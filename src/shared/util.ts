export const clamp = (v: number, min: number, max: number): number =>
  Math.min(max, Math.max(min, v));

export function hash(x: number, z: number, seed = 0): number {
  let h = Math.imul(x, 1597334677) ^ Math.imul(z, 3812015801) ^ Math.imul(seed, 2798796415);
  h = Math.imul(h ^ (h >>> 16), 2246822519);
  h = Math.imul(h ^ (h >>> 13), 3266489917);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

export const pick = <T>(arr: readonly T[], f: number): T =>
  arr[((Math.floor(f * arr.length) % arr.length) + arr.length) % arr.length];

export const isAzure = (city?: { terrainId?: string | null } | null): boolean =>
  !city?.terrainId || city.terrainId === 'azure';
