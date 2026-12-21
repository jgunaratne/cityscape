import * as T from 'three';
import { sky } from './sky.ts';

// Pair opposing samples of the depth field to estimate how much of the sky
// nearby geometry occludes. On a planar wall the slopes cancel. A depth
// discontinuity beyond the kernel's world radius cannot darken the surface.
const contactShader = `
  varying vec2 v;
  uniform sampler2D image,dep;
  uniform mat4 inverseProj;
  uniform vec2 resolution;
  uniform float night,dusk,radius;
  float depthAt(vec2 p) {
    float d=texture2D(dep,p).x*2.-1.;
    return (inverseProj[2][2]*d+inverseProj[3][2])/(inverseProj[2][3]*d+inverseProj[3][3]);
  }
  float horizon(float dz,float r){
    return dz*inversesqrt(r*r+dz*dz)*(1.-smoothstep(r*2.,r*7.,abs(dz)));
  }
  void main(){
    vec3 c=texture2D(image,v).rgb;
    float range=depthAt(v);
    float occlusion=0.;
    for(int k=0;k<8;k++) {
      float a=float(k)*2.39996;
      float px=1.75+radius*float(k)/7.;
      vec2 d=vec2(cos(a),sin(a))*px/resolution;
      float r=.25*px/radius;
      float cavity=horizon(depthAt(v+d)-range,r)+horizon(depthAt(v-d)-range,r);
      occlusion+=max(0.,cavity-.11);
    }
    c*=mix(vec3(1.),vec3(.48,.54,.64),clamp(occlusion*.135,0.,1.));
    // Mipmap levels form a cheap light pyramid for diffuse highlights.
    vec3 small=textureLod(image,v,2.1).rgb;
    vec3 halo=textureLod(image,v,4.1).rgb;
    c+=max(small-.7,0.)*.14+max(halo-.6,0.)*.1;
    c+=night*(max(small-.11,0.)*.52+max(halo-.075,0.)*.68);
    vec3 soft=textureLod(image,v,5.65).rgb;
    c+=max(soft-.48,0.)*.092;
    c+=dusk*vec3(.105,.046,.01)*smoothstep(.4,1.,v.y-.42*v.x);
    c+=night*vec3(1.,.74,.51)*max(soft.r-.071,0.)*.22;
    c+=dusk*vec3(1.,.56,.25)*max(small.r-.49,0.)*.2;
    c*=mix(vec3(1.),vec3(.97,1.015,1.06),1.-smoothstep(.03,.36,dot(c,vec3(.2,.7,.1))));
    gl_FragColor=vec4(c,1.);
  }`;
const vert = `varying vec2 v;void main(){v=uv;gl_Position=vec4(position.xy,0.,1.);}`;

// Keep both color and depth. The AO and light pyramid are rebuilt only when
// moving the camera or editing the city, not every time a car moves.
export class Scenery {
  target: T.WebGLRenderTarget;
  filtered: T.WebGLRenderTarget;
  shade: T.Scene;
  camera: T.OrthographicCamera;
  uniforms: {
    [uniform: string]: T.IUniform;
    image: T.IUniform<T.Texture>;
    dep: T.IUniform<T.DepthTexture | null>;
    night: T.IUniform<number>;
    dusk: T.IUniform<number>;
    resolution: T.IUniform<T.Vector2>;
    inverseProj: T.IUniform<T.Matrix4>;
    radius: T.IUniform<number>;
  };
  image: { value: T.Texture };

  constructor(scene: T.Scene) {
    this.target = new T.WebGLRenderTarget(1, 1, {
      samples: 4,
      depthTexture: new T.DepthTexture(1, 1),
      generateMipmaps: true,
      minFilter: T.LinearMipmapLinearFilter,
    });
    this.filtered = new T.WebGLRenderTarget(1, 1, { depthBuffer: false });
    this.shade = new T.Scene();
    this.camera = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1);
    this.uniforms = {
      image: { value: this.target.texture },
      dep: { value: this.target.depthTexture },
      night: sky.night,
      dusk: sky.dusk,
      resolution: sky.resolution,
      inverseProj: { value: new T.Matrix4() },
      radius: { value: 8 },
    };
    const plane = new T.PlaneGeometry(2, 2);
    const pass = new T.ShaderMaterial({
      uniforms: this.uniforms,
      vertexShader: vert,
      fragmentShader: contactShader,
    });
    this.shade.add(new T.Mesh(plane, pass));
    this.image = { value: this.filtered.texture };
    const copy = new T.ShaderMaterial({
      uniforms: { image: this.image, dep: this.uniforms.dep },
      depthFunc: T.AlwaysDepth,
      vertexShader: vert,
      fragmentShader: `uniform sampler2D image;uniform sampler2D dep;varying vec2 v;
        void main(){gl_FragColor=texture2D(image,v);gl_FragDepth=texture2D(dep,v).x;}`,
    });
    const quad = new T.Mesh(plane, copy);
    quad.renderOrder = -1000;
    quad.frustumCulled = false;
    quad.layers.set(1);
    scene.add(quad);
    for (const obj of scene.children) {
      if (obj instanceof T.Light) obj.layers.enable(1);
      if (obj.name === 'water') obj.layers.set(1);
    }
  }
  resize(w: number, h: number, samples: number): void {
    if (this.target.samples !== samples) this.target.dispose();
    this.target.samples = samples;
    this.target.texture.generateMipmaps = !!samples;
    this.target.texture.minFilter = samples ? T.LinearMipmapLinearFilter : T.LinearFilter;
    this.target.setSize(w, h);
    this.filtered.setSize(samples ? w : 1, samples ? h : 1);
    sky.resolution.value.set(w, h);
  }
  render(renderer: T.WebGLRenderer, scene: T.Scene, camera: T.Camera, span: number): void {
    camera.layers.set(0);
    renderer.setRenderTarget(this.target);
    renderer.render(scene, camera);
    camera.layers.enableAll();
    if (!this.target.samples) {
      this.image.value = this.target.texture;
      return;
    }
    this.uniforms.inverseProj.value.copy(camera.projectionMatrixInverse);
    this.uniforms.radius.value = T.MathUtils.clamp((this.target.height / span) * 0.22, 3, 24);
    renderer.setRenderTarget(this.filtered);
    renderer.render(this.shade, this.camera);
    this.image.value = this.filtered.texture;
  }
}
