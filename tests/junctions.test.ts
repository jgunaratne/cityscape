import type * as T from 'three';
import test from 'node:test';
import assert from 'node:assert/strict';
import { N, terrainFor } from '../src/shared/world.ts';
const { water } = terrainFor();
import { Recipe } from '../src/render/models.ts';
import { ELEVATED_HEIGHT } from '../src/render/transport/freeway.ts';
import { drawJunction, junctionAt } from '../src/render/transport/junctions.ts';
import type { MissingArm } from '../src/render/transport/junctions.ts';
import type { TransportGrid } from '../src/render/transport/transport.ts';

interface RecipeShapeData {
  m: number[] | Float32Array;
  c: number[] | Float32Array;
}

interface TestRecipe extends Recipe {
  data: Record<string, RecipeShapeData>;
}

interface RecordedCall {
  shape: string;
  x: number;
  y: number;
  z: number;
  w: number;
  h: number;
  d: number;
  color: T.ColorRepresentation;
  angle: number;
}

const idx = (x: number, z: number): number => z * N + x;

function makeBlankCity() {
  return {
    type: new Uint8Array(N * N),
    over: new Uint8Array(N * N),
    dir: new Uint8Array(N * N),
    crossing: new Uint8Array(N * N),
  };
}

function makeRecorder(): { b: TestRecipe; calls: RecordedCall[] } {
  const b = new Recipe() as unknown as TestRecipe;
  const calls: RecordedCall[] = [];
  const origAdd = b.add.bind(b);
  b.add = (shape, x, y, z, w, h, d, color, angle = 0, rotation = null) => {
    calls.push({ shape, x, y, z, w, h, d, color, angle });
    origAdd(shape, x, y, z, w, h, d, color, angle, rotation);
  };
  return { b, calls };
}

function findDryTile(x0 = 20, z0 = 20) {
  for (let z = z0; z < N - 5; z++) {
    for (let x = x0; x < N - 5; x++) {
      if (
        !water(x, z) &&
        !water(x + 1, z) &&
        !water(x - 1, z) &&
        !water(x, z + 1) &&
        !water(x, z - 1)
      ) {
        return [x, z];
      }
    }
  }
  throw new Error('Expected dry patch');
}

function findWaterTile() {
  for (let z = 10; z < N - 10; z++) {
    for (let x = 10; x < N - 10; x++) {
      if (water(x, z)) return [x, z];
    }
  }
  throw new Error('Expected water tile');
}

function assertFiniteRecipe(b: Recipe): void {
  const packed = b.pack() as unknown as TestRecipe;
  for (const arr of Object.values(packed.data)) {
    for (const v of arr.m) assert.ok(Number.isFinite(v), 'Expected finite matrix element');
    for (const c of arr.c) assert.ok(Number.isFinite(c), 'Expected finite color element');
  }
}

function totalInstances(b: TestRecipe): number {
  let sum = 0;
  for (const arr of Object.values(b.data)) sum += arr.c.length / 3;
  return sum;
}

