import { test } from 'node:test';
import assert from 'node:assert/strict';
import { City, N, TILE } from '../src/shared/sim.ts';
import { footprint } from '../src/ui/map.ts';
import { pointOnPath, streetPath } from '../src/render/transport/routes.ts';
const i = N * 70 + 70;
function corridor(res: number): City {
  const c = new City(false);
  c.money = 1e6;
  c.build(1, footprint(1, i, i + 14));
  c.build(22, [i - 3 * N]);
  c.build(7, [i - 2 * N + 4]);
  for (let k = 0; k < 4; k++) {
    c.build(res, [i + N + k]);
    c.build(11, [i + 11 + N + k]);
  }
  assert.equal(c.stats.traffic, 0);
  assert.equal(c.trips[i + 7], 0);
  for (let j = 0; j < 4; j++) c.tick();
  return c;
}
test('Trip demand follows occupants, not painted land or unused roads', () => {
  const results = [TILE.RES, TILE.MED_RES, TILE.DENSE_RES].map(corridor);
  const [low, medium, high] = results.map((c) => c.traffic[i + 7]);
  console.log('Low, medium and high congestion in %', low, medium, high);
  assert.ok(low > 0 && low < medium && medium < high);
  const c = results[2],
    before = c.stats.traffic;
  const extra = i - 10 * N;
  c.build(14, footprint(14, extra, extra + 14));
  assert.equal(c.stats.traffic, before);
  assert.equal(c.traffic[extra + 6], 0);
  assert.equal(c.traffic[i + 7], high);
  c.build(13, footprint(13, i + 6, i + 8));
  assert.ok(c.traffic[i + 7] < high);
  assert.deepEqual(City.load(c.save()).traffic, c.traffic);
});
test('Only linked transit stops relieve their local commuter corridor', () => {
  const c = corridor(TILE.DENSE_RES);
  const original = c.trips[i + 7];
  c.build(16, [i + 1]);
  assert.equal(c.trips[i + 7], original);
  c.build(16, [i + 12]);
  assert.ok(c.trips[i + 7] < original);
  assert.ok(c.stats.riders > 0);
  c.undo();
  assert.equal(c.trips[i + 7], original);
});
test('Elevated bypass carries traffic through its ramps without a phantom ground link', () => {
  const c = corridor(TILE.DENSE_RES);
  c.build(0, footprint(0, i + 5, i + 9));
  c.build(14, [i + 4, i + 10]);
  c.build(15, footprint(15, i + 5, i + 9));
  assert.equal(c.traffic[i + 7], 0);
  assert.ok(c.elevatedTraffic[i + 7] > 0);
  const path = streetPath(c, i, true, TILE.ROAD);
  assert.ok(pointOnPath(path, 7).elevated);
  c.build(TILE.CLEAR, [i + 7]);
  assert.equal(c.trips[i + 7], 0);
});
