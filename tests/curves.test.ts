import test from 'node:test';
import assert from 'node:assert/strict';
import { N, terrainFor } from '../src/shared/world.ts';
const { water } = terrainFor();
import { Recipe } from '../src/render/models.ts';
import { curvedFootprint, bendAt, drawBend, sampleBend } from '../src/render/transport/curves.ts';

interface RecipeShapeData {
  m: number[] | Float32Array;
  c: number[] | Float32Array;
}

interface TestRecipe extends Recipe {
  data: Record<string, RecipeShapeData>;
  trains: [number, number, number][];
}

const idx = (x: number, z: number): number => z * N + x;

function makeBlankCity() {
  return {
    type: new Uint8Array(N * N),
    dir: new Uint8Array(N * N),
    crossing: new Uint8Array(N * N),
  };
}

function assertValidPath(ids: number[], start: number, end: number): void {
  assert.ok(ids.length >= 1);
  assert.equal(ids[0], start);
  assert.equal(ids[ids.length - 1], end);
  const seen = new Set<number>();
  for (let k = 0; k < ids.length; k++) {
    const id = ids[k];
    assert.ok(Number.isInteger(id) && id >= 0 && id < N * N, `Out of bounds tile ${id}`);
    assert.equal(seen.has(id), false, `Duplicate tile ${id}`);
    seen.add(id);
    if (k > 0) {
      const prev = ids[k - 1];
      const dx = Math.abs((id % N) - (prev % N));
      const dz = Math.abs(Math.floor(id / N) - Math.floor(prev / N));
      assert.equal(dx + dz, 1, `Path must be 4-connected between ${prev} and ${id}`);
    }
  }
}

test('curvedFootprint returns straight aligned lines, valid bounds, and mirrored bends without holes or duplicates', () => {
  // Single tile & out-of-bounds
  assert.deepEqual(curvedFootprint(idx(10, 10), idx(10, 10)), [idx(10, 10)]);
  assert.deepEqual(curvedFootprint(-1, idx(10, 10)), []);
  assert.deepEqual(curvedFootprint(idx(10, 10), N * N), []);

  // Straight horizontal & vertical
  const horiz = curvedFootprint(idx(20, 30), idx(25, 30), 1);
  assert.deepEqual(horiz, [
    idx(20, 30),
    idx(21, 30),
    idx(22, 30),
    idx(23, 30),
    idx(24, 30),
    idx(25, 30),
  ]);
  const vert = curvedFootprint(idx(40, 15), idx(40, 11), -1);
  assert.deepEqual(vert, [idx(40, 15), idx(40, 14), idx(40, 13), idx(40, 12), idx(40, 11)]);

  // Diagonal sweeps across corners and quadrants
  for (const [s, e] of [
    [idx(10, 10), idx(24, 22)],
    [idx(24, 10), idx(10, 22)],
    [idx(0, 0), idx(N - 1, N - 1)],
    [idx(N - 1, 0), idx(0, N - 1)],
    [idx(50, 50), idx(51, 51)],
  ]) {
    const p1 = curvedFootprint(s, e, 1);
    const p2 = curvedFootprint(s, e, -1);
    assertValidPath(p1, s, e);
    assertValidPath(p2, s, e);
    assert.notDeepEqual(p1, p2, 'Opposite bend signs should sweep opposite sides');

    // Reversing endpoints with opposite bend traces the same tiles in reverse
    const p1Rev = curvedFootprint(e, s, -1);
    assert.deepEqual(p1Rev, [...p1].reverse());
  }
});

