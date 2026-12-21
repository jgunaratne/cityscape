import {
  POWER_PER_TURBINE,
  TILE,
  TOOLS,
  WATER_PER_TOWER,
  isRoadType,
  isZone,
} from '../../src/shared/sim.ts';
import type { City, CityStats } from '../../src/shared/sim.ts';
import { MID, N, clamp, hash } from '../../src/shared/world.ts';
import { urbanCore, preferredTier } from '../../src/shared/urbanCore.ts';
import type { UrbanCore } from '../../src/shared/urbanCore.ts';
import {
  employment,
  housing,
  isFactory,
  isHome,
  isShop,
  zoneGroup,
} from '../../src/shared/zoning.ts';

export interface DistrictArchetype {
  name: string;
  resShare: number;
  mixedShare: number;
  comShare: number;
  indShare: number;
  parkShare: number;
  densityBias: number;
}

export type ZoneCategory = 'res' | 'com' | 'ind' | 'mixed';
export type LotRole = ZoneCategory | 'park';
export type DistrictPriority = 'balanced' | 'homes' | 'jobs';

export interface SiteInput {
  roads: number[];
  lots: number[];
}

interface CityContext {
  pop: number;
  jobs: number;
  cJobs: number;
  iJobs: number;
  happy: number;
  net: number;
  demand: readonly [number, number, number] | number[];
  peak: number;
  tax: number;
  schools: number;
  power: number;
  water: number;
  activeStops: number;
  cityWealth: number;
  core: UrbanCore;
}

interface TransitPoint {
  x: number;
  z: number;
  kind: number;
}

interface SurroundingZone {
  x: number;
  z: number;
  t: number;
  tier: number;
  cat: ZoneCategory | null;
  home: boolean;
  shop: boolean;
  factory: boolean;
}

interface LotInfo {
  idx: number;
  x: number;
  z: number;
  bx: number;
  bz: number;
  lx: number;
  lz: number;
  blockInner: boolean;
  onSiteOuterEdge: boolean;
  touchesPreExistingRoad: boolean;
  transitScore: number;
  railTransitScore: number;
  corridorScore: number;
  existingNeighborMaxTier: number;
  avgExistingTier: number;
  existingHomePull: number;
  existingShopPull: number;
  existingIndPull: number;
  existingParkPull: number;
  existingSchoolPull: number;
  nearWater: number;
  smogExposure: number;
  quietScore: number;
  wealthScore: number;
  blockSeed: number;
  lotSeed: number;
}

interface SiteAnalysis {
  ctx: CityContext;
  lots: LotInfo[];
  transitPoints: TransitPoint[];
  minX: number;
  maxX: number;
  minZ: number;
  maxZ: number;
}

interface RoleQuotas {
  homes: number;
  mixed: number;
  shops: number;
  industry: number;
  parks: number;
}

export const DISTRICT_ARCHETYPES: readonly DistrictArchetype[] = [
  {
    name: 'Garden district',
    resShare: 0.64,
    mixedShare: 0.14,
    comShare: 0.08,
    indShare: 0,
    parkShare: 0.14,
    densityBias: -0.2,
  },
  {
    name: 'Mixed neighborhood',
    resShare: 0.42,
    mixedShare: 0.24,
    comShare: 0.16,
    indShare: 0.08,
    parkShare: 0.1,
    densityBias: 0.05,
  },
  {
    name: 'Market district',
    resShare: 0.18,
    mixedShare: 0.22,
    comShare: 0.34,
    indShare: 0.18,
    parkShare: 0.08,
    densityBias: 0.25,
  },
];

const TIER_TOOLS: Record<ZoneCategory, readonly number[]> = {
  res: [TILE.RES, TILE.MED_RES, TILE.DENSE_RES],
  com: [TILE.COM, TILE.MED_COM, TILE.DENSE_COM],
  ind: [TILE.IND, TILE.MED_IND, TILE.DENSE_IND],
  mixed: [TILE.MIXED, TILE.MED_MIXED, TILE.DENSE_MIXED],
};

export function categoryOf(tool: number): ZoneCategory | null {
  const g = zoneGroup(tool);
  if (g === TILE.RES) return 'res';
  if (g === TILE.COM) return 'com';
  if (g === TILE.IND) return 'ind';
  if (g === TILE.MIXED) return 'mixed';
  return null;
}

export function densityTier(tool: number): number {
  for (const list of Object.values(TIER_TOOLS)) {
    const idx = list.indexOf(tool);
    if (idx !== -1) return idx + 1;
  }
  return 0;
}

export function toolFor(category: ZoneCategory, tier: number): number {
  const list = TIER_TOOLS[category];
  if (!list) return TILE.RES;
  return list[clamp(tier - 1, 0, list.length - 1)];
}

