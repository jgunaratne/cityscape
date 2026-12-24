import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TOOLS, TILE, N } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water, rugged } = terrainFor();
import { footprint } from '../src/ui/map.ts';
import type * as T from 'three';
import { axis, infrastructure } from '../src/render/transport/transport.ts';
import type { TrainRecipeBuilder } from '../src/render/transport/transport.ts';
import { Recipe, makeChunk } from '../src/render/models.ts';

interface RecordedBox {
  x: number;
  y: number;
  z: number;
  w: number;
  h: number;
  d: number;
  color: number | string;
}

interface RecordedRod {
  a: T.Vector3;
  b: T.Vector3;
  diameter: number;
  color: number | string;
}

interface TestRecipe extends Recipe {
  data: Record<string, { m: Float32Array; c: Float32Array }>;
  trains: [number, number, number][];
}

function idxAt(x: number, z: number): number {
  return z * N + x;
}

function findCrossing(axisDir: 'ns' | 'ew', margin = 0) {
  for (let fixed = 60; fixed < N - 12; fixed++) {
    let start = -1;
    let waterStart = -1;
    let waterEnd = -1;
    for (let p = 10; p < N - 10; p++) {
      const x = axisDir === 'ns' ? fixed : p;
      const z = axisDir === 'ns' ? p : fixed;
      if (water(x, z)) {
        if (start !== -1 && waterStart === -1) waterStart = p;
        if (waterStart !== -1) waterEnd = p;
      } else if (!rugged(x, z)) {
        if (waterStart !== -1 && p - waterEnd === 1 && p + 3 < N - 10) {
          const endOk = [p, p + 1, p + 2].every((q) => {
            for (let dm = -margin; dm <= 0; dm++) {
              const cx = axisDir === 'ns' ? fixed + dm : q;
              const cz = axisDir === 'ns' ? q : fixed + dm;
              if (water(cx, cz) || rugged(cx, cz)) return false;
            }
            return true;
          });
          const startOk = [start, start + 1, start + 2].every((q) => {
            for (let dm = -margin; dm <= 0; dm++) {
              const cx = axisDir === 'ns' ? fixed + dm : q;
              const cz = axisDir === 'ns' ? q : fixed + dm;
              if (water(cx, cz) || rugged(cx, cz)) return false;
            }
            return true;
          });
          if (endOk && startOk && waterStart - start >= 3) {
            return { fixed, start, waterStart, waterEnd, end: p + 2 };
          }
        }
        if (waterStart === -1) {
          if (start === -1) start = p;
        } else {
          start = p;
          waterStart = -1;
          waterEnd = -1;
        }
      } else {
        start = -1;
        waterStart = -1;
        waterEnd = -1;
      }
    }
  }
  throw new Error(`No ${axisDir} crossing found`);
}

function recordInfrastructure(
  city: City,
  x: number,
  z: number,
  lod: number,
): { boxes: RecordedBox[]; rods: RecordedRod[]; trains: [number, number, number][] } {
  const boxes: RecordedBox[] = [];
  const rods: RecordedRod[] = [];
  const trains: [number, number, number][] = [];
  const b: TrainRecipeBuilder = {
    trains,
    box(bx, by, bz, w, h, d, color) {
      boxes.push({ x: bx, y: by, z: bz, w, h, d, color });
    },
    add(shape, bx, by, bz, w, h, d, color) {
      if (shape === 'box') boxes.push({ x: bx, y: by, z: bz, w, h, d, color });
    },
    rod(a, p, diameter, color) {
      rods.push({ a, b: p, diameter, color });
    },
  };
  infrastructure(b, city, x, z, idxAt(x, z), city.type[idxAt(x, z)], lod);
  return { boxes, rods, trains };
}

test('TOOLS[TILE.RAIL] retains $20 base cost and documents $40 auto-bridge', () => {
  const railTool = TOOLS[TILE.RAIL];
  assert.equal(railTool.cost, 20);
  assert.equal(railTool.unlock, 0);
  assert.match(railTool.description, /bridge/i);
  assert.match(railTool.description, /\$40/);
});