test('bendAt detects perpendicular corners for streets 1/12/13/14 and rail 17, rejecting intersections, stations, and crossings', () => {
  const city = makeBlankCity();
  const x = 40;
  const z = 40;
  const c = idx(x, z);

  // Corner cases for all ordinary street types and rail 17
  for (const [type, rail] of [
    [1, false],
    [12, false],
    [13, false],
    [14, false],
    [17, true],
  ] as const) {
    city.type.fill(0);
    city.crossing.fill(0);
    city.type[c] = type;
    city.type[idx(x + 1, z)] = type;
    city.type[idx(x, z + 1)] = type;

    const meta = bendAt(city, c, rail);
    assert.ok(meta, `Expected bend metadata for type=${type}`);
    assert.equal(meta.sx, 1);
    assert.equal(meta.sz, 1);
    assert.equal(meta.corner, 'SE');
    assert.equal(meta.cx, x + 0.5);
    assert.equal(meta.cz, z + 0.5);
    assert.equal(bendAt(city, c, !rail), null);

    // T-intersection -> null
    city.type[idx(x - 1, z)] = type;
    assert.equal(bendAt(city, c, rail), null);
    city.type[idx(x - 1, z)] = 0;

    // Straight opposite neighbors -> null
    city.type[idx(x, z + 1)] = 0;
    city.type[idx(x - 1, z)] = type;
    assert.equal(bendAt(city, c, rail), null);
  }

  // Train station (18) never bends itself, but rail 17 can bend into a station
  city.type.fill(0);
  city.type[c] = 17;
  city.type[idx(x - 1, z)] = 18;
  city.type[idx(x, z - 1)] = 17;
  const toStation = bendAt(city, c, true);
  assert.ok(toStation);
  assert.equal(toStation.corner, 'NW');
  assert.equal(bendAt(city, idx(x - 1, z), true), null);

  // Elevated freeway (15) never bends
  city.type.fill(0);
  city.type[c] = 15;
  city.type[idx(x + 1, z)] = 15;
  city.type[idx(x, z + 1)] = 15;
  assert.equal(bendAt(city, c, false), null);

  // Crossing at tile itself returns null; crossing neighbor connects only on its matching axis
  city.type.fill(0);
  city.type[c] = 1;
  city.type[idx(x + 1, z)] = 1;
  city.type[idx(x, z + 1)] = 17;
  city.crossing[idx(x, z + 1)] = 1; // 1 = rail E-W, road N-S
  assert.ok(bendAt(city, c, false), 'Road should connect N-S into crossing=1');
  city.crossing[idx(x, z + 1)] = 2; // 2 = rail N-S, road E-W
  assert.equal(bendAt(city, c, false), null, 'Road must not connect N-S into crossing=2');

  city.crossing[c] = 1;
  city.type[idx(x, z + 1)] = 1;
  assert.equal(bendAt(city, c, false), null, 'Crossing tile itself must not bend');
  assert.equal(bendAt(city, c, true), null, 'Crossing tile itself must not bend');

  // Grid boundary wraparound check: (N-1, 10) has (0, 11) right after it in linear index!
  city.type.fill(0);
  city.crossing.fill(0);
  const edge = idx(N - 1, 10);
  city.type[edge] = 1;
  city.type[idx(0, 11)] = 1;
  city.type[idx(N - 1, 11)] = 1;
  assert.equal(bendAt(city, edge, false), null);
});

test('drawBend emits valid curved geometry for streets and rail across land, water bridges, and LODs', () => {
  const city = makeBlankCity();

  // Land road types 1, 12, 13, 14
  let landX = 20;
  let landZ = 20;
  while (water(landX, landZ)) landX++;
  const landIdx = idx(landX, landZ);

  for (const type of [1, 12, 13, 14]) {
    city.type.fill(0);
    city.dir.fill(0);
    city.type[landIdx] = type;
    city.type[idx(landX - 1, landZ)] = type;
    city.type[idx(landX, landZ + 1)] = type;
    city.dir[landIdx] = 1;

    for (const lod of [0, 1, 2]) {
      const b = new Recipe() as unknown as TestRecipe;
      b.trains = [];
      assert.equal(drawBend(b, city, landX, landZ, landIdx, false, lod), true);
      assert.ok(
        (b.data.asphalt?.c.length ?? 0) > 0,
        `Expected asphalt for type ${type} lod ${lod}`,
      );
      if (type === 1) {
        assert.ok((b.data.paving?.c.length ?? 0) > 0, `Expected paving for type 1 lod ${lod}`);
      }
      if (lod < 2) {
        assert.ok(
          (b.data.box?.c.length ?? 0) > 0,
          `Expected lane markings/curb for type ${type} lod ${lod}`,
        );
      }
      b.pack();
      for (const arr of Object.values(b.data)) {
        for (const v of arr.m) assert.ok(Number.isFinite(v));
      }
    }
  }

  // Non-bend returns false without emitting
  const nonBend = new Recipe();
  assert.equal(drawBend(nonBend, city, landX, landZ, landIdx, true, 0), false);
  assert.deepEqual(Object.keys(nonBend.data), []);

  // Find a water tile for curved rail & road bridge verification
  let wx = -1;
  let wz = -1;
  for (let z = 10; z < N - 10 && wx === -1; z++) {
    for (let x = 10; x < N - 10; x++) {
      if (water(x, z)) {
        wx = x;
        wz = z;
        break;
      }
    }
  }
  assert.ok(wx !== -1, 'Expected at least one water tile on map');
  const wIdx = idx(wx, wz);

  city.type.fill(0);
  city.type[wIdx] = 17;
  city.type[idx(wx + 1, wz)] = 17;
  city.type[idx(wx, wz - 1)] = 17;

  for (const lod of [0, 1, 2]) {
    const b = new Recipe() as unknown as TestRecipe;
    b.trains = [];
    assert.equal(drawBend(b, city, wx, wz, wIdx, true, lod), true);
    assert.ok((b.data.box?.c.length ?? 0) > 0);
    if (lod < 2) {
      assert.ok(
        (b.data.cylinder?.c.length ?? 0) > 0,
        `Expected truss rods on rail bridge at lod ${lod}`,
      );
    }
    assert.equal(b.trains.length, lod === 0 ? 1 : 0);
    b.pack();
  }

  // Road bridge (type 1 on water)
  city.type[wIdx] = 1;
  city.type[idx(wx + 1, wz)] = 1;
  city.type[idx(wx, wz - 1)] = 1;
  const roadBridge = new Recipe() as unknown as TestRecipe;
  assert.equal(drawBend(roadBridge, city, wx, wz, wIdx, false, 0), true);
  assert.ok((roadBridge.data.asphalt?.c.length ?? 0) > 0);
  assert.ok((roadBridge.data.box?.c.length ?? 0) > 0);
});

