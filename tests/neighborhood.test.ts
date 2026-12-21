import test from 'node:test';
import assert from 'node:assert/strict';
import { City, N, TILE, isZone } from '../src/shared/sim.ts';
import type { DistrictPlan } from '../src/shared/protocol.ts';
import { districtLayouts, planDistrict } from '../server/ai/district.ts';
import { categoryOf, densityTier } from '../server/ai/neighborhood.ts';

function countDistrictStrokes(plan: DistrictPlan): number {
  let strokes = 0;
  for (const { tool, indices } of plan.actions) {
    if (tool === TILE.ROAD) {
      const remaining = new Set(indices);
      const connected = new Set(plan.anchors);
      const neighbors = (i: number): number[] =>
        [i - 1, i + 1, i - N, i + N].filter((j) => Math.abs((j % N) - (i % N)) <= 1);
      while (remaining.size) {
        const first =
          [...remaining].find((t) => neighbors(t).some((j) => connected.has(j))) ??
          remaining.values().next().value;
        if (first === undefined) break;
        let i: number = first;
        let heading = 0;
        const run: number[] = [];
        while (run.length < 8 && remaining.has(i)) {
          run.push(i);
          remaining.delete(i);
          connected.add(i);
          const next = neighbors(i).filter((j) => remaining.has(j));
          if (!next.length) break;
          const j = next.includes(i + heading) ? i + heading : next[0];
          heading = j - i;
          i = j;
        }
        strokes++;
      }
    } else {
      strokes += Math.ceil(indices.length / 8);
    }
  }
  return strokes;
}

function lotMap(plan: DistrictPlan): Map<number, number> {
  const map = new Map<number, number>();
  for (const { tool, indices } of plan.actions) {
    for (const idx of indices) map.set(idx, tool);
  }
  return map;
}

function countByTier(plan: DistrictPlan, tier: number): number {
  let total = 0;
  for (const { tool, indices } of plan.actions) {
    if (densityTier(tool) === tier) total += indices.length;
  }
  return total;
}

function countByTool(plan: DistrictPlan, tool: number): number {
  return plan.actions.find((a) => a.tool === tool)?.indices.length ?? 0;
}

function countByCategory(plan: DistrictPlan, cat: string): number {
  let total = 0;
  for (const { tool, indices } of plan.actions) {
    if (categoryOf(tool) === cat) total += indices.length;
  }
  return total;
}

function setupRailCity(activeRail: boolean): City {
  const city = new City(false);
  city.money = 200000;
  city.peak = 16000;
  for (let x = 70; x <= 90; x++) assert.equal(city.build(TILE.ROAD, [60 * N + x]).error, '');
  for (let z = 61; z <= 70; z++) assert.equal(city.build(TILE.ROAD, [z * N + 70]).error, '');
  assert.equal(city.build(TILE.POWER, [58 * N + 71]).error, '');
  assert.equal(city.build(TILE.POWER, [58 * N + 72]).error, '');
  assert.equal(city.build(TILE.WATER, [58 * N + 73]).error, '');
  const rail = [];
  for (let x = 68; x <= 95; x++) rail.push(59 * N + x);
  assert.equal(city.build(TILE.RAIL, rail).error, '');
  assert.equal(city.build(TILE.TRAIN_STATION, [59 * N + 75]).error, '');
  if (activeRail) assert.equal(city.build(TILE.TRAIN_STATION, [59 * N + 92]).error, '');
  return city;
}

test('Active rail/transit builds denser mixed/urban cores than unpaired stations or non-transit areas', async () => {
  const activeCity = setupRailCity(true);
  const unpairedCity = setupRailCity(false);
  assert.equal(activeCity.stats.activeStops, 2);
  assert.equal(unpairedCity.stats.activeStops, 0);

  const activePlan = await planDistrict(activeCity, 2, 'balanced');
  const unpairedPlan = await planDistrict(unpairedCity, 2, 'balanced');

  assert.ok('actions' in activePlan);
  assert.ok('actions' in unpairedPlan);
  assert.equal(activePlan.error, undefined);
  assert.equal(unpairedPlan.error, undefined);
  assert.ok(
    countByTier(activePlan, 3) > countByTier(unpairedPlan, 3),
    `Expected more high-density lots near active rail (${countByTier(activePlan, 3)} vs ${countByTier(unpairedPlan, 3)})`,
  );
  assert.ok(
    countByCategory(activePlan, 'mixed') + countByCategory(activePlan, 'com') > 0,
    'Active transit plan should include mixed-use and commercial lots',
  );
  assert.equal(activeCity.buildDistrict(activePlan).error, '');
});

