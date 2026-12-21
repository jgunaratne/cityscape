import { geography, geographies } from './geography.ts';
import { clamp, hash } from './util.ts';
export { clamp, hash };
// Integer tile centers. Terrain is deterministic, so a save needs only the lots.
export const N = 160;
export const MID = N / 2;

export interface Terrain {
  readonly id: string;
  readonly BANK_GRID: Float32Array;
  readonly ELEV_GRID: Float32Array;
  readonly RUGGED_GRID: Uint8Array;
  water: (x: number, z: number) => boolean;
  rugged: (x: number, z: number) => boolean;
  bank: (x: number, z: number) => number;
  elevation: (x: number, z: number) => number;
  terrainName: (x: number, z: number) => string;
  readonly center: [number, number] | null;
}

export interface TerrainLike {
  terrain?: Terrain;
  terrainId?: string;
}

const smoothstep = (e0: number, e1: number, x: number): number => {
  const t = clamp((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
};

function noise2(x: number, z: number, seed = 0): number {
  const ix = Math.floor(x),
    iz = Math.floor(z);
  const fx = x - ix,
    fz = z - iz;
  const ux = fx * fx * fx * (fx * (fx * 6 - 15) + 10);
  const uz = fz * fz * fz * (fz * (fz * 6 - 15) + 10);
  const a = hash(ix, iz, seed);
  const b = hash(ix + 1, iz, seed);
  const c = hash(ix, iz + 1, seed);
  const d = hash(ix + 1, iz + 1, seed);
  return a + (b - a) * ux + (c - a) * uz + (a - b - c + d) * ux * uz;
}

function fbm(x: number, z: number, octaves = 4, seed = 10): number {
  let sum = 0,
    amp = 0.5,
    freq = 1,
    norm = 0;
  for (let i = 0; i < octaves; i++) {
    sum += amp * noise2(x * freq, z * freq, seed + i * 31);
    norm += amp;
    amp *= 0.5;
    freq *= 2.03;
  }
  return sum / norm;
}

function ridged(x: number, z: number, octaves = 4, seed = 70): number {
  let sum = 0,
    amp = 0.5,
    freq = 1,
    norm = 0;
  for (let i = 0; i < octaves; i++) {
    const n = 1 - Math.abs(noise2(x * freq, z * freq, seed + i * 47) * 2 - 1);
    sum += amp * n * n;
    norm += amp;
    amp *= 0.5;
    freq *= 2.11;
  }
  return sum / norm;
}

function distSegment(
  px: number,
  pz: number,
  ax: number,
  az: number,
  bx: number,
  bz: number,
): number {
  const vx = bx - ax,
    vz = bz - az;
  const wx = px - ax,
    wz = pz - az;
  const c1 = vx * wx + vz * wz;
  if (c1 <= 0) return Math.hypot(px - ax, pz - az);
  const c2 = vx * vx + vz * vz;
  if (c2 <= c1) return Math.hypot(px - bx, pz - bz);
  const t = c1 / c2;
  return Math.hypot(px - (ax + t * vx), pz - (az + t * vz));
}

export function river(x: number): number {
  const t = x - MID;
  return (
    MID +
    7.4 +
    0.98 * Math.sin(0.29 * t) -
    0.3 * Math.sin(0.65 * t) -
    0.065 * t +
    4 * Math.sin(0.095 * t) ** 3
  );
}

function bankRiver(x: number, z: number): number {
  const t = x - MID;
  const width = 2.47 + 0.44 * Math.cos(0.4 * t) + 0.16 * Math.sin(t * 1.57);
  return Math.abs(z - river(x)) - width;
}

function bankSea(x: number, z: number): number {
  const n = (fbm(x * 0.045, z * 0.045, 3, 211) - 0.5) * 7.5;
  const u = clamp((x - 32) / 128, 0, 1);
  const coastZ = 159 - 43 * Math.pow(u, 1.15) + 3.4 * Math.sin(x * 0.085) + n;
  const dCoast = (coastZ - z) * 0.89;
  const dIsle = Math.hypot((x - 144) * 0.85, z - 144) - (3.6 + 1.4 * fbm(x * 0.2, z * 0.2, 2, 313));
  return Math.max(dCoast, -dIsle);
}

function lakeDist(
  x: number,
  z: number,
  cx: number,
  cz: number,
  rx: number,
  rz: number,
  angle: number,
  seed: number,
): number {
  const dx = x - cx,
    dz = z - cz;
  const c = Math.cos(angle),
    s = Math.sin(angle);
  const lx = (dx * c + dz * s) / rx;
  const lz = (-dx * s + dz * c) / rz;
  const warp = (fbm(x * 0.11, z * 0.11, 3, seed) - 0.5) * 0.45;
  return (Math.hypot(lx, lz) - (1 + warp)) * Math.min(rx, rz);
}

function bankLakes(x: number, z: number): number {
  const d1 = lakeDist(x, z, 22, 68, 6.8, 4.8, 0.35, 401);
  const d2 = lakeDist(x, z, 136, 40, 7.6, 5.2, -0.4, 503);
  const d3 = lakeDist(x, z, 46, 122, 6.6, 4.8, 0.25, 607);
  return Math.min(d1, d2, d3);
}

function computeBank(x: number, z: number): { d: number; kind: number } {
  const dr = bankRiver(x, z);
  const ds = bankSea(x, z);
  const dl = bankLakes(x, z);
  if (dr <= ds && dr <= dl) return { d: dr, kind: 1 };
  if (ds <= dl) return { d: ds, kind: 2 };
  return { d: dl, kind: 3 };
}

function hillRaw(x: number, z: number): number {
  // NW mountain range framing the initial 3D view, plus forested foothill spur.
  const d1 = distSegment(x, z, 4, 50, 18, 32);
  const d2 = distSegment(x, z, 18, 32, 33, 17);
  const d3 = distSegment(x, z, 33, 17, 48, 3);
  const dSpine = Math.min(d1, d2, d3);
  const warp = (fbm(x * 0.065, z * 0.065, 3, 701) - 0.5) * 6.5;
  const dw = dSpine + warp;

  const dSpur = distSegment(x, z, 51, 34, 56, 49) + warp * 0.6;
  const spurEnv = smoothstep(10.5, 0, dSpur);

  const hillEnv = Math.max(smoothstep(17.5, 0, dw), spurEnv * 0.78);
  const mtnEnv = smoothstep(11.8, 0, dw);

  let h = 0;
  if (hillEnv > 0) {
    const baseHills = hillEnv * (1.2 + 2.4 * fbm(x * 0.08, z * 0.08, 4, 809));
    const peaks = Math.pow(mtnEnv, 1.3) * (2.8 + 9.5 * ridged(x * 0.072, z * 0.072, 4, 911));
    h = baseHills + peaks;
  }

  // Secondary gentle forested hills in the SW.
  const dSW = distSegment(x, z, 8, 116, 22, 130) + (fbm(x * 0.075, z * 0.075, 3, 1013) - 0.5) * 5.0;
  const swEnv = smoothstep(13.5, 0, dSW);
  if (swEnv > 0) {
    h = Math.max(h, swEnv * (1.0 + 3.5 * fbm(x * 0.085, z * 0.085, 4, 1103)));
  }

  return h;
}

function computeElevation(
  x: number,
  z: number,
  bInfo: { d: number; kind: number } = computeBank(x, z),
): number {
  const { d, kind } = bInfo;
  if (d < 0.49) {
    const deep = kind === 2 ? -1.15 : -0.55;
    return Math.max(deep, (d - 0.49) * 0.49);
  }
  return hillRaw(x, z) * smoothstep(0.4, 2.5, d);
}

// Precomputed 0.5-tile grid matching terrain vertices [-0.5 .. N - 0.5].
export const GRID_SIDE = N * 2 + 1;
function sampleGrid(grid: Float32Array, x: number, z: number): number {
  const gx = (x + 0.5) * 2;
  const gz = (z + 0.5) * 2;
  const ix = Math.floor(gx),
    iz = Math.floor(gz);
  const fx = gx - ix,
    fz = gz - iz;
  if (fx === 0 && fz === 0) return grid[iz * GRID_SIDE + ix];
  const ix1 = ix + 1 < GRID_SIDE ? ix + 1 : ix;
  const iz1 = iz + 1 < GRID_SIDE ? iz + 1 : iz;
  const a = grid[iz * GRID_SIDE + ix];
  const b = grid[iz * GRID_SIDE + ix1];
  const c = grid[iz1 * GRID_SIDE + ix];
  const d = grid[iz1 * GRID_SIDE + ix1];
  return a + (b - a) * fx + (c - a) * fz + (a - b - c + d) * fx * fz;
}

// Terrain templates are cached per region landscape. Simulation callers keep
// the instance on their city, so concurrent rooms never share an active map.
const terrainCache = new Map<string, Terrain>();
const HILL_THRESHOLD = 0.04;
const MOUNTAIN_THRESHOLD = 4.5;
export function terrainFor(id = 'azure'): Terrain {
  const cached = terrainCache.get(id);
  if (cached) return cached;
  if (typeof id !== 'string' || (id !== 'azure' && !Object.hasOwn(geographies, id)))
    throw new Error('Unknown terrain');
  const sample: (x: number, z: number) => { d: number; kind: number; h?: number } =
    id === 'azure' ? computeBank : (x, z) => geography(id, x, z);
  const height = (x: number, z: number, info: { d: number; kind: number; h?: number }): number =>
    id === 'azure' || info.d < 0.49
      ? computeElevation(x, z, info)
      : Math.max(0, info.h || 0) * smoothstep(0.4, 2.5, info.d);
  const BANK_GRID = new Float32Array(GRID_SIDE * GRID_SIDE);
  const ELEV_GRID = new Float32Array(GRID_SIDE * GRID_SIDE);
  const WATER_KIND = new Uint8Array(GRID_SIDE * GRID_SIDE); // 1=River, 2=Sea, 3=Lake

  for (let iz = 0; iz < GRID_SIDE; iz++) {
    const z = iz * 0.5 - 0.5;
    const row = iz * GRID_SIDE;
    for (let ix = 0; ix < GRID_SIDE; ix++) {
      const x = ix * 0.5 - 0.5;
      const info = sample(x, z);
      const idx = row + ix;
      BANK_GRID[idx] = info.d;
      WATER_KIND[idx] = info.kind;
      ELEV_GRID[idx] = height(x, z, info);
    }
  }

  const RUGGED_GRID = new Uint8Array(N * N);
  for (let tz = 0; tz < N; tz++) {
    for (let tx = 0; tx < N; tx++) {
      const centerIdx = (tz * 2 + 1) * GRID_SIDE + (tx * 2 + 1);
      if (BANK_GRID[centerIdx] < 0.39) continue;
      let maxH = 0;
      for (let dz = 0; dz <= 2; dz++) {
        const r = (tz * 2 + dz) * GRID_SIDE;
        for (let dx = 0; dx <= 2; dx++) {
          const h = ELEV_GRID[r + tx * 2 + dx];
          if (h > maxH) maxH = h;
        }
      }
      if (maxH >= MOUNTAIN_THRESHOLD) RUGGED_GRID[tz * N + tx] = 1;
    }
  }

  function bank(x: number, z: number): number {
    if (x >= -0.5 && x <= N - 0.5 && z >= -0.5 && z <= N - 0.5) {
      return sampleGrid(BANK_GRID, x, z);
    }
    return sample(x, z).d;
  }

  const water = (x: number, z: number): boolean => bank(x, z) < 0.39;

  function elevation(x: number, z: number): number {
    if (x >= -0.5 && x <= N - 0.5 && z >= -0.5 && z <= N - 0.5) {
      return sampleGrid(ELEV_GRID, x, z);
    }
    return height(x, z, sample(x, z));
  }

  function rugged(x: number, z: number): boolean {
    if (water(x, z)) return false;
    if (Number.isInteger(x) && Number.isInteger(z) && x >= 0 && x < N && z >= 0 && z < N) {
      return RUGGED_GRID[z * N + x] === 1;
    }
    if (elevation(x, z) >= MOUNTAIN_THRESHOLD) return true;
    // Check immediate slope edges around arbitrary points.
    return (
      elevation(x - 0.5, z) >= MOUNTAIN_THRESHOLD ||
      elevation(x + 0.5, z) >= MOUNTAIN_THRESHOLD ||
      elevation(x, z - 0.5) >= MOUNTAIN_THRESHOLD ||
      elevation(x, z + 0.5) >= MOUNTAIN_THRESHOLD
    );
  }

  function terrainName(x: number, z: number): string {
    if (water(x, z)) {
      let kind: number;
      if (x >= -0.5 && x <= N - 0.5 && z >= -0.5 && z <= N - 0.5) {
        const ix = clamp(Math.round((x + 0.5) * 2), 0, GRID_SIDE - 1);
        const iz = clamp(Math.round((z + 0.5) * 2), 0, GRID_SIDE - 1);
        kind = WATER_KIND[iz * GRID_SIDE + ix];
      } else {
        kind = sample(x, z).kind;
      }
      return kind === 1 ? 'River' : kind === 2 ? 'Sea' : 'Lake';
    }
    const elev = elevation(x, z);
    if (elev >= MOUNTAIN_THRESHOLD) return 'Mountain';
    if (elev > HILL_THRESHOLD) return 'Hills';
    return 'Plain';
  }

  const terrain: Terrain = {
    id,
    BANK_GRID,
    ELEV_GRID,
    RUGGED_GRID,
    water,
    rugged,
    bank,
    elevation,
    terrainName,
    center: geographies[id]?.center ?? null,
  };
  terrainCache.set(id, terrain);
  return terrain;
}
export const terrainOf = (city?: TerrainLike | null): Terrain =>
  city?.terrain ?? terrainFor(city?.terrainId);

export function seedCity(type: Uint8Array, level: Uint8Array): void {
  const { water } = terrainFor();
  function put(x: number, z: number, kind: number, floors = 1): void {
    const i = (z + MID) * N + x + MID;
    if (kind !== 1 && water(x + MID, z + MID)) return;
    type[i] = kind;
    level[i] = floors;
  }
  // Individual neighborhoods are cut into the street grid rather than filling a square.
  for (const [x0, z0, cols, rows] of [
    [-12, -7, 4, 2],
    [-7, -12, 3, 1],
    [8, -7, 1, 1],
    [-7, 13, 2, 1],
  ]) {
    for (let x = x0; x <= x0 + 5 * cols; x++) {
      for (let z = z0; z <= z0 + 5 * rows; z++) {
        if ((x - x0) % 5 === 0 || (z - z0) % 5 === 0) {
          if (!water(x + MID, z + MID)) put(x, z, 1);
          continue;
        }
        const r = hash(x, z),
          d = Math.hypot(x + 1, z + 1.5);
        if (r < 0.12 || (z >= 13 && r < 0.38)) continue;
        if (x > 8 || (x > 4 && z < -7)) put(x, z, 4, r < 0.48 ? 1 : 2);
        else if (d < 3.5 || (z < 0 && d < 6.8 && r > 0.73))
          put(x, z, 3, d < 2.5 ? 3 : 1 + Math.floor(r * 2));
        else if (r > 0.955) put(x, z, 5);
        else if (d < 5 || r > 0.79)
          put(x, z, 29, 2); // Established apartments are medium-density lots.
        else put(x, z, 2, 1);
      }
    }
  }
  // Stepped skyline with the tallest spire set back from the waterfront.
  for (const [x, z, h] of [
    [-4, -3, 4],
    [-3, -4, 3],
    [-1, -3, 5],
    [0, -3, 3],
    [1, -4, 4],
    [2, -5, 3],
    [-3, -1, 3],
    [0, 0, 3],
    [2, -1, 2],
    [-1, -5, 3],
  ])
    put(x, z, 3, h);
  for (let z = 3; z <= 13; z++) put(-2, z, 1);
  for (let z = -2; z <= 4; z++) put(8, z, 1);
  for (let x = 9; x <= 11; x++) put(x, -2, 1);
  for (let x = -12; x <= -7; x++) put(x, 3, 1);
  for (let z = 0; z <= 2; z++) for (let x = 1; x <= 2; x++) put(x, z, 5);
  put(9, 0, 6);
  put(11, 0, 6);
  put(-8, -6, 7);

  // A compact office core, mixed residential towers at the waterfront,
  // apartments along the inner avenues and detached homes beyond them.
  for (let i = 0; i < type.length; i++) {
    if (type[i] === 4) level[i] = 1;
    if (![2, 3, 29].includes(type[i])) continue;
    const dx = (i % N) - 79,
      dz = Math.floor(i / N) - 78;
    const d = Math.hypot(dx, dz);
    if (d <= 3) {
      if (dz > 0 && dx <= 1) {
        type[i] = 10;
        level[i] = 1;
      } else if (dx === 1 && dz < 0) {
        type[i] = 35;
        level[i] = 2;
      } else {
        type[i] = 11;
        level[i] = level[i] === 5 ? 5 : 1;
      }
    } else if (d <= 7) {
      if (type[i] === 3 && d <= 4) {
        type[i] = 30;
        level[i] = Math.max(1, level[i] - 1);
      } else {
        const wasHome = type[i] !== 3;
        type[i] = 29;
        level[i] = wasHome && d <= 4.3 ? 2 : 1;
      }
    } else if (type[i] !== 3) {
      type[i] = 2;
      level[i] = 1;
    }
  }
}
