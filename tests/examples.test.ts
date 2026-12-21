import assert from 'node:assert/strict';
import test from 'node:test';
import { buildExample, EXAMPLE_IDS } from '../src/shared/examples.ts';
import { geographies } from '../src/shared/geography.ts';
import { makeChunk } from '../src/render/models.ts';
import { freewayLink } from '../src/render/transport/freeway.ts';
import { City, N, TILE, isRoadType, isZone } from '../src/shared/sim.ts';
import type { Terrain } from '../src/shared/world.ts';
import { validateSites } from '../src/shared/sites.ts';
import { densities, zoneGroup } from '../src/shared/zoning.ts';

function isConnectedWaterBridge(
  arr: ArrayLike<number>,
  terrain: Terrain,
  x: number,
  z: number,
  predicate: (val: number, idx: number) => boolean,
): boolean {
  const i = z * N + x;
  const ew = x > 0 && x < N - 1 && predicate(arr[i - 1], i - 1) && predicate(arr[i + 1], i + 1);
  const ns = z > 0 && z < N - 1 && predicate(arr[i - N], i - N) && predicate(arr[i + N], i + N);
  if (!ew && !ns) return false;
  const dx = ew ? 1 : 0;
  const dz = ew ? 0 : 1;
  let lx = x;
  let lz = z;
  while (lx >= 0 && lx < N && lz >= 0 && lz < N && terrain.water(lx, lz)) {
    const li = lz * N + lx;
    if (!predicate(arr[li], li)) return false;
    lx -= dx;
    lz -= dz;
  }
  if (lx < 0 || lx >= N || lz < 0 || lz >= N || terrain.rugged(lx, lz)) return false;
  if (!predicate(arr[lz * N + lx], lz * N + lx)) return false;
  let rx = x;
  let rz = z;
  while (rx >= 0 && rx < N && rz >= 0 && rz < N && terrain.water(rx, rz)) {
    const ri = rz * N + rx;
    if (!predicate(arr[ri], ri)) return false;
    rx += dx;
    rz += dz;
  }
  if (rx < 0 || rx >= N || rz < 0 || rz >= N || terrain.rugged(rx, rz)) return false;
  if (!predicate(arr[rz * N + rx], rz * N + rx)) return false;
  return true;
}

test('buildExample rejects unknown city ids', () => {
  assert.throws(() => buildExample('atlantis'), /Unknown example city/);
});

