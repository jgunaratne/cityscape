import { N, clamp } from './world.ts';
import type { Terrain } from './world.ts';
import { isFactory, isZone, housing, densities, zoneGroup } from './zoning.ts';
import { isAnchor, siteSize, sizesFor } from './sites.ts';
import type { City } from './sim.ts';

export const departments = ['education', 'health', 'safety', 'parks'] as const;
export type DepartmentKey = (typeof departments)[number];
export type PolicyKey = DepartmentKey | 'cleanAir';
export type CityPolicyKey = PolicyKey | 'bond';
export const fundingLevels = [50, 75, 100, 125, 150] as const;
export type FundingLevel = (typeof fundingLevels)[number];
export const bond = { principal: 5000, months: 36, payment: 150 } as const;

export interface Policies {
  education: number;
  health: number;
  safety: number;
  parks: number;
  cleanAir: boolean;
}

export type MonthlyRecord = [number, number, number, number, number, number];

export interface CivicBands {
  smog: Uint8Array;
  health: Uint8Array;
  education: Uint8Array;
  fire: Uint8Array;
  police: Uint8Array;
  parks: Uint8Array;
  rail: Uint8Array;
  landValue: Uint8Array;
  pollution: Uint8Array;
  safety: Uint8Array;
}

export interface CivicCache {
  bands: CivicBands;
  lots: number[];
  costs: Record<DepartmentKey, number>;
  adjustment: number;
  cleanAirCost: number;
  topology: number;
}

export interface CivicConditions {
  costs: Record<DepartmentKey, number>;
  cleanAirCost: number;
  adjustment: number;
  wellbeing: number;
  landValue: number;
  pollution: number;
  education: number;
  health: number;
  safety: number;
  mix: [number, number, number];
  unserved: number;
  construction: number;
  worstAir: number;
  leastSafe: number;
  isolated: number;
}

const area = N * N;
const field = (): Uint8Array => new Uint8Array(area);
const shores = new WeakMap<Terrain, Uint8Array>();
function shoreFor(terrain: Terrain): Uint8Array {
  const cached = shores.get(terrain);
  if (cached) return cached;
  const shore = field();
  for (let i = 0; i < area; i++) {
    const distance = terrain.bank(i % N, Math.floor(i / N));
    if (distance >= 0.39 && distance < 4) shore[i] = Math.round((4 - distance) * 3);
  }
  shores.set(terrain, shore);
  return shore;
}
type InfluenceBand = 'parks' | 'education' | 'health' | 'fire' | 'police';
const sources: Record<number, readonly [InfluenceBand, number]> = {
  5: ['parks', 6],
  8: ['education', 10],
  26: ['parks', 8],
  27: ['education', 13],
  28: ['education', 16],
  39: ['health', 13],
  40: ['fire', 10],
  41: ['police', 11],
  42: ['education', 7],
  43: ['education', 10],
  44: ['parks', 8],
  45: ['parks', 9],
  49: ['parks', 4],
  52: ['parks', 11],
  53: ['education', 14],
  54: ['parks', 12],
  55: ['parks', 8],
  57: ['education', 12],
  58: ['parks', 11],
  59: ['parks', 11],
  60: ['parks', 9],
  61: ['parks', 13],
};
const airSources: Record<number, number> = {
  21: 78,
  23: 32,
  24: 44,
  25: 25,
  4: 16,
  31: 20,
  32: 26,
};
export function newPolicies(): Policies {
  return { education: 100, health: 100, safety: 100, parks: 100, cleanAir: false };
}
export function validPolicy(key: string, value: unknown): boolean {
  if (key === 'cleanAir') return typeof value === 'boolean';
  return (
    (departments as readonly string[]).includes(key) &&
    typeof value === 'number' &&
    (fundingLevels as readonly number[]).includes(value)
  );
}
export function restoreCivicData(city: City, data: Record<string, unknown>): void {
  if (data.funding !== undefined) {
    if (!data.funding || typeof data.funding !== 'object' || Array.isArray(data.funding))
      throw new Error('Invalid funding settings');
    for (const [key, value] of Object.entries(data.funding)) {
      if (!validPolicy(key, value)) throw new Error('Invalid funding level');
      if (key === 'cleanAir') city.funding.cleanAir = value as boolean;
      else city.funding[key as DepartmentKey] = value as number;
    }
  }
  if (data.bondMonths !== undefined) {
    if (
      typeof data.bondMonths !== 'number' ||
      !Number.isInteger(data.bondMonths) ||
      data.bondMonths < 0 ||
      data.bondMonths > bond.months
    )
      throw new Error('Invalid bond term');
    city.bondMonths = data.bondMonths;
  }
  const history = data.history;
  if (history !== undefined) {
    if (
      !Array.isArray(history) ||
      history.length > 24 ||
      !history.every(
        (row, i) =>
          Array.isArray(row) &&
          row.length === 6 &&
          row.every((v): v is number => typeof v === 'number' && Number.isSafeInteger(v)) &&
          row[0] === city.month - history.length + i + 1,
      )
    )
      throw new Error('Invalid monthly records');
    city.history = history as MonthlyRecord[];
  }
}

// Services reach nearby blocks most strongly. More funding increases both
// effective reach and quality, but multiple schools do not stack indefinitely.
function influence(
  values: Uint8Array,
  i: number,
  size: number,
  radius: number,
  strength: number,
  add = false,
): void {
  const x = (i % N) + (size - 1) / 2,
    z = Math.floor(i / N) + (size - 1) / 2;
  for (let b = Math.max(0, Math.ceil(z - radius)); b <= Math.min(N - 1, z + radius); b++) {
    for (let a = Math.max(0, Math.ceil(x - radius)); a <= Math.min(N - 1, x + radius); a++) {
      const d = ((x - a) ** 2 + (z - b) ** 2) / (radius * radius);
      if (d >= 1) continue;
      const j = b * N + a,
        k = Math.round(strength * (1 - d));
      values[j] = add ? Math.min(160, values[j] + k) : Math.min(100, Math.max(values[j], k));
    }
  }
}

