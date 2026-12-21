import * as T from 'three';
import { N, terrainOf } from '../shared/world.ts';
import type { Terrain } from '../shared/world.ts';
import { towerShapes } from './buildings/towerShapes.ts';

export interface EnvCity {
  type?: ArrayLike<number>;
  terrain?: Terrain;
  terrainId?: string;
}

// Compact world-space fields are shared across instanced surfaces. Updating
// these on edits avoids a second full city render for every reflective wall.
function field(n: number, channels: number): { value: T.DataTexture } {
  const t = new T.DataTexture(
    new Uint8Array(n * n * channels),
    n,
    n,
    channels === 1 ? T.RedFormat : T.RGBAFormat,
  );
  if (channels === 1) t.magFilter = t.minFilter = T.LinearFilter;
  t.needsUpdate = true;
  return { value: t };
}
const scale = 4;
export const shoreMask = field(N * scale, 1);
export const skyline = field(N, 4);
export const sunlight = { value: new T.Vector3() };
const terrain = new Uint8Array(N * N * 4);

export function updateTerrain(city: EnvCity | null = null): void {
  const elevFn = terrainOf(city).elevation;
  const bankFn = terrainOf(city).bank;
  for (let i = 0; i < N * N; i++) {
    const x = i % N,
      z = Math.floor(i / N),
      h = elevFn(x, z),
      d = bankFn(x, z);
    const rgb =
      d < 0 ? [7, 113, 165] : d < 0.5 ? [221, 183, 105] : h > 2 ? [108, 125, 139] : [56, 120, 53];
    terrain.set([...rgb, Math.min(255, Math.max(0, Math.round(h * 16)))], i * 4);
  }
  if (city?.type) updateShore(city as EnvCity & { type: ArrayLike<number> });
}

updateTerrain();

export function updateShore(city: EnvCity & { type: ArrayLike<number> }): void {
  const mask = shoreMask.value.image.data as Uint8Array,
    n = N * scale;
  const bankFn = terrainOf(city).bank;
  mask.fill(0);
  for (let i = 0; i < N * N; i++) {
    if (city.type[i] !== 26) continue;
    const x = i % N,
      z = Math.floor(i / N);
    // Feather the lawn boundary, spreading farther on the downhill side so
    // neighboring beaches share a single apron all the way into the shallows.
    for (let v = Math.max(0, z * scale - 8); v < Math.min(n, z * scale + 12); v++)
      for (let u = Math.max(0, x * scale - 8); u < Math.min(n, x * scale + 12); u++) {
        const wx = (u + 0.5) / scale - 0.5,
          wz = (v + 0.5) / scale - 0.5;
        const d = Math.hypot(
          Math.max(0, Math.abs(wx - x) - 0.4),
          Math.max(0, Math.abs(wz - z) - 0.4),
        );
        const slope = 1 - T.MathUtils.smoothstep(bankFn(wx, wz), -0.8, 0.89);
        const a = 1 - T.MathUtils.smoothstep(d, 0.11 + 0.48 * slope, 0.53 + 1.35 * slope);
        mask[v * n + u] = Math.max(mask[v * n + u], Math.round(a * 255));
      }
  }
  shoreMask.value.needsUpdate = true;
}

export function updateSkyline(
  city: { type: ArrayLike<number> },
  meshes: Record<string, T.InstancedMesh | undefined>,
): void {
  const data = skyline.value.image.data as Uint8Array;
  data.set(terrain);
  for (let i = 0; i < N * N; i++) {
    const t = city.type[i];
    if (t === 1 || (t >= 12 && t <= 14) || t === 47) data.set([46, 51, 63, 1], i * 4);
    if (t === 26) data.set([231, 191, 137, 1], i * 4);
  }
  for (const key of [
    'house',
    'glass',
    'houseFine',
    'glassFine',
    'roundGlass',
    ...Object.keys(towerShapes),
    'roundHouse',
    'siding',
    'crown',
    'pine',
  ]) {
    const mesh = meshes[key];
    if (!mesh || !mesh.instanceColor) continue;
    const matrices = mesh.instanceMatrix.array,
      colors = mesh.instanceColor.array;
    for (let j = 0; j < mesh.count; j++) {
      const k = 16 * j,
        x = Math.round(matrices[k + 12]),
        z = Math.round(matrices[k + 14]);
      if (x < 0 || z < 0 || x >= N || z >= N) continue;
      const top = matrices[k + 13] + Math.abs(matrices[k + 5]) * 0.5;
      const p = 4 * (z * N + x);
      if (top * 16 <= data[p + 3]) continue;
      for (let c = 0; c < 3; c++) data[p + c] = Math.round(255 * Math.min(1, colors[3 * j + c]));
      data[p + 3] = Math.min(255, Math.ceil(top * 16));
    }
  }
  skyline.value.needsUpdate = true;
}

// Trace a reflected ray through the local height/color map. This approximates
// skyline parallax, even for buildings behind the player. A gently tinted sky
// is visible between towers and light grazes the edges of curved glazing.
export const glassShader = `
uniform sampler2D skyline;
uniform vec3 sunlight;
vec3 reflectCity(vec3 origin,vec3 ray,float nightFactor,float evening) {
  vec3 zenith=mix(vec3(.085,.38,.74),vec3(.31,.21,.51),evening);
  vec3 horizon=mix(vec3(.79,.92,.99),vec3(1.,.56,.23),evening);
  vec3 color=mix(horizon,zenith,smoothstep(0.,.85,abs(ray.y)));
  float cloud=sin(7.8*ray.x+2.4*ray.z+origin.z*.2)*.65+.35*sin(24.*ray.y+ray.x*12.+origin.y*.46);
  color+=smoothstep(.37,.87,cloud)*.18;
  color=mix(color,vec3(.014,.055,.135),nightFactor);
  for(int i=1;i<=15;i++) {
    float distance=float(i)*.46;
    vec3 q=origin+ray*distance;
    vec2 cell=floor(q.xz+.5);
    if(all(equal(cell,floor(origin.xz+.5))))continue;
    vec4 sampleAt=textureLod(skyline,(cell+.5)/${N}.0,0.);
    float height=sampleAt.a*15.94;
    if(q.y>height)continue;
    vec3 albedo=sampleAt.rgb;
    if(height>.82 && q.y>.02){
      vec2 panel=fract(vec2((q.x+q.z)*5.,q.y*5.5));
      float window=step(.22,panel.x)*step(.27,panel.y);
      albedo*=1.-.45*window;
      albedo+=window*vec3(.59,.3,.12)*nightFactor;
    }
    if(height<.1)albedo=mix(albedo,vec3(.11,.29,.46),.42);
    color=mix(color,albedo*(1.-.59*nightFactor),.58-.04*distance);
    break;
  }
  return color;
}`;
