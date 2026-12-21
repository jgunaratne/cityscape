import { shoreMask, skyline, sunlight, glassShader } from './environment.ts';
import * as T from 'three';
import { bindSurfaces } from './surfaces.ts';
import type { SurfaceName } from './surfaces.ts';
import { sky } from './sky.ts';
import { GRID_SIDE, N, hash, terrainOf } from '../shared/world.ts';
import type { Terrain } from '../shared/world.ts';

// Keep the window grid in sync with the near-camera sills and mullions.
// Even distant towers share this shader instead of instancing every pane.
export function facade(glass: boolean): T.MeshPhongMaterial {
  const mat = new T.MeshPhongMaterial({
    specular: glass ? 0x6b879e : 0x24282e,
    shininess: glass ? 68 : 16,
  });
  mat.customProgramCacheKey = () => (glass ? 'curtain-wall-v2' : 'masonry-v2');
  mat.onBeforeCompile = (shader) => {
    shader.uniforms.night = sky.night;
    if (glass) {
      shader.uniforms.skyline = skyline;
      shader.uniforms.sunlight = sunlight;
    }
    shader.uniforms.dusk = sky.dusk;
    const vary =
      'uniform float night; uniform float dusk; varying vec3 vSite; varying vec3 vWorldNormal; varying vec3 vSize; varying vec3 vSide; varying vec2 vUV;\n';
    shader.vertexShader =
      vary +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      vSite = (instanceMatrix * vec4(position, 1.)).xyz;
      vWorldNormal=inverseTransformDirection(transformedNormal,viewMatrix);
      vSide = abs(normal);
      vUV = uv;
      vSize = vec3(length(instanceMatrix[0].xyz), length(instanceMatrix[1].xyz), length(instanceMatrix[2].xyz));
    `,
      );
    shader.fragmentShader =
      vary +
      (glass ? glassShader + '\n' : '') +
      shader.fragmentShader.replace(
        '#include <color_fragment>',
        `
      #include <color_fragment>
      if (vSide.y < .5) {
        vec2 grid = max(vec2(1.), floor(vec2(mix(vSize.x,vSize.z,vSide.x), vSize.y) * vec2(${glass ? '8.,6.7' : '5.7,5.4'})+.45));
        vec2 p = vUV * grid;
        vec2 cell = abs(fract(p) - .5);
        vec2 aa = min(fwidth(p)*.42,vec2(.31))+.001;
        vec2 lot=floor(vSite.xz+.5);
        float roomHash=dot(floor(p),vec2(23.187,7.32))+dot(lot,vec2(3.61,9.53));
        float variation=fract(sin(roomHash)*138.387);
        float blinds=fract(sin(roomHash*4.2)*433.21);
        float lightMask=smoothstep(.5,.52,variation+blinds*.12);
        float frame=1.-smoothstep(.02,.093,min(fract(p.y),1.-fract(p.y)));
        vec2 edges = vec2(${glass ? '.465,.433' : '.285,.29'});
        vec2 masks = 1.-smoothstep(edges-aa,edges+aa,cell);
        float pane = masks.x * masks.y;
        vec3 wall = diffuseColor.rgb;
        vec3 eye=isOrthographic?vec3(viewMatrix[0][2],viewMatrix[1][2],viewMatrix[2][2]):normalize(cameraPosition-vSite);
        vec3 n=normalize(vWorldNormal);
        ${
          glass
            ? `
          vec3 reflected = mix(wall*.37, wall*1.24+vec3(.08,.16,.19),vUV.y);
          reflected*=detail_glass(p/8.,1.26);
          float rim=pow(1.-clamp(dot(eye,n),0.,1.),4.);
          vec3 ray=reflect(-eye,n);
          if(surfaceStrength>.5){
            vec3 viewColor=reflectCity(vSite,ray,night,dusk);
            reflected=mix(reflected,viewColor*vec3(.57,.88,1.02),.46+.30*rim);
            totalEmissiveRadiance+=viewColor*(.08+.23*rim+night*.12)*pane;
            vec3 lightDir=normalize(vec3(sunlight.x,sunlight.y*.26,sunlight.z));
            float sun=clamp(dot(ray,lightDir),0.,1.);
            float stripe=clamp(dot(normalize(ray.xz),normalize(sunlight.xz)),0.,1.);
            float sparkle=pow(sun,38.)+.43*pow(stripe,96.)*smoothstep(.14,.99,vUV.y);
            totalEmissiveRadiance+=mix(vec3(1.,.94,.74),vec3(1.,.48,.17),dusk)*sparkle*pane*(1.-night);
          }
          reflected+=vec3(.12,.2,.27)*rim;
          reflected=mix(reflected,vec3(.91,.49,.18),dusk*vUV.y*.48);
          diffuseColor.rgb = mix(wall*.35+.045, reflected*(.78+variation*.34),pane);
        `
            : `
          vec2 wallUV=vec2(vUV.x*mix(vSize.x,vSize.z,vSide.x),vSite.y);
          vec3 brickwork=detail_brick(wallUV*1.18,1.78);
          vec3 panels=detail_concrete(wallUV*1.55,1.92);
          wall*=mix(brickwork,panels,smoothstep(1.2,2.2,vSize.y));
          // Subtle horizontal stone course / cornice band between stories.
          float course=1.-smoothstep(.0,.055,abs(fract(p.y)-.04));
          wall*=1.-course*.11;
          // Crisp sky-reflecting tint on masonry windows with subtle Fresnel rim.
          float wRim=pow(1.-clamp(dot(eye,n),0.,1.),3.);
          vec3 window = mix(vec3(.035,.089,.14), vec3(.18,.36,.46), variation);
          window += vec3(.09,.15,.22)*wRim*(1.-night*.7);
          if(variation > .93) window=vec3(1.,.69,.26);
          diffuseColor.rgb = mix(wall, window, pane);
        `
        }
        diffuseColor.rgb *= .73 + .27*smoothstep(0.,.48,vSite.y);
        diffuseColor.rgb*=1.-frame*.08;
        // Recessed rooms slide behind the outside frames as the camera moves.
        // Fade sub-pixel features out before they turn into shimmer.
        float detail=(1.-smoothstep(.041,.104,max(aa.x,aa.y)))*surfaceStrength;
        float aperture=1.;
        if(detail>.01){
          vec2 uv=(fract(p)-.5)/edges;
          vec2 offset=vec2(dot(eye,vec3(n.z,0.,-n.x)),eye.y)*.20/max(.37,dot(eye,n));
          vec2 room=uv-offset;
          float recess=smoothstep(.87,1.05,max(abs(room.x),abs(room.y)));
          float shade=step(.48,blinds)*smoothstep(1.48-1.61*blinds,1.60-1.61*blinds,room.y);
          float bar=1.-smoothstep(.018,.045+aa.x*2.,abs(uv.x));
          float slat=.87+.13*cos(room.y*28.)*(1.-smoothstep(.014,.04,aa.y));
          vec3 inner=mix(diffuseColor.rgb,vec3(.49,.47,.39)*slat,.46*shade);
          inner*=1.-.44*recess;
          inner=mix(inner,wall*.36+.04,.73*bar);
          diffuseColor.rgb=mix(diffuseColor.rgb,inner,pane*detail);
          aperture-=detail*max(.8*bar,max(.42*recess,.55*shade));
        }
        float lit=pane*aperture*lightMask*(night+dusk*.47);
        vec3 tungsten=vec3(.99,.52,.16);
        vec3 skyLight=vec3(.22,.53,.81);
        vec3 warmth=mix(tungsten,skyLight,step(.75,fract(lot.x*.3+lot.y*.16+variation*.25)));
        totalEmissiveRadiance+=warmth*lit*(.33+.68*blinds);
        totalEmissiveRadiance+=night*pane*vec3(.003,.016,.033);
      } else {
        // Textured flat rooftops with concrete/membrane grain and subtle parapet-edge AO.
        vec2 roofUV = vSite.xz * 1.15;
        diffuseColor.rgb *= detail_concrete(roofUV, 1.35);
        float edgeDist = min(min(vUV.x, 1. - vUV.x), min(vUV.y, 1. - vUV.y));
        float parapetAO = 0.78 + 0.22 * smoothstep(0.0, 0.11, edgeDist);
        vec2 seam = abs(fract(vSite.xz * 2.4) - 0.5);
        float seamLine = 1.0 - 0.06 * (1.0 - smoothstep(0.46, 0.495, max(seam.x, seam.y)));
        diffuseColor.rgb *= parapetAO * seamLine;
      }
    `,
      );
    const surfaceNames: SurfaceName[] = glass ? ['glass', 'concrete'] : ['brick', 'concrete'];
    bindSurfaces(shader, ...surfaceNames);
  };
  return mat;
}

// Continuous terrain with adaptive flat-plain & open-water quad merging to keep
// triangle counts low while preserving 0.5-tile resolution on shores and peaks.
export function landscape(
  scene: T.Scene,
  city: { terrain?: Terrain; terrainId?: string } | null = null,
): { value: number } {
  const S = GRID_SIDE;
  const vCount = S * S;
  const { ELEV_GRID: elevGrid, BANK_GRID: bankGrid } = terrainOf(city);
  const positions = new Float32Array(vCount * 3);
  const colors = new Float32Array(vCount * 3);

  const c = new T.Color(),
    cAux = new T.Color();
  const sand = new T.Color(0xffdf97),
    wetBed = new T.Color(0xb8a369);
  const dark = new T.Color(0x5cab54),
    pale = new T.Color(0xbad958);
  const forest = new T.Color(0x3f8f46),
    moss = new T.Color(0x63a84a);
  const slate = new T.Color(0x687584),
    granite = new T.Color(0x949087);
  const snow = new T.Color(0xf4f9fd),
    snowShade = new T.Color(0xdbe8f5);

  for (let iz = 0; iz < S; iz++) {
    const z = iz * 0.5 - 0.5;
    const izU = iz > 0 ? iz - 1 : 0;
    const izD = iz + 1 < S ? iz + 1 : S - 1;
    const row = iz * S;
    for (let ix = 0; ix < S; ix++) {
      const x = ix * 0.5 - 0.5;
      const idx = row + ix;
      const y = elevGrid[idx];
      const d = bankGrid[idx];

      const p3 = idx * 3;
      positions[p3] = x;
      positions[p3 + 1] = y;
      positions[p3 + 2] = z;

      const v =
        0.48 +
        0.13 * Math.sin(x * 0.69 + z * 0.29) +
        0.135 * Math.cos(z * 0.92 - x * 0.33) +
        0.21 * Math.sin(z * 0.27 + x * 0.2) +
        0.08 * hash(idx, 4);
      c.copy(dark).lerp(pale, v);

      if (y > 0.01) {
        const ixL = ix > 0 ? ix - 1 : 0;
        const ixR = ix + 1 < S ? ix + 1 : S - 1;
        const sx = elevGrid[row + ixR] - elevGrid[row + ixL];
        const sz = elevGrid[izD * S + ix] - elevGrid[izU * S + ix];
        const slope = Math.hypot(sx, sz);

        const hillMix = T.MathUtils.smoothstep(y, 0.08, 2.0);
        cAux.copy(forest).lerp(moss, T.MathUtils.clamp(v, 0, 1));
        c.lerp(cAux, hillMix * 0.88);

        const strata = 0.5 + 0.5 * Math.sin(y * 2.8 + x * 0.22 - z * 0.19);
        const rockElev = T.MathUtils.smoothstep(y + (v - 0.5) * 1.1, 3.4, 6.2);
        const rockSlope =
          T.MathUtils.smoothstep(slope, 0.42, 0.92) * T.MathUtils.smoothstep(y, 0.5, 2.2);
        const rockMix = Math.max(rockElev, rockSlope);
        if (rockMix > 0) {
          cAux.copy(slate).lerp(granite, T.MathUtils.clamp(0.25 + 0.5 * strata + 0.2 * v, 0, 1));
          c.lerp(cAux, rockMix);
        }

        const snowLine = 6.9 + (v - 0.5) * 1.1 + 1.5 * T.MathUtils.smoothstep(slope, 0.72, 1.35);
        const snowMix = T.MathUtils.smoothstep(y, snowLine - 0.7, snowLine + 1.1);
        if (snowMix > 0) {
          cAux.copy(snow).lerp(snowShade, T.MathUtils.smoothstep(slope, 0.25, 0.9) * 0.45);
          c.lerp(cAux, snowMix);
        }
      }

      const sandMask =
        T.MathUtils.smoothstep(0.52 - d, 0, 0.42) * (1 - T.MathUtils.smoothstep(y, 0.3, 1.2));
      if (sandMask > 0) c.lerp(sand, sandMask);
      if (d < 0.05) c.lerp(wetBed, T.MathUtils.smoothstep(-d, 0, 0.65) * 0.45);

      colors[p3] = c.r;
      colors[p3 + 1] = c.g;
      colors[p3 + 2] = c.b;
    }
  }

  const landIndices = [];
  for (let tz = 0; tz < N; tz++) {
    const z0 = tz * 2;
    const zMin = z0 > 0 ? z0 - 1 : 0;
    const zMax = z0 + 3 < S ? z0 + 3 : S - 1;
    for (let tx = 0; tx < N; tx++) {
      const x0 = tx * 2;
      const xMin = x0 > 0 ? x0 - 1 : 0;
      const xMax = x0 + 3 < S ? x0 + 3 : S - 1;
      let flat = true;
      for (let iz = zMin; iz <= zMax && flat; iz++) {
        const r = iz * S;
        for (let ix = xMin; ix <= xMax; ix++) {
          if (elevGrid[r + ix] !== 0) {
            flat = false;
            break;
          }
        }
      }
      if (flat) {
        const a = z0 * S + x0,
          b = a + 2,
          d = a + 2 * S,
          e = d + 2;
        landIndices.push(a, d, b, b, d, e);
      } else {
        for (let dz = 0; dz < 2; dz++) {
          const r0 = (z0 + dz) * S,
            r1 = r0 + S;
          for (let dx = 0; dx < 2; dx++) {
            const a = r0 + x0 + dx,
              b = a + 1,
              d = r1 + x0 + dx,
              e = d + 1;
            landIndices.push(a, d, b, b, d, e);
          }
        }
      }
    }
  }

  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.BufferAttribute(positions, 3));
  geo.setAttribute('color', new T.BufferAttribute(colors, 3));
  geo.setIndex(landIndices);
  geo.computeVertexNormals();
  const meadow = new T.MeshLambertMaterial({ vertexColors: true });
  meadow.onBeforeCompile = (shader) => {
    shader.uniforms.shoreMask = shoreMask;
    shader.vertexShader =
      'varying vec3 field;\n' +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `#include <begin_vertex>
      field=position;`,
      );
    shader.fragmentShader =
      `uniform sampler2D shoreMask;varying vec3 field;
      float seed(vec2 p){vec3 q=fract(p.xyx*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
      float patches(vec2 p){vec2 i=floor(p);vec2 u=fract(p);u=u*u*(3.-2.*u);
        return mix(mix(seed(i),seed(i+vec2(1.,0.)),u.x),mix(seed(i+vec2(0.,1.)),seed(i+1.),u.x),u.y);}
      \n` +
      shader.fragmentShader.replace(
        '#include <color_fragment>',
        `#include <color_fragment>
        vec2 bed=field.xz+vec2(field.y*.27,field.y*.6);
        vec3 turf=detail_meadow(bed*.48,.94);
        vec3 crag=detail_granite(bed*.28,1.45);
        vec3 dune=detail_sand(bed*.74,1.62);
        float beach=1.-smoothstep(-.15,.01,field.y);
        float apron=texture2D(shoreMask,(field.xz+.5)/${N}.0).r;
        float sandCoverage=smoothstep(.02,.83,apron+.19*(patches(bed*3.)-.5)*apron);
        vec3 sandColor=mix(vec3(.62,.382,.166),vec3(.97,.775,.435),smoothstep(-.19,-.025,field.y));
        diffuseColor.rgb=mix(diffuseColor.rgb,sandColor,sandCoverage);
        beach=max(beach,sandCoverage);
        float graniteWeight=smoothstep(1.6,4.8,field.y)*(1.-smoothstep(6.9,8.4,field.y));
        diffuseColor.rgb*=mix(mix(turf,dune,beach),crag,graniteWeight);
        float clumps=patches(bed*1.9)*.45+patches(bed*7.3)*.35+patches(bed*25.)*.2;
        float grit=seed(floor(bed*65.));
        float slope=smoothstep(.4,3.,field.y);
        diffuseColor.rgb*=.99+.26*(clumps-.5)+.054*(grit-.5);
        diffuseColor.rgb+=vec3(.014,.013,.002)*smoothstep(.7,.8,clumps);
        diffuseColor.rgb*=1.+slope*(.32*(patches(bed*5.3)-.5)+.085*sin(22.*field.y+clumps*4.));
      `,
      );
    bindSurfaces(shader, 'meadow', 'granite', 'sand');
  };
  const land = new T.Mesh(geo, meadow);
  land.name = 'land';
  land.receiveShadow = true;
  scene.add(land);

  // Build compact water mesh at y = -0.22 (merging open deep-water quads).
  const remap = new Int32Array(vCount).fill(-1);
  const wPos: number[] = [],
    wNorm: number[] = [],
    wShore: number[] = [],
    wIndices: number[] = [];
  const wVert = (idx: number): number => {
    let v = remap[idx];
    if (v >= 0) return v;
    v = wShore.length;
    remap[idx] = v;
    const p3 = idx * 3;
    wPos.push(positions[p3], -0.22, positions[p3 + 2]);
    wNorm.push(0, 1, 0);
    wShore.push(bankGrid[idx]);
    return v;
  };
  const pushWaterQuad = (a: number, b: number, d: number, e: number): void => {
    const va = wVert(a),
      vb = wVert(b),
      vd = wVert(d),
      ve = wVert(e);
    wIndices.push(va, vd, vb, vb, vd, ve);
  };

  for (let tz = 0; tz < N; tz++) {
    const z0 = tz * 2;
    for (let tx = 0; tx < N; tx++) {
      const x0 = tx * 2;
      let minB = Infinity,
        maxB = -Infinity;
      for (let dz = 0; dz <= 2; dz++) {
        const r = (z0 + dz) * S + x0;
        for (let dx = 0; dx <= 2; dx++) {
          const b = bankGrid[r + dx];
          if (b < minB) minB = b;
          if (b > maxB) maxB = b;
        }
      }
      if (minB >= 0.7) continue;
      if (maxB < -1.5) {
        const a = z0 * S + x0;
        pushWaterQuad(a, a + 2, a + 2 * S, a + 2 * S + 2);
      } else {
        for (let dz = 0; dz < 2; dz++) {
          const r0 = (z0 + dz) * S + x0,
            r1 = r0 + S;
          for (let dx = 0; dx < 2; dx++) {
            const a = r0 + dx,
              b = a + 1,
              d = r1 + dx,
              e = d + 1;
            if (Math.min(bankGrid[a], bankGrid[b], bankGrid[d], bankGrid[e]) < 0.7) {
              pushWaterQuad(a, b, d, e);
            }
          }
        }
      }
    }
  }

  const waterGeo = new T.BufferGeometry();
  waterGeo.setAttribute('position', new T.Float32BufferAttribute(wPos, 3));
  waterGeo.setAttribute('normal', new T.Float32BufferAttribute(wNorm, 3));
  waterGeo.setAttribute('shore', new T.Float32BufferAttribute(wShore, 1));
  waterGeo.setIndex(wIndices);

  const time = { value: 0 };
  const surface = new T.MeshLambertMaterial({ color: 0xffffff });
  surface.onBeforeCompile = (shader) => {
    shader.uniforms.now = time;
    shader.uniforms.shoreMask = shoreMask;
    for (const name of ['resolution', 'mirror', 'reflection', 'night', 'dusk'] as const)
      shader.uniforms[name] = sky[name];
    shader.vertexShader =
      'attribute float shore; varying vec3 wet;\n' +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      wet = vec3(position.xz, shore);
    `,
      );
    shader.fragmentShader =
      `uniform sampler2D shoreMask;uniform float now,night,dusk,reflection; uniform sampler2D mirror; uniform vec2 resolution; varying vec3 wet;
      float random2(vec2 p){ vec3 q=fract(p.xyx*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
      float ripple(vec2 p) {
        vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
        return mix(mix(random2(i),random2(i+vec2(1,0)),f.x),mix(random2(i+vec2(0,1)),random2(i+1.),f.x),f.y);
      }\n` +
      shader.fragmentShader.replace(
        '#include <color_fragment>',
        `
      vec2 p = mat2(.81,.586,-.586,.81)*wet.xy;
      float t=now*.36;
      float wave = ripple(p*vec2(3.8,16.)+vec2(t,-t*1.5));
      float swell = ripple(p*vec2(1.4,4.)+vec2(t*.6,t));
      float edge = -wet.z + .09*wave + .085*sin(p.y*7.+t);
      vec3 sea=mix(vec3(.014,.64,.68),vec3(.008,.251,.58),smoothstep(0.,1.9,edge+.38*swell));
      sea=mix(sea,vec3(.005,.165,.44),smoothstep(2.4,11.,edge+.5*swell));
      sea += vec3(.018,.061,.078)*(swell+wave-.8);
      sea += vec3(.42,.56,.59)*smoothstep(.86,.99,wave+.063*swell);
      float surf = pow(.5+.5*sin(edge*12.-now*1.35+2.*swell), 6.);
      sea += vec3(.14,.19,.18)*surf*(1.-smoothstep(.08,1.3,edge))*smoothstep(.04,.22,edge);
      sea += vec3(.37,.36,.25)*(1.-smoothstep(.045,.18,edge));
      float ripples=ripple(p*vec2(6.1,43.)-vec2(t*.36,t));
      float streak=smoothstep(.87,.97,ripples*.6+wave*.4);
      vec3 rippleSun=mix(vec3(1.,.98,.8),vec3(1.,.41,.11),dusk);
      sea=mix(sea, vec3(.12,.29,.42),dusk*.46);
      sea+=rippleSun*streak*.55;
      if(reflection>.5){
        vec2 coords=gl_FragCoord.xy/resolution;
        vec2 delta=vec2(swell+wave-1.,ripples+wave-1.);
        vec2 projected=vec2(1.-coords.x,coords.y) + delta*vec2(.007,.019);
        vec4 mirrored=textureLod(mirror,clamp(projected,vec2(.001),vec2(.999)),.46);
        float strength=smoothstep(-.12,.54,edge)*(.38+.32*swell+.28*night);
        sea*=1.-mirrored.a*strength*.78;
        totalEmissiveRadiance+=mirrored.rgb*strength*(.55+night*.52);
        float glow=exp(-abs(coords.x-.23+.11*delta.x)*6.);
        totalEmissiveRadiance+=dusk*glow*(.07+.59*wave*wave+.55*streak)*vec3(.99,.41,.105);
      }
      totalEmissiveRadiance+=night*vec3(.003,.012,.036)*(.45+swell);
      float coast=texture2D(shoreMask,(wet.xy+.5)/${N}.0).r;
      float swash=edge+.066*sin(now*1.12+p.x*2.3)+.042*(wave-.5);
      vec3 lagoon=mix(vec3(.65,.79,.56),vec3(.048,.66,.71),smoothstep(.03,.58,swash));
      sea=mix(sea,lagoon,coast*(1.-smoothstep(.3,1.36,swash))*.86);
      sea+=coast*vec3(.68,.63,.53)*(.54+.46*wave)*(1.-smoothstep(.024,.11,abs(swash-.085)));
      diffuseColor.rgb=sea;
    `,
      );
  };
  const water = new T.Mesh(waterGeo, surface);
  water.name = 'water';
  water.receiveShadow = true;
  water.visible = wIndices.length > 0;
  water.layers.set(1);
  scene.add(water);
  return time;
}

// Subtle miniature lens: sample the periphery only. The center stays sharp
// and the HUD is rendered separately by the browser, at native resolution.
export function lens() {
  const scene = new T.Scene(),
    camera = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1);
  const target = new T.WebGLRenderTarget(1, 1, { samples: 4 });
  const uniforms = {
    image: { value: target.texture },
    pixel: { value: new T.Vector2() },
    blur: { value: 1 },
  };
  const material = new T.ShaderMaterial({
    uniforms,
    vertexShader: `varying vec2 v; void main(){v=uv;gl_Position=vec4(position.xy,0.,1.);}`,
    fragmentShader: `uniform sampler2D image; uniform vec2 pixel; uniform float blur; varying vec2 v;
      void main(){
        float k = smoothstep(.235,.545,abs(v.y-.48))*blur;
        vec3 c=texture2D(image,v).rgb;
        if (k>.05) {
          vec2 r = k*pixel*2.6;
          vec3 b=vec3(0.);
          for (int i=1;i<=12;i++) {
            float a=float(i)*2.39996;
            b += texture2D(image,v+r*sqrt(float(i)/12.)*vec2(cos(a),sin(a))).rgb;
          }
          c = (c+b)/13.;
        }
        c *= (1.035-.25*dot(v-.5,v-.5));
        gl_FragColor=vec4(c,1.);
        #include <colorspace_fragment>
      }`,
  });
  scene.add(new T.Mesh(new T.PlaneGeometry(2, 2), material));
  return { scene, camera, target, uniforms };
}