for (const id of EXAMPLE_IDS) {
  test(`example city "${id}" builds cleanly with valid sites, networks, services, and finances`, () => {
    const city = buildExample(id);
    const geo = geographies[id];

    assert.ok(city instanceof City);
    assert.equal(city.terrainId, id);
    assert.equal(city.name, geo.name);
    assert.deepEqual(city.center, geo.center);
    assert.equal(typeof city.terrain.bank, 'function');
    assert.equal(typeof city.terrain.water, 'function');
    assert.equal(typeof city.terrain.rugged, 'function');
    assert.equal(typeof city.terrain.elevation, 'function');

    // Site and save/load validation
    validateSites(city);
    const reloaded = City.load(city.save());
    assert.equal(reloaded.terrainId, id);
    assert.deepEqual(reloaded.stats, city.stats);

    // Terrain & placement validation across entire N x N grid
    const roadClasses = new Set<number>();
    let elevFreewayTiles = 0;
    let elevRampLinks = 0;
    for (let z = 0; z < N; z++) {
      for (let x = 0; x < N; x++) {
        const i = z * N + x;
        const t = city.type[i];
        const w = city.terrain.water(x, z);
        const r = city.terrain.rugged(x, z);

        if (r) {
          assert.equal(t, 0, `Rugged tile (${x},${z}) must have clear surface`);
          assert.equal(city.over[i], 0, `Rugged tile (${x},${z}) must have no elevated freeway`);
          assert.equal(city.viaduct[i], 0, `Rugged tile (${x},${z}) must have no elevated rail`);
          assert.equal(city.bus[i], 0, `Rugged tile (${x},${z}) must have no bus stop`);
          assert.notEqual(city.under[i], TILE.SUBWAY_STATION);
          assert.notEqual(city.under[i], TILE.PORTAL);
        }

        if (w) {
          assert.ok(
            t === 0 || isRoadType(t) || t === TILE.RAIL || t === TILE.SEAPORT || t === TILE.PIER,
            `Invalid surface tile ${t} on water at (${x},${z})`,
          );
          assert.equal(city.bus[i], 0, `Bus stop must not be on water at (${x},${z})`);
          assert.notEqual(city.under[i], TILE.SUBWAY_STATION);
          assert.notEqual(city.under[i], TILE.PORTAL);
          if (isRoadType(t)) {
            assert.ok(
              isConnectedWaterBridge(city.type, city.terrain, x, z, isRoadType),
              `Abrupt road over water at (${x},${z})`,
            );
          }
          if (t === TILE.RAIL) {
            assert.ok(
              isConnectedWaterBridge(
                city.type,
                city.terrain,
                x,
                z,
                (v, k) => v === TILE.RAIL || v === TILE.TRAIN_STATION || Boolean(city.crossing[k]),
              ),
              `Abrupt rail over water at (${x},${z})`,
            );
          }
        }

        if (isRoadType(t)) roadClasses.add(t);
        if (city.over[i] === TILE.ELEVATED_FREEWAY) {
          elevFreewayTiles++;
          if (freewayLink(city, i)) elevRampLinks++;
        }
      }
    }

    assert.ok(roadClasses.has(TILE.ROAD));
    assert.ok(roadClasses.has(TILE.ONE_WAY));
    assert.ok(roadClasses.has(TILE.AVENUE));
    assert.ok(roadClasses.has(TILE.FREEWAY));
    assert.ok(elevFreewayTiles > 0);
    assert.equal(elevRampLinks, 2);
    assert.equal(city._cachedCounts.badOneWay, 0);

    // Substantial population, jobs, utilities, services, and finances
    const s = city.stats;
    const c = s.conditions;
    assert.ok(s.pop >= 50_000 && s.pop <= 550_000, `Unexpected population ${s.pop}`);
    assert.ok(s.cJobs > 0 && s.iJobs > 0);
    assert.ok(s.nuclearPlants >= 1);
    assert.ok(s.waterTowers >= 1);
    assert.ok(s.power >= s.pop * 1.15);
    assert.ok(s.water >= s.pop * 1.15);
    assert.ok(s.seaports >= 1);
    assert.ok(s.shippingYards >= 1);
    assert.ok(s.beaches >= 1);
    assert.ok(s.airports >= 1);
    assert.ok(s.parks > 0);
    assert.ok(s.civicCount >= 5);
    assert.ok(s.bridges > 0);

    assert.ok(s.busStops >= 4);
    assert.ok(s.trainStations >= 2);
    assert.ok(s.subwayStations >= 2);
    assert.equal(s.activeStops, s.busStops + s.trainStations + s.subwayStations);
    assert.ok(s.riders > 0);
    assert.ok(s.railCommuters > 0);

    assert.equal(c.unserved, 0);
    assert.ok(c.education > 25);
    assert.ok(c.health > 25);
    assert.ok(c.safety > 20);
    assert.ok(s.happy >= 75);
    assert.ok(s.net > 0);
    assert.ok(city.money >= 20_000);

    // Density gradient: high near center -> medium -> low on outer edges
    assert.ok(c.mix[0] > 0 && c.mix[1] > 0 && c.mix[2] > 0);
    const dists: [number[], number[], number[]] = [[], [], []];
    const [cx, cz] = city.center!;
    for (let i = 0; i < N * N; i++) {
      const t = city.type[i];
      if (!isZone(t)) continue;
      const tier = densities[zoneGroup(t)].indexOf(t);
      dists[tier].push(Math.hypot((i % N) - cx, Math.floor(i / N) - cz));
    }
    const mean = (arr: number[]): number => arr.reduce((a, b) => a + b, 0) / arr.length;
    assert.ok(
      mean(dists[2]) < mean(dists[1]),
      'High density should be closer to center than medium',
    );
    assert.ok(
      mean(dists[1]) < mean(dists[0]),
      'Medium density should be closer to center than low',
    );

    // Deterministic build
    const second = buildExample(id);
    assert.deepEqual(second.stats, s);

    // Multi-month tick stability and 3D chunk rendering
    const chX = Math.floor(cx / 16) * 16;
    const chZ = Math.floor(cz / 16) * 16;
    const chunk = makeChunk(city, chX, chZ, 0) as { data: Record<string, unknown> };
    assert.ok(chunk.data.box);

    for (let m = 0; m < 3; m++) city.tick();
    assert.ok(city.stats.pop >= s.pop);
    assert.ok(city.stats.net > 0);
  });
}
