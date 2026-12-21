import test from 'node:test';
import assert from 'node:assert/strict';
import catalog from '../src/shared/atlas.json' with { type: 'json' };
import { City, TILE, N } from '../src/shared/sim.ts';
import { Regions, atlasKey } from '../src/shared/regions.ts';
import type { StorageLike } from '../src/shared/regions.ts';
import { centerPlan, applyCenterPlan } from '../src/shared/centerPlan.ts';
import { urbanCore, preferredTier } from '../src/shared/urbanCore.ts';
import { densityTier } from '../server/ai/neighborhood.ts';
import { terrainFor } from '../src/shared/world.ts';
import { planDistrict } from '../server/ai/district.ts';

const catalogById: Record<string, unknown> = catalog;
const build = (id: string): City => City.load(JSON.stringify(catalogById[id]));
function setup(home = new City()): Regions {
  const data = new Map<string, string>();
  const storage: StorageLike = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => {
      data.set(k, v);
    },
    removeItem: (k: string) => {
      data.delete(k);
    },
  };
  return new Regions(storage, home, build);
}

test('Different worlds can be simulated and saved independently of the displayed landscape', async () => {
  const ny = build('nyc'),
    la = build('la');
  const i = Array.from(ny.type.keys()).find(
    (i) =>
      !ny.type[i] &&
      !la.type[i] &&
      ny.terrain.water(i % N, Math.floor(i / N)) &&
      ny.terrain.bank(i % N, Math.floor(i / N)) < -1 &&
      !la.terrain.water(i % N, Math.floor(i / N)) &&
      !la.terrain.rugged(i % N, Math.floor(i / N)),
  );
  assert.ok(i !== undefined && Number.isInteger(i));
  for (const id of ['la', 'nyc', 'sea', 'sf']) {
    assert.equal(terrainFor(id).id, id);
    assert.match(ny.quote(TILE.RES, [i]).error, /water/);
    assert.equal(la.quote(TILE.RES, [i]).error, '');
    assert.equal(City.load(ny.save()).terrainId, 'nyc');
  }
  const plans = await Promise.all([ny, la].map((c) => planDistrict(c, 1, 'balanced')));
  plans.forEach((plan, j) => {
    assert.ok('actions' in plan);
    assert.equal(plan.error, undefined);
    assert.equal([ny, la][j].buildDistrict(plan).error, '');
  });
  const old = JSON.parse(new City().save());
  delete old.terrainId;
  delete old.center;
  delete old.neighbors;
  assert.equal(City.load(JSON.stringify(old)).terrainId, 'azure');
  assert.throws(() => City.load(JSON.stringify({ ...old, terrainId: 'unknown' })), /terrain/);
});

test('Travel preserves edits and only the city buying a route pays its construction fee', () => {
  const home = new City();
  home.name = 'West home';
  const atlas = setup(home);
  assert.throws(() => atlas.link('nyc', 'rail'), /stations/);
  const prior = home.money;
  const linked = atlas.link('nyc', 'road');
  assert.equal(linked.money, prior - 1200);
  assert.equal(home.money, prior);
  assert.ok(linked.stats.regional.freight > 0 && linked.stats.regional.inbound > 0);
  const ny = atlas.visit('nyc');
  assert.equal(ny.money, catalog.nyc.money);
  assert.equal(ny.stats.regional.outbound, linked.stats.regional.inbound);
  const rail = atlas.link('sf', 'rail');
  assert.ok(rail.stats.regional.rail > 0);
  assert.equal(rail.money, ny.money - 2800);
  const sf = atlas.visit('sf');
  assert.equal(sf.stats.regional.rail, rail.stats.regional.rail);
  sf.name = 'Renamed Bay';
  sf.tick();
  const priorBay = sf.money;
  const reloaded = new Regions(atlas.storage, sf, build);
  const first = reloaded.visit('home');
  assert.equal(first.name, home.name);
  assert.equal(first.money, prior - 1200);
  assert.equal(first.month, 0);
  const bay = reloaded.visit('sf');
  assert.equal(bay.name, 'Renamed Bay');
  assert.equal(bay.money, priorBay);
  const disconnected = reloaded.link('nyc', 'rail');
  assert.equal(disconnected.stats.regional.links.length, 0);
  assert.equal(reloaded.visit('nyc').stats.regional.rail, 0);
});

