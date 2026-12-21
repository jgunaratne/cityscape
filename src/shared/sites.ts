import { N, terrainFor } from './world.ts';
import type { Terrain } from './world.ts';
import type { ToolDef } from './catalog.ts';

export interface CivicToolDef extends ToolDef {
  readonly upkeep: number;
  readonly jobs: number;
}

export interface SiteQuoteCity {
  type: ArrayLike<number>;
  over: ArrayLike<number>;
  viaduct: ArrayLike<number>;
  under: ArrayLike<number>;
  terrain: Terrain;
  money: number;
}

export interface DetailedQuoteResult {
  cost: number;
  tiles: number[];
  dirs: number[];
  spans?: Map<number, number>;
  cleared?: number[];
  restyleSurface?: Set<number>;
  restyleUpper?: Set<number>;
  error: string;
}

export const specialTools: readonly ToolDef[] = (
  [
    ['Seaport', 1300, 'Freight docks · Build on water or along the shoreline. Creates shipping jobs.'],
    ['Airport', 2600, 'Regional terminal and runway · Adds jobs and attracts businesses.'],
    ['Shipping yard', 450, 'Freight warehouses and container storage · More jobs with a seaport.'],
    ['Public beach', 120, 'Build next to water to attract visitors and improve happiness.'],
    ['High school', 750, 'Secondary education · Helps nearby families and supports growth.'],
    ['University', 2100, 'Higher education · Supports skilled jobs and commercial growth.'],
  ] as const
).map(([name, cost, description], i) =>
  Object.freeze({ id: 23 + i, name, cost, description, unlock: 0 }),
);

export const civicTools: readonly CivicToolDef[] = (
  [
    ['City Hall', 950, 80, 65, 'Coordinates services and improves civic happiness.'],
    ['Hospital', 1150, 190, 180, 'Health coverage supports nearby homes.'],
    ['Fire station', 550, 80, 28, 'Local fire protection improves livability.'],
    ['Police station', 600, 85, 38, 'Safety coverage helps nearby neighborhoods.'],
    ['Public library', 475, 55, 20, 'Local learning and education coverage.'],
    ['Science museum', 1200, 100, 95, 'Education and tourism support jobs.'],
    ['Stadium', 2100, 175, 330, 'Large recreation venue generating visitor trips.'],
    ['Zoo', 1400, 130, 110, 'Family attraction providing green space and jobs.'],
  ] as const
).map(([name, cost, upkeep, jobs, description], i) =>
  Object.freeze({
    id: 38 + i,
    name,
    cost,
    upkeep,
    jobs,
    description: `${description} $${upkeep}/mo`,
    unlock: 0,
  }),
);
const sizes: Record<number, readonly number[]> = {
  38: [2],
  39: [2],
  40: [2],
  41: [2],
  42: [2],
  43: [3],
  44: [4],
  45: [5, 6],
  5: [1, 2, 3],
  8: [2],
  9: [1, 2, 3],
  21: [3, 4],
  22: [3, 4],
  23: [4, 6],
  24: [8, 10],
  25: [1, 2, 3],
  26: [1, 2, 3],
  27: [2, 3],
  28: [3],
  52: [3],
  53: [4],
  54: [3],
  55: [4],
  56: [3],
  57: [2],
  58: [2],
  59: [2],
  60: [1],
  61: [2],
};
const single: readonly number[] = [1];
export const sizesFor = (t: number): readonly number[] => sizes[t] ?? single;
export function siteDescription(tool: ToolDef, size: number): string {
  if (size === 4 && tool.id === 21)
    return 'Powers 32,000 residents · $160/month. Causes smog near homes.';
  if (size === 4 && tool.id === 22) return 'Powers 135,000 residents · $467/month. No local smog.';
  return tool.description;
}
export const siteCost = (tool: ToolDef, size: number): number =>
  Math.ceil((tool.cost * size) / sizesFor(tool.id)[0]);
// Inclusive code ranges encode the footprint and row-major local offset (0..254).
// Earlier ranges retain their original values for backward-compatible saves.
const offsets: Record<number, number> = {
  1: 0,
  2: 1,
  3: 5,
  6: 14,
  8: 50,
  4: 114,
  5: 130,
  10: 155,
};
export const siteSize = (code: number): number =>
  code >= 155
    ? 10
    : code >= 130
      ? 5
      : code >= 114
        ? 4
        : code >= 50
          ? 8
          : code >= 14
            ? 6
            : code >= 5
              ? 3
              : code > 0
                ? 2
                : 1;
