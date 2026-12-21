import { isAzure } from '../shared/util.ts';
import * as T from 'three';
import { CHUNK } from './models.ts';
import { sky } from './sky.ts';
import { N, MID, terrainOf } from '../shared/world.ts';
import { axis, isStreet } from './transport/transport.ts';
import type { City } from '../shared/sim.ts';

export interface LightChunk {
  x: number;
  z: number;
  lod: number;
  azureBridge?: boolean;
  data: Record<string, { m: ArrayLike<number>; c: ArrayLike<number> } | undefined>;
}

// Impostors instead of per-lamp point lights. Two instanced passes cover both
// the pool on the pavement and the glow around the visible bulb. They share
// the same depth test as scenery, so a tower can occlude the light behind it.
function splats(floor: boolean): T.InstancedMesh {
  const material = new T.ShaderMaterial({
    transparent: true,
    blending: T.AdditiveBlending,
    depthWrite: false,
    uniforms: { night: sky.night, dusk: sky.dusk },
    vertexShader: `varying vec2 p; varying vec3 tint;
      void main(){
        p=position.xy*2.;tint=instanceColor;
        vec4 center=modelViewMatrix*instanceMatrix*vec4(0.,0.,0.,1.);
        ${floor ? 'center=modelViewMatrix*instanceMatrix*vec4(position.x,0.,position.y,1.);' : 'center.xy+=position.xy*length(instanceMatrix[0].xyz);'}
        gl_Position=projectionMatrix*center;
      }`,
    fragmentShader: `varying vec2 p;varying vec3 tint;uniform float night,dusk;
      void main(){
        float d=dot(p,p);float falloff=max(0.,1.-d);
        float intensity=${floor ? 'falloff*falloff*.181' : '(.048/(d+.018))*falloff'};
        gl_FragColor=vec4(tint*intensity*(night+.34*dusk),1.);
      }`,
    side: T.DoubleSide,
    forceSinglePass: true,
  });
  const mesh = new T.InstancedMesh(new T.PlaneGeometry(1, 1), material, 3072);
  mesh.setColorAt(0, new T.Color());
  mesh.count = 0;
  mesh.frustumCulled = false;
  return mesh;
}
export class StreetLights {
  pools: T.InstancedMesh;
  glows: T.InstancedMesh;
  constructor(scene: T.Scene) {
    this.pools = splats(true);
    this.glows = splats(false);
    scene.add(this.pools, this.glows);
  }
  refresh(city: City, chunks: readonly LightChunk[]): void {
    const { glows, pools } = this;
    glows.count = pools.count = 0;
    glows.visible = pools.visible = sky.night.value + sky.dusk.value > 0;
    if (!glows.visible) return;
    const color = new T.Color(),
      m = new T.Matrix4(),
      elevFn = terrainOf(city).elevation;
    function put(
      mesh: T.InstancedMesh,
      x: number,
      y: number,
      z: number,
      size: number,
      hex: number,
    ): void {
      if (mesh.count >= mesh.instanceMatrix.count) return;
      m.makeScale(size, size, size);
      m.setPosition(x, y, z);
      mesh.setMatrixAt(mesh.count, m);
      mesh.setColorAt(mesh.count++, color.set(hex));
    }
    for (const chunk of chunks) {
      if (chunk.lod === 2) continue;
      const lamp = chunk.data.lamp;
      if (lamp)
        for (let j = 0; j < lamp.c.length / 3; j++) {
          const off = j * 16 + 12;
          const hue = color.fromArray(lamp.c, j * 3).getHex();
          put(glows, lamp.m[off], lamp.m[off + 1], lamp.m[off + 2], 0.37, hue);
        }
      for (let z = chunk.z; z < chunk.z + CHUNK; z++)
        for (let x = chunk.x; x < chunk.x + CHUNK; x++) {
          const i = z * N + x;
          const type = city.type[i];
          if (!isStreet(type)) continue;
          const along = axis(city, x, z, i, type);
          const off = (x + z) % 2 ? 0.24 : -0.24;
          const u = x + (along ? 0 : off),
            v = z + (along ? off : 0);
          const ground = Math.max(0, elevFn(x, z));
          const color = type === 14 || type === 47 ? 0x9dceff : 0xffab49;
          put(pools, u, ground + 0.082, v, 1.15, color);
          if ((x + z) % 3 === 0)
            put(
              glows,
              x + (along ? 0 : 0.315),
              ground + 0.407,
              z + (along ? 0.315 : 0),
              0.37,
              color,
            );
          if (
            isAzure(city) &&
            chunk.azureBridge &&
            x === MID - 2 &&
            z >= MID + 4 &&
            z <= MID + 10 &&
            type === 1
          ) {
            for (let side of [-1, 1])
              for (let k = 0; k < 3; k++) {
                const dz = z + k / 3 - 0.333 - (MID + 7);
                const h =
                  Math.abs(dz) < 1.8
                    ? 0.665 + 1.44 * (dz / 1.8) ** 2
                    : 2.1 - 1.21 * (Math.abs(dz) - 1.8);
                put(glows, x + side * 0.36, h, z + k / 3 - 0.333, 0.255, 0xff922d);
              }
          }
        }
    }
    for (const mesh of [glows, pools]) {
      mesh.instanceMatrix.needsUpdate = true;
      if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true;
    }
  }
}