function measureCityContext(city: City): CityContext {
  const s: Partial<CityStats> = city.stats || {};
  const pop = s.pop ?? 0;
  const jobs = s.jobs ?? 0;
  const cJobs = s.cJobs ?? 0;
  const iJobs = s.iJobs ?? 0;
  const happy = s.happy ?? 66;
  const net = s.net ?? 0;
  const demand = Array.isArray(s.demand) ? s.demand : [50, 50, 50];
  const peak = Math.max(city.peak ?? 0, pop);
  const tax = city.tax ?? 9;

  const happyScore = clamp((happy - 38) / 52, 0, 1);
  const fiscalScore = clamp((net + 20) / Math.max(180, pop * 0.06 + 140), 0, 1);
  const taxScore = clamp((13 - tax) / 6, 0, 1);
  const scaleScore = clamp(Math.log10(Math.max(10, peak + 10)) / 5.2, 0, 1);
  const cityWealth = clamp(
    happyScore * 0.4 + fiscalScore * 0.28 + taxScore * 0.14 + scaleScore * 0.18,
    0,
    1,
  );

  return {
    pop,
    jobs,
    cJobs,
    iJobs,
    happy,
    net,
    demand,
    peak,
    tax,
    schools: s.schools ?? 0,
    power: s.power ?? 0,
    water: s.water ?? 0,
    activeStops: s.activeStops ?? 0,
    cityWealth,
    core: urbanCore(city),
  };
}

function activeTransitPoints(city: City): TransitPoint[] {
  const points: TransitPoint[] = [];
  const seen = new Set<string>();
  if (Array.isArray(city.activeStops)) {
    for (const stop of city.activeStops) {
      if (!stop || !Number.isInteger(stop.idx)) continue;
      const key = `${stop.idx}:${stop.kind}`;
      if (seen.has(key)) continue;
      seen.add(key);
      points.push({
        x: stop.idx % N,
        z: Math.floor(stop.idx / N),
        kind: stop.kind,
      });
    }
  }
  for (let i = 0; i < city.type.length; i++) {
    const t = city.type[i];
    if (t === TILE.TRANSIT || t === TILE.CITY_HALL) {
      points.push({ x: i % N, z: Math.floor(i / N), kind: t });
    }
  }
  return points;
}

function isMajorCorridorTile(city: City, idx: number): boolean {
  const t = city.type[idx];
  return (
    t === TILE.AVENUE ||
    t === TILE.FREEWAY ||
    t === TILE.MEGA_HIGHWAY ||
    t === TILE.ONE_WAY ||
    city.over[idx] === TILE.ELEVATED_FREEWAY ||
    (isRoadType(t) && (city.traffic?.[idx] ?? 0) >= 35)
  );
}