test('sampleBend computes exact quarter-circle positions/headings for turns and linear paths for straights', () => {
  const city = makeBlankCity();
  const x = 50;
  const z = 50;
  const c = idx(x, z);

  // Right-angle turn: East -> South (corner SE at (50.5, 50.5))
  const fromE = idx(x + 1, z);
  const toS = idx(x, z + 1);
  const s0 = sampleBend(city, c, false, fromE, toS, 0);
  const sMid = sampleBend(city, c, false, fromE, toS, 0.5);
  const s1 = sampleBend(city, c, false, fromE, toS, 1);

  assert.ok(Math.abs(s0.x - (x + 0.5)) < 1e-9);
  assert.ok(Math.abs(s0.z - z) < 1e-9);
  assert.ok(Math.abs(Math.abs(s0.heading) - Math.PI) < 1e-9); // heading West (-X)

  const distMid = Math.hypot(sMid.x - (x + 0.5), sMid.z - (z + 0.5));
  assert.ok(Math.abs(distMid - 0.5) < 1e-9, `Expected radius 0.5, got ${distMid}`);
  assert.ok(Math.abs(sMid.heading - (-3 * Math.PI) / 4) < 1e-9);

  assert.ok(Math.abs(s1.x - x) < 1e-9);
  assert.ok(Math.abs(s1.z - (z + 0.5)) < 1e-9);
  assert.ok(Math.abs(s1.heading - -Math.PI / 2) < 1e-9); // heading South (+Z)

  // Straight West -> East
  const fromW = idx(x - 1, z);
  const st0 = sampleBend(city, c, true, fromW, fromE, 0);
  const stMid = sampleBend(city, c, true, fromW, fromE, 0.5);
  const st1 = sampleBend(city, c, true, fromW, fromE, 1);
  assert.deepEqual(st0, { x: x - 0.5, z, heading: 0 });
  assert.deepEqual(stMid, { x, z, heading: 0 });
  assert.deepEqual(st1, { x: x + 0.5, z, heading: 0 });

  // Straight South -> North
  const stSN = sampleBend(city, c, false, toS, idx(x, z - 1), 0.25);
  assert.ok(Math.abs(stSN.x - x) < 1e-9);
  assert.ok(Math.abs(stSN.z - (z + 0.25)) < 1e-9);
  assert.ok(Math.abs(stSN.heading - Math.PI / 2) < 1e-9);

  // Clamping & degenerate fallback produce finite values
  const clamped = sampleBend(city, c, false, fromE, toS, 2.5);
  assert.ok(Math.abs(clamped.x - s1.x) < 1e-9 && Math.abs(clamped.z - s1.z) < 1e-9);
  const same = sampleBend(city, c, false, fromE, fromE, 0.5);
  assert.ok(Number.isFinite(same.x) && Number.isFinite(same.z) && Number.isFinite(same.heading));
});
