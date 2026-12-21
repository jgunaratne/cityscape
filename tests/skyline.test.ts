import assert from 'node:assert/strict';
import test from 'node:test';
import { City, N, TILE } from '../src/shared/sim.ts';
import { Recipe, makeChunk } from '../src/render/models.ts';
import { towerSite, towerParcels, drawLargeTower } from '../src/render/buildings/towerParcels.ts';
import { towerHeight } from '../src/render/buildings/towerHeight.ts';
import { bridgeRuns, spanInfo, AZURE_SPAN } from '../src/render/transport/bridgeRuns.ts';
import type { SpanInfo } from '../src/render/transport/bridgeRuns.ts';
import { drawBridgeArt } from '../src/render/transport/bridgeArt.ts';

interface RecipeShapeData {
  m: Float32Array;
  c: Float32Array;
}

interface TestRecipe {
  data: Record<string, RecipeShapeData | undefined>;
}

const anchor = 79 * N + 79;
const quad = [anchor, anchor + 1, anchor + N, anchor + N + 1];

test('A tower can straddle four chunks, but never spans a street or an undeveloped lot', () => {
  const c = new City(false);
  for (const i of quad) {
    c.type[i] = TILE.DENSE_COM;
    c.level[i] = 5;
  }
  c.refresh();
  const parcels = towerParcels(c);
  for (const i of quad)
    assert.deepEqual(towerSite(parcels, i), { anchor, tiles: quad, width: 2, depth: 2, level: 5 });
  const layout = { towers: parcels, bridges: bridgeRuns(c) };
  const chunk = makeChunk(c, 72, 72, 0, false, layout) as unknown as TestRecipe;
  assert.ok(chunk.data.paving?.m.some((v, i) => i % 16 === 12 && v === 79.5));
  for (const [x, z] of [
    [80, 72],
    [72, 80],
    [80, 80],
  ]) {
    const data = (makeChunk(c, x, z, 0, false, layout) as unknown as TestRecipe).data;
    assert.ok(!data.glass && !data.house && !data.slopeGlass && !data.taperGlass);
  }
  const saved = City.load(c.save());
  assert.deepEqual(towerParcels(saved), parcels);
  assert.equal(c.build(TILE.ROAD, [anchor + N]).error, '');
  assert.deepEqual(towerSite(towerParcels(c), anchor)?.tiles, quad.slice(0, 2));
  assert.equal(towerSite(towerParcels(c), anchor + N), null);
  c.undo();
  assert.deepEqual(towerParcels(c), parcels);
  c.level[anchor + 1] = 0;
  c.type[anchor + N + 1] = TILE.DENSE_RES;
  assert.deepEqual(towerSite(towerParcels(c), anchor)?.tiles, [anchor, anchor + N]);
  assert.equal(towerSite(towerParcels(c), anchor + N + 1), null);
});

test('Towers keep varied heights and reserve landmark height for a small, spaced-out minority', () => {
  const heights: number[] = [],
    peaks = new Set<string>();
  for (let z = 0; z < N; z += 2)
    for (let x = 0; x < N; x += 2) {
      const h = towerHeight(x, z, 5, 4);
      heights.push(h);
      assert.ok(h > towerHeight(x, z, 4, 4));
      assert.ok(h > towerHeight(x, z, 5, 2));
      if (h > 8) {
        for (let dx = -2; dx <= 2; dx++)
          for (let dz = -2; dz <= 2; dz++) assert.ok(!peaks.has(`${x + dx},${z + dz}`));
        peaks.add(`${x},${z}`);
      }
      if (x >= 16 || z >= 16) continue;
      for (const [width, depth] of [
        [1, 2],
        [2, 1],
        [2, 2],
      ])
        for (const lod of [0, 1, 2]) {
          const b = new Recipe();
          drawLargeTower(b, { anchor: z * N + x, width, depth, level: 5 }, 11, lod);
          for (const part of Object.values((b as unknown as TestRecipe).data)) {
            if (!part) continue;
            const { m } = part;
            for (let k = 0; k < m.length; k += 16) {
              for (const [a, left, extent] of [
                [0, x, width],
                [2, z, depth],
              ]) {
                const half =
                  (Math.abs(m[k + a]) + Math.abs(m[k + 4 + a]) + Math.abs(m[k + 8 + a])) / 2;
                assert.ok(
                  m[k + 12 + a] - half >= left - 0.501 &&
                    m[k + 12 + a] + half <= left + extent - 0.499,
                );
              }
              assert.ok(m[k + 13] + m[k + 5] / 2 < 15);
            }
          }
        }
    }
  assert.ok(peaks.size > 0 && peaks.size / heights.length < 0.03);
  heights.sort((a, b) => a - b);
  assert.ok(
    heights[Math.floor(heights.length * 0.9)] - heights[Math.floor(heights.length * 0.1)] > 1.5,
  );
});

test('Straight styles span the river continuously, and undo restores Port Azure’s original cables', () => {
  const c = new City();
  const ids = Array.from({ length: 6 }, (_, i) => (85 + i) * N + 78);
  assert.equal(bridgeRuns(c)[ids[0]], AZURE_SPAN);
  const budget = c.money;
  for (let style = 1; style <= 5; style++) {
    assert.equal(c.build(TILE.ROAD, ids, 1, style).error, '');
    assert.equal(c.money, budget);
    const spans = bridgeRuns(c);
    ids.forEach((i, k) => {
      const span = spanInfo(spans[i]);
      assert.ok(span);
      assert.deepEqual(
        [span.style, span.ew, span.start, span.length],
        [style, false, k, ids.length],
      );
    });
    assert.equal(c.build(0, [ids[3]]).error, '');
    const cut = bridgeRuns(c);
    assert.equal(spanInfo(cut[ids[0]])?.length, 3);
    assert.equal(spanInfo(cut[ids[4]])?.length, 2);
    assert.equal(cut[ids[3]], 0);
    c.undo();
    c.undo();
    assert.equal(bridgeRuns(c)[ids[0]], AZURE_SPAN);
  }
});

test('Long bridges divide into balanced spans; all five styles draw in both orientations', () => {
  const c = new City(false);
  const ids = Array.from({ length: 25 }, (_, i) => 87 * N + 65 + i);
  const lastId = ids.at(-1)!;
  c.type.fill(TILE.RAIL, ids[0], lastId + 1);
  for (const i of ids) c.bridgeStyle[i] = 2;
  const runs = bridgeRuns(c);
  assert.deepEqual(
    ids
      .map((i) => spanInfo(runs[i]))
      .filter((s): s is SpanInfo => s !== null && s.start === 0)
      .map((s) => s.length),
    [8, 9, 8],
  );
  for (const style of [1, 2, 3, 4, 5])
    for (const ew of [false, true])
      for (const lod of [0, 1, 2]) {
        const b = new Recipe();
        for (let i = 0; i < 8; i++)
          drawBridgeArt(b, style, ew ? i : 0, ew ? 0 : i, ew, i, 8, 0.42, 0.108, lod);
        const data = (b as unknown as TestRecipe).data;
        assert.ok((data.box?.m.length ?? 0) > 0);
        for (const part of Object.values(data)) if (part) assert.ok(part.m.every(Number.isFinite));
      }
});