export function analyzeSite(city: City, site: SiteInput): SiteAnalysis {
  const { bank, water, rugged } = city.terrain;
  const ctx = measureCityContext(city);
  const lots = site.lots;
  const roadSet = new Set<number>(site.roads);
  const lotSet = new Set<number>(lots);

  let minX = N,
    maxX = -1,
    minZ = N,
    maxZ = -1;
  for (const i of [...site.roads, ...lots]) {
    const x = i % N;
    const z = Math.floor(i / N);
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (z < minZ) minZ = z;
    if (z > maxZ) maxZ = z;
  }

  const scanPad = 12;
  const sx0 = Math.max(0, minX - scanPad);
  const sx1 = Math.min(N - 1, maxX + scanPad);
  const sz0 = Math.max(0, minZ - scanPad);
  const sz1 = Math.min(N - 1, maxZ + scanPad);

  const surroundingZones: SurroundingZone[] = [];
  const surroundingParks: Array<{ x: number; z: number }> = [];
  const surroundingSchools: Array<{ x: number; z: number }> = [];
  const surroundingCorridors: Array<{ x: number; z: number }> = [];
  const surroundingRoads: Array<{ x: number; z: number; major: boolean }> = [];
  const surroundingWater: Array<{ x: number; z: number }> = [];

  for (let z = sz0; z <= sz1; z++) {
    const row = z * N;
    for (let x = sx0; x <= sx1; x++) {
      const idx = row + x;
      if (water(x, z)) {
        surroundingWater.push({ x, z });
      }
      if (roadSet.has(idx) || lotSet.has(idx)) continue;
      const t = city.type[idx];
      if (isRoadType(t) || city.over[idx] === TILE.ELEVATED_FREEWAY) {
        surroundingRoads.push({ x, z, major: isMajorCorridorTile(city, idx) });
        if (isMajorCorridorTile(city, idx)) surroundingCorridors.push({ x, z });
      }
      if (t === 0) continue;
      if (isZone(t)) {
        surroundingZones.push({
          x,
          z,
          t,
          tier: densityTier(t),
          cat: categoryOf(t),
          home: isHome(t),
          shop: isShop(t),
          factory: isFactory(t),
        });
      } else if (t === TILE.PARK || t === TILE.BEACH || t === TILE.ZOO || t === TILE.MUSEUM) {
        surroundingParks.push({ x, z });
      } else if (
        t === TILE.SCHOOL ||
        t === TILE.HIGH_SCHOOL ||
        t === TILE.UNIVERSITY ||
        t === TILE.LIBRARY
      ) {
        surroundingSchools.push({ x, z });
      } else if (
        t === TILE.COAL ||
        t === TILE.SEAPORT ||
        t === TILE.SHIPPING ||
        t === TILE.AIRPORT
      ) {
        surroundingZones.push({
          x,
          z,
          t,
          tier: 2,
          cat: 'ind',
          home: false,
          shop: t === TILE.AIRPORT,
          factory: t !== TILE.AIRPORT,
        });
      }
    }
  }

  const transitPoints = activeTransitPoints(city);
  const w = Math.max(1, maxX - minX);
  const h = Math.max(1, maxZ - minZ);

  const lotInfos = lots.map((idx) => {
    const x = idx % N;
    const z = Math.floor(idx / N);
    const u = x - minX;
    const v = z - minZ;
    const bx = Math.floor(Math.max(0, u - 1) / 5);
    const bz = Math.floor(Math.max(0, v - 1) / 5);
    const lx = Math.max(0, u - 1) % 5;
    const lz = Math.max(0, v - 1) % 5;
    const blockInner = (lx === 1 || lx === 2) && (lz === 1 || lz === 2);

    const onSiteOuterEdge = u <= 1 || u >= w - 1 || v <= 1 || v >= h - 1;
    let touchesPreExistingRoad = false;
    let majorRoadDist = Infinity;
    for (const r of surroundingRoads) {
      const d = Math.hypot(x - r.x, z - r.z);
      if (d <= 2.5) touchesPreExistingRoad = true;
      if (r.major && d < majorRoadDist) majorRoadDist = d;
    }

    // Active transit influence (rail, subway, transit hub, active bus stop).
    let transitScore = 0;
    let railTransitScore = 0;
    for (const tp of transitPoints) {
      const d = Math.hypot(x - tp.x, z - tp.z);
      if (tp.kind === TILE.SUBWAY_STATION && d <= 9) {
        const wgt = 1.35 * (1 - d / 10);
        transitScore += wgt;
        railTransitScore += wgt;
      } else if (tp.kind === TILE.TRAIN_STATION && d <= 10) {
        const wgt = 1.25 * (1 - d / 11);
        transitScore += wgt;
        railTransitScore += wgt;
      } else if (tp.kind === TILE.TRANSIT && d <= 10) {
        const wgt = 1.1 * (1 - d / 11);
        transitScore += wgt;
        railTransitScore += wgt * 0.85;
      } else if (tp.kind === TILE.CITY_HALL && d <= 8) {
        transitScore += 0.65 * (1 - d / 9);
      } else if (tp.kind === TILE.BUS_STOP && d <= 6) {
        transitScore += 0.55 * (1 - d / 7);
      }
    }

    let corridorScore = 0;
    if (majorRoadDist <= 8) corridorScore += 1.0 * (1 - majorRoadDist / 9);
    if (touchesPreExistingRoad) corridorScore += 0.32;

    let existingNeighborMaxTier = 0;
    let existingDensitySum = 0;
    let existingDensityW = 0;
    let existingHomePull = 0;
    let existingShopPull = 0;
    let existingIndPull = 0;
    let smogExposure = 0;

    for (const zTile of surroundingZones) {
      const d = Math.hypot(x - zTile.x, z - zTile.z);
      if (d <= 4.5 && zTile.tier > existingNeighborMaxTier) {
        existingNeighborMaxTier = zTile.tier;
      }
      if (d <= 8) {
        const wgt = 1 - d / 9;
        existingDensitySum += zTile.tier * wgt;
        existingDensityW += wgt;
        if (zTile.home) existingHomePull += wgt;
        if (zTile.shop) existingShopPull += wgt;
        if (zTile.factory) {
          existingIndPull += wgt;
          if (d <= 5.5) smogExposure += 1 - d / 6;
        }
      }
    }

    let existingParkPull = 0;
    for (const p of surroundingParks) {
      const d = Math.hypot(x - p.x, z - p.z);
      if (d <= 7) existingParkPull += 1 - d / 8;
    }

    let existingSchoolPull = 0;
    for (const sc of surroundingSchools) {
      const d = Math.hypot(x - sc.x, z - sc.z);
      if (d <= 12) existingSchoolPull += 1 - d / 13;
    }

    let nearWater = 0;
    for (const wt of surroundingWater) {
      const d = Math.hypot(x - wt.x, z - wt.z);
      if (d <= 4.5) nearWater = Math.max(nearWater, 1 - d / 5);
    }
    const bVal = bank(x, z);
    if (bVal >= 0.4 && bVal <= 3.5) nearWater = Math.max(nearWater, 1 - (bVal - 0.4) / 3.5);

    const nearHills =
      rugged(x - 1, z) || rugged(x + 1, z) || rugged(x, z - 1) || rugged(x, z + 1) ? 0.5 : 0;

    // Quieter outer edges away from corridors, shops, industry, and active transit.
    const distFromCityMid = Math.hypot(x - MID, z - MID);
    const edgeBonus =
      onSiteOuterEdge && !touchesPreExistingRoad ? 0.65 : onSiteOuterEdge ? 0.28 : 0;
    const quietRaw =
      edgeBonus +
      nearWater * 0.35 +
      nearHills * 0.35 +
      Math.min(0.4, existingParkPull * 0.22) +
      Math.min(0.25, distFromCityMid / 80) -
      Math.min(0.85, transitScore * 0.7) -
      Math.min(0.65, corridorScore * 0.65) -
      Math.min(0.4, existingShopPull * 0.16) -
      Math.min(0.5, smogExposure * 0.45) -
      (existingNeighborMaxTier >= 3 ? 0.45 : existingNeighborMaxTier >= 2 ? 0.2 : 0);
    const quietScore = clamp(quietRaw, 0, 1.3);

    const wealthScore = clamp(
      ctx.cityWealth +
        nearWater * 0.22 +
        Math.min(0.18, existingParkPull * 0.12) +
        Math.min(0.15, existingSchoolPull * 0.1) +
        Math.min(0.12, transitScore * 0.08) -
        Math.min(0.32, smogExposure * 0.25),
      0,
      1,
    );

    const avgExistingTier = existingDensityW > 0 ? existingDensitySum / existingDensityW : 0;
    const blockSeed = hash(minX + bx * 5, minZ + bz * 5, 4219);
    const lotSeed = hash(x, z, 9137);

    return {
      idx,
      x,
      z,
      bx,
      bz,
      lx,
      lz,
      blockInner,
      onSiteOuterEdge,
      touchesPreExistingRoad,
      transitScore,
      railTransitScore,
      corridorScore,
      existingNeighborMaxTier,
      avgExistingTier,
      existingHomePull,
      existingShopPull,
      existingIndPull,
      existingParkPull,
      existingSchoolPull,
      nearWater,
      smogExposure,
      quietScore,
      wealthScore,
      blockSeed,
      lotSeed,
    };
  });

  return { ctx, lots: lotInfos, transitPoints, minX, maxX, minZ, maxZ };
}