test('High-density transit cores transition through medium density to detached homes on quieter edges', async () => {
  const city = setupRailCity(true);
  // Add a second active subway corridor near the rail edge to establish a clear core-to-edge gradient.
  const sub = [];
  for (let x = 70; x <= 92; x++) sub.push(61 * N + x);
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, sub).error, '');
  assert.equal(city.build(TILE.SUBWAY_STATION, [61 * N + 75]).error, '');
  assert.equal(city.build(TILE.SUBWAY_STATION, [61 * N + 90]).error, '');

  const plan = await planDistrict(city, 4, 'balanced');
  assert.ok('actions' in plan);
  assert.equal(plan.error, undefined);

  const map = lotMap(plan);
  interface LotPoint {
    x: number;
    z: number;
    tool: number;
  }
  const denseLots: LotPoint[] = [];
  const mediumLots: LotPoint[] = [];
  const lowResLots: LotPoint[] = [];

  for (const [idx, tool] of map) {
    if (!isZone(tool)) continue;
    const x = idx % N;
    const z = Math.floor(idx / N);
    const tier = densityTier(tool);
    if (tier === 3) denseLots.push({ x, z, tool });
    else if (tier === 2) mediumLots.push({ x, z, tool });
    else if (tool === TILE.RES) lowResLots.push({ x, z, tool });
  }

  assert.ok(denseLots.length > 0, 'Expected high-density core near active rail and subway');
  assert.ok(mediumLots.length > 0, 'Expected medium-density transition lots');
  assert.ok(lowResLots.length > 0, 'Expected detached low-density homes on quieter edges');

  // Average distance from the rail/subway corridor (z=60) should increase from high -> medium -> detached.
  const avgDist = (list: LotPoint[]): number =>
    list.reduce((s, p) => s + Math.hypot(p.x - 80, p.z - 60), 0) / list.length;
  assert.ok(
    avgDist(lowResLots) > avgDist(denseLots),
    `Expected detached homes (${avgDist(lowResLots).toFixed(1)}) farther from transit core than dense lots (${avgDist(denseLots).toFixed(1)})`,
  );

  // Every high-density lot next to a low-density lot should be buffered or on a quiet outer edge.
  for (const d of denseLots) {
    for (const l of lowResLots) {
      assert.ok(
        Math.hypot(d.x - l.x, d.z - l.z) > 2.1,
        'High-density lots must transition through medium density rather than abutting detached homes',
      );
    }
  }
});

test('Demand and priority shift district composition between homes, mixed use, shops, and industry', async () => {
  const highHomeCity = new City(false);
  highHomeCity.money = 100000;
  highHomeCity.peak = 8000;
  highHomeCity.stats.demand = [92, 20, 15];

  const highJobCity = new City(false);
  highJobCity.money = 100000;
  highJobCity.peak = 8000;
  highJobCity.stats.demand = [25, 88, 82];

  const homePlan = await planDistrict(highHomeCity, 2, 'homes');
  const jobPlan = await planDistrict(highJobCity, 2, 'jobs');

  assert.ok('actions' in homePlan);
  assert.ok('actions' in jobPlan);
  assert.ok(homePlan.residents > jobPlan.residents);
  assert.ok(jobPlan.jobs > homePlan.jobs);
  assert.ok(
    countByCategory(homePlan, 'res') > countByCategory(jobPlan, 'res'),
    'High residential demand should allocate more residential lots',
  );
  assert.ok(
    countByCategory(jobPlan, 'com') + countByCategory(jobPlan, 'ind') >
      countByCategory(homePlan, 'com') + countByCategory(homePlan, 'ind'),
    'High commercial/industrial demand should allocate more workplace lots',
  );
});

