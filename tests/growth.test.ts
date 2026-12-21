import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TILE, N } from '../src/shared/sim.ts';
const center = 70 * N + 80;

test('All five zone types start vacant, earn nothing and open in waves after save and reload', () => {
  const c = new City(false);
  c.peak = 100000;
  c.build(
    TILE.ROAD,
    Array.from({ length: 10 }, (_, i) => center + i),
  );
  c.build(TILE.WATER, [center - N]);
  c.build(TILE.POWER, [center + 1 - N]);
  const ids = [TILE.RES, TILE.COM, TILE.IND, TILE.DENSE_RES, TILE.DENSE_COM].flatMap((t, j) => {
    const lots = [center + N + 2 * j, center + N + 2 * j + 1];
    assert.equal(c.build(t, lots).error, '');
    return lots;
  });
  assert.equal(c.stats.income, 0);
  assert.equal(c.stats.pop, 0);
  assert.equal(c.stats.jobs, 0);
  assert.ok(ids.every((i) => c.level[i] === 0));
  c.tick();
  assert.ok(ids.every((i) => c.level[i] === 0));
  assert.ok(ids.some((i) => c.buildMonths[i] === 1));
  const copy = City.load(c.save());
  assert.deepEqual(copy.buildMonths, c.buildMonths);
  copy.tick();
  assert.ok(ids.some((i) => copy.level[i] === 0) && ids.some((i) => copy.level[i] === 1));
  copy.tick();
  copy.tick();
  assert.ok(ids.every((i) => copy.level[i] > 0));
  assert.ok(copy.stats.pop > 0 && copy.stats.jobs > 0 && copy.stats.income > 0);
});

test('Development waits for a road, power and water; bulldoze/undo keeps progress', () => {
  const c = new City(false);
  c.build(TILE.RES, [center]);
  for (let i = 0; i < 8; i++) c.tick();
  assert.equal(c.level[center], 0);
  assert.match(c.zoneStatus(center), /road/);
  c.build(TILE.ROAD, [center - 1]);
  c.tick();
  assert.match(c.zoneStatus(center), /power/);
  c.build(TILE.POWER, [center + 2]);
  c.tick();
  assert.match(c.zoneStatus(center), /water/);
  c.build(TILE.WATER, [center + 3]);
  c.tick();
  const wait = c.buildMonths[center];
  c.build(TILE.CLEAR, [center]);
  assert.equal(c.buildMonths[center], 0);
  c.undo();
  assert.equal(c.buildMonths[center], wait);
  for (let i = 0; i < wait; i++) c.tick();
  assert.equal(c.level[center], 1);
});

test('Coal and nuclear generation affects capacity, upkeep, local smog and saves', () => {
  const c = new City(false);
  c.money = 10000;
  c.build(TILE.ROAD, [center - 1]);
  c.build(TILE.WATER, [center - 2]);
  c.build(TILE.NUCLEAR, [center + 4]);
  assert.equal(c.stats.power, 100000);
  assert.equal(c.stats.nuclearPlants, 1);
  c.build(TILE.RES, [center]);
  for (let m = 0; m < 4; m++) c.tick();
  const old = c.stats;
  assert.equal(c.build(TILE.COAL, [center + 1]).error, '');
  assert.equal(c.stats.coalPlants, 1);
  assert.equal(c.stats.power, 124000);
  assert.equal(c.stats.expenses - old.expenses, 120);
  assert.ok(c.stats.happy < old.happy);
  assert.equal(City.load(c.save()).stats.power, 124000);
  c.undo();
  assert.equal(c.stats.power, 100000);
  assert.equal(c.stats.happy, old.happy);
});

for (const roadFirst of [true, false])
  test(`Road/rail cross automatically, road first: ${roadFirst}`, () => {
    const c = new City(false);
    const road = Array.from({ length: 9 }, (_, k) => center + k - 4);
    const rail = Array.from({ length: 9 }, (_, k) => center + (k - 4) * N);
    const pairs: [number, number[]][] = roadFirst
      ? [
          [1, road],
          [17, rail],
        ]
      : [
          [17, rail],
          [1, road],
        ];
    for (const [t, tiles] of pairs) {
      const q = c.quote(t, tiles);
      assert.equal(q.tiles.length, 9);
      assert.equal(c.build(t, tiles).cost, q.cost);
    }
    assert.equal(c.type[center], TILE.ROAD);
    assert.equal(c.crossing[center], 2);
    assert.equal(c.stats.overpasses, 1);
    assert.equal(c.stats.roads, 9);
    c.build(TILE.BUS_STOP, [road[0], road[8]]);
    c.build(TILE.TRAIN_STATION, [rail[0], rail[8]]);
    const copy = City.load(c.save());
    assert.equal(copy.stats.activeStops, 4);
    assert.equal(copy.crossing[center], 2);
    copy.build(TILE.CLEAR, [center]);
    assert.equal(copy.crossing[center], 0);
    assert.equal(copy.type[center], TILE.RAIL);
    assert.equal(copy.stats.activeStops, 2);
    copy.undo();
    assert.equal(copy.stats.activeStops, 4);
  });

test('Mature low residential lots remain single-family, not apartment buildings', async () => {
  const { makeChunk } = await import('../src/render/models.ts');
  const { generateCandidates } = await import('../server/ai/planner.ts');
  const c = new City(false);
  c.money = 100000;
  c.peak = 500000;
  const homes: number[] = [];
  for (let z = 64; z < 72; z++) for (let x = 80; x < 88; x++) homes.push(z * N + x);
  c.build(TILE.RES, homes);
  c.build(TILE.ROAD, [center]);
  for (let lv = 1; lv <= 5; lv++) {
    for (const i of homes) c.level[i] = lv;
    c.refresh();
    assert.ok(c.stats.pop <= 6 * homes.length);
    for (const lod of [0, 1, 2]) {
      const { data } = makeChunk(c, 80, 64, lod) as unknown as {
        data: Record<string, { m: Float32Array; c: Float32Array } | undefined>;
      };
      assert.equal(data.roundGlass, undefined);
      assert.equal(data.roundHouse, undefined);
      for (const entry of Object.values(data)) {
        if (!entry) continue;
        const { m } = entry;
        for (let k = 0; k < m.length; k += 16) {
          const top = m[k + 13] + Math.abs(m[k + 5]) * 0.5;
          assert.ok(top < 1, `Unexpected high-rise on single-family lot at level ${lv}`);
        }
      }
    }
  }
  const plans = generateCandidates(c, { maxCandidates: 20 }).candidates;
  assert.ok(
    !plans.some(
      (a) => a.tool === TILE.DENSE_RES && a.indices.some((i: number) => homes.includes(i)),
    ),
  );
});