function computeQuotas(
  archetype: DistrictArchetype,
  totalLots: number,
  ctx: CityContext,
  priority: DistrictPriority,
): RoleQuotas {
  const [dR, dC, dI] = ctx.demand;
  let resW = archetype.resShare;
  let mixedW = archetype.mixedShare;
  let comW = archetype.comShare;
  let indW = archetype.indShare;
  let parkW = archetype.parkShare;

  // Demand-sensitive shifts while preserving each district's distinct identity.
  const rDelta = (dR - 50) / 250;
  const cDelta = (dC - 50) / 250;
  const iDelta = (dI - 50) / 250;

  resW = Math.max(0.1, resW + rDelta * 0.7);
  mixedW = Math.max(0.08, mixedW + (rDelta + cDelta) * 0.35);
  comW = Math.max(0.06, comW + cDelta * 0.75);
  if (indW > 0) {
    indW = Math.max(0.04, indW + iDelta * 0.65);
  }

  // Strong local wealth shifts slightly away from heavy industry toward parks & mixed use.
  if (ctx.cityWealth >= 0.7) {
    parkW += 0.03;
    mixedW += 0.03;
    if (indW > 0.06) indW -= 0.03;
  }

  if (priority === 'homes') {
    resW += 0.22;
    mixedW += 0.06;
    comW = Math.max(0.05, comW - 0.12);
    indW = Math.max(0, indW - 0.1);
  } else if (priority === 'jobs') {
    comW += 0.16;
    indW += archetype.indShare > 0 ? 0.12 : 0.06;
    mixedW += 0.04;
    resW = Math.max(0.08, resW - 0.22);
    parkW = Math.max(0.05, parkW - 0.04);
  }

  const sum = resW + mixedW + comW + indW + parkW;
  let parks = Math.max(1, Math.round((parkW / sum) * totalLots));
  let shops = Math.max(1, Math.round((comW / sum) * totalLots));
  let industry = indW > 0 ? Math.max(1, Math.round((indW / sum) * totalLots)) : 0;
  let mixed = Math.max(1, Math.round((mixedW / sum) * totalLots));
  let homes = totalLots - parks - shops - industry - mixed;

  if (homes < 1) {
    const steal = 1 - homes;
    homes = 1;
    if (mixed > steal) mixed -= steal;
    else if (shops > steal + 1) shops -= steal;
    else if (parks > steal) parks -= steal;
  }

  // Guarantee expansionChoices compatibility: >= 1 housing lot and >= 1 non-housing job lot.
  if (homes + mixed < 1) homes = 1;
  if (shops + industry < 1) shops = 1;

  return { homes, mixed, shops, industry, parks };
}

