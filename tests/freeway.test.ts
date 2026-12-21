import test from 'node:test';
import assert from 'node:assert/strict';
import { N, terrainFor } from '../src/shared/world.ts';
const { water } = terrainFor();
import { Recipe } from '../src/render/models.ts';
import {
  ELEVATED_HEIGHT,
  freewayLink,
  freewayHeight,
  freewayRamp,
} from '../src/render/transport/freeway.ts';
import { streetPath, pointOnPath } from '../src/render/transport/routes.ts';

interface RecipeShapeData {
  m: number[] | Float32Array;
  c: number[] | Float32Array;
}

interface TestRecipe {
  data: Record<string, RecipeShapeData>;
  lift?: number;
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

function findDrySpan(z: number, xStart: number, len: number): number {
  for (let x = xStart; x < N - len - 2; x++) {
    let ok = true;
    for (let k = 0; k < len; k++) {
      if (water(x + k, z)) {
        ok = false;
        break;
      }
    }
    if (ok) return x;
  }
  throw new Error(`No dry span of length ${len} on z=${z}`);
}

function findWaterTile() {
  for (let z = 10; z < N - 10; z++) {
    for (let x = 10; x < N - 10; x++) {
      if (water(x, z)) return [x, z];
    }
  }
  throw new Error('Expected at least one water tile');
}

function assertFiniteRecipe(b: Recipe): void {
  const packed = b.pack() as unknown as TestRecipe;
  for (const arr of Object.values(packed.data)) {
    for (const v of arr.m) assert.ok(Number.isFinite(v), 'Expected finite matrix element');
    for (const c of arr.c) assert.ok(Number.isFinite(c), 'Expected finite color element');
  }
}

test('freewayLink detects axis-aware 1-tile and 2-tile endpoints and rejects bridges, underpasses, and unrelated roads', () => {
  const city = makeBlankCity();
  const z = 20;
  const x0 = findDrySpan(z, 20, 10);

  // Build 14 at x0, elevated 15 at x0+1..x0+4, 14 at x0+5
  city.type[idx(x0, z)] = 14;
  for (let k = 1; k <= 4; k++) city.over[idx(x0 + k, z)] = 15;
  city.type[idx(x0 + 5, z)] = 14;

  const westLink = freewayLink(city, idx(x0 + 1, z));
  assert.ok(westLink);
  assert.equal(westLink.target, idx(x0, z));
  assert.equal(westLink.dir, -1);
  assert.equal(westLink.along, true);
  assert.equal(westLink.axis, 1);
  assert.deepEqual(westLink.tiles, [idx(x0 + 1, z), idx(x0 + 2, z)]);

  const eastLink = freewayLink(city, idx(x0 + 4, z));
  assert.ok(eastLink);
  assert.equal(eastLink.target, idx(x0 + 5, z));
  assert.equal(eastLink.dir, 1);
  assert.deepEqual(eastLink.tiles, [idx(x0 + 4, z), idx(x0 + 3, z)]);

  // Mid-span tiles are not endpoints
  assert.equal(freewayLink(city, idx(x0 + 2, z)), null);
  assert.equal(freewayLink(city, idx(x0 + 3, z)), null);
  // Ground tile is not an elevated link site
  assert.equal(freewayLink(city, idx(x0, z)), null);

  // 3-tile elevated span with ramps at both ends shrinks each ramp to 1 tile
  city.over[idx(x0 + 4, z)] = 0;
  city.type[idx(x0 + 4, z)] = 14;
  city.type[idx(x0 + 5, z)] = 0;
  const shortWest = freewayLink(city, idx(x0 + 1, z));
  const shortEast = freewayLink(city, idx(x0 + 3, z));
  assert.ok(shortWest);
  assert.ok(shortEast);
  assert.deepEqual(shortWest.tiles, [idx(x0 + 1, z)]);
  assert.deepEqual(shortEast.tiles, [idx(x0 + 3, z)]);

  // Placing an ordinary street at x0+2 blocks 2-tile ramp and keeps x0+2 as a flat bridge,
  // while x0+1 remains a 1-tile ramp; placing rail/street at x0+1 rejects ramp completely.
  city.over[idx(x0 + 4, z)] = 15;
  city.type[idx(x0 + 4, z)] = 0;
  city.type[idx(x0 + 5, z)] = 14;
  city.type[idx(x0 + 2, z)] = 1; // street under x0+2
  const oneTileBecauseBridge = freewayLink(city, idx(x0 + 1, z));
  assert.ok(oneTileBecauseBridge);
  assert.deepEqual(oneTileBecauseBridge.tiles, [idx(x0 + 1, z)]);

  city.type[idx(x0 + 1, z)] = 17; // rail underpass at endpoint -> must not smash with ramp
  assert.equal(freewayLink(city, idx(x0 + 1, z)), null);
  city.type[idx(x0 + 1, z)] = 1; // ordinary street under endpoint -> bridge, not ramp
  assert.equal(freewayLink(city, idx(x0 + 1, z)), null);
  city.type[idx(x0 + 1, z)] = 0;

  // Crossing under endpoint -> no ramp
  city.crossing[idx(x0 + 1, z)] = 1;
  assert.equal(freewayLink(city, idx(x0 + 1, z)), null);
  city.crossing[idx(x0 + 1, z)] = 0;

  // Unrelated parallel 14 beside elevated endpoint does not connect
  city.type[idx(x0, z)] = 0;
  city.type[idx(x0 + 1, z + 1)] = 14;
  city.type[idx(x0 + 2, z + 1)] = 14;
  assert.equal(freewayLink(city, idx(x0 + 1, z)), null);
  city.type[idx(x0 + 1, z + 1)] = 0;
  city.type[idx(x0 + 2, z + 1)] = 0;

  // Unrelated perpendicular 14 crossing at end of elevated freeway does not connect
  city.type[idx(x0, z)] = 14;
  city.type[idx(x0, z - 1)] = 14;
  city.type[idx(x0, z + 1)] = 14;
  assert.equal(freewayLink(city, idx(x0 + 1, z)), null);

  // Water tile under endpoint stays a bridge
  const [wx, wz] = findWaterTile();
  city.over[idx(wx, wz)] = 15;
  city.over[idx(wx + 1, wz)] = 15;
  city.type[idx(wx - 1, wz)] = 14;
  assert.equal(freewayLink(city, idx(wx, wz)), null);

  // Grid row boundary safety
  city.over[idx(N - 1, 10)] = 15;
  city.over[idx(N - 2, 10)] = 15;
  city.type[idx(0, 11)] = 14;
  assert.equal(freewayLink(city, idx(N - 1, 10)), null);
});

test('freewayLink supports N-S endpoints and elevated 90-degree elbows stay flat', () => {
  const city = makeBlankCity();
  const x = 35;
  const z0 = 20;
  // N-S: 14 at z0, elevated at z0+1..z0+3, elbow at z0+4 turning East to x+1
  city.type[idx(x, z0)] = 14;
  city.over[idx(x, z0 + 1)] = 15;
  city.over[idx(x, z0 + 2)] = 15;
  city.over[idx(x, z0 + 3)] = 15;
  city.over[idx(x, z0 + 4)] = 15;
  city.over[idx(x + 1, z0 + 4)] = 15;

  const link = freewayLink(city, idx(x, z0 + 1));
  assert.ok(link);
  assert.equal(link.along, false);
  assert.equal(link.axis, 2);
  assert.equal(link.dir, -N);
  assert.equal(link.target, idx(x, z0));
  assert.deepEqual(link.tiles, [idx(x, z0 + 1), idx(x, z0 + 2)]);

  // Elbow itself is not an endpoint even if adjacent to 14
  city.type[idx(x, z0 + 5)] = 14;
  assert.equal(freewayLink(city, idx(x, z0 + 4)), null);
});

test('freewayHeight returns smooth 0..0.86 height across 1-tile and 2-tile ramps and stays axis-aware', () => {
  const city = makeBlankCity();
  const z = 20;
  const x0 = findDrySpan(z, 20, 8);

  // 2-tile ramp on West end (x0+1, x0+2), flat bridge at x0+3, 1-tile ramp on East end?
  // Let's make 14 at x0, over=15 at x0+1..x0+4, 14 at x0+5
  city.type[idx(x0, z)] = 14;
  for (let k = 1; k <= 4; k++) city.over[idx(x0 + k, z)] = 15;
  city.type[idx(x0 + 5, z)] = 14;

  // Ground tile
  assert.equal(freewayHeight(city, x0, z, true), 0);

  // West 2-tile ramp: x0+1 goes 0 -> 0.43, x0+2 goes 0.43 -> 0.86
  assert.ok(Math.abs(freewayHeight(city, x0 + 0.51, z, true) - 0) < 0.02);
  assert.ok(Math.abs(freewayHeight(city, x0 + 1, z, true) - 0.215) < 1e-9);
  assert.ok(Math.abs(freewayHeight(city, x0 + 1.49, z, true) - 0.43) < 0.02);
  assert.ok(Math.abs(freewayHeight(city, x0 + 1.51, z, true) - 0.43) < 0.02);
  assert.ok(Math.abs(freewayHeight(city, x0 + 2, z, true) - 0.645) < 1e-9);
  assert.ok(Math.abs(freewayHeight(city, x0 + 2.49, z, true) - 0.86) < 0.02);

  // East 2-tile ramp: x0+3 goes 0.86 -> 0.43, x0+4 goes 0.43 -> 0
  assert.ok(Math.abs(freewayHeight(city, x0 + 3, z, true) - 0.645) < 1e-9);
  assert.ok(Math.abs(freewayHeight(city, x0 + 4, z, true) - 0.215) < 1e-9);

  // Wrong axis on straight elevated / ramp returns 0 (underpass protection)
  assert.equal(freewayHeight(city, x0 + 1, z, false), 0);

  // 1-tile ramp when x0+2 has a street underneath
  city.type[idx(x0 + 2, z)] = 1;
  assert.ok(Math.abs(freewayHeight(city, x0 + 0.5, z, true) - 0) < 1e-9);
  assert.ok(Math.abs(freewayHeight(city, x0 + 1, z, true) - ELEVATED_HEIGHT * 0.5) < 1e-9);
  assert.ok(Math.abs(freewayHeight(city, x0 + 1.49, z, true) - ELEVATED_HEIGHT) < 0.02);
  // x0+2 is now a flat bridge at 0.86 for E-W, 0 for N-S underpass
  assert.equal(freewayHeight(city, x0 + 2, z, true), ELEVATED_HEIGHT);
  assert.equal(freewayHeight(city, x0 + 2, z, false), 0);
});

test('freewayRamp emits tapered ramp geometry and 90-degree elevated elbow curves', () => {
  const city = makeBlankCity();
  const z = 25;
  const x0 = findDrySpan(z, 20, 10);

  // E-W: 14 at x0, over=15 at x0+1..x0+4, elbow at x0+5 turning South to z+1..z+2
  city.type[idx(x0, z)] = 14;
  for (let k = 1; k <= 5; k++) city.over[idx(x0 + k, z)] = 15;
  city.over[idx(x0 + 5, z + 1)] = 15;
  city.over[idx(x0 + 5, z + 2)] = 15;
  city.type[idx(x0 + 6, z)] = 0;

  // Put street under x0+3 so x0+1..x0+2 is a 2-tile ramp and x0+3 is flat bridge
  city.type[idx(x0 + 3, z)] = 1;

  for (const lod of [0, 1, 2]) {
    const b1 = new Recipe();
    const d1 = (b1 as unknown as TestRecipe).data;
    assert.equal(freewayRamp(b1, city, x0 + 1, z, idx(x0 + 1, z), lod), true);
    assert.ok((d1.asphalt?.c.length ?? 0) > 0);
    assert.ok((d1.box?.c.length ?? 0) > 0);
    assert.ok((d1.wedge?.c.length ?? 0) > 0);
    assertFiniteRecipe(b1);

    const b2 = new Recipe();
    const d2 = (b2 as unknown as TestRecipe).data;
    assert.equal(freewayRamp(b2, city, x0 + 2, z, idx(x0 + 2, z), lod), true);
    assert.ok((d2.asphalt?.c.length ?? 0) > 0);
    assert.ok((d2.box?.c.length ?? 0) > 0);
    assertFiniteRecipe(b2);

    // Bridge tile returns false
    const bBridge = new Recipe();
    assert.equal(freewayRamp(bBridge, city, x0 + 3, z, idx(x0 + 3, z), lod), false);
    assert.deepEqual(Object.keys(bBridge.data), []);

    // Flat straight tile returns false
    const bFlat = new Recipe();
    assert.equal(freewayRamp(bFlat, city, x0 + 4, z, idx(x0 + 4, z), lod), false);
    assert.deepEqual(Object.keys(bFlat.data), []);

    // Elevated elbow returns true and emits lifted curved road + piers without mutating b.lift
    const bElbow = new Recipe();
    const elbowRef = bElbow as unknown as TestRecipe;
    elbowRef.lift = 0.25;
    assert.equal(freewayRamp(bElbow, city, x0 + 5, z, idx(x0 + 5, z), lod), true);
    assert.equal(elbowRef.lift, 0.25);
    assert.ok((elbowRef.data.asphalt?.c.length ?? 0) > 0);
    assert.ok((elbowRef.data.box?.c.length ?? 0) > 0);
    assertFiniteRecipe(bElbow);
  }
});

test('streetPath seamlessly transitions between ground 14, ramps, elevated 15, and elevated elbows', () => {
  const city = makeBlankCity();
  const z = 30;
  const x0 = findDrySpan(z, 20, 12);

  // Build route: 14 (x0..x0+1) -> ramp/elevated 15 (x0+2..x0+5) -> elbow (x0+5, z) ->
  // South (x0+5, z+1..z+2) -> ramp (x0+5, z+2) -> ground 14 (x0+5, z+3..z+4)
  city.type[idx(x0, z)] = 14;
  city.type[idx(x0 + 1, z)] = 14;
  city.over[idx(x0 + 2, z)] = 15;
  city.over[idx(x0 + 3, z)] = 15;
  city.over[idx(x0 + 4, z)] = 15;
  city.over[idx(x0 + 5, z)] = 15;
  city.over[idx(x0 + 5, z + 1)] = 15;
  city.over[idx(x0 + 5, z + 2)] = 15;
  city.type[idx(x0 + 5, z + 3)] = 14;
  city.type[idx(x0 + 5, z + 4)] = 14;

  // Put a cross-street under x0+4 to ensure bridge works cleanly mid-route
  city.type[idx(x0 + 4, z - 1)] = 1;
  city.type[idx(x0 + 4, z)] = 1;
  city.type[idx(x0 + 4, z + 1)] = 1;

  const expected = [
    idx(x0, z),
    idx(x0 + 1, z),
    idx(x0 + 2, z),
    idx(x0 + 3, z),
    idx(x0 + 4, z),
    idx(x0 + 5, z),
    idx(x0 + 5, z + 1),
    idx(x0 + 5, z + 2),
    idx(x0 + 5, z + 3),
    idx(x0 + 5, z + 4),
  ];

  const fromGround = streetPath(city, idx(x0, z), true, 14);
  assert.deepEqual(fromGround.ids, expected);
  assert.equal(fromGround.loop, false);
  assert.ok(fromGround.elevated);

  const fromElevated = streetPath(city, idx(x0 + 4, z), true, 15);
  assert.deepEqual(fromElevated.ids, expected);

  // Sample heights in both forward and reverse along the path
  const samples = [0.2, 1.5, 2.0, 3.0, 4.0, 5.0, 6.5, 7.5, 8.5];
  for (const dist of samples) {
    const sFwd = pointOnPath(fromGround, dist, true);
    const sRev = pointOnPath(fromGround, dist, false);
    assert.ok(Number.isFinite(sFwd.x) && Number.isFinite(sFwd.z) && Number.isFinite(sFwd.heading));
    assert.ok(Math.abs(Math.abs(sRev.heading - sFwd.heading) - Math.PI) < 1e-6);
    const along = Math.abs(Math.cos(sFwd.heading)) > 0.707;
    const h = sFwd.elevated ? freewayHeight(city, sFwd.x, sFwd.z, along) : 0;
    assert.ok(h >= 0 && h <= ELEVATED_HEIGHT + 1e-9);
  }

  // Ground road crossing UNDER elevated bridge x0+4 stays purely on ground road
  const crossStreet = streetPath(city, idx(x0 + 4, z - 1), false, 1);
  assert.deepEqual(crossStreet.ids, [idx(x0 + 4, z - 1), idx(x0 + 4, z), idx(x0 + 4, z + 1)]);
  assert.equal(crossStreet.elevated, undefined);
});

test('streetPath closes mixed 14/15 loops and ignores unrelated parallel 14', () => {
  const city = makeBlankCity();
  // Rectangular closed loop:
  // Top (z=39): ground 14 x=40..44, with N-S approach tiles at (40,40) and (44,40)
  for (let x = 40; x <= 44; x++) city.type[idx(x, 39)] = 14;
  city.type[idx(40, 40)] = 14;
  city.type[idx(44, 40)] = 14;
  city.type[idx(40, 41)] = 14;
  city.type[idx(40, 42)] = 14;
  city.over[idx(40, 43)] = 15;
  city.over[idx(40, 44)] = 15;
  city.over[idx(41, 44)] = 15;
  city.over[idx(42, 44)] = 15;
  city.over[idx(43, 44)] = 15;
  city.over[idx(44, 44)] = 15;
  city.over[idx(44, 43)] = 15;
  city.over[idx(44, 42)] = 15;
  city.over[idx(44, 41)] = 15;
  // Unrelated parallel 14 next to bottom elevated segment:
  city.type[idx(42, 45)] = 14;
  city.type[idx(43, 45)] = 14;

  const loopPath = streetPath(city, idx(42, 39), true, 14);
  assert.equal(loopPath.loop, true);
  assert.equal(loopPath.ids.length, 18);
  assert.equal(loopPath.ids.includes(idx(42, 45)), false);
});
