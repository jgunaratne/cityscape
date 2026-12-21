import type { ToolDef } from './catalog.ts';

// Density is the permitted land use. Level is the development stage (vacant
// through mature). Mixed buildings provide both housing and retail jobs.
export const densities: Record<number, number[]> = {
  2: [2, 29, 10],
  3: [3, 30, 11],
  4: [4, 31, 32],
  33: [33, 34, 35],
};
const group = new Uint8Array(36);
for (const [key, types] of Object.entries(densities))
  for (const id of types) group[id] = Number(key);
export const zoneGroup = (t: number): number => group[t] || 0;
export const isZone = (t: number): boolean => !!group[t];
export const isHome = (t: number): boolean => group[t] === 2 || group[t] === 33;
export const isShop = (t: number): boolean => group[t] === 3 || group[t] === 33;
export const isFactory = (t: number): boolean => group[t] === 4;
export const zoneDemand = (t: number, d: readonly number[]): number =>
  group[t] === 33 ? (d[0] + d[1]) / 2 : d[group[t] - 2];
export const housing: Record<number, readonly number[]> = {
  2: [0, 2, 3, 4, 5, 6],
  29: [0, 38, 72, 112, 152, 210],
  10: [0, 140, 260, 420, 620, 880],
  33: [0, 12, 24, 40, 62, 90],
  34: [0, 45, 85, 140, 195, 270],
  35: [0, 108, 205, 310, 460, 650],
};
export const employment: Record<number, readonly number[]> = {
  3: [0, 14, 28, 46, 70, 100],
  30: [0, 50, 88, 140, 212, 315],
  11: [0, 110, 210, 340, 500, 720],
  4: [0, 22, 42, 68, 100, 140],
  31: [0, 66, 120, 195, 275, 390],
  32: [0, 142, 248, 395, 540, 800],
  33: [0, 8, 16, 24, 36, 50],
  34: [0, 26, 48, 75, 106, 145],
  35: [0, 61, 112, 180, 266, 390],
};
export const zoningTools: readonly ToolDef[] = (
  [
    ['Medium residential', 65],
    ['Medium commercial', 75],
    ['Medium industrial', 75],
    ['High industrial', 160],
    ['Low mixed use', 35],
    ['Medium mixed use', 85],
    ['High mixed use', 185],
  ] as const
).map(([name, cost], i) => {
  const id = 29 + i,
    r = housing[id],
    j = employment[id];
  const description =
    [r && `${r[1]}–${r[5]} residents`, j && `${j[1]}–${j[5]} jobs`].filter(Boolean).join(' and ') +
    ' per lot';
  return Object.freeze({ name, id, cost, description, unlock: 0 });
});