test('junctionAt detects exactly 3-arm T junctions in all 4 orientations and rejects non-T shapes, crossings, and boundary wrap', () => {
  const city = makeBlankCity();
  const [x, z] = findDryTile();
  const c = idx(x, z);

  // 0, 1, 2 (straight & L), and 4 arms -> null
  city.type[c] = 1;
  assert.equal(junctionAt(city, c, false), null);
  city.type[idx(x + 1, z)] = 1;
  assert.equal(junctionAt(city, c, false), null);
  city.type[idx(x - 1, z)] = 1;
  assert.equal(junctionAt(city, c, false), null); // straight
  city.type[idx(x - 1, z)] = 0;
  city.type[idx(x, z + 1)] = 1;
  assert.equal(junctionAt(city, c, false), null); // L-bend
  city.type[idx(x - 1, z)] = 1;
  city.type[idx(x, z - 1)] = 1;
  assert.equal(junctionAt(city, c, false), null); // 4-way

  // All 4 T orientations on ground
  const arms = [
    ['N', idx(x, z - 1), 0],
    ['S', idx(x, z + 1), Math.PI],
    ['W', idx(x - 1, z), Math.PI * 0.5],
    ['E', idx(x + 1, z), -Math.PI * 0.5],
  ] as const;
  for (const [missing, missingId, expectedTheta] of arms) {
    city.type.fill(0);
    city.type[c] = 13;
    city.type[idx(x + 1, z)] = 13;
    city.type[idx(x - 1, z)] = 13;
    city.type[idx(x, z + 1)] = 13;
    city.type[idx(x, z - 1)] = 13;
    city.type[missingId] = 0;

    const meta = junctionAt(city, c, false);
    assert.ok(meta, `Expected T metadata for missing=${missing}`);
    assert.equal(meta.missing, missing);
    assert.ok(Math.abs(meta.theta - expectedTheta) < 1e-9);
    assert.equal(junctionAt(city, c, true), null);
  }

  // Respects city.crossing axis on neighbors (1: rail EW / road NS; 2: rail NS / road EW)
  city.type.fill(0);
  city.crossing.fill(0);
  city.type[c] = 1;
  city.type[idx(x - 1, z)] = 1;
  city.type[idx(x + 1, z)] = 1;
  city.type[idx(x, z + 1)] = 17;
  city.crossing[idx(x, z + 1)] = 1; // rail EW, road NS -> connects N-S to tile c!
  const withCross1 = junctionAt(city, c, false);
  assert.ok(withCross1);
  assert.equal(withCross1.missing, 'N');

  city.crossing[idx(x, z + 1)] = 2; // rail NS, road EW -> does NOT connect N-S!
  assert.equal(junctionAt(city, c, false), null);

  //Crossing at tile c itself is never a ground T-junction
  city.crossing[idx(x, z + 1)] = 1;
  city.crossing[c] = 1;
  assert.equal(junctionAt(city, c, false), null);

  // Crossing=2 on East neighbor connects E-W
  city.type.fill(0);
  city.crossing.fill(0);
  city.type[c] = 1;
  city.type[idx(x, z - 1)] = 1;
  city.type[idx(x, z + 1)] = 1;
  city.type[idx(x + 1, z)] = 1;
  city.crossing[idx(x + 1, z)] = 2;
  assert.equal(junctionAt(city, c, false)?.missing, 'W');
  city.crossing[idx(x + 1, z)] = 1;
  assert.equal(junctionAt(city, c, false), null);

  // Elevated layer (city.over === 15)
  city.type.fill(0);
  city.crossing.fill(0);
  city.over.fill(0);
  city.over[c] = 15;
  city.over[idx(x - 1, z)] = 15;
  city.over[idx(x + 1, z)] = 15;
  city.over[idx(x, z - 1)] = 15;
  assert.equal(junctionAt(city, c, true)?.missing, 'S');
  assert.equal(junctionAt(city, c, false), null);

  // Grid boundary wraparound check (x=N-1 must not wrap to x=0 on next row)
  city.type.fill(0);
  const edge = idx(N - 1, 10);
  city.type[edge] = 1;
  city.type[idx(N - 1, 9)] = 1;
  city.type[idx(N - 1, 11)] = 1;
  city.type[idx(0, 11)] = 1; // linear edge + 1 wraps to (0, 11)!
  assert.equal(junctionAt(city, edge, false), null);

  // Invalid inputs
  assert.equal(drawJunction(null as unknown as Recipe, city, x, z, c, false, 0), false);
  assert.equal(
    drawJunction(new Recipe(), null as unknown as TransportGrid, x, z, c, false, 0),
    false,
  );
  assert.equal(drawJunction(new Recipe(), city, x, z, -1, false, 0), false);
});

