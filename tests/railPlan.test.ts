import test from 'node:test';
import assert from 'node:assert/strict';
import { performance } from 'node:perf_hooks';
import { City, N, TILE, isZone } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water, rugged } = terrainFor();
import { railPlan, railPlans, commitRailStroke } from '../server/ai/railPlan.ts';
import { buildMegacity } from './benchmark.ts';

function snapshotZones(city: City): Array<[number, number, number]> {
  const zones: Array<[number, number, number]> = [];
  for (let i = 0; i < city.type.length; i++) {
    if (isZone(city.type[i])) {
      zones.push([i, city.type[i], city.level[i]]);
    }
  }
  return zones;
}

function assertZonesPreserved(city: City, beforeZones: Array<[number, number, number]>): void {
  for (const [idx, t, lv] of beforeZones) {
    assert.equal(city.type[idx], t, `Zone at ${idx} must not be bulldozed or replaced`);
    assert.equal(city.level[idx], lv, `Zone level at ${idx} must stay intact`);
  }
}

function assertNoOccupiedWaterBridges(city: City): void {
  for (let i = 0; i < city.type.length; i++) {
    const x = i % N;
    const z = (i / N) | 0;
    if (!water(x, z)) continue;
    if (city.viaduct[i]) {
      assert.equal(city.type[i], 0, `Elevated rail bridge at ${i} must not cross occupied water`);
      assert.equal(city.over[i], 0);
      assert.equal(city.bus[i], 0);
    }
    if (city.type[i] === TILE.RAIL || city.type[i] === TILE.TRAIN_STATION) {
      assert.equal(city.over[i], 0, `Surface rail bridge at ${i} must not cross occupied water`);
      assert.equal(city.crossing[i], 0);
    }
  }
}

test('Starter city with $4500 treasury avoids early drain and returns null', () => {
  for (const reserve of [0, 150, 400]) {
    const starter = new City(true);
    const before = starter.save();
    assert.equal(railPlan(starter, reserve), null);
    assert.deepEqual(railPlans(starter, reserve), []);
    assert.equal(starter.save(), before);
  }
});

test('Rich starter gets a worthwhile elevated rail plan, preserves zones, and avoids overbuilding', () => {
  const city = new City(true);
  city.name = 'SECRET_USER_CITY_NAME';
  city.money = 25000;
  const reserve = 400;
  const beforeZones = snapshotZones(city);
  const startMoney = city.money;

  const plans = railPlans(city, reserve);
  assert.ok(
    plans.length >= 2,
    `Expected >=2 distinct options on rich starter, got ${plans.length}`,
  );
  for (const p of plans) {
    assert.equal(typeof p.name, 'string');
    assert.equal(typeof p.reason, 'string');
    assert.ok(p.cost > 0);
    assert.ok(p.activeStopsGain >= 2);
    assert.ok(p.ridersGain > 0);
    assert.ok(!JSON.stringify(p).includes('SECRET_USER_CITY_NAME'));
    for (const s of p.strokes) {
      assert.ok(s.indices.length >= 1 && s.indices.length <= 121);
    }
  }

  const plan = railPlan(city, reserve);
  assert.ok(plan);
  assert.equal(plan.mode, 'elevated', 'Rich starter with open roads should prefer elevated rail');

  const undoBefore = city._undoStack.length;
  for (const stroke of plan.strokes) {
    const q = city.quote(stroke.tool, stroke.indices);
    assert.equal(q.error, '');
    assert.equal(q.cleared.length, 0);
    assert.equal(commitRailStroke(city, stroke, reserve), true);
  }

  assert.equal(city._undoStack.length, undoBefore + plan.strokes.length);
  assert.equal(startMoney - city.money, plan.cost);
  assert.ok(city.money >= reserve);
  assert.ok(city.stats.activeStops >= 2);
  assert.ok(city.stats.riders > 500);
  assert.ok(city.stats.railCommuters > 0);
  assert.ok(city.stats.net > 0);
  assertZonesPreserved(city, beforeZones);
  assertNoOccupiedWaterBridges(city);

  // Subsequent passes may cover remaining unserved areas, then stop without overbuilding.
  let extraTurns = 0;
  while (extraTurns < 4) {
    const next = railPlan(city, reserve);
    if (!next) break;
    extraTurns++;
    for (const stroke of next.strokes) {
      assert.equal(commitRailStroke(city, stroke, reserve), true);
    }
    assertZonesPreserved(city, beforeZones);
  }
  assert.equal(railPlan(city, reserve), null, 'Covered starter must stop instead of overbuilding');
});

