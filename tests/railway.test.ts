import test from 'node:test';
import assert from 'node:assert/strict';
import { Scene } from 'three';
import { City, N, TILE } from '../src/shared/sim.ts';
import { footprint } from '../src/ui/map.ts';
import { trainLines, pointOnPath } from '../src/render/transport/routes.ts';
import { viaductHeight, VIADUCT_HEIGHT } from '../src/render/transport/viaduct.ts';
import { makeChunk } from '../src/render/models.ts';
import { Motion } from '../src/render/motion.ts';

interface TestMotion {
  routes: unknown[];
  undergroundTrains: { skyRail?: boolean }[];
  batches: {
    meshes: Record<string, { count: number; instanceMatrix: { array: Float32Array } }>;
  };
  refresh(city: City, chunks: unknown[]): void;
  update(t: number, mode: string, transit: boolean): void;
}

const i = 65 * N + 80;
function build(city: City, tool: number, a: number, b = a) {
  const result = city.build(tool, footprint(tool, a, b));
  assert.equal(result.error, '');
  return result;
}

test('A single train travels from elevated station through express track into subway', () => {
  const city = new City(false);
  build(city, TILE.ELEVATED_RAIL, i - 5, i);
  build(city, TILE.TRAIN_STATION, i - 5);
  build(city, TILE.HIGH_SPEED, i + 1, i + 4);
  build(city, TILE.SUBWAY_TUNNEL, i + 4, i + 4 + 4 * N);
  build(city, TILE.SUBWAY_STATION, i + 4 + 4 * N);
  const loaded = City.load(city.save());
  for (const c of [city, loaded]) {
    assert.equal(c.stats.activeStops, 2);
    assert.equal(c.stats.fastTrack, 4);
    assert.equal(c.stats.elevatedRails, 6);
    assert.equal(c.railRamps[i], 1);
    assert.equal(c.portals[i + 4], 1);
    assert.equal(viaductHeight(c, 79.5, 65, i), VIADUCT_HEIGHT);
    assert.equal(viaductHeight(c, 80.5, 65, i), 0);
    const lines = trainLines(c, [i - 5 + 2 * N * N]);
    assert.equal(lines.length, 1);
    const { path } = lines[0];
    assert.ok((path.express ?? 0) > 0);
    assert.ok(pointOnPath(path, 0).skyRail);
    assert.ok(pointOnPath(path, path.length).underground);
    let last = pointOnPath(path, 0, true, c);
    for (let d = 0.025; d < path.length; d += 0.025) {
      const next = pointOnPath(path, d, true, c);
      assert.ok(Math.hypot(last.x - next.x, last.z - next.z) < 0.026);
      last = next;
    }
  }
});

test('A through-track crossing stays separate until the player builds a portal', () => {
  const c = new City(false);
  build(c, TILE.RAIL, i - 3, i + 3);
  build(c, TILE.SUBWAY_TUNNEL, i - 3 * N, i + 3 * N);
  build(c, TILE.TRAIN_STATION, i - 3);
  build(c, TILE.SUBWAY_STATION, i + 3 * N);
  assert.equal(c.stats.activeStops, 0);
  assert.equal(c.portals[i], 0);
  build(c, TILE.PORTAL, i);
  assert.equal(c.stats.activeStops, 2);
  assert.ok(c.quote(TILE.TRAIN_STATION, [i]).error);
  assert.equal(City.load(c.save()).stats.activeStops, 2);
  assert.ok(c.undo());
  assert.equal(c.stats.activeStops, 0);
  assert.equal(c.under[i], TILE.SUBWAY_TUNNEL);
});

test('Express upgrade preserves stations and connecting standard tracks do not downgrade it', () => {
  const c = new City(false);
  build(c, TILE.RAIL, i, i + 3);
  build(c, TILE.TRAIN_STATION, i);
  build(c, TILE.HIGH_SPEED, i, i + 3);
  assert.equal(c.type[i], TILE.TRAIN_STATION);
  assert.equal(c.stats.fastTrack, 4);
  const extension = build(c, TILE.RAIL, i + 3, i + 5);
  assert.equal(extension.cost, 40);
  assert.equal(c.stats.fastTrack, 4);
  assert.ok(c.undo());
  assert.ok(c.undo());
  assert.equal(c.stats.fastTrack, 0);
  assert.equal(c.type[i], TILE.TRAIN_STATION);
});

test('A viaduct crosses a road without descending through traffic', () => {
  const c = new City(false);
  build(c, TILE.ROAD, i - N, i + N);
  build(c, TILE.ELEVATED_RAIL, i - 3, i);
  build(c, TILE.RAIL, i + 1, i + 3);
  assert.equal(c.railRamps[i], 0);
  assert.equal(viaductHeight(c, 80, 65, i), VIADUCT_HEIGHT);
  build(c, TILE.CLEAR, i);
  assert.equal(c.viaduct[i], 0);
  assert.equal(c.type[i], TILE.ROAD);
  assert.ok(c.undo());
  assert.equal(c.viaduct[i], TILE.ELEVATED_RAIL);
});

test('Elevated-only track renders trains above the deck, with no ground railway', () => {
  const c = new City(false);
  build(c, TILE.ELEVATED_RAIL, i, i + 6);
  const chunk = makeChunk(c, 80, 64, 0) as unknown as {
    trains: unknown[];
    data: Record<string, unknown>;
  };
  assert.equal(chunk.trains.length, 7);
  const motion = new Motion(new Scene()) as unknown as TestMotion;
  motion.refresh(c, [{ ...chunk, lod: 0 }]);
  motion.update(1, '2D', true);
  assert.equal(motion.routes.length, 1);
  assert.ok(motion.undergroundTrains.every((car) => car.skyRail));
  const mesh = motion.batches.meshes.box;
  const heights = [];
  for (let k = 0; k < mesh.count; k++) {
    const a = mesh.instanceMatrix.array;
    if (Math.abs(a[16 * k + 14] - 65) < 0.15 && Math.abs(a[16 * k + 12] - 83) < 4)
      heights.push(a[16 * k + 13]);
  }
  assert.ok(heights.length > 5);
  assert.ok(heights.every((y) => y > VIADUCT_HEIGHT));
});