function assignRoles(
  siteInfo: SiteAnalysis,
  archetype: DistrictArchetype,
  quotas: RoleQuotas,
): Map<number, LotRole> {
  const { lots } = siteInfo;
  const roles = new Map<number, LotRole>();
  const remaining = new Set<number>(lots.map((_, i) => i));

  const claim = (
    role: LotRole,
    scoreFn: (lot: LotInfo, li: number) => number,
    count: number,
  ): void => {
    for (let k = 0; k < count && remaining.size > 0; k++) {
      let bestIdx = -1;
      let bestScore = -Infinity;
      for (const li of remaining) {
        const sc = scoreFn(lots[li], li);
        if (sc > bestScore) {
          bestScore = sc;
          bestIdx = li;
        }
      }
      if (bestIdx >= 0) {
        roles.set(bestIdx, role);
        remaining.delete(bestIdx);
      }
    }
  };

  // 1. Place industry first on outer / industrial-adjacent edges away from homes, schools, and water.
  if (quotas.industry > 0) {
    claim(
      'ind',
      (lot) =>
        lot.existingIndPull * 4.5 +
        lot.smogExposure * 2.0 +
        (lot.onSiteOuterEdge ? 1.5 : -0.8) -
        lot.existingHomePull * 5.0 -
        lot.existingSchoolPull * 4.0 -
        lot.existingParkPull * 3.0 -
        lot.nearWater * 4.0 -
        lot.railTransitScore * 1.5 +
        (lot.lotSeed - 0.5) * 0.4,
      quotas.industry,
    );
  }

  // 2. Place parks: buffer between new/existing industry and homes, plus spread across blocks.
  const blockParkCount = new Map<string, number>();
  const indLots = [...roles.entries()].filter(([, r]) => r === 'ind').map(([li]) => lots[li]);
  claim(
    'park',
    (lot) => {
      const bKey = `${lot.bx},${lot.bz}`;
      const alreadyInBlock = blockParkCount.get(bKey) ?? 0;
      let bufferBonus = 0;
      for (const il of indLots) {
        const d = Math.hypot(lot.x - il.x, lot.z - il.z);
        if (d >= 1.5 && d <= 4.5) bufferBonus += 1.6;
      }
      return (
        (lot.blockInner ? 1.4 : 0) +
        lot.nearWater * 2.0 +
        bufferBonus +
        lot.smogExposure * 1.2 -
        alreadyInBlock * 3.5 +
        (lot.lotSeed - 0.5) * 0.45
      );
    },
    quotas.parks,
  );
  for (const [li, r] of roles) {
    if (r === 'park') {
      const bKey = `${lots[li].bx},${lots[li].bz}`;
      blockParkCount.set(bKey, (blockParkCount.get(bKey) ?? 0) + 1);
    }
  }

  // 3. Place commercial shops near active transit, corridors, and existing shops.
  claim(
    'com',
    (lot) => {
      let nearNewInd = 0;
      for (const il of indLots) {
        if (Math.hypot(lot.x - il.x, lot.z - il.z) <= 3.5) nearNewInd += 0.6;
      }
      return (
        lot.transitScore * 3.2 +
        lot.corridorScore * 2.8 +
        lot.existingShopPull * 2.4 +
        nearNewInd -
        lot.quietScore * 2.0 +
        (archetype.name === 'Market district' ? lot.blockSeed * 0.5 : 0) +
        (lot.lotSeed - 0.5) * 0.35
      );
    },
    quotas.shops,
  );

  // 4. Place mixed-use along transit/corridor edges and bridging retail to housing.
  claim(
    'mixed',
    (lot) =>
      lot.transitScore * 2.8 +
      lot.corridorScore * 2.2 +
      lot.existingShopPull * 1.4 +
      lot.existingHomePull * 0.8 -
      lot.smogExposure * 1.8 -
      lot.quietScore * 1.2 +
      (lot.blockSeed - 0.5) * 0.6 +
      (lot.lotSeed - 0.5) * 0.35,
    quotas.mixed,
  );

  // 5. Remaining lots become residential homes.
  for (const li of remaining) {
    roles.set(li, 'res');
  }

  return roles;
}