test('Synthetic busy large city (megacity) finds ranked rail/subway extensions rapidly', () => {
  const mega = buildMegacity();
  const reserve = 1200;
  const startActive = mega.stats.activeStops;
  const startRiders = mega.stats.riders;
  const beforeZones = snapshotZones(mega);

  const t0 = performance.now();
  const plans = railPlans(mega, reserve);
  const elapsedMs = performance.now() - t0;

  assert.ok(
    elapsedMs < 1500,
    `Expected sparse fast planning (<1500ms), took ${elapsedMs.toFixed(1)}ms`,
  );
  assert.ok(
    plans.length >= 2,
    `Expected multiple distinct transit options on megacity, got ${plans.length}`,
  );

  const chosen = railPlan(mega, reserve);
  assert.ok(chosen);
  assert.ok(chosen.activeStopsGain >= 2);
  assert.ok(chosen.ridersGain >= 5000);

  const startMoney = mega.money;
  for (const stroke of chosen.strokes) {
    assert.ok(stroke.indices.length <= 121);
    assert.equal(commitRailStroke(mega, stroke, reserve), true);
  }

  assert.equal(startMoney - mega.money, chosen.cost);
  assert.ok(mega.stats.activeStops >= startActive + 2);
  assert.ok(mega.stats.riders > startRiders);
  assert.ok(chosen.railCommutersGain > 0);
  assertZonesPreserved(mega, beforeZones);
});

test('Uses subway under dense development when surface and elevated corridors are blocked', () => {
  const city = new City(false);
  city.money = 50000;
  city.peak = 60000;
  const idx = (x: number, z: number): number => z * N + x;

  // Build dense residential block on the west and dense commercial block on the east,
  // separated by a continuous elevated freeway barrier and dense zones with no road corridor.
  for (let z = 62; z <= 70; z++) {
    for (let x = 62; x <= 68; x++) {
      city.type[idx(x, z)] = z === 66 ? TILE.ROAD : TILE.DENSE_RES;
      city.level[idx(x, z)] = z === 66 ? 1 : 4;
    }
    for (let x = 80; x <= 86; x++) {
      city.type[idx(x, z)] = z === 66 ? TILE.ROAD : TILE.DENSE_COM;
      city.level[idx(x, z)] = z === 66 ? 1 : 4;
    }
  }
  // North-south elevated freeway wall + dense zones between x=69..79 blocking surface & elevated rail
  for (let z = 50; z <= 82; z++) {
    for (let x = 69; x <= 79; x++) {
      if (x === 74) {
        city.type[idx(x, z)] = TILE.ROAD;
        city.level[idx(x, z)] = 1;
        city.over[idx(x, z)] = TILE.ELEVATED_FREEWAY;
      } else {
        city.type[idx(x, z)] = TILE.DENSE_COM;
        city.level[idx(x, z)] = 3;
      }
    }
  }
  // Utilities
  city.type[idx(58, 62)] = TILE.NUCLEAR;
  city.level[idx(58, 62)] = 1;
  for (let k = 0; k < 6; k++) {
    city.type[idx(58, 68 + k)] = TILE.WATER;
    city.level[idx(58, 68 + k)] = 1;
  }
  city.refresh();
  const beforeZones = snapshotZones(city);

  const plan = railPlan(city, 500);
  assert.ok(plan, 'Should plan a subway when surface/elevated corridors are blocked by dense dev');
  assert.equal(plan.mode, 'subway');

  for (const stroke of plan.strokes) {
    assert.equal(commitRailStroke(city, stroke, 500), true);
  }

  assert.ok(city.stats.activeStops >= 2);
  assert.ok(city.stats.subwayStations >= 2);
  assert.ok(city.stats.riders > 0);
  assertZonesPreserved(city, beforeZones);
});

test('Reconnects existing unpaired stations into active service without standalone orphans', () => {
  const city = new City(false);
  city.money = 12000;
  const idx = (x: number, z: number): number => z * N + x;

  // Two small neighborhoods with one unpaired train station each
  assert.equal(city.build(TILE.ROAD, [idx(70, 70), idx(71, 70), idx(72, 70)]).error, '');
  assert.equal(city.build(TILE.RES, [idx(70, 71), idx(71, 71), idx(72, 71)]).error, '');
  assert.equal(city.build(TILE.ROAD, [idx(84, 70), idx(85, 70), idx(86, 70)]).error, '');
  assert.equal(city.build(TILE.COM, [idx(84, 71), idx(85, 71), idx(86, 71)]).error, '');
  assert.equal(city.build(TILE.POWER, [idx(68, 70)]).error, '');
  assert.equal(city.build(TILE.WATER, [idx(68, 71)]).error, '');
  for (let i = 0; i < 4; i++) city.tick();

  assert.equal(city.build(TILE.TRAIN_STATION, [idx(71, 69), idx(85, 69)]).error, '');
  assert.equal(city.stats.trainStations, 2);
  assert.equal(city.stats.activeStops, 0);
  assert.equal(city.stats.riders, 0);

  const plan = railPlan(city, 400);
  assert.ok(plan);
  assert.equal(plan.kind, 'reconnect');
  assert.equal(plan.activeStopsGain, 2);

  for (const stroke of plan.strokes) {
    assert.equal(commitRailStroke(city, stroke, 400), true);
  }

  assert.equal(city.stats.activeStops, 2);
  assert.ok(city.stats.riders > 0);
});