test('drawJunction emits all 4 orientations for types 1, 12, 13, 14, 15 with no pavement or lane lines into absent fourth', () => {
  const [x, z] = findDryTile();
  const c = idx(x, z);
  const armOffsets: Record<MissingArm, [number, number]> = {
    N: [0, -1],
    S: [0, 1],
    W: [-1, 0],
    E: [1, 0],
  };

  for (const [kind, high] of [
    [1, false],
    [12, false],
    [13, false],
    [14, false],
    [15, true],
  ] as const) {
    for (const missing of ['N', 'S', 'E', 'W'] as const) {
      const city = makeBlankCity();
      const layer = high ? city.over : city.type;
      layer[c] = kind;
      for (const [dirName, [dx, dz]] of Object.entries(armOffsets)) {
        if (dirName !== missing) layer[idx(x + dx, z + dz)] = kind;
      }
      if (kind === 12) city.dir[c] = 0;

      const { b, calls } = makeRecorder();
      assert.equal(drawJunction(b, city, x, z, c, high, 0), true);
      assert.ok(
        (b.data.asphalt?.c.length ?? 0) > 0,
        `Expected asphalt for type ${kind} missing ${missing}`,
      );
      assertFiniteRecipe(b);

      const [mx, mz] = armOffsets[missing];
      // Verify no asphalt, sidewalk paving (type 1), or lane/crosswalk markings extend out into missing side
      const limit = kind === 1 ? 0.42 : 0.475;
      for (const item of calls) {
        const halfA =
          (Math.abs(Math.cos(item.angle)) * item.w + Math.abs(Math.sin(item.angle)) * item.d) * 0.5;
        const halfB =
          (Math.abs(Math.sin(item.angle)) * item.w + Math.abs(Math.cos(item.angle)) * item.d) * 0.5;
        if (item.shape === 'asphalt') {
          const dist = (item.x - x) * mx + (item.z - z) * mz;
          const half = mx !== 0 ? halfA : halfB;
          assert.ok(
            dist + half <= limit + 1e-6,
            `Asphalt leaked toward missing ${missing} on kind ${kind}: dist=${dist}, half=${half}`,
          );
        }
        if (item.shape === 'paving' && kind === 1) {
          const dist = (item.x - x) * mx + (item.z - z) * mz;
          const half = mx !== 0 ? halfA : halfB;
          assert.ok(
            dist + half <= 0.42 + 1e-6,
            `Paving leaked toward missing ${missing} on street 1: dist=${dist}, half=${half}`,
          );
        }
        // Crosswalks / centerlines must not sit on the missing-arm edge (> 0.32 toward missing side, except barrier/edge line)
        if (item.color === 0xffe091 || item.color === 0xfbf9e6) {
          const dist = (item.x - x) * mx + (item.z - z) * mz;
          assert.ok(dist <= 0.3, `Street marking leaked toward missing ${missing}: dist=${dist}`);
        }
      }

      // Freeway variants must have missing-side barrier and zero barrier/raised median blocking the branch throat
      if (kind === 14 || kind === 15) {
        const barriers = calls.filter((it) => it.color === 0xced4d5);
        assert.ok(barriers.length > 0, `Expected barriers on freeway kind ${kind}`);
        const [bx, bz] = [-mx, -mz]; // branch vector
        const centerClear = barriers.every((it) => {
          const alongBranch = (it.x - x) * bx + (it.z - z) * bz;
          const perp = Math.abs((it.x - x) * bz - (it.z - z) * bx);
          // Must not place a barrier across the branch mouth (alongBranch > 0.15 and perp < 0.25)
          return !(alongBranch > 0.15 && perp < 0.25);
        });
        assert.equal(centerClear, true, `Barrier blocked branch mouth on kind ${kind}`);

        const raisedMedians = calls.filter(
          (it) => (it.color === 0xffc140 || it.color === 0x8bb83e) && it.h > 0.015,
        );
        const medianClear = raisedMedians.every((it) => {
          const perp = Math.abs((it.x - x) * bz - (it.z - z) * bx);
          const alongBranch = (it.x - x) * bx + (it.z - z) * bz;
          return !(perp < 0.2 && alongBranch < 0.35);
        });
        assert.equal(
          medianClear,
          true,
          `Raised median blocked center turning throat on kind ${kind}`,
        );
      }
    }
  }
});