function chooseDensityTiers(
  siteInfo: SiteAnalysis,
  archetype: DistrictArchetype,
  roles: Map<number, LotRole>,
): Map<number, number> {
  const { ctx, lots } = siteInfo;
  const tiers = new Map<number, number>();
  const rawScores = new Map<number, number>();

  let scaleBase = ctx.cityWealth >= 0.35 ? 0.92 : 0.8;
  if (ctx.peak >= 35000) scaleBase = 2.05;
  else if (ctx.peak >= 12000) scaleBase = 1.68;
  else if (ctx.peak >= 2000) scaleBase = 1.32;
  else if (ctx.peak >= 500) scaleBase = 1.05;

  for (let i = 0; i < lots.length; i++) {
    const role = roles.get(i);
    if (role === 'park') continue;
    const lot = lots[i];

    const catDemand =
      role === 'res'
        ? ctx.demand[0]
        : role === 'com'
          ? ctx.demand[1]
          : role === 'ind'
            ? ctx.demand[2]
            : (ctx.demand[0] + ctx.demand[1]) / 2;

    const transitDrive = role === 'ind' ? lot.existingIndPull * 0.45 : lot.transitScore * 0.95;
    const raw =
      scaleBase +
      archetype.densityBias +
      (!lot.onSiteOuterEdge ? 0.32 : 0) +
      (lot.blockInner ? 0.12 : 0) +
      transitDrive +
      lot.corridorScore * 0.45 +
      (lot.wealthScore - 0.45) * 0.45 +
      ((catDemand - 50) / 100) * 0.35 -
      lot.quietScore * 1.05 +
      (lot.blockSeed - 0.5) * 0.4 +
      (lot.lotSeed - 0.5) * 0.18;

    rawScores.set(i, raw);

    const highEligible =
      ctx.peak >= 12000 ||
      lot.existingNeighborMaxTier >= 3 ||
      (role !== 'ind' && lot.railTransitScore >= 0.85 && ctx.peak >= 2000);
    const highComEligible =
      ctx.peak >= 15000 ||
      lot.existingNeighborMaxTier >= 3 ||
      (lot.railTransitScore >= 0.95 && ctx.peak >= 3000);

    let tier = 1;
    if (raw >= 2.2 && (role === 'com' ? highComEligible : highEligible)) {
      tier = 3;
    } else if (raw >= 1.32 || (role === 'mixed' && raw >= 1.12)) {
      tier = 2;
    }

    // Detached homes on quieter edges unless right next to active transit or an existing dense block.
    if (
      role === 'res' &&
      lot.quietScore >= 0.65 &&
      lot.transitScore < 0.45 &&
      lot.existingNeighborMaxTier < 3
    ) {
      tier = 1;
    }

    // Do not downzone next to existing medium/high density areas when not on a quiet outer buffer.
    if (lot.existingNeighborMaxTier >= 2 && lot.quietScore < 0.72 && tier < 2) {
      tier = 2;
    }
    if (
      lot.existingNeighborMaxTier >= 3 &&
      lot.quietScore < 0.5 &&
      (lot.transitScore >= 0.4 || lot.corridorScore >= 0.35) &&
      tier < 3 &&
      highEligible
    ) {
      tier = 3;
    }

    tiers.set(i, tier);
  }

  // Use relative accessibility in a mature district: a large wealthy city
  // should not turn every new block into the same wall of towers. Keep a
  // quieter residential pocket even when every absolute score is high.
  if (ctx.peak >= 35000 && lots.length >= 32) {
    const ranked = [...tiers.keys()].sort(
      (a, b) => (rawScores.get(a) ?? 0) - (rawScores.get(b) ?? 0),
    );
    const maxHigh =
      archetype.name === 'Garden district'
        ? 0.28
        : archetype.name === 'Market district'
          ? 0.6
          : 0.45;
    const lowHomes = ranked.filter(
      (i) =>
        roles.get(i) === 'res' &&
        lots[i].existingNeighborMaxTier < 3 &&
        !lots[i].touchesPreExistingRoad,
    );
    const pocket = lowHomes[0];
    if (pocket !== undefined) {
      const distance = (i: number): number =>
        Math.hypot(lots[i].x - lots[pocket].x, lots[i].z - lots[pocket].z);
      for (const i of lowHomes
        .sort((a, b) => distance(a) - distance(b))
        .slice(0, Math.ceil(lowHomes.length * 0.32)))
        tiers.set(i, 1);
    }
    for (const i of ranked.slice(0, Math.ceil(ranked.length * (1 - maxHigh)))) {
      if (tiers.get(i) === 3 && lots[i].existingNeighborMaxTier < 3) tiers.set(i, 2);
    }
  }

  // Smooth transition: ensure high-density lots step down through medium density toward low-density lots.
  for (let i = 0; i < lots.length; i++) {
    if (tiers.get(i) !== 3) continue;
    const a = lots[i];
    for (let j = 0; j < lots.length; j++) {
      if (i === j || tiers.get(j) !== 1) continue;
      const b = lots[j];
      if (Math.hypot(a.x - b.x, a.z - b.z) <= 2.1) {
        if (
          ctx.peak >= 35000 &&
          roles.get(j) === 'res' &&
          b.existingNeighborMaxTier < 3 &&
          a.existingNeighborMaxTier < 3
        ) {
          tiers.set(i, 2);
        } else if (b.quietScore < 0.85) {
          tiers.set(j, 2);
        } else if (a.transitScore < 0.7 && a.existingNeighborMaxTier < 3) {
          tiers.set(i, 2);
        }
      }
    }
  }

  // The downtown gradient takes precedence over district wealth and transit.
  // A station can influence the transition band, never turn the fringe into a CBD.
  if (ctx.core.radius && ctx.peak >= 1000) {
    for (const [index, tier] of tiers) {
      const lot = lots[index];
      const band = preferredTier(ctx.core, lot.x, lot.z);
      const relative = Math.hypot(lot.x - ctx.core.x, lot.z - ctx.core.z) / ctx.core.radius;
      if (band === 3) tiers.set(index, 3);
      else if (band === 1) tiers.set(index, 1);
      else
        tiers.set(index, relative < 1.2 && tier === 3 ? 3 : relative > 1.9 && tier === 1 ? 1 : 2);
    }
  }
  return tiers;
}

