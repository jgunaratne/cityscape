import test from 'node:test';
import assert from 'node:assert/strict';
import { City, N, TILE, TOOLS } from '../src/shared/sim.ts';
import { siteTiles, wholeSite, shoreDirection } from '../src/shared/sites.ts';
import { densities } from '../src/shared/zoning.ts';
import { makeChunk } from '../src/render/models.ts';
import { footprint } from '../src/ui/map.ts';
const at = (x: number, z: number): number => x + N * z;
const plot = at(79, 63);

for (const t of [TILE.COAL, TILE.NUCLEAR])
  test(`${TOOLS[t].name} needs a complete 3×3 site and charges once`, () => {
    const c = new City(false),
      lots = siteTiles(plot, 3);
    c.money = 20000;
    assert.ok(c.quote(t, plot, 1).error);
    assert.ok(c.quote(t, plot, 2).error);
    c.build(TILE.PARK, lots[3]);
    assert.ok(c.build(t, plot).error);
    assert.equal(c.type[plot], 0);
    c.undo();
    const placed = c.build(t, plot);
    assert.deepEqual(placed.tiles, lots);
    assert.equal(c.money, 20000 - TOOLS[t].cost);
    assert.equal(c.stats.power, t === TILE.COAL ? 24000 : 100000);
    assert.equal(c.stats.expenses, t === TILE.COAL ? 120 : 350);
    const restored = City.load(c.save());
    assert.deepEqual(wholeSite(restored, lots[3]), lots);
    assert.deepEqual(restored.build(0, lots[3]).tiles, lots);
    assert.equal(restored.stats.power, 0);
    restored.undo();
    assert.equal(restored.stats.power, c.stats.power);
    assert.deepEqual(restored.site, c.site);
  });

test('Campuses are atomic even across chunk edges; shore facilities face the water', () => {
  const c = new City(false);
  c.money = 100000;
  c.peak = 25000;
  for (const kind of [8, 9, 25, 27, 28]) {
    const size = kind === 8 ? 2 : 3;
    const site = c.build(kind, plot, size);
    assert.equal(site.error, '');
    assert.equal(site.tiles.length, size * size);
    assert.ok(c.build(2, plot + N + 1).error);
    assert.ok(c.quote(8, at(159, 100), 2).error);
    const stored = City.load(c.save());
    assert.deepEqual(stored.stats, c.stats);
    const b = makeChunk(c, 72, 56, 0) as unknown as { data: Record<string, unknown> };
    assert.ok(b.data.box);
    c.build(0, plot + (size - 1) * N + (size - 1));
    assert.ok(site.tiles.every((i) => !c.type[i]));
  }
  for (const kind of [23, 26]) {
    const sz = kind === 23 ? 4 : 2;
    assert.ok(c.build(kind, plot, sz).error);
    const coast = kind === 23 ? at(72, 80) : at(72, 82);
    assert.equal(shoreDirection(coast, sz), 1);
    assert.equal(c.build(kind, coast, sz).error, '');
    assert.equal(kind === 23 ? c.stats.seaports : c.stats.beaches, 1);
    c.undo();
  }
});
test('All twelve densities provide distinct income sources after construction, including mixed use', () => {
  for (const uses of Object.values(densities)) {
    let previous = 0;
    for (const t of uses) {
      const c = new City(false);
      c.build(1, plot - N);
      c.build(6, plot - 3);
      c.build(7, plot + 3);
      assert.equal(c.build(t, plot).error, '');
      assert.equal(c.level[plot], 0);
      assert.equal(c.stats.income, 0);
      for (let m = 0; m < 4; m++) c.tick();
      const loaded = City.load(c.save());
      assert.equal(loaded.type[plot], t);
      assert.deepEqual(loaded.stats, c.stats);
      const capacity = c.stats.pop + c.stats.jobs;
      assert.ok(capacity > previous);
      previous = capacity;
      if (t >= 33) {
        assert.ok(c.stats.pop > 0 && c.stats.cJobs > 0);
        assert.equal(c.stats.iJobs, 0);
      }
    }
  }
});
test('Vacant zones accept road and rail directly, with undo restoring development', () => {
  const c = new City(false);
  c.money = 30000;
  for (const t of [1, 12, 13, 14, 15, 17]) {
    assert.equal(c.build(34, [plot, plot + 1]).error, '');
    const wait = c.buildMonths[plot];
    assert.equal(c.build(t, [plot, plot + 1]).tiles.length, 2);
    assert.equal(c.buildMonths[plot], 0);
    c.undo();
    assert.equal(c.type[plot], 34);
    assert.equal(c.buildMonths[plot], wait);
    c.undo();
  }
  const link = footprint(1, plot, plot + 8);
  c.build(1, link);
  c.build(16, [plot + 1, plot + 7]);
  for (const t of [13, 14, 1]) {
    assert.deepEqual(c.build(t, link).tiles, link);
    assert.equal(c.stats.activeStops, 2);
  }
});

test('Regional and international airports occupy 64 and 100 lots, with atomic demolition', () => {
  for (const size of [8, 10]) {
    const c = new City(false);
    const r = c.build(TILE.AIRPORT, plot, size);
    assert.equal(r.error, '');
    assert.equal(r.tiles.length, size ** 2);
    assert.equal(c.stats.airports, 1);
    const copy = City.load(c.save());
    const lastTile = r.tiles.at(-1);
    assert.ok(lastTile !== undefined);
    assert.deepEqual(wholeSite(copy, lastTile), r.tiles);
    copy.build(0, [lastTile]);
    assert.equal(copy.stats.airports, 0);
    assert.ok(r.tiles.every((i) => !copy.type[i]));
    copy.undo();
    assert.equal(copy.stats.airports, 1);
  }
});