test('New regions and player-founded cities retain their own saves, names, links and budgets', () => {
  const atlas = setup();
  atlas.link('sea', 'road');
  const next = atlas.addRegion('Delta');
  assert.equal(next.stats.pop, 0);
  assert.equal(next.stats.regional.links.length, 0);
  const second = atlas.addCity('Pier Point', 'sf');
  assert.equal(second.terrainId, 'sf');
  assert.equal(second.stats.pop, 0);
  assert.throws(() => atlas.link('nyc', 'road'), /road/);
  assert.throws(() => atlas.addCity('Pier Point', 'azure'), /unique/);
  assert.equal(atlas.changeRegion(0).stats.regional.links.length, 1);
  atlas.changeRegion(1);
  assert.equal(atlas.visit('north').name, 'Pier Point');
});

test('Out of storage and insufficient funds leave the current city untouched', () => {
  const city = new City();
  const atlas = setup(city);
  const save = city.save();
  atlas.storage.setItem = () => {
    throw new Error('No storage');
  };
  assert.throws(() => atlas.link('sea', 'road'), /storage/);
  assert.equal(city.save(), save);
  assert.equal(atlas.region.links.length, 0);
  city.money = 5;
  assert.throws(() => atlas.link('sea', 'road'), /funds/);
  assert.equal(atlas.storage.getItem(atlasKey), null);
});

test('Density bands follow the city, not the map midpoint, with a preview and single undo', () => {
  const c = new City(false);
  c.money = 1000000;
  const lots = [];
  for (let z = 62; z <= 75; z++)
    for (let x = 35; x <= 66; x++) {
      const i = z * N + x;
      if (c.terrain.water(x, z) || c.terrain.rugged(x, z)) continue;
      lots.push(i);
      c.type[i] = TILE.MED_RES;
      c.level[i] = 2;
    }
  c.refresh();
  const core = urbanCore(c);
  assert.ok(core.x < 60 && core.x > 42);
  const before = c.save(),
    p = centerPlan(c);
  assert.ok(p.up > 0 && p.down > 0);
  assert.equal(c.save(), before);
  assert.equal(applyCenterPlan(c, p), '');
  for (const i of lots)
    assert.equal(densityTier(c.type[i]), preferredTier(core, i % N, Math.floor(i / N)));
  assert.ok(c.undo());
  const restored = City.load(before);
  assert.deepEqual(c.type, restored.type);
  assert.deepEqual(c.level, restored.level);
  assert.equal(c.money, restored.money);
  const onlyUp = centerPlan(c, true);
  assert.equal(onlyUp.down, 0);
  c.money = 5;
  assert.match(applyCenterPlan(c, onlyUp), /funds/);
});

test('Every built city steps from high downtown density through mid-rise blocks to low outskirts', () => {
  for (const city of [new City(), ...Object.keys(catalog).map(build)]) {
    const { x, z } = urbanCore(city);
    const zones: Array<{ tier: number; d: number }> = [];
    city.type.forEach((t, i) => {
      const tier = densityTier(t);
      if (tier) zones.push({ tier, d: Math.hypot((i % N) - x, Math.floor(i / N) - z) });
    });
    zones.sort((a, b) => a.d - b.d);
    const average = (a: number, b: number): number => {
      const band = zones.slice(Math.floor(a * zones.length), Math.floor(b * zones.length));
      return band.reduce((sum, t) => sum + t.tier, 0) / band.length;
    };
    const center = average(0, 0.03),
      middle = average(0.1, 0.45),
      outer = average(0.8, 1);
    assert.ok(center > middle && middle > outer, `${city.name}: ${center},${middle},${outer}`);
    assert.ok(outer < 1.6 && center > 2, city.name);
  }
});