function consolidateToolsForPacing(
  lots: readonly LotInfo[],
  tools: number[],
  blocks: number,
): void {
  if (blocks > 2) return;
  const maxZoneTools = blocks === 1 ? 4 : 5;

  const zoneCounts = (): Map<number, number> => {
    const counts = new Map<number, number>();
    for (const t of tools) {
      if (isZone(t)) counts.set(t, (counts.get(t) ?? 0) + 1);
    }
    return counts;
  };

  let counts = zoneCounts();
  while (counts.size > maxZoneTools) {
    // Pick smallest count zone tool that we can safely merge without dropping housing or pure job coverage.
    const sorted = [...counts.entries()].sort((a, b) => a[1] - b[1]);
    let merged = false;
    for (const [victim] of sorted) {
      const cat = categoryOf(victim);
      const tier = densityTier(victim);
      const housingCount = tools.filter((t) => isZone(t) && Boolean(housing[t])).length;
      const pureJobCount = tools.filter((t) => isZone(t) && !housing[t]).length;
      const victimCount = counts.get(victim) ?? 0;

      if (housing[victim] && housingCount <= victimCount) continue;
      if (!housing[victim] && pureJobCount <= victimCount) continue;

      // Prefer same-tier or higher-tier compatible housing/job tool so medium/high lots aren't downzoned,
      // then same category, then same housing/job polarity.
      let replacement: number | null = null;
      for (const [cand] of sorted) {
        if (cand === victim) continue;
        if (
          densityTier(cand) === tier &&
          Boolean(housing[cand]) === Boolean(housing[victim]) &&
          (categoryOf(cand) === cat || categoryOf(cand) === 'mixed' || cat === 'mixed')
        ) {
          replacement = cand;
          break;
        }
      }
      if (!replacement) {
        for (const [cand] of sorted) {
          if (cand === victim) continue;
          if (categoryOf(cand) === cat && densityTier(cand) >= tier) {
            replacement = cand;
            break;
          }
        }
      }
      if (!replacement && tier >= 2) {
        for (const [cand] of sorted) {
          if (cand === victim) continue;
          if (densityTier(cand) >= tier && Boolean(housing[cand]) === Boolean(housing[victim])) {
            replacement = cand;
            break;
          }
        }
      }
      if (!replacement) {
        for (const [cand] of sorted) {
          if (cand === victim) continue;
          if (categoryOf(cand) === cat && Math.abs(densityTier(cand) - tier) <= 1) {
            replacement = cand;
            break;
          }
        }
      }
      if (!replacement) {
        for (const [cand] of sorted) {
          if (cand === victim) continue;
          if (Boolean(housing[cand]) === Boolean(housing[victim])) {
            replacement = cand;
            break;
          }
        }
      }
      if (!replacement) continue;

      for (let i = 0; i < tools.length; i++) {
        if (tools[i] === victim) tools[i] = replacement;
      }
      merged = true;
      break;
    }
    if (!merged) break;
    counts = zoneCounts();
  }
}