test('drawJunction supports mixed road widths, one-way orientations, water bridges, and LOD scaling', () => {
  const [x, z] = findDryTile();
  const c = idx(x, z);

  // Avenue (13) through + Street (1) branch + Street (1) left arm
  const mixed = makeBlankCity();
  mixed.type[c] = 13;
  mixed.type[idx(x - 1, z)] = 1;
  mixed.type[idx(x + 1, z)] = 13;
  mixed.type[idx(x, z + 1)] = 1;

  let prevCount = Infinity;
  for (const lod of [0, 1, 2]) {
    const b = new Recipe() as unknown as TestRecipe;
    assert.equal(drawJunction(b, mixed, x, z, c, false, lod), true);
    assert.ok((b.data.asphalt?.c.length ?? 0) > 0);
    if (lod === 2) {
      // LOD 2 skips fine markings/crosswalks/arrows
      const hasMarkings = Object.values(b.data).length > 2;
      assert.equal(hasMarkings, false);
    }
    const count = totalInstances(b);
    assert.ok(count < prevCount, `Expected LOD ${lod} count (${count}) < prev (${prevCount})`);
    prevCount = count;
    assertFiniteRecipe(b);
  }

  // Freeway (14) through + Street (1) branch
  mixed.type[idx(x - 1, z)] = 14;
  mixed.type[idx(x + 1, z)] = 14;
  mixed.type[c] = 14;
  mixed.type[idx(x, z + 1)] = 1;
  const fwyMix = new Recipe() as unknown as TestRecipe;
  assert.equal(drawJunction(fwyMix, mixed, x, z, c, false, 0), true);
  assert.ok((fwyMix.data.asphalt?.c.length ?? 0) > 0);
  assert.ok((fwyMix.data.paving?.c.length ?? 0) > 0);
  assertFiniteRecipe(fwyMix);

  // One-way (12) in all 4 dir values
  for (let d = 0; d < 4; d++) {
    const ow = makeBlankCity();
    ow.type[c] = 12;
    ow.type[idx(x - 1, z)] = 12;
    ow.type[idx(x + 1, z)] = 12;
    ow.type[idx(x, z + 1)] = 12;
    ow.dir[c] = d;
    const b = new Recipe();
    assert.equal(drawJunction(b, ow, x, z, c, false, 0), true);
    assertFiniteRecipe(b);
  }

  // Water bridge T-junctions for street (1) and freeway (14)
  const [wx, wz] = findWaterTile();
  const wc = idx(wx, wz);
  for (const kind of [1, 14]) {
    const wb = makeBlankCity();
    wb.type[wc] = kind;
    wb.type[idx(wx - 1, wz)] = kind;
    wb.type[idx(wx + 1, wz)] = kind;
    wb.type[idx(wx, wz + 1)] = kind;
    const b = new Recipe() as unknown as TestRecipe;
    assert.equal(drawJunction(b, wb, wx, wz, wc, false, 0), true);
    assert.ok((b.data.asphalt?.c.length ?? 0) > 0);
    assert.ok((b.data.box?.c.length ?? 0) > 0);
    assertFiniteRecipe(b);
  }
});

