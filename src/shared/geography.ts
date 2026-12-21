import { clamp, hash } from './util.ts';
const N = 160;

const smoothstep = (e0: number, e1: number, x: number): number => {
  const t = clamp((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
};

function noise2(x: number, z: number, seed = 0): number {
  const ix = Math.floor(x);
  const iz = Math.floor(z);
  const fx = x - ix;
  const fz = z - iz;
  const ux = fx * fx * fx * (fx * (fx * 6 - 15) + 10);
  const uz = fz * fz * fz * (fz * (fz * 6 - 15) + 10);
  const a = hash(ix, iz, seed);
  const b = hash(ix + 1, iz, seed);
  const c = hash(ix, iz + 1, seed);
  const d = hash(ix + 1, iz + 1, seed);
  return a + (b - a) * ux + (c - a) * uz + (a - b - c + d) * ux * uz;
}

function fbm(x: number, z: number, octaves = 4, seed = 10): number {
  let sum = 0;
  let amp = 0.5;
  let freq = 1;
  let norm = 0;
  for (let i = 0; i < octaves; i++) {
    sum += amp * noise2(x * freq, z * freq, seed + i * 31);
    norm += amp;
    amp *= 0.5;
    freq *= 2.03;
  }
  return sum / norm;
}

function ridged(x: number, z: number, octaves = 4, seed = 70): number {
  let sum = 0;
  let amp = 0.5;
  let freq = 1;
  let norm = 0;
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
  const vx = bx - ax;
  const vz = bz - az;
  const wx = px - ax;
  const wz = pz - az;
  const c1 = vx * wx + vz * wz;
  if (c1 <= 0) return Math.hypot(px - ax, pz - az);
  const c2 = vx * vx + vz * vz;
  if (c2 <= c1) return Math.hypot(px - bx, pz - bz);
  const t = c1 / c2;
  return Math.hypot(px - (ax + t * vx), pz - (az + t * vz));
}

type ChannelPoint = readonly [number, number, number];

export interface TerrainSample {
  d: number;
  kind: number;
  h: number;
}

export interface GeographySpec {
  name: string;
  center: [number, number];
  description: string;
  places: [string, number, number, number][];
  grids: [number, number, number, number, number, number][];
  roads: [number, number, number, number][];
  rails: [number, number, number, number][];
  park: [number, number, number, number];
}

// Signed distance to a variable-width polyline; negative inside the channel.
function distChannel(px: number, pz: number, pts: readonly ChannelPoint[]): number {
  let best = Infinity;
  for (let i = 0; i < pts.length - 1; i++) {
    const [ax, az, aw] = pts[i];
    const [bx, bz, bw] = pts[i + 1];
    const vx = bx - ax;
    const vz = bz - az;
    const c2 = vx * vx + vz * vz;
    let t = 0;
    if (c2 > 0) {
      t = clamp(((px - ax) * vx + (pz - az) * vz) / c2, 0, 1);
    }
    const d = Math.hypot(px - (ax + t * vx), pz - (az + t * vz)) - (aw + (bw - aw) * t);
    if (d < best) best = d;
  }
  return best;
}

// Signed distance to an ellipse; negative inside.
function distEllipse(
  px: number,
  pz: number,
  cx: number,
  cz: number,
  rx: number,
  rz: number,
  angle = 0,
  warp = 0,
): number {
  const dx = px - cx;
  const dz = pz - cz;
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const lx = (dx * c + dz * s) / rx;
  const lz = (-dx * s + dz * c) / rz;
  return (Math.hypot(lx, lz) - (1 + warp)) * Math.min(rx, rz);
}

// Signed distance to an axis-aligned rounded box; negative inside.
function distBox(
  px: number,
  pz: number,
  x0: number,
  z0: number,
  x1: number,
  z1: number,
  r = 0,
): number {
  const cx = (x0 + x1) * 0.5;
  const cz = (z0 + z1) * 0.5;
  const hx = (x1 - x0) * 0.5 - r;
  const hz = (z1 - z0) * 0.5 - r;
  const dx = Math.abs(px - cx) - hx;
  const dz = Math.abs(pz - cz) - hz;
  return Math.hypot(Math.max(dx, 0), Math.max(dz, 0)) + Math.min(Math.max(dx, dz), 0) - r;
}

function pickWater(candidates: readonly { d: number; kind: number }[]): {
  d: number;
  kind: number;
} {
  let best = candidates[0];
  for (let i = 1; i < candidates.length; i++) {
    if (candidates[i].d < best.d) best = candidates[i];
  }
  return best;
}

/**
 * New York City ('nyc'): slender Manhattan island with Central Park, Hudson & East
 * Rivers, Harlem River, Upper NY Harbor, Staten Island, New Jersey, Brooklyn/Queens/Bronx.
 */
const NYC_HUDSON: readonly ChannelPoint[] = [
  [64, -8, 3.6],
  [64.5, 22, 3.4],
  [65.5, 58, 3.6],
  [66.2, 92, 3.8],
  [66.5, 114, 4.4],
];

const NYC_HARLEM: readonly ChannelPoint[] = [
  [66, 17, 2.0],
  [76, 16, 1.9],
  [87, 17.5, 2.0],
  [92, 26, 2.2],
  [94, 38, 2.6],
];

const NYC_EAST_RIVER: readonly ChannelPoint[] = [
  [91.5, 113, 4.2],
  [93.5, 98, 3.6],
  [94.5, 76, 3.3],
  [95, 52, 3.4],
  [96, 37, 3.8],
  [104, 29, 4.6],
  [124, 25, 6.2],
  [164, 22, 8.5],
];

const NYC_KILL_VAN_KULL: readonly ChannelPoint[] = [
  [16, 121, 2.4],
  [16, 148, 2.8],
];

const NYC_NORTH_KILL: readonly ChannelPoint[] = [
  [16, 121, 2.2],
  [42, 120.5, 2.3],
  [62, 120, 2.8],
];

function nycTerrain(x: number, z: number): TerrainSample {
  const nCoast = (fbm(x * 0.075, z * 0.075, 3, 101) - 0.5) * 1.6;
  const nFine = (fbm(x * 0.16, z * 0.16, 2, 103) - 0.5) * 0.6;

  // Rivers (kind = 1)
  const dHudson = distChannel(x, z, NYC_HUDSON) + nCoast * 0.55;
  const dHarlem = distChannel(x, z, NYC_HARLEM) + nFine * 0.45;
  const dEast = distChannel(x, z, NYC_EAST_RIVER) + nCoast * 0.55;
  const dKills =
    Math.min(distChannel(x, z, NYC_KILL_VAN_KULL), distChannel(x, z, NYC_NORTH_KILL)) + nFine * 0.4;
  const dRiver = Math.min(dHudson, dHarlem, dEast, dKills);

  // Upper NY Bay, The Narrows, Lower Bay & Atlantic Ocean (kind = 2)
  const dUpperBay = distEllipse(x, z, 77, 121, 17.5, 11.5, 0, nCoast * 0.04);
  const dNarrows =
    distChannel(x, z, [
      [76, 125, 9.5],
      [77, 136, 9.2],
      [82, 148, 16],
    ]) +
    nCoast * 0.55;
  const bayCoastZ = 143 - 6 * smoothstep(96, 150, x) + nCoast * 1.2;
  const dOcean = (bayCoastZ - z) * 0.92;
  const dJamaicaBay = distEllipse(x, z, 134, 136, 11, 6.5, -0.15, nCoast * 0.08);
  let dSea = Math.min(dUpperBay, dNarrows, dOcean, dJamaicaBay);

  // Carve Battery Park tip, Brooklyn/Staten Island shores, and Governors Island cleanly
  const dManhattanTip = distBox(x, z, 70.5, 102, 87.5, 113.5, 4.5) + nFine * 0.4;
  const dGovIsle = distEllipse(x, z, 80, 121.5, 3.2, 2.4, 0.2, nFine * 0.06);
  const dStaten = distBox(x, z, 19, 123, 62, 150, 5.5) + nCoast * 0.5;
  const dBrooklyn = distBox(x, z, 97, 94, 152, 136, 5) + nCoast * 0.5;
  const dLandCarve = Math.min(dManhattanTip, dGovIsle, dStaten, dBrooklyn);
  dSea = Math.max(dSea, -dLandCarve);

  // Flushing Meadows / Kissena Lake in Queens (kind = 3)
  const dLake = distEllipse(x, z, 128, 62, 3.2, 2.4, -0.2, nFine * 0.05);

  const w = pickWater([
    { d: Math.max(dRiver, -dGovIsle), kind: 1 },
    { d: dSea, kind: 2 },
    { d: dLake, kind: 3 },
  ]);

  if (w.d < 0.39) {
    return { d: w.d, kind: w.kind, h: 0 };
  }

  let h = 0;

  // Washington Heights / Fort Tryon ridge at northern tip of Manhattan
  const dWashHts = distSegment(x, z, 73.5, 20, 75.5, 27);
  const envWash = smoothstep(3.6, 0, dWashHts);
  if (envWash > 0) {
    h = Math.max(h, envWash * (0.9 + 1.4 * fbm(x * 0.14, z * 0.14, 3, 121)));
  }

  // NJ Palisades / Watchung hills in NW New Jersey
  const dPalisades = distSegment(x, z, 49, 7, 50, 26);
  const envPal = smoothstep(5.5, 0, dPalisades);
  const dWatchung = distSegment(x, z, 8, 28, 28, 8);
  const envWat = smoothstep(10.5, 0, dWatchung);
  if (envPal > 0 || envWat > 0) {
    const njH =
      Math.max(envPal * 2.1, envWat * 3.4) * (0.65 + 0.7 * ridged(x * 0.08, z * 0.08, 3, 131));
    h = Math.max(h, njH);
  }

  // Staten Island Todt Hill (south of Verrazzano bridge corridor z = 132)
  const dTodt = distSegment(x, z, 31, 139, 43, 144);
  const envTodt = smoothstep(4.5, 0, dTodt);
  if (envTodt > 0) {
    h = Math.max(h, envTodt * (1.1 + 1.5 * fbm(x * 0.12, z * 0.12, 3, 149)));
  }

  // Far NE Bronx/Westchester wooded hills
  const dBronxHills = distSegment(x, z, 136, 4, 154, 12);
  const envBronx = smoothstep(7.5, 0, dBronxHills);
  if (envBronx > 0) {
    h = Math.max(h, envBronx * (0.8 + 1.6 * fbm(x * 0.1, z * 0.1, 3, 157)));
  }

  return { d: w.d, kind: w.kind, h };
}

/**
 * San Francisco Bay Area ('sf'): hilly SF peninsula, Golden Gate strait with flat
 * bridge corridor, Marin headlands, SF Bay with Treasure Island, Bay Bridge & Oakland.
 */
function sfTerrain(x: number, z: number): TerrainSample {
  const nCoast = (fbm(x * 0.065, z * 0.065, 3, 211) - 0.5) * 2.2;
  const nFine = (fbm(x * 0.16, z * 0.16, 2, 223) - 0.5) * 0.7;

  // Pacific Ocean along the west coast
  const oceanX = 35.5 + 1.8 * Math.sin(z * 0.045) + nCoast * 0.85;
  const dPacific = (x - oceanX) * 0.94;

  // Golden Gate Strait (z = 46..56) connecting Pacific to SF Bay
  const dGoldenGate =
    distChannel(x, z, [
      [28, 51, 5.8],
      [47, 51, 4.4],
      [64, 51, 6.2],
    ]) +
    nFine * 0.45;

  // San Francisco Bay & San Pablo Bay
  const dCentralBay =
    distChannel(x, z, [
      [94, 16, 22],
      [102, 42, 20],
      [104, 68, 20],
      [108, 96, 19.5],
      [116, 124, 18.5],
      [126, 144, 12],
    ]) +
    nCoast * 0.85;

  const dMarin = distBox(x, z, 28, -4, 71, 45.5, 4) + nCoast * 0.5;
  const dSFNorth = distBox(x, z, 37, 56.5, 83, 114, 4.5) + nCoast * 0.45;
  const dSFSouth = distBox(x, z, 38, 108, 94, 164, 5) + nCoast * 0.55;
  const dEastBay = distBox(x, z, 122, 34, 164, 164, 4) + nCoast * 0.55;
  const dSouthShore = distBox(x, z, 90, 146, 164, 164, 4) + nCoast * 0.5;
  const dRichmondNorth = distBox(x, z, 126, -4, 164, 40, 4) + nCoast * 0.5;
  const dTreasureIsle = distEllipse(x, z, 101.5, 69, 4.2, 3.4, 0, nFine * 0.05);
  const dAlcatraz = distEllipse(x, z, 72, 49, 2.2, 1.4, -0.2, nFine * 0.05);

  // Flat Golden Gate Bridge approach tips
  const dBridgeMarin = distBox(x, z, 44.5, 36, 49.5, 45.5, 0.8);
  const dBridgeSF = distBox(x, z, 44.5, 56.5, 49.5, 66, 0.8);

  const dLand = Math.min(
    dMarin,
    dSFNorth,
    dSFSouth,
    dEastBay,
    dSouthShore,
    dRichmondNorth,
    dTreasureIsle,
    dAlcatraz,
    dBridgeMarin,
    dBridgeSF,
  );

  let dSea = Math.min(dPacific, dGoldenGate, dCentralBay);
  dSea = Math.max(dSea, -dLand);

  // Keep the Golden Gate strait channel open across x = 40..54, z = 47.4..54.6
  const dStraitCut = distBox(x, z, 32, 47.4, 58, 54.6, 0.5);
  dSea = Math.min(dSea, dStraitCut);

  // Lake Merced (SW SF) and Lake Merritt (Oakland)
  const dMerced = distEllipse(x, z, 41.5, 118, 2.3, 3.6, 0.15, nFine * 0.05);
  const dMerritt = distEllipse(x, z, 134, 62, 2.6, 2.2, 0.3, nFine * 0.05);
  const dLake = Math.min(dMerced, dMerritt);

  const w = pickWater([
    { d: dSea, kind: 2 },
    { d: dLake, kind: 3 },
  ]);

  if (w.d < 0.39) {
    return { d: w.d, kind: w.kind, h: 0 };
  }

  let h = 0;

  // Marin Headlands & Mt. Tamalpais (bridge corridor x 44..50, z 35..46 stays flat)
  const dTam = distSegment(x, z, 32, 10, 44, 24);
  const dHeadlands = distSegment(x, z, 31, 30, 39, 41);
  const envMarin = Math.max(smoothstep(10.5, 0, dTam), smoothstep(6.2, 0, dHeadlands) * 0.78);
  if (envMarin > 0) {
    const bridgeMask = smoothstep(2.2, 5.2, Math.abs(x - 47));
    const marinMask = z > 33 && x > 42 && x < 52 ? bridgeMask : 1;
    h = Math.max(h, marinMask * envMarin * (1.5 + 5.2 * ridged(x * 0.085, z * 0.085, 4, 233)));
  }

  // Twin Peaks / Mount Sutro / Mount Davidson in central SF
  const dTwinPeaks = distSegment(x, z, 53, 88, 57, 97);
  const envTP = smoothstep(5.5, 0, dTwinPeaks);
  if (envTP > 0) {
    h = Math.max(h, envTP * (1.3 + 3.6 * ridged(x * 0.11, z * 0.11, 3, 241)));
  }

  // Lands End bluff at NW tip of SF (clear of bridge corridor x = 47)
  const dLandsEnd = distSegment(x, z, 39, 59, 42, 60);
  const envLE = smoothstep(2.2, 0, dLandsEnd);
  if (envLE > 0) {
    h = Math.max(h, envLE * (0.8 + 1.4 * fbm(x * 0.15, z * 0.15, 2, 251)));
  }

  // San Bruno Mountain south of SF Mission
  const dSanBruno = distSegment(x, z, 60, 125, 68, 129);
  const envSB = smoothstep(5.0, 0, dSanBruno);
  if (envSB > 0) {
    h = Math.max(h, envSB * (1.2 + 3.1 * ridged(x * 0.095, z * 0.095, 3, 263)));
  }

  // Oakland / Berkeley Hills (x >= 146)
  const dEBHills = distSegment(x, z, 150, 44, 155, 134);
  const envEB = smoothstep(7.5, 0, dEBHills);
  if (envEB > 0) {
    h = Math.max(h, envEB * (1.4 + 4.8 * ridged(x * 0.08, z * 0.08, 4, 271)));
  }

  return { d: w.d, kind: w.kind, h };
}

/**
 * Seattle & Puget Sound ('sea'): Puget Sound, Kitsap/Bainbridge, Elliott Bay,
 * West Seattle, artificial Duwamish Waterway & Ship Canal, Lake Union, Lake Washington.
 */
function seaTerrain(x: number, z: number): TerrainSample {
  const nCoast = (fbm(x * 0.065, z * 0.065, 3, 307) - 0.5) * 2.0;
  const nFine = (fbm(x * 0.16, z * 0.16, 2, 317) - 0.5) * 0.65;

  // Puget Sound N-S corridor (kind = 2)
  const dSound =
    distChannel(x, z, [
      [39, -6, 14.5],
      [37, 36, 14],
      [38, 76, 14],
      [34, 118, 12.5],
      [30, 166, 13.5],
    ]) +
    nCoast * 0.85;

  // Elliott Bay cutting east into Downtown Seattle (kind = 2)
  const dElliott =
    distChannel(x, z, [
      [48, 84, 9.5],
      [60, 86, 9.0],
      [67, 89, 5.5],
    ]) +
    nFine * 0.45;

  const dKitsap = distBox(x, z, -4, 4, 23, 154, 4.5) + nCoast * 0.6;
  const dWestSeattle = distBox(x, z, 43.5, 97, 63, 148, 4.5) + nCoast * 0.45;
  const dSeattleMain = distBox(x, z, 55, -4, 164, 164, 4) + nCoast * 0.55;
  const dSouthLink = distBox(x, z, 48, 134, 72, 164, 3);

  // Carve Elliott Bay into the mainland after defining the two peninsulas.
  const shore = Math.max(dSound, -Math.min(dKitsap, dWestSeattle, dSeattleMain, dSouthLink));
  const dSea = Math.min(shore, dElliott);

  // Artificial Duwamish Waterway (kind = 1)
  const dDuwamish = distChannel(x, z, [
    [68, 93, 2.2],
    [68, 128, 2.1],
    [73, 144, 1.9],
    [78, 164, 1.8],
  ]);

  // Artificial Ship Canal / Salmon Bay / Montlake Cut (kind = 1)
  const dSalmonBay = distChannel(x, z, [
    [51, 55, 2.2],
    [63, 55.5, 2.0],
    [74, 57, 2.1],
  ]);
  const dMontlakeCut = distChannel(x, z, [
    [86, 57, 1.9],
    [98, 56.5, 1.9],
    [112, 57, 2.2],
  ]);
  const dRiver = Math.min(dDuwamish, dSalmonBay, dMontlakeCut);

  // Lake Union (kind = 3)
  const dLakeUnion = distEllipse(x, z, 80, 58.5, 7.2, 6.2, 0.1, nFine * 0.05);

  // Lake Washington (kind = 3) with Mercer Island carved inside
  const dLakeWashRaw =
    distChannel(x, z, [
      [120, 14, 10.5],
      [121, 54, 11.5],
      [121, 96, 12.2],
      [120, 136, 10.5],
      [118, 148, 7.0],
    ]) +
    nCoast * 0.65;
  const dMercer = distBox(x, z, 117.5, 84, 124.5, 108, 3.2) + nFine * 0.35;
  const dLakeWash = Math.max(dLakeWashRaw, -dMercer);

  // Green Lake in North Seattle (kind = 3)
  const dGreenLake = distEllipse(x, z, 82, 33, 3.4, 2.5, -0.2, nFine * 0.05);

  const dLake = Math.min(dLakeUnion, dLakeWash, dGreenLake);

  const w = pickWater([
    { d: dRiver, kind: 1 },
    { d: dSea, kind: 2 },
    { d: dLake, kind: 3 },
  ]);

  if (w.d < 0.39) {
    return { d: w.d, kind: w.kind, h: 0 };
  }

  let h = 0;

  // Queen Anne / Magnolia gentle ridge
  const dQueenAnne = distSegment(x, z, 60, 63, 66, 67);
  const envQA = smoothstep(3.8, 0, dQueenAnne);
  if (envQA > 0) {
    h = Math.max(h, envQA * (0.9 + 1.8 * fbm(x * 0.13, z * 0.13, 3, 331)));
  }

  // Capitol Hill / First Hill crest (clear of SR-520 z = 62 and I-90 z = 94)
  const dCapHill = distSegment(x, z, 95, 73, 98, 85);
  const envCap = smoothstep(4.2, 0, dCapHill);
  if (envCap > 0) {
    h = Math.max(h, envCap * (0.95 + 2.0 * fbm(x * 0.12, z * 0.12, 3, 337)));
  }

  // Beacon Hill ridge south of I-90
  const dBeacon = distSegment(x, z, 88, 108, 92, 126);
  const envBeacon = smoothstep(4.8, 0, dBeacon);
  if (envBeacon > 0) {
    h = Math.max(h, envBeacon * (0.9 + 1.9 * fbm(x * 0.11, z * 0.11, 3, 347)));
  }

  // West Seattle ridge south of bridge corridor z = 104
  const dWSHill = distSegment(x, z, 49, 116, 54, 128);
  const envWS = smoothstep(4.5, 0, dWSHill);
  if (envWS > 0) {
    h = Math.max(h, envWS * (1.0 + 1.7 * fbm(x * 0.12, z * 0.12, 3, 353)));
  }

  // Kitsap / Olympic foothills on far west
  const dKitsapHills = distSegment(x, z, 6, 16, 10, 142);
  const envKit = smoothstep(7.2, 0, dKitsapHills);
  if (envKit > 0) {
    h = Math.max(h, envKit * (1.4 + 4.4 * ridged(x * 0.08, z * 0.08, 4, 367)));
  }

  // Cascade foothills along far eastern edge
  const dCascades = distSegment(x, z, 155, 10, 156, 148);
  const envCas = smoothstep(5.5, 0, dCascades);
  if (envCas > 0) {
    h = Math.max(h, envCas * (1.6 + 5.2 * ridged(x * 0.075, z * 0.075, 4, 379)));
  }

  return { d: w.d, kind: w.kind, h };
}

/**
 * Los Angeles Basin ('la'): coastal basin, Santa Monica Bay, Palos Verdes headland,
 * San Pedro & Long Beach harbors with Terminal Island, LA River, Mountain ranges.
 */
const LA_RIVER: readonly ChannelPoint[] = [
  [30, 13, 2.0],
  [58, 14, 2.2],
  [82, 16, 2.3],
  [87, 30, 2.4],
  [88, 52, 2.6],
  [88, 82, 2.7],
  [83, 110, 2.8],
  [81, 131, 3.2],
];

function laTerrain(x: number, z: number): TerrainSample {
  const nCoast = (fbm(x * 0.06, z * 0.06, 3, 401) - 0.5) * 2.1;
  const nFine = (fbm(x * 0.16, z * 0.16, 2, 409) - 0.5) * 0.65;

  // LA River (kind = 1)
  const dRiver = distChannel(x, z, LA_RIVER) + nFine * 0.35;

  // Santa Monica Bay & Pacific Ocean (kind = 2)
  let coastX;
  if (z < 46) {
    coastX = 12 - (46 - z) * 0.4;
  } else {
    const u = clamp((z - 46) / 72, 0, 1);
    coastX = 14 + 26 * Math.pow(u, 0.72) + Math.sin(u * Math.PI) * 2.2;
  }
  const dSMB = (x - (coastX + nCoast * 0.75)) * 0.92;

  const southZ = 134 + 22 * smoothstep(90, 152, x) + nCoast * 0.85;
  const dSouthOcean = (southZ - z) * 0.92;

  const dHarborBay = distBox(x, z, 54, 130, 94, 158, 3) + nFine * 0.35;
  const dMarina = distEllipse(x, z, 32, 79, 3.4, 2.2, 0.1, nFine * 0.04);

  let dSea = Math.min(dSMB, dSouthOcean, dHarborBay, dMarina);

  const dMalibu = distBox(x, z, -4, -4, 38, 43, 4) + nCoast * 0.5;
  const dPV = distEllipse(x, z, 46, 127, 9.5, 8.5, -0.25, nCoast * 0.05);
  const dTerminal = distBox(x, z, 66, 131, 80, 136, 1.2);
  const dSanPedroLand = distBox(x, z, 48, 122, 60, 136, 2);
  const dLongBeachLand = distBox(x, z, 86, 124, 106, 137, 2);

  const dLand = Math.min(dMalibu, dPV, dTerminal, dSanPedroLand, dLongBeachLand);
  dSea = Math.max(dSea, -dLand);

  // Echo Park / Silver Lake reservoir (kind = 3)
  const dEchoLake = distEllipse(x, z, 76, 54, 2.4, 2.1, 0.15, nFine * 0.04);

  const w = pickWater([
    { d: dRiver, kind: 1 },
    { d: dSea, kind: 2 },
    { d: dEchoLake, kind: 3 },
  ]);

  if (w.d < 0.39) {
    return { d: w.d, kind: w.kind, h: 0 };
  }

  let h = 0;

  // Santa Monica Mountains / Hollywood Hills (Cahuenga Pass x 73..83 stays flat)
  const dSMMtn = distSegment(x, z, 10, 31, 66, 25);
  const envSMM = smoothstep(7.5, 0, dSMMtn);
  if (envSMM > 0) {
    const passMask = smoothstep(73, 67, x);
    h = Math.max(h, passMask * envSMM * (1.2 + 4.0 * ridged(x * 0.085, z * 0.085, 4, 421)));
  }

  // San Gabriel Mountains along northern/northeastern edge
  const dSGMtn = distSegment(x, z, 95, 16, 154, 18);
  const envSGM = smoothstep(13.5, 0, dSGMtn);
  if (envSGM > 0) {
    h = Math.max(h, envSGM * (2.0 + 7.5 * ridged(x * 0.072, z * 0.072, 4, 433)));
  }

  // Palos Verdes Peninsula coastal hills
  const dPVHill = distSegment(x, z, 42, 126, 49, 130);
  const envPV = smoothstep(4.2, 0, dPVHill);
  if (envPV > 0) {
    h = Math.max(h, envPV * (1.1 + 2.2 * fbm(x * 0.12, z * 0.12, 3, 443)));
  }

  return { d: w.d, kind: w.kind, h };
}

export type GeographyId = 'nyc' | 'sf' | 'sea' | 'la';

const TERRAIN_FNS: Record<string, (x: number, z: number) => TerrainSample> = {
  nyc: nycTerrain,
  sf: sfTerrain,
  sea: seaTerrain,
  la: laTerrain,
};

export const geographies: Record<string, GeographySpec> = {
  nyc: {
    name: 'New York City',
    center: [80, 96],
    description:
      'Slender Manhattan island with Central Park, flanked by the Hudson and East Rivers, Upper New York Harbor, New Jersey, Brooklyn, Queens, the Bronx, and Staten Island.',
    places: [
      ['Lower & Midtown Manhattan', 80, 96, 1.0],
      ['Central Park', 80, 62, 0.9],
      ['Brooklyn & East River', 106, 102, 0.82],
      ['New York Harbor & Narrows', 74, 124, 0.72],
    ],
    grids: [
      [72, 38, 88, 50, 4, 4],
      [72, 52, 75, 72, 3, 4],
      [84, 52, 88, 72, 4, 4],
      [72, 74, 88, 108, 4, 4],
      [102, 48, 142, 88, 5, 5],
      [100, 92, 142, 130, 5, 5],
      [24, 52, 58, 112, 5, 5],
      [88, 6, 126, 13, 5, 4],
    ],
    roads: [
      [52, 34, 86, 34],
      [50, 86, 88, 86],
      [50, 104, 88, 104],
      [80, 74, 112, 74],
      [80, 96, 112, 96],
      [78, 106, 112, 106],
      [52, 132, 104, 132],
      [74, 34, 74, 108],
      [86, 24, 86, 108],
      [82, 10, 82, 34],
    ],
    rails: [
      [32, 92, 80, 92],
      [80, 20, 80, 108],
      [80, 80, 128, 80],
      [80, 102, 124, 102],
    ],
    park: [76, 52, 83, 72],
  },
  sf: {
    name: 'San Francisco Bay',
    center: [76, 70],
    description:
      'Hilly San Francisco peninsula and Golden Gate strait with a flat bridge corridor to Marin, Golden Gate Park, Treasure Island, the Bay Bridge, and the East Bay plain.',
    places: [
      ['Downtown SF & Embarcadero', 76, 70, 1.0],
      ['Golden Gate Bridge', 47, 51, 0.85],
      ['Golden Gate Park', 47, 79, 0.9],
      ['Oakland & East Bay', 128, 72, 0.8],
    ],
    grids: [
      [65, 60, 81, 82, 4, 4],
      [65, 84, 81, 106, 4, 4],
      [39, 64, 60, 74, 4, 4],
      [39, 84, 46, 112, 4, 5],
      [125, 50, 142, 92, 4, 5],
      [125, 96, 142, 134, 5, 5],
      [54, 16, 68, 34, 4, 4],
    ],
    roads: [
      [47, 36, 47, 66],
      [80, 69, 126, 69],
      [84, 116, 126, 116],
      [47, 66, 78, 66],
      [76, 60, 76, 114],
      [128, 44, 128, 138],
    ],
    rails: [
      [76, 68, 128, 68],
      [79, 62, 79, 144],
      [130, 44, 130, 140],
    ],
    park: [38, 76, 56, 81],
  },
  sea: {
    name: 'Seattle & Puget Sound',
    center: [76, 80],
    description:
      'Puget Sound and Elliott Bay framing downtown Seattle, connected by the Ship Canal and Duwamish Waterway to Lake Union, Lake Washington, Mercer Island, and West Seattle.',
    places: [
      ['Downtown Seattle & Elliott Bay', 76, 80, 1.0],
      ['Lake Union & Ship Canal', 80, 59, 0.9],
      ['West Seattle', 52, 104, 0.85],
      ['Lake Washington & Bellevue', 124, 80, 0.72],
    ],
    grids: [
      [73, 69, 89, 91, 4, 4],
      [73, 96, 82, 132, 4, 5],
      [64, 22, 104, 50, 5, 5],
      [46, 99, 60, 110, 4, 4],
      [137, 46, 148, 120, 4, 5],
      [15, 40, 21, 100, 3, 5],
    ],
    roads: [
      [48, 104, 84, 104],
      [90, 94, 144, 94],
      [92, 62, 144, 62],
      [76, 44, 76, 72],
      [88, 46, 88, 70],
      [78, 70, 78, 130],
    ],
    rails: [
      [78, 28, 78, 136],
      [80, 92, 144, 92],
      [52, 106, 80, 106],
    ],
    park: [95, 60, 103, 66],
  },
  la: {
    name: 'Los Angeles Basin',
    center: [82, 66],
    description:
      'Expansive coastal basin bordered by Santa Monica Bay, Palos Verdes, and the San Pedro harbors, crossed by the Los Angeles River below the Santa Monica and San Gabriel Mountains.',
    places: [
      ['Downtown LA & LA River', 82, 66, 1.0],
      ['Santa Monica Bay', 34, 66, 0.85],
      ['San Pedro & Long Beach Harbor', 72, 132, 0.82],
      ['Hollywood & Griffith Park', 70, 42, 0.85],
    ],
    grids: [
      [72, 58, 84, 78, 4, 4],
      [38, 52, 68, 74, 5, 5],
      [42, 82, 78, 114, 6, 6],
      [92, 46, 138, 118, 6, 6],
      [24, 7, 72, 17, 5, 4],
      [86, 122, 118, 130, 5, 4],
    ],
    roads: [
      [34, 62, 124, 62],
      [38, 96, 124, 96],
      [76, 10, 76, 126],
      [56, 133, 92, 133],
      [72, 50, 108, 50],
      [72, 74, 108, 74],
    ],
    rails: [
      [32, 64, 122, 64],
      [74, 10, 74, 126],
      [44, 94, 118, 94],
    ],
    park: [66, 38, 76, 44],
  },
};

export function geography(id: string, x: number, z: number): TerrainSample {
  const fn = TERRAIN_FNS[id];
  if (!fn) throw new Error(`Unknown geography: ${id}`);
  return fn(x, z);
}