export const siteCode = (size: number, k: number): number => (size === 1 ? 0 : offsets[size] + k);
export const isAnchor = (code: number): boolean => code === offsets[siteSize(code)];
export function siteTiles(anchor: number, size: number): number[] {
  if (
    !Number.isInteger(anchor) ||
    anchor < 0 ||
    (anchor % N) + size > N ||
    Math.floor(anchor / N) + size > N
  )
    return [];
  return Array.from(
    { length: size * size },
    (_, k) => anchor + (k % size) + N * Math.floor(k / size),
  );
}
export function wholeSite(city: { site: ArrayLike<number> }, i: number): number[] {
  const code = city.site[i],
    size = siteSize(code),
    k = code - siteCode(size, 0);
  return siteTiles(i - (k % size) - N * Math.floor(k / size), size);
}
export function shoreDirection(
  anchor: number,
  size: number,
  isWater: (x: number, z: number) => boolean = terrainFor().water,
): number {
  const x = anchor % N,
    z = Math.floor(anchor / N),
    counts = [0, 0, 0, 0];
  for (let n = 0; n < size; n++) {
    if (x + size < N && isWater(x + size, z + n)) counts[0]++;
    if (z + size < N && isWater(x + n, z + size)) counts[1]++;
    if (x > 0 && isWater(x - 1, z + n)) counts[2]++;
    if (z > 0 && isWater(x + n, z - 1)) counts[3]++;
  }
  const best = Math.max(...counts);
  return best ? counts.indexOf(best) : -1;
}
export function siteQuote(
  city: SiteQuoteCity,
  tool: ToolDef,
  anchor: number,
  size: number,
): DetailedQuoteResult {
  const fail = (error: string, tiles: number[] = []): DetailedQuoteResult => ({
    cost: 0,
    tiles,
    dirs: [],
    error,
  });
  if (!sizesFor(tool.id).includes(size)) return fail('Choose a valid site size');
  const tiles = siteTiles(anchor, size);
  if (!tiles.length) return fail('Keep the entire site on the map');
  if (
    tiles.some(
      (i) =>
        city.type[i] ||
        city.over[i] ||
        city.viaduct[i] ||
        city.under[i] === 20 ||
        (tool.id !== 23 && city.terrain.water(i % N, Math.floor(i / N))) ||
        city.terrain.rugged(i % N, Math.floor(i / N)),
    )
  )
    return fail(
      tool.id === 23 ? 'Choose an empty site on water or shoreline' : 'Choose an empty, flat site on land',
      tiles,
    );
  if (
    tool.id === 23 &&
    !tiles.some((i) => city.terrain.water(i % N, Math.floor(i / N))) &&
    shoreDirection(anchor, size, city.terrain.water) < 0
  )
    return fail('Choose water or dry land touching the water', tiles);
  if (tool.id === 26 && shoreDirection(anchor, size, city.terrain.water) < 0)
    return fail('Choose dry land touching the water', tiles);
  const cost = siteCost(tool, size);
  return {
    cost,
    tiles,
    dirs: [],
    spans: new Map(),
    error: cost > city.money ? `Insufficient funds (need $${cost.toLocaleString()})` : '',
  };
}
export function validateSites(city: { type: ArrayLike<number>; site: ArrayLike<number> }): void {
  for (let i = 0; i < city.type.length; i++) {
    if (!city.site[i]) {
      if (
        city.type[i] !== 8 &&
        city.type[i] !== 21 &&
        city.type[i] !== 22 &&
        sizesFor(city.type[i])[0] > 1
      )
        throw new Error('Missing campus footprint');
      continue;
    }
    const size = siteSize(city.site[i]),
      tiles = wholeSite(city, i);
    if (
      (!sizesFor(city.type[i]).includes(size) &&
        !(city.type[i] === 8 && size === 3) &&
        !(city.type[i] === 23 && (size === 2 || size === 3)) &&
        !(city.type[i] === 24 && (size === 3 || size === 6)) &&
        !(city.type[i] === 45 && size === 3) &&
        !([21, 22].includes(city.type[i]) && size === 2)) ||
      !tiles.length ||
      tiles.some((j, k) => city.site[j] !== siteCode(size, k) || city.type[j] !== city.type[i])
    )
      throw new Error('Incomplete campus footprint');
  }
}
