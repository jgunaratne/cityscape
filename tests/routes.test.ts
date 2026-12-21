import test from 'node:test';
import assert from 'node:assert/strict';
import { City, N } from '../src/shared/sim.ts';
import { trainLines, pointOnPath, streetPath } from '../src/render/transport/routes.ts';
import { trainMotion } from '../src/render/motion.ts';
import { freewayHeight, freewayLink } from '../src/render/transport/freeway.ts';
import { roadHeight } from '../src/render/transport/transport.ts';
import { footprint } from '../src/ui/map.ts';
import { laneOffset } from '../src/render/transport/transitions.ts';
const i = 65 * N + 80;
function line(c: City, t: number, from: number, to: number): void {
  const p = footprint(t, from, to);
  assert.equal(c.build(t, p).error, '');
}
test('L-shaped station service samples a continuous curve in both travel directions', () => {
  const c = new City(false);
  line(c, 17, i - 5, i);
  line(c, 17, i, i + 6 * N);
  c.build(18, [i - 5, i + 6 * N]);
  const [route] = trainLines(c, [i - 1]);
  assert.equal(route.path.ids.length, 12);
  assert.equal(c.stats.activeStops, 2);
  const p = route.path;
  let last = pointOnPath(p, 0);
  let corner = false;
  for (let v = 0.025; v < p.length; v += 0.025) {
    const next = pointOnPath(p, v),
      reverse = pointOnPath(p, v, false);
    assert.ok(Math.hypot(last.x - next.x, last.z - next.z) < 0.026);
    assert.ok(Math.abs(reverse.heading - next.heading - Math.PI) < 1e-6);
    if (Math.abs(Math.sin(next.heading * 2)) > 0.9) corner = true;
    last = next;
  }
  assert.ok(corner);
  assert.ok(last.z > 70.96);
});
test('Routes turn onto branches at a four-way junction, loops stay connected', () => {
  const c = new City(false);
  line(c, 17, i - 4, i + 4);
  line(c, 17, i - 3 * N, i + 3 * N);
  const routes = trainLines(c, [i]);
  assert.equal(routes.length, 2);
  for (const { path } of routes) {
    const k = path.ids.indexOf(i);
    assert.notEqual(Math.abs(path.ids[k - 1] - i), Math.abs(path.ids[k + 1] - i));
  }
  const ring = new City(false);
  for (const [a, b] of [
    [i, i + 4],
    [i + 4, i + 4 + 4 * N],
    [i + 4 + 4 * N, i + 4 * N],
    [i + 4 * N, i],
  ])
    line(ring, 17, a, b);
  const { path } = trainLines(ring, [i])[0];
  assert.equal(path.loop, true);
  assert.deepEqual(pointOnPath(path, 0), pointOnPath(path, path.length));
});
test('Road heights and lanes join when changing classes, crossing tracks and sharing a ramp endpoint', () => {
  const c = new City(false);
  line(c, 1, i - 8, i - 5);
  line(c, 13, i - 4, i - 2);
  line(c, 14, i - 1, i + 3);
  line(c, 15, i + 3, i + 8);
  assert.ok(laneOffset(c, 75.51, 65, true, 0.8) < laneOffset(c, 76.3, 65, true, 0.8));
  assert.equal(freewayLink(c, i + 3)?.target, i + 2);
  const path = streetPath(c, i - 8, true, 1);
  assert.equal(path.ids.at(-1), i + 8);
  assert.equal(pointOnPath(path, path.length - 0.1).elevated, true);
  assert.ok(freewayHeight(c, 83, 65, true) > 0 && freewayHeight(c, 83, 65, true) < 0.86);
  line(c, 17, i - 4 * N, i + 4 * N);
  assert.ok(roadHeight(c, 80, 65, true) > 0.5);
  assert.equal(roadHeight(c, 80, 65, false), 0);
});

test('Trains run through intermediate stations and dwell at each station stop', () => {
  const c = new City(false);
  c.money = 100_000;
  // Build a straight 11-tile track with an intermediate station in the middle
  // and stations near both ends, plus track continuing beyond.
  line(c, 17, i - 5, i + 5);
  c.build(18, [i - 3]);
  c.build(18, [i]);
  c.build(18, [i + 3]);
  const [service] = trainLines(c, [i - 5]);
  assert.ok(service, 'Expected a single continuous end-to-end train line');
  assert.equal(service.path.ids.length, 11);
  assert.equal(service.path.stops?.length, 3);
  const midStop = service.path.stops![1];
  let sawBefore = false;
  let sawStoppedAtMid = false;
  let sawAfter = false;
  for (let t = 0; t < 20; t += 0.1) {
    const m = trainMotion(service.path, t, 2.5, 0, 1.0);
    if (m.pos < midStop - 1) sawBefore = true;
    if (m.stopped && Math.abs(m.pos - midStop) < 0.05) sawStoppedAtMid = true;
    if (m.pos > midStop + 1) sawAfter = true;
  }
  assert.ok(
    sawBefore && sawStoppedAtMid && sawAfter,
    'Train should stop at and pass through station',
  );
});