test('elevated freeway T renders at height offset 0.86 with deck and keeps piers clear of surface transport', () => {
  const [x, z] = findDryTile();
  const c = idx(x, z);

  // Clear ground: elevated T emits deck at y ~ 0.86 and 4 support piers down to ground
  const clearCity = makeBlankCity();
  clearCity.over[c] = 15;
  clearCity.over[idx(x - 1, z)] = 15;
  clearCity.over[idx(x + 1, z)] = 15;
  clearCity.over[idx(x, z + 1)] = 15;

  const clearRec = makeRecorder();
  assert.equal(drawJunction(clearRec.b, clearCity, x, z, c, true, 0), true);
  assertFiniteRecipe(clearRec.b);
  const asphaltMinY = Math.min(
    ...clearRec.calls.filter((it) => it.shape === 'asphalt').map((it) => it.y),
  );
  assert.ok(
    Math.abs(asphaltMinY - (ELEVATED_HEIGHT + 0.046)) < 0.01,
    `Expected elevated asphalt at 0.86 + 0.046, got ${asphaltMinY}`,
  );
  const clearPiers = clearRec.calls.filter((it) => it.color === 0xaab5bb && it.y < 0.6);
  assert.equal(clearPiers.length, 4);

  // Surface narrow street (1) N-S underneath: piers must straddle outside sidewalk (|dx - x| > 0.42)
  const streetUnder = makeBlankCity();
  streetUnder.over[c] = 15;
  streetUnder.over[idx(x - 1, z)] = 15;
  streetUnder.over[idx(x + 1, z)] = 15;
  streetUnder.over[idx(x, z + 1)] = 15;
  streetUnder.type[c] = 1;
  streetUnder.type[idx(x, z - 1)] = 1;
  streetUnder.type[idx(x, z + 1)] = 1;
  const streetRec = makeRecorder();
  assert.equal(drawJunction(streetRec.b, streetUnder, x, z, c, true, 0), true);
  for (const p of streetRec.calls.filter((it) => it.color === 0xaab5bb && it.y < 0.6)) {
    assert.ok(
      Math.abs(p.x - x) - p.w * 0.5 >= 0.415 - 1e-6,
      `Pier hit surface street 1 corridor: x=${p.x}, w=${p.w}`,
    );
  }

  // Surface rail (17) E-W underneath: piers must clear ballast (|dz - z| > 0.33)
  const railUnder = makeBlankCity();
  railUnder.over[c] = 15;
  railUnder.over[idx(x - 1, z)] = 15;
  railUnder.over[idx(x + 1, z)] = 15;
  railUnder.over[idx(x, z + 1)] = 15;
  railUnder.type[c] = 17;
  railUnder.type[idx(x - 1, z)] = 17;
  railUnder.type[idx(x + 1, z)] = 17;
  const railRec = makeRecorder();
  assert.equal(drawJunction(railRec.b, railUnder, x, z, c, true, 0), true);
  for (const p of railRec.calls.filter((it) => it.color === 0xaab5bb && it.y < 0.6)) {
    assert.ok(
      Math.abs(p.z - z) - p.d * 0.5 >= 0.33 - 1e-6,
      `Pier hit surface rail 17 corridor: z=${p.z}, d=${p.d}`,
    );
  }

  // Surface wide freeway (14) T + crossing underneath: zero piers inside transport footprint, ground & high layer both emit independently
  const wideUnder = makeBlankCity();
  wideUnder.over[c] = 15;
  wideUnder.over[idx(x - 1, z)] = 15;
  wideUnder.over[idx(x + 1, z)] = 15;
  wideUnder.over[idx(x, z + 1)] = 15;
  wideUnder.type[c] = 14;
  wideUnder.type[idx(x - 1, z)] = 14;
  wideUnder.type[idx(x + 1, z)] = 14;
  wideUnder.type[idx(x, z - 1)] = 14; // ground T missing South while elevated T missing North!

  const mixedRec = makeRecorder();
  assert.equal(drawJunction(mixedRec.b, wideUnder, x, z, c, false, 0), true);
  assert.equal(drawJunction(mixedRec.b, wideUnder, x, z, c, true, 0), true);
  const badPiers = mixedRec.calls.filter((it) => it.color === 0xaab5bb && it.y < 0.6);
  assert.equal(badPiers.length, 0, 'Wide surface road must have no vertical piers passing through');
  assertFiniteRecipe(mixedRec.b);
});