test('commitRailStroke enforces zone protection, water-bridge safety, reserve, highlight cap, and single undo', () => {
  const city = new City(true);
  city.money = 20000;

  // 1. Reject vacant zone replacement even though city.quote would allow RAIL/ELEVATED_RAIL
  const vacantIdx = 65 * N + 65;
  assert.equal(city.build(TILE.ROAD, [65 * N + 64]).error, '');
  assert.equal(city.build(TILE.RES, [vacantIdx]).error, '');
  assert.equal(city.level[vacantIdx], 0);
  const undoBefore = city._undoStack.length;
  assert.equal(commitRailStroke(city, { tool: TILE.RAIL, indices: [vacantIdx] }, 0), false);
  assert.equal(
    commitRailStroke(city, { tool: TILE.ELEVATED_RAIL, indices: [vacantIdx] }, 0),
    false,
  );
  assert.equal(city.type[vacantIdx], TILE.RES);
  assert.equal(city._undoStack.length, undoBefore);

  // 2. Reject bridges across occupied water (existing road bridge)
  let waterRoadIdx = -1;
  for (let i = 0; i < city.type.length; i++) {
    if (water(i % N, (i / N) | 0) && city.type[i] === TILE.ROAD) {
      waterRoadIdx = i;
      break;
    }
  }
  assert.ok(waterRoadIdx >= 0);
  assert.equal(
    commitRailStroke(city, { tool: TILE.ELEVATED_RAIL, indices: [waterRoadIdx] }, 0),
    false,
  );
  assert.equal(city.viaduct[waterRoadIdx], 0);

  // 3. Reject strokes > 121 tiles
  const overLimit = Array.from({ length: 122 }, (_, k) => 20 * N + 10 + k);
  assert.equal(commitRailStroke(city, { tool: TILE.SUBWAY_TUNNEL, indices: overLimit }, 0), false);

  // 4. Reject concurrent reserve breach & disconnected station placement
  const plan = railPlan(city, 400);
  assert.ok(plan);
  assert.equal(commitRailStroke(city, plan.strokes[0], city.money - 10), false);
  const stationStroke = plan.strokes.find((s) => s.role === 'station');
  if (stationStroke) {
    // Trying to place the station stroke before the track stroke must fail
    assert.equal(commitRailStroke(city, stationStroke, 400), false);
  }

  // 5. Valid stroke pushes exactly one undo entry and restores cleanly on undo()
  const beforeCommit = JSON.parse(city.save());
  assert.equal(commitRailStroke(city, plan.strokes[0], 400), true);
  assert.equal(city._undoStack.length, undoBefore + 1);
  assert.equal(city.undo(), true);
  const afterUndo = JSON.parse(city.save());
  assert.equal(afterUndo.money, beforeCommit.money);
  assert.deepEqual(afterUndo.rle, beforeCommit.rle);
  assert.deepEqual(afterUndo.viaduct, beforeCommit.viaduct);
  assert.deepEqual(afterUndo.under, beforeCommit.under);
  assert.deepEqual(afterUndo.crossing, beforeCommit.crossing);
});

test('Handles invalid, empty, rugged-only, and over-reserved cities gracefully', () => {
  assert.equal(railPlan(null, 0), null);
  assert.deepEqual(railPlans(null, 0), []);

  const empty = new City(false);
  assert.equal(railPlan(empty, 0), null);

  const rich = new City(true);
  rich.money = 10000;
  assert.equal(railPlan(rich, 9900), null);

  // Confirm rugged tile cannot receive stations via commitRailStroke
  for (let i = 0; i < N * N; i++) {
    if (rugged(i % N, (i / N) | 0)) {
      assert.equal(commitRailStroke(rich, { tool: TILE.TRAIN_STATION, indices: [i] }, 0), false);
      assert.equal(commitRailStroke(rich, { tool: TILE.SUBWAY_STATION, indices: [i] }, 0), false);
      break;
    }
  }
});