test('Respects existing player lots, avoids industrial smog near homes, and does not downzone adjacent areas', async () => {
  const city = new City(false);
  city.money = 200000;
  city.peak = 20000;

  // Player road & existing DENSE_RES, PARK, and SCHOOL on the south side of the road.
  for (let x = 75; x <= 85; x++) assert.equal(city.build(TILE.ROAD, [60 * N + x]).error, '');
  assert.equal(city.build(TILE.POWER, [59 * N + 74]).error, '');
  assert.equal(city.build(TILE.POWER, [59 * N + 75]).error, '');
  assert.equal(city.build(TILE.WATER, [59 * N + 76]).error, '');
  const playerDense = [61 * N + 77, 61 * N + 78, 61 * N + 79];
  const playerPark = 61 * N + 81;
  assert.equal(city.build(TILE.DENSE_RES, playerDense).error, '');
  assert.equal(city.build(TILE.PARK, [playerPark]).error, '');

  const beforeTypes = city.type.slice();
  const layouts = districtLayouts(city, 2, 200);
  const market = layouts.find((l) => l.name === 'Market district') ?? layouts[0];
  assert.ok(market);

  const map = lotMap(market);
  // Existing player lots are never touched or overwritten.
  for (const idx of [...playerDense, playerPark]) {
    assert.ok(!map.has(idx), 'Plan must not overwrite existing player lot');
  }

  // Industry must stay separated from existing player residential & park lots.
  for (const [idx, tool] of map) {
    if (categoryOf(tool) === 'ind') {
      const x = idx % N;
      const z = Math.floor(idx / N);
      for (const pIdx of [...playerDense, playerPark]) {
        const px = pIdx % N;
        const pz = Math.floor(pIdx / N);
        assert.ok(
          Math.hypot(x - px, z - pz) >= 4,
          'New industrial lots must not sit immediately next to existing player homes or parks',
        );
      }
    }
    // New lots immediately adjacent to existing DENSE_RES (d <= 4.5) must not downzone to tier 1.
    if (isZone(tool)) {
      const x = idx % N;
      const z = Math.floor(idx / N);
      const nearDense = playerDense.some(
        (pIdx) => Math.hypot(x - (pIdx % N), z - Math.floor(pIdx / N)) <= 4.5,
      );
      if (nearDense) {
        assert.ok(
          densityTier(tool) >= 2,
          `Adjacent lot (${x},${z}) near DENSE_RES should be >= medium density, got ${tool}`,
        );
      }
    }
  }

  assert.equal(city.buildDistrict(market).error, '');
  for (let i = 0; i < beforeTypes.length; i++) {
    if (beforeTypes[i] !== 0) assert.equal(city.type[i], beforeTypes[i]);
  }
});

test('Retains parks and schools when feasible, and varies neighborhoods spatially across blocks', async () => {
  const city = new City(true);
  city.money = 120000;
  city.peak = 12000;
  city.stats.pop = 9000;
  city.stats.net = 500;
  city.stats.power = 24000;
  city.stats.water = 24000;

  const plan = await planDistrict(city, 4, 'balanced');
  assert.ok('actions' in plan);
  assert.equal(plan.error, undefined);
  assert.ok(countByTool(plan, TILE.PARK) >= 4, 'Expected parks retained across 4-block district');
  assert.equal(
    countByTool(plan, TILE.SCHOOL),
    4,
    'Expected 4-tile (2x2) school retained when pop >= 6500 & net > 150',
  );

  // Verify the 4 blocks are not identical stamps and include multiple density tiers.
  const distinctZoneTools = plan.actions.filter((a) => isZone(a.tool)).map((a) => a.tool);
  assert.ok(distinctZoneTools.length >= 3, 'Expected varied zone types across 4-block district');
  assert.ok(
    countByTier(plan, 1) > 0 && countByTier(plan, 2) > 0,
    'Expected spatial density mix including both low and medium density',
  );
  assert.equal(city.buildDistrict(plan).error, '');

  // A subsequent district elsewhere should also produce a distinct valid neighborhood.
  const next = await planDistrict(city, 2, 'balanced');
  assert.ok('actions' in next);
  assert.equal(next.error, undefined);
  assert.notDeepEqual(next.center, plan.center);
  assert.equal(city.buildDistrict(next).error, '');
});

test('Starter and empty city plans stay within budget, satisfy utilities, and replay under 15 strokes', async () => {
  for (const starter of [true, false]) {
    for (const blocks of [1, 2]) {
      const city = new City(starter);
      const plan = await planDistrict(city, blocks, 'balanced');
      assert.ok('actions' in plan);
      assert.equal(plan.error, undefined, `Failed for starter=${starter} blocks=${blocks}`);
      const strokes = countDistrictStrokes(plan);
      assert.ok(
        strokes < 15,
        `Expected < 15 strokes for starter=${starter} blocks=${blocks}, got ${strokes}`,
      );
      assert.equal(city.buildDistrict(plan).error, '');
      assert.ok(city.stats.power >= city.stats.pop);
      assert.ok(city.stats.water >= city.stats.pop);
    }
  }

  // Tight budget gracefully steps down to affordable low-density plan.
  const tight = new City(false);
  tight.money = 1000;
  const tightPlan = await planDistrict(tight, 1, 'balanced');
  assert.ok('actions' in tightPlan);
  assert.equal(tightPlan.error, undefined);
  assert.ok(tightPlan.cost <= 900);
  assert.equal(tight.buildDistrict(tightPlan).error, '');
});