// Cache coverage when the street/building topology changes. The per-month
// work below only updates traffic exposure and the occupied-lot averages.
function prepare(city: City, upkeep: Float64Array): CivicCache {
  const policy = city.funding;
  const bands: CivicBands = {
    smog: field(),
    health: field(),
    education: field(),
    fire: field(),
    police: field(),
    parks: field(),
    rail: field(),
    landValue: field(),
    pollution: field(),
    safety: field(),
  };
  const costs: Record<DepartmentKey, number> = { education: 0, health: 0, safety: 0, parks: 0 };
  const lots: number[] = [];
  let emitters = 0;
  for (let i = 0; i < area; i++) {
    const t = city.type[i];
    if (!t) continue;
    if (isZone(t)) lots.push(i);
    if (!isAnchor(city.site[i])) continue;
    const size = siteSize(city.site[i]);
    if (airSources[t] && (!isFactory(t) || city.level[i])) {
      emitters += size * size;
      influence(bands.smog, i, size, 4 + size, airSources[t], true);
    }
    const source = sources[t];
    if (!source) continue;
    const [kind, base] = source;
    const dept: DepartmentKey = kind === 'police' || kind === 'fire' ? 'safety' : kind;
    costs[dept] += upkeep[t] * Math.max(1, size / sizesFor(t)[0]);
    const factor = policy[dept] / 100;
    influence(bands[kind], i, size, (base + size - 1) * Math.sqrt(factor), 100 * factor);
  }
  for (const stop of city.activeStops) {
    if (stop.kind === 18 || stop.kind === 20) influence(bands.rail, stop.idx, 1, 8, 100);
  }
  let adjustment = 0;
  for (const key of departments) {
    const base = costs[key];
    costs[key] = Math.round((base * policy[key]) / 100);
    adjustment += costs[key] - base;
  }
  const cleanAirCost = emitters * 2;
  if (policy.cleanAir) adjustment += cleanAirCost;
  return { bands, lots, costs, adjustment, cleanAirCost, topology: city.topoHash };
}

export function assessCity(city: City, upkeep: Float64Array): CivicConditions {
  const shore = shoreFor(city.terrain);
  let civic = city.civic;
  if (civic?.topology !== city.topoHash) {
    civic = prepare(city, upkeep);
    city.civic = civic;
  }
  const { bands: b, lots, costs, adjustment, cleanAirCost } = civic;
  let pop = 0,
    homeValue = 0,
    exposure = 0,
    educated = 0,
    care = 0,
    protectedHomes = 0,
    unserved = 0,
    construction = 0;
  let worstAir = -1,
    leastSafe = -1,
    isolated = -1;
  const mix: [number, number, number] = [0, 0, 0];
  for (const i of lots) {
    const t = city.type[i];
    mix[densities[zoneGroup(t)].indexOf(t)]++;
    const traffic = city.localTraffic[i];
    const smog = b.smog[i] * (city.funding.cleanAir ? 0.55 : 1) + traffic * 0.2 - b.parks[i] * 0.14;
    b.pollution[i] = clamp(Math.round(smog), 0, 100);
    b.safety[i] = Math.round((b.fire[i] + b.police[i]) / 2);
    const value =
      32 +
      (city.access[i] ? 16 : -12) +
      shore[i] +
      b.parks[i] * 0.18 +
      b.rail[i] * 0.11 +
      b.health[i] * 0.09 +
      b.education[i] * 0.12 +
      b.safety[i] * 0.1 -
      b.pollution[i] * 0.37 -
      traffic * 0.1;
    b.landValue[i] = clamp(Math.round(value), 1, 100);
    if (!city.access[i]) {
      unserved++;
      if (isolated < 0) isolated = i;
    }
    if (!city.level[i]) construction++;
    const people = housing[t]?.[city.level[i]] ?? 0;
    if (!people) continue;
    pop += people;
    homeValue += people * b.landValue[i];
    exposure += people * b.pollution[i];
    if (b.education[i] >= 40) educated += people;
    if (b.health[i] >= 40) care += people;
    if (b.fire[i] >= 40 && b.police[i] >= 40) protectedHomes += people;
    if (worstAir < 0 || b.pollution[i] > b.pollution[worstAir]) worstAir = i;
    if (leastSafe < 0 || b.safety[i] < b.safety[leastSafe]) leastSafe = i;
  }
  const mean = (x: number): number => (pop ? Math.round(x / pop) : 0);
  const pollution = mean(exposure),
    landValue = mean(homeValue),
    education = mean(educated * 100),
    health = mean(care * 100),
    safety = mean(protectedHomes * 100);
  const wellbeing = pop
    ? Math.round((health + safety) * 0.025 - pollution * 0.07 + (education - 50) * 0.025)
    : 0;
  return {
    costs,
    cleanAirCost,
    adjustment,
    wellbeing,
    landValue,
    pollution,
    education,
    health,
    safety,
    mix,
    unserved,
    construction,
    worstAir,
    leastSafe,
    isolated,
  };
}

export function recordMonth(city: City): void {
  const s = city.stats;
  city.history.push([city.month, s.pop, s.net, s.happy, s.traffic, s.riders]);
  if (city.history.length > 24) city.history.shift();
}