test('Land-water-land rail drag with real footprint() bridges water, preserves road logic, and tracks stats', () => {
  const city = new City(false);
  city.money = 100_000;

  const ns = findCrossing('ns');
  const startIdx = idxAt(ns.fixed, ns.start);
  const endIdx = idxAt(ns.fixed, ns.end);
  const drag = footprint(TILE.RAIL, startIdx, endIdx);

  const waterCount = drag.filter((i) => water(i % N, Math.floor(i / N))).length;
  const landCount = drag.length - waterCount;
  assert.ok(waterCount >= 2, 'Expected multiple water tiles in river crossing');
  assert.ok(landCount >= 4, 'Expected land approaches on both banks');

  const expectedCost = landCount * 20 + waterCount * 40;
  const quote = city.quote(TILE.RAIL, drag);
  assert.equal(quote.error, '');
  assert.equal(quote.cost, expectedCost);
  assert.equal(quote.tiles.length, drag.length);

  const built = city.build(TILE.RAIL, drag);
  assert.equal(built.error, '');
  assert.equal(built.cost, expectedCost);
  assert.equal(city.money, 100_000 - expectedCost);
  assert.equal(city.stats.bridges, waterCount);
  assert.equal(city.stats.roads, 0);

  // Rail bridges do not grant road access to adjacent land lots
  assert.equal(city.access[idxAt(ns.fixed + 1, ns.start)], 0);

  // Undo refunds exact mixed land + water cost and clears bridge count
  assert.equal(city.undo(), true);
  assert.equal(city.money, 100_000);
  assert.equal(city.stats.bridges, 0);
  assert.ok(drag.every((i) => city.type[i] === TILE.CLEAR));

  // East-West crossing across lake also works via footprint()
  const ew = findCrossing('ew');
  const ewDrag = footprint(TILE.RAIL, idxAt(ew.start, ew.fixed), idxAt(ew.end, ew.fixed));
  const ewWater = ewDrag.filter((i) => water(i % N, Math.floor(i / N))).length;
  const ewRes = city.build(TILE.RAIL, ewDrag);
  assert.equal(ewRes.error, '');
  assert.equal(city.stats.bridges, ewWater);
});

test('Water train stations are rejected even over rail bridges, and rugged rail stays rejected', () => {
  const city = new City(false);
  city.money = 100_000;
  const ns = findCrossing('ns');
  const waterIdx = idxAt(ns.fixed, ns.waterStart);

  const qWaterStation = city.quote(TILE.TRAIN_STATION, [waterIdx]);
  assert.match(qWaterStation.error, /water/i);
  assert.equal(city.type[waterIdx], TILE.CLEAR);

  assert.equal(city.build(TILE.RAIL, [waterIdx]).error, '');
  const bWaterOverRail = city.build(TILE.TRAIN_STATION, [waterIdx]);
  assert.match(bWaterOverRail.error, /water/i);
  assert.equal(city.type[waterIdx], TILE.RAIL);

  for (let i = 0; i < N * N; i++) {
    const x = i % N;
    const z = Math.floor(i / N);
    if (rugged(x, z)) {
      assert.match(city.build(TILE.RAIL, [i]).error, /too steep/);
      break;
    }
  }
});

test('Stations connected across water serve riders and survive save/load, demolish, reconnect, and undo', () => {
  const city = new City(false);
  city.money = 200_000;
  const ns = findCrossing('ns', 3);
  const x = ns.fixed;

  // Build powered, watered, road-served neighborhoods on both river banks
  const roadN = [idxAt(x - 2, ns.start), idxAt(x - 1, ns.start)];
  const roadS = [idxAt(x - 2, ns.end), idxAt(x - 1, ns.end)];
  assert.equal(city.build(TILE.ROAD, roadN).error, '');
  assert.equal(city.build(TILE.ROAD, roadS).error, '');
  assert.equal(city.build(TILE.POWER, [idxAt(x - 3, ns.start)]).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x - 3, ns.start + 1)]).error, '');
  assert.equal(
    city.build(TILE.RES, [idxAt(x - 1, ns.start + 1), idxAt(x - 2, ns.start + 1)]).error,
    '',
  );
  assert.equal(
    city.build(TILE.COM, [idxAt(x - 1, ns.end - 1), idxAt(x - 2, ns.end - 1)]).error,
    '',
  );

  for (let month = 0; month < 4; month++) city.tick();
  // Drag rail across land-water-land, then upgrade both land ends to Train Stations
  const drag = footprint(TILE.RAIL, idxAt(x, ns.start), idxAt(x, ns.end));
  const waterCount = drag.filter((i) => water(i % N, Math.floor(i / N))).length;
  assert.equal(city.build(TILE.RAIL, drag).error, '');
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x, ns.start), idxAt(x, ns.end)]).error, '');

  assert.equal(city.stats.trainStations, 2);
  assert.equal(city.stats.activeStops, 2);
  assert.equal(city.stats.bridges, waterCount);
  assert.ok(
    city.stats.riders > 0,
    `Expected riders across bridged stations, got ${city.stats.riders}`,
  );

  const ridersBeforeSave = city.stats.riders;
  const loaded = City.load(city.save());
  assert.deepEqual(loaded.stats, city.stats);
  assert.equal(loaded.stats.riders, ridersBeforeSave);
  assert.equal(loaded.stats.bridges, waterCount);

  // Elevated freeway can cross over a rail bridge and demolishes top layer first
  const bridgeMid = idxAt(x, ns.waterStart);
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [bridgeMid]).error, '');
  assert.equal(city.over[bridgeMid], TILE.ELEVATED_FREEWAY);
  assert.equal(city.build(TILE.CLEAR, [bridgeMid]).error, '');
  assert.equal(city.over[bridgeMid], 0);
  assert.equal(city.type[bridgeMid], TILE.RAIL);

  // Demolish one water bridge tile -> breaks service
  assert.equal(city.build(TILE.CLEAR, [bridgeMid]).error, '');
  assert.equal(city.type[bridgeMid], TILE.CLEAR);
  assert.equal(city.stats.bridges, waterCount - 1);
  assert.equal(city.stats.activeStops, 0);
  assert.equal(city.stats.riders, 0);

  // Reconnect water bridge tile -> costs $40 and restores service
  const moneyBeforeReconnect = city.money;
  const reconnect = city.build(TILE.RAIL, [bridgeMid]);
  assert.equal(reconnect.error, '');
  assert.equal(reconnect.cost, 40);
  assert.equal(city.money, moneyBeforeReconnect - 40);
  assert.equal(city.stats.bridges, waterCount);
  assert.equal(city.stats.activeStops, 2);
  assert.equal(city.stats.riders, ridersBeforeSave);

  // Undo reconnect -> refunds $40 and breaks service again
  assert.equal(city.undo(), true);
  assert.equal(city.money, moneyBeforeReconnect);
  assert.equal(city.stats.bridges, waterCount - 1);
  assert.equal(city.stats.activeStops, 0);
  assert.equal(city.stats.riders, 0);
});