export function buildNeighborhoodTools(
  city: City,
  site: SiteInput,
  archetype: DistrictArchetype,
  blocks: number,
  priority: DistrictPriority,
  budget: number,
  headroom = 0,
): number[] | null {
  const siteInfo = analyzeSite(city, site);
  const { ctx, lots } = siteInfo;
  const quotas = computeQuotas(archetype, lots.length, ctx, priority);
  const roles = assignRoles(siteInfo, archetype, quotas);
  const tiers = chooseDensityTiers(siteInfo, archetype, roles);

  const tools = lots.map((_, i) => {
    const role = roles.get(i);
    if (role === 'park') return TILE.PARK;
    return toolFor(role ?? 'res', tiers.get(i) ?? 1);
  });

  // Retain a 2x2 (4-tile) school campus in larger growing cities where finances allow.
  const wantsSchool =
    ctx.peak >= 6500 &&
    ctx.net > 150 &&
    ctx.schools * 8000 < ctx.pop &&
    budget >= TOOLS[TILE.SCHOOL].cost + 600;
  if (wantsSchool) {
    const lotPos = new Map<number, number>();
    for (let i = 0; i < lots.length; i++) lotPos.set(lots[i].idx, i);
    let bestQuad: number[] | null = null;
    let bestSc = -Infinity;
    for (let i = 0; i < lots.length; i++) {
      const a = lots[i];
      const quad = [
        i,
        lotPos.get(a.idx + 1) ?? -1,
        lotPos.get(a.idx + N) ?? -1,
        lotPos.get(a.idx + N + 1) ?? -1,
      ];
      if (quad.some((q) => q < 0)) continue;
      if (quad.some((q) => tools[q] !== TILE.PARK && categoryOf(tools[q]) !== 'res')) continue;
      const quadSet = new Set(quad);
      const remainingParks = tools.filter((t, k) => !quadSet.has(k) && t === TILE.PARK).length;
      const remainingHomes = tools.filter(
        (t, k) => !quadSet.has(k) && isZone(t) && housing[t],
      ).length;
      if (remainingHomes < 1) continue;
      if (quad.some((q) => tools[q] === TILE.PARK) && remainingParks < 1) continue;
      const sc =
        (a.bx === 0 && a.bz === 0 ? 1.5 : 0) +
        (a.blockInner ? 1.0 : 0) -
        a.smogExposure * 2.0 -
        a.existingSchoolPull * 1.5;
      if (sc > bestSc) {
        bestSc = sc;
        bestQuad = quad;
      }
    }
    if (bestQuad) {
      for (const q of bestQuad) tools[q] = TILE.SCHOOL;
    }
  }

  consolidateToolsForPacing(lots, tools, blocks);

  // Calibrate densities and place utilities so the plan fits budget and covers opening capacity.
  const fitBudgetAndUtilities = (): number[] | null => {
    const working = tools.slice();

    for (let step = 0; step < working.length * 4; step++) {
      const hasHome = working.some((t) => isZone(t) && housing[t]);
      const hasPureJob = working.some((t) => isZone(t) && !housing[t]);
      if (!hasHome || !hasPureJob) return null;

      // Rank utility placement slots from lowest desirability / outer edges,
      // keeping the last housing lot, last pure job lot, school, and last park safe.
      const parkCount = working.filter((x) => x === TILE.PARK).length;
      const homeCount = working.filter((x) => isZone(x) && housing[x]).length;
      const pureJobCount = working.filter((x) => isZone(x) && !housing[x]).length;

      const ranked = lots
        .map((l, i) => {
          const t = working[i];
          const isSchool = t === TILE.SCHOOL;
          const isProtectedPark = t === TILE.PARK && parkCount <= 1;
          const isProtectedHome = Boolean(housing[t]) && homeCount <= 1;
          const isProtectedJob = isZone(t) && !housing[t] && pureJobCount <= 1;
          const protectedLot = isSchool || isProtectedPark || isProtectedHome || isProtectedJob;
          const utilDesire =
            l.smogExposure * 2.0 +
            (l.onSiteOuterEdge ? 1.0 : 0) -
            l.transitScore * 2.0 -
            l.nearWater * 1.5 -
            (t === TILE.PARK ? 2.5 : 0) -
            (t === TILE.RES && ctx.peak >= 35000 ? 3 : 0);
          return { i, protectedLot, utilDesire };
        })
        .sort(
          (a, b) => Number(a.protectedLot) - Number(b.protectedLot) || b.utilDesire - a.utilDesire,
        );

      const finalTools = working.slice();
      let powerCount = 0;
      let waterCount = 0;
      let remHomes = homeCount;
      let remPureJobs = pureJobCount;
      let openingRes = finalTools.reduce((sum, t) => sum + (housing[t]?.[1] ?? 0), 0);

      for (const cand of ranked) {
        const powerDeficit =
          ctx.pop + headroom + openingRes - (ctx.power + powerCount * POWER_PER_TURBINE);
        const waterDeficit =
          ctx.pop + headroom + openingRes - (ctx.water + waterCount * WATER_PER_TOWER);
        if (powerDeficit <= 0 && waterDeficit <= 0) break;

        const cur = finalTools[cand.i];
        if (housing[cur] && remHomes <= 1) continue;
        if (isZone(cur) && !housing[cur] && remPureJobs <= 1) continue;

        if (housing[cur]) remHomes--;
        else if (isZone(cur)) remPureJobs--;
        openingRes -= housing[cur]?.[1] ?? 0;

        if (powerDeficit >= waterDeficit && powerDeficit > 0) {
          finalTools[cand.i] = TILE.POWER;
          powerCount++;
        } else {
          finalTools[cand.i] = TILE.WATER;
          waterCount++;
        }
      }

      if (
        ctx.power + powerCount * POWER_PER_TURBINE < ctx.pop + headroom + openingRes ||
        ctx.water + waterCount * WATER_PER_TOWER < ctx.pop + headroom + openingRes
      ) {
        return null;
      }

      let cost = 0;
      let countedSchool = false;
      for (const t of finalTools) {
        if (t === TILE.SCHOOL) {
          if (!countedSchool) {
            cost += TOOLS[t].cost;
            countedSchool = true;
          }
        } else {
          cost += TOOLS[t].cost;
        }
      }
      if (cost <= budget) return finalTools;

      // Over budget: step down the most expensive downgradable lot.
      let bestDowngrade = -1;
      let bestScore = -Infinity;
      let nextToolForDowngrade = 0;

      for (let i = 0; i < working.length; i++) {
        if (finalTools[i] === TILE.POWER || finalTools[i] === TILE.WATER) continue;
        const cur = working[i];
        let cand = 0;
        const cat = categoryOf(cur);
        const tier = densityTier(cur);
        if (cur === TILE.SCHOOL) {
          cand = TILE.PARK;
        } else if (cat && tier > 1) {
          cand = toolFor(cat, tier - 1);
        } else if (cat === 'mixed' && tier === 1) {
          cand = homeCount > 2 ? TILE.COM : TILE.RES;
        } else if (cur === TILE.PARK && parkCount > 1) {
          cand = TILE.RES;
        }
        if (!cand) continue;
        const savings = TOOLS[cur].cost - TOOLS[cand].cost;
        // Prefer stepping down lower-transit lots first.
        const priorityScore = savings - lots[i].transitScore * 15;
        if (savings > 0 && priorityScore > bestScore) {
          bestScore = priorityScore;
          bestDowngrade = i;
          nextToolForDowngrade = cand;
        }
      }

      if (bestDowngrade < 0) return null;
      if (working[bestDowngrade] === TILE.SCHOOL) {
        for (let k = 0; k < working.length; k++) {
          if (working[k] === TILE.SCHOOL) working[k] = k === bestDowngrade ? TILE.PARK : TILE.RES;
        }
      } else {
        working[bestDowngrade] = nextToolForDowngrade;
      }
    }
    return null;
  };

  return fitBudgetAndUtilities();
}