test('Rail bridge mesh renders piers and trussed guards at lod 0/1 in both orientations and clears train/elevated', () => {
  const city = new City(false);
  city.money = 200_000;

  const ns = findCrossing('ns');
  const ew = findCrossing('ew');

  const nsDrag = footprint(TILE.RAIL, idxAt(ns.fixed, ns.start), idxAt(ns.fixed, ns.end));
  const ewDrag = footprint(TILE.RAIL, idxAt(ew.start, ew.fixed), idxAt(ew.end, ew.fixed));
  assert.equal(city.build(TILE.RAIL, nsDrag).error, '');
  assert.equal(city.build(TILE.RAIL, ewDrag).error, '');

  const nsX = ns.fixed;
  const nsZ = ns.waterStart;
  const ewX = ew.waterStart;
  const ewZ = ew.fixed;
  assert.equal(axis(city, nsX, nsZ, idxAt(nsX, nsZ), TILE.RAIL), false);
  assert.equal(axis(city, ewX, ewZ, idxAt(ewX, ewZ), TILE.RAIL), true);

  // Land tile has no rods/piers
  const landMesh = recordInfrastructure(city, ns.fixed, ns.start, 0);
  assert.equal(landMesh.rods.length, 0);

  for (const lod of [0, 1]) {
    const nsMesh = recordInfrastructure(city, nsX, nsZ, lod);
    const ewMesh = recordInfrastructure(city, ewX, ewZ, lod);

    for (const [label, mesh, bx, bz, along] of [
      ['NS', nsMesh, nsX, nsZ, false],
      ['EW', ewMesh, ewX, ewZ, true],
    ] as const) {
      assert.ok(mesh.rods.length >= 10, `${label} lod${lod} should emit truss rods`);
      assert.ok(
        mesh.boxes.some((p) => p.y - p.h / 2 < -0.25),
        `${label} lod${lod} should have piers reaching below waterline`,
      );
      for (const p of mesh.boxes) {
        const top = p.y + p.h / 2;
        assert.ok(top < 0.78, `${label} lod${lod} box top ${top} must clear elevated deck (0.785)`);
        const lateral = along ? Math.abs(p.z - bz) : Math.abs(p.x - bx);
        if (p.y > 0.1) {
          assert.ok(
            lateral - (along ? p.d : p.w) / 2 >= 0.35,
            `${label} lod${lod} guard must clear train envelope`,
          );
        }
      }
      for (const r of mesh.rods) {
        assert.ok(Math.max(r.a.y, r.b.y) < 0.78, `${label} rod must clear elevated deck`);
        const latA = along ? Math.abs(r.a.z - bz) : Math.abs(r.a.x - bx);
        const latB = along ? Math.abs(r.b.z - bz) : Math.abs(r.b.x - bx);
        assert.ok(Math.min(latA, latB) >= 0.28, `${label} rod must stay outside train envelope`);
      }
    }
    assert.equal(nsMesh.trains.length, lod === 0 ? 1 : 0);
  }

  // Real Recipe / makeChunk builds box + cylinder buffers cleanly with elevated freeway overhead
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [idxAt(nsX, nsZ)]).error, '');
  const chunkX = nsX & ~7;
  const chunkZ = nsZ & ~7;
  const chunk = makeChunk(city, chunkX, chunkZ, 0) as unknown as TestRecipe;
  assert.ok(chunk.data.box.c.length > 0);
  assert.ok(chunk.data.cylinder.c.length > 0);
  assert.ok(chunk.trains.length > 0);

  // Verify Recipe directly produces expected shapes without introducing any new shape keys
  const recipe = new Recipe() as unknown as TestRecipe;
  recipe.trains = [];
  infrastructure(recipe, city, ewX, ewZ, idxAt(ewX, ewZ), TILE.RAIL, 1);
  assert.ok(recipe.data.box.c.length > 0);
  assert.ok(recipe.data.cylinder.c.length > 0);
  assert.deepEqual(Object.keys(recipe.data).sort(), ['box', 'cylinder']);
});
