import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { randomBytes } from 'node:crypto';
import { WebSocket } from 'ws';
import { City, TILE, N } from '../src/shared/sim.ts';
import { BRIDGE_STYLES, isBridgeTool } from '../src/shared/bridgeStyles.ts';
import { attachRooms } from '../server/rooms.ts';
import type { AttachRoomsOptions } from '../server/rooms.ts';
import { AwayService } from '../server/away.ts';
import type { AwayClient } from '../server/away.ts';
import { terrainFor } from '../src/shared/world.ts';

const { water, rugged } = terrainFor();

interface RoomMsg {
  op: string;
  code: string;
  players: Array<{ id: string; name: string }>;
  save: string;
  message: string;
}

interface Waiter {
  resolve: (msg: RoomMsg) => void;
  reject: (err: Error) => void;
}

interface TestClient {
  ws: WebSocket;
  send: (obj: Record<string, unknown>) => void;
  nextMessage: (
    predicate?: ((msg: RoomMsg) => boolean) | null,
    timeoutMs?: number,
  ) => Promise<RoomMsg>;
  close: () => void;
}

interface PilotMsg {
  op: string;
  save: string;
  error: string;
}

function idxAt(x: number, z: number): number {
  return z * N + x;
}

function findWaterRun(city: City, length = 3): number[] {
  for (let z = 5; z < N - 5; z++) {
    for (let x = 5; x < N - length - 5; x++) {
      let ok = true;
      for (let k = 0; k < length; k++) {
        const idx = idxAt(x + k, z);
        if (city.type[idx] !== 0 || !water(x + k, z) || rugged(x + k, z)) {
          ok = false;
          break;
        }
      }
      if (ok) return Array.from({ length }, (_, k) => idxAt(x + k, z));
    }
  }
  throw new Error(`No water run of length ${length} found`);
}

function findLandWaterLandSpan(city: City): { l1: number; w: number; l2: number } {
  for (let z = 5; z < N - 5; z++) {
    for (let x = 5; x < N - 6; x++) {
      const l1 = idxAt(x, z);
      const w = idxAt(x + 1, z);
      const l2 = idxAt(x + 2, z);
      if (
        city.type[l1] === 0 &&
        !water(x, z) &&
        !rugged(x, z) &&
        city.type[w] === 0 &&
        water(x + 1, z) &&
        !rugged(x + 1, z) &&
        city.type[l2] === 0 &&
        !water(x + 2, z) &&
        !rugged(x + 2, z)
      ) {
        return { l1, w, l2 };
      }
    }
  }
  throw new Error('No land-water-land span found');
}

function findClearLand(city: City, count = 1): number[] {
  const found: number[] = [];
  for (let z = 2; z < N - 2 && found.length < count; z++) {
    for (let x = 2; x < N - 2 && found.length < count; x++) {
      const idx = idxAt(x, z);
      if (city.type[idx] === 0 && !water(x, z) && !rugged(x, z)) {
        found.push(idx);
      }
    }
  }
  return found;
}

async function startTestServer(options: AttachRoomsOptions = {}) {
  const server = http.createServer((_req, res) => {
    res.writeHead(404);
    res.end();
  });
  const roomsHandle = attachRooms(server, options);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', () => resolve()));
  const { port } = server.address() as AddressInfo;
  const wsUrl = `ws://127.0.0.1:${port}/city-room`;
  const origin = `http://127.0.0.1:${port}`;
  return {
    wsUrl,
    origin,
    async stop() {
      roomsHandle.close();
      await new Promise<void>((resolve) => server.close(() => resolve()));
    },
  };
}

function connectClient(url: string, headers: Record<string, string> = {}): Promise<TestClient> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url, { headers });
    const queue: RoomMsg[] = [];
    const waiters: Waiter[] = [];

    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString('utf8')) as RoomMsg;
      const w = waiters.shift();
      if (w) w.resolve(msg);
      else queue.push(msg);
    });

    ws.on('close', () => {
      while (waiters.length > 0) waiters.shift()!.reject(new Error('Socket closed'));
    });

    ws.once('open', () => {
      resolve({
        ws,
        send(obj: Record<string, unknown>) {
          ws.send(JSON.stringify(obj));
        },
        nextMessage(predicate: ((msg: RoomMsg) => boolean) | null = null, timeoutMs = 3000) {
          for (let i = 0; i < queue.length; i++) {
            if (!predicate || predicate(queue[i])) return Promise.resolve(queue.splice(i, 1)[0]);
          }
          return new Promise<RoomMsg>((res, rej) => {
            const timer = setTimeout(() => {
              const idx = waiters.findIndex((w) => w.resolve === wrappedResolve);
              if (idx >= 0) waiters.splice(idx, 1);
              rej(new Error('Timed out waiting for WebSocket message'));
            }, timeoutMs);
            const wrappedResolve = (msg: RoomMsg) => {
              if (predicate && !predicate(msg)) {
                queue.push(msg);
                waiters.push({ resolve: wrappedResolve, reject: wrappedReject });
                return;
              }
              clearTimeout(timer);
              res(msg);
            };
            const wrappedReject = (err: Error) => {
              clearTimeout(timer);
              rej(err);
            };
            waiters.push({ resolve: wrappedResolve, reject: wrappedReject });
          });
        },
        close() {
          if (ws.readyState === WebSocket.OPEN || ws.readyState === WebSocket.CONNECTING) {
            ws.close();
          }
        },
      });
    });

    ws.once('error', reject);
  });
}

test('Bridge style arrays initialize to zero and shared constants match contract', () => {
  assert.deepEqual(BRIDGE_STYLES, ['Auto', 'Beam', 'Golden Gate', 'Cable-stayed', 'Arch', 'Truss']);
  for (const t of [1, 12, 13, 14, 15, 17, 36, 46]) {
    assert.equal(isBridgeTool(t), true, `Expected tool ${t} to be a bridge tool`);
  }
  for (const t of [0, 2, 5, 16, 18, 19, 20, 37]) {
    assert.equal(isBridgeTool(t), false, `Expected tool ${t} not to be a bridge tool`);
  }

  const city = new City(false);
  assert.ok(city.bridgeStyle instanceof Uint8Array);
  assert.ok(city.upperBridgeStyle instanceof Uint8Array);
  assert.equal(city.bridgeStyle.length, N * N);
  assert.equal(city.upperBridgeStyle.length, N * N);
  assert.equal(
    city.bridgeStyle.every((v) => v === 0),
    true,
  );
  assert.equal(
    city.upperBridgeStyle.every((v) => v === 0),
    true,
  );
});

test('Invalid bridgeStyle IDs are rejected cleanly by quote and build', () => {
  const city = new City(false);
  city.money = 50000;
  const [wIdx] = findWaterRun(city, 1);
  const rev0 = city.revision;

  for (const bad of [-1, 6, 99, 1.5, NaN, Infinity, 'Arch', null, {}]) {
    const styleArg = bad as unknown as number;
    const q = city.quote(TILE.ROAD, [wIdx], 1, styleArg);
    assert.ok(q.error.length > 0, `quote should reject style ${String(bad)}`);
    const b = city.build(TILE.ROAD, [wIdx], 1, styleArg);
    assert.ok(b.error.length > 0, `build should reject style ${String(bad)}`);
    const nonBridge = city.quote(TILE.SUBWAY_TUNNEL, [wIdx], 1, styleArg);
    assert.ok(
      nonBridge.error.length > 0,
      `non-bridge quote should still reject invalid ${String(bad)}`,
    );
  }

  assert.equal(city.type[wIdx], 0);
  assert.equal(city.bridgeStyle[wIdx], 0);
  assert.equal(city.money, 50000);
  assert.equal(city.revision, rev0);
});

test('Bridge styles apply only to water tiles and have no land, civic, or topology impact', () => {
  const city = new City(true);
  city.money = 100000;
  const { l1, w, l2 } = findLandWaterLandSpan(city);

  const res = city.build(TILE.AVENUE, [l1, w, l2], 1, 2);
  assert.equal(res.error, '');
  assert.deepEqual(res.tiles, [l1, w, l2]);
  assert.equal(city.bridgeStyle[l1], 0);
  assert.equal(city.bridgeStyle[w], 2);
  assert.equal(city.bridgeStyle[l2], 0);

  // Redrawing on land with a nonzero style must not restyle land
  assert.ok(city.quote(TILE.AVENUE, [l1], 1, 3).error.length > 0);

  // Non-bridge tools do not alter bridgeStyle even with valid nonzero style
  const sub = city.build(TILE.SUBWAY_TUNNEL, [w], 1, 4);
  assert.equal(sub.error, '');
  assert.equal(city.bridgeStyle[w], 2);
  assert.equal(city.upperBridgeStyle[w], 0);

  // Elevated freeway across land + water applies upperBridgeStyle only on water
  const elev = city.build(TILE.ELEVATED_FREEWAY, [l1, w, l2], 1, 5);
  assert.equal(elev.error, '');
  assert.equal(city.upperBridgeStyle[l1], 0);
  assert.equal(city.upperBridgeStyle[w], 5);
  assert.equal(city.upperBridgeStyle[l2], 0);
  assert.equal(city.bridgeStyle[w], 2);

  // Style-only change must not alter landValue, happiness, pop, bridges, or _topoHash
  const topoBefore = city._topoHash;
  const landValueBefore = city.stats.conditions.landValue;
  const happyBefore = city.stats.happy;
  const popBefore = city.stats.pop;
  const bridgesBefore = city.stats.bridges;
  const revBefore = city.revision;

  const restyle = city.build(TILE.AVENUE, [w], 1, 3);
  assert.equal(restyle.error, '');
  assert.equal(restyle.cost, 0);
  assert.equal(city.bridgeStyle[w], 3);
  assert.equal(city.upperBridgeStyle[w], 5);
  assert.equal(city.revision, revBefore + 1);
  assert.equal(city._topoHash, topoBefore);
  assert.equal(city.stats.conditions.landValue, landValueBefore);
  assert.equal(city.stats.happy, happyBefore);
  assert.equal(city.stats.pop, popBefore);
  assert.equal(city.stats.bridges, bridgesBefore);
});

test('Supports roads, rail, high speed, elevated freeway, elevated rail, upgrades, and free restyling', () => {
  const city = new City(false);
  city.money = 100000;
  const [w1, w2, w3, w4] = findWaterRun(city, 4);

  // 1. Road -> Avenue (omitted keeps) -> Freeway (nonzero updates) -> free restyle with $0
  assert.equal(city.build(TILE.ROAD, [w1], 1, 2).error, '');
  assert.equal(city.bridgeStyle[w1], 2);

  assert.equal(city.build(TILE.AVENUE, [w1]).error, '');
  assert.equal(city.type[w1], TILE.AVENUE);
  assert.equal(city.bridgeStyle[w1], 2);

  assert.equal(city.build(TILE.FREEWAY, [w1], 1, 4).error, '');
  assert.equal(city.type[w1], TILE.FREEWAY);
  assert.equal(city.bridgeStyle[w1], 4);

  const savedMoney = city.money;
  city.money = 0;
  const freeQuote = city.quote(TILE.FREEWAY, [w1], 1, 5);
  assert.equal(freeQuote.error, '');
  assert.equal(freeQuote.cost, 0);
  assert.deepEqual(freeQuote.tiles, [w1]);

  const freeBuild = city.build(TILE.FREEWAY, [w1], 1, 5);
  assert.equal(freeBuild.error, '');
  assert.equal(freeBuild.cost, 0);
  assert.equal(city.type[w1], TILE.FREEWAY);
  assert.equal(city.bridgeStyle[w1], 5);
  assert.equal(city.money, 0);

  // Redrawing same style or Auto (0) is a no-op
  assert.ok(city.quote(TILE.FREEWAY, [w1], 1, 5).error.length > 0);
  assert.ok(city.quote(TILE.FREEWAY, [w1], 1, 0).error.length > 0);
  city.money = savedMoney;

  // 2. Rail -> High-speed (omitted keeps) -> High-speed restyle preserves fast=1
  assert.equal(city.build(TILE.RAIL, [w2], 1, 1).error, '');
  assert.equal(city.type[w2], TILE.RAIL);
  assert.equal(city.fast[w2], 0);
  assert.equal(city.bridgeStyle[w2], 1);

  // Ordinary rail cannot restyle express track or downgrade it
  assert.equal(city.build(TILE.HIGH_SPEED, [w2]).error, '');
  assert.equal(city.fast[w2], 1);
  assert.equal(city.bridgeStyle[w2], 1);
  assert.ok(city.quote(TILE.RAIL, [w2], 1, 3).error.length > 0);

  // Redrawing HIGH_SPEED over HIGH_SPEED restyles freely and preserves fast=1
  const hsRestyle = city.build(TILE.HIGH_SPEED, [w2], 1, 3);
  assert.equal(hsRestyle.error, '');
  assert.equal(hsRestyle.cost, 0);
  assert.equal(city.fast[w2], 1);
  assert.equal(city.type[w2], TILE.RAIL);
  assert.equal(city.bridgeStyle[w2], 3);

  // 3. Elevated freeway on w3 (with surface road underneath)
  assert.equal(city.build(TILE.ROAD, [w3], 1, 2).error, '');
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [w3], 1, 4).error, '');
  assert.equal(city.bridgeStyle[w3], 2);
  assert.equal(city.upperBridgeStyle[w3], 4);

  const efRestyle = city.build(TILE.ELEVATED_FREEWAY, [w3], 1, 1);
  assert.equal(efRestyle.error, '');
  assert.equal(efRestyle.cost, 0);
  assert.equal(city.over[w3], TILE.ELEVATED_FREEWAY);
  assert.equal(city.upperBridgeStyle[w3], 1);
  assert.equal(city.bridgeStyle[w3], 2);

  // 4. Elevated rail on w4 (with surface rail underneath)
  assert.equal(city.build(TILE.RAIL, [w4], 1, 3).error, '');
  assert.equal(city.build(TILE.ELEVATED_RAIL, [w4], 1, 5).error, '');
  assert.equal(city.viaduct[w4], TILE.ELEVATED_RAIL);
  assert.equal(city.bridgeStyle[w4], 3);
  assert.equal(city.upperBridgeStyle[w4], 5);

  const erRestyle = city.build(TILE.ELEVATED_RAIL, [w4], 1, 2);
  assert.equal(erRestyle.error, '');
  assert.equal(erRestyle.cost, 0);
  assert.equal(city.viaduct[w4], TILE.ELEVATED_RAIL);
  assert.equal(city.upperBridgeStyle[w4], 2);
  assert.equal(city.bridgeStyle[w4], 3);
});

test('One-way single-click restyle preserves direction and crossing restyle preserves crossing & fast', () => {
  const city = new City(false);
  city.money = 100000;
  const [w1, w2] = findWaterRun(city, 2);
  const z = Math.floor(w1 / N);
  const x = w1 % N;
  assert.equal(w2, w1 + 1);

  // Drag West (w2 -> w1) so dir is 2 (West)
  assert.equal(city.build(TILE.ONE_WAY, [w2, w1], 1, 2).error, '');
  assert.equal(city.dir[w1], 2);
  assert.equal(city.dir[w2], 2);
  assert.equal(city.bridgeStyle[w1], 2);

  // Single-click restyle on w1 MUST preserve dir === 2 and cost 0
  const single = city.build(TILE.ONE_WAY, [w1], 1, 4);
  assert.equal(single.error, '');
  assert.equal(single.cost, 0);
  assert.equal(city.dir[w1], 2);
  assert.equal(city.bridgeStyle[w1], 4);

  // Dragging in SAME direction (West) is also a free restyle
  const sameDrag = city.build(TILE.ONE_WAY, [w2, w1], 1, 5);
  assert.equal(sameDrag.error, '');
  assert.equal(sameDrag.cost, 0);
  assert.equal(city.dir[w1], 2);
  assert.equal(city.dir[w2], 2);
  assert.equal(city.bridgeStyle[w1], 5);
  assert.equal(city.bridgeStyle[w2], 5);

  // Dragging in OPPOSITE direction (East) reorients, costs normal bridge fee, keeps style if 0
  const reorient = city.build(TILE.ONE_WAY, [w1, w2], 1, 0);
  assert.equal(reorient.error, '');
  assert.ok(reorient.cost > 0);
  assert.equal(city.dir[w1], 0);
  assert.equal(city.bridgeStyle[w1], 5);

  // Crossing (road + high-speed rail) on water: pure restyle preserves crossing, dir, fast
  const north = idxAt(x, z - 1);
  const south = idxAt(x, z + 1);
  if (!rugged(x, z - 1) && !rugged(x, z + 1)) {
    assert.equal(city.build(TILE.HIGH_SPEED, [north, w1, south], 1, 3).error, '');
    assert.equal(city.crossing[w1], 2);
    assert.equal(city.fast[w1], 1);
    assert.equal(city.bridgeStyle[w1], 3);

    // Restyle crossing via ONE_WAY single click preserves crossing=2, fast=1, dir=0
    const restyleCross = city.build(TILE.ONE_WAY, [w1], 1, 1);
    assert.equal(restyleCross.error, '');
    assert.equal(restyleCross.cost, 0);
    assert.equal(city.crossing[w1], 2);
    assert.equal(city.fast[w1], 1);
    assert.equal(city.dir[w1], 0);
    assert.equal(city.bridgeStyle[w1], 1);

    // Restyle crossing via HIGH_SPEED preserves crossing=2, fast=1, type=ONE_WAY
    const restyleCrossRail = city.build(TILE.HIGH_SPEED, [w1], 1, 4);
    assert.equal(restyleCrossRail.error, '');
    assert.equal(restyleCrossRail.cost, 0);
    assert.equal(city.type[w1], TILE.ONE_WAY);
    assert.equal(city.crossing[w1], 2);
    assert.equal(city.fast[w1], 1);
    assert.equal(city.bridgeStyle[w1], 4);

    // 1st demolish clears crossing -> leaves RAIL and keeps bridgeStyle=4; 2nd clears RAIL & bridgeStyle
    assert.equal(city.build(TILE.CLEAR, [w1]).error, '');
    assert.equal(city.crossing[w1], 0);
    assert.equal(city.type[w1], TILE.RAIL);
    assert.equal(city.bridgeStyle[w1], 4);
    assert.equal(city.build(TILE.CLEAR, [w1]).error, '');
    assert.equal(city.type[w1], 0);
    assert.equal(city.bridgeStyle[w1], 0);
  }

  // Pure restyle on road bridge with bus stop preserves bus stop
  assert.equal(city.build(TILE.BUS_STOP, [w2]).error, '');
  const restyleWithBus = city.build(TILE.ONE_WAY, [w2], 1, 2);
  assert.equal(restyleWithBus.error, '');
  assert.equal(restyleWithBus.cost, 0);
  assert.equal(city.bus[w2], TILE.BUS_STOP);
  assert.equal(city.bridgeStyle[w2], 2);
});

test('Layered demolition and undo preserve and restore bridgeStyle and upperBridgeStyle', () => {
  const city = new City(false);
  city.money = 100000;
  const [w1, w2] = findWaterRun(city, 2);

  // Build surface road (style 2) + bus stop + elevated freeway (style 4) + subway tunnel on w1
  assert.equal(city.build(TILE.ROAD, [w1], 1, 2).error, '');
  assert.equal(city.build(TILE.BUS_STOP, [w1]).error, '');
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [w1], 1, 4).error, '');
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, [w1]).error, '');

  // Restyle both layers then undo restyle
  assert.equal(city.build(TILE.ROAD, [w1], 1, 5).error, '');
  assert.equal(city.bridgeStyle[w1], 5);
  assert.equal(city.undo(), true);
  assert.equal(city.bridgeStyle[w1], 2);

  // 1st demolish clears elevated freeway & upperBridgeStyle, keeps surface bridgeStyle
  assert.equal(city.build(TILE.CLEAR, [w1]).error, '');
  assert.equal(city.over[w1], 0);
  assert.equal(city.upperBridgeStyle[w1], 0);
  assert.equal(city.bridgeStyle[w1], 2);

  // Undo restores elevated freeway & upperBridgeStyle=4
  assert.equal(city.undo(), true);
  assert.equal(city.over[w1], TILE.ELEVATED_FREEWAY);
  assert.equal(city.upperBridgeStyle[w1], 4);
  assert.equal(city.bridgeStyle[w1], 2);

  // Clear all 4 layers in order
  assert.equal(city.build(TILE.CLEAR, [w1]).error, ''); // over
  assert.equal(city.build(TILE.CLEAR, [w1]).error, ''); // bus
  assert.equal(city.bridgeStyle[w1], 2);
  assert.equal(city.build(TILE.CLEAR, [w1]).error, ''); // under
  assert.equal(city.bridgeStyle[w1], 2);
  assert.equal(city.build(TILE.CLEAR, [w1]).error, ''); // surface
  assert.equal(city.type[w1], 0);
  assert.equal(city.bridgeStyle[w1], 0);

  // Undo surface demolish restores road & bridgeStyle=2
  assert.equal(city.undo(), true);
  assert.equal(city.type[w1], TILE.ROAD);
  assert.equal(city.bridgeStyle[w1], 2);

  // Elevated rail + surface rail layered demolish on w2
  assert.equal(city.build(TILE.RAIL, [w2], 1, 3).error, '');
  assert.equal(city.build(TILE.ELEVATED_RAIL, [w2], 1, 5).error, '');
  assert.equal(city.build(TILE.CLEAR, [w2]).error, '');
  assert.equal(city.viaduct[w2], 0);
  assert.equal(city.upperBridgeStyle[w2], 0);
  assert.equal(city.bridgeStyle[w2], 3);
  assert.equal(city.build(TILE.CLEAR, [w2]).error, '');
  assert.equal(city.type[w2], 0);
  assert.equal(city.bridgeStyle[w2], 0);
});

test('refresh detects style-only external edits and save/load preserves fidelity and backward compatibility', () => {
  const city = new City(false);
  city.money = 100000;
  const [w1, w2] = findWaterRun(city, 2);

  assert.equal(city.build(TILE.ROAD, [w1], 1, 2).error, '');
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [w1], 1, 4).error, '');
  assert.equal(city.build(TILE.ELEVATED_RAIL, [w2], 1, 3).error, '');

  const rev0 = city.revision;
  const hash0 = city._gridHash;
  const topo0 = city._topoHash;

  city.bridgeStyle[w1] = 5;
  city.refresh();
  assert.equal(city.revision, rev0 + 1);
  assert.notEqual(city._gridHash, hash0);
  assert.equal(city._topoHash, topo0);

  const hash1 = city._gridHash;
  city.upperBridgeStyle[w2] = 1;
  city.refresh();
  assert.equal(city.revision, rev0 + 2);
  assert.notEqual(city._gridHash, hash1);

  // Full save fidelity
  const saved = city.save();
  const loaded = City.load(saved);
  assert.equal(loaded.revision, city.revision);
  assert.equal(loaded._gridHash, city._gridHash);
  assert.equal(loaded.bridgeStyle[w1], 5);
  assert.equal(loaded.upperBridgeStyle[w1], 4);
  assert.equal(loaded.upperBridgeStyle[w2], 1);

  // Backward compatibility: v3 without optional bridgeStyle/upperBridgeStyle
  const parsed = JSON.parse(saved);
  delete parsed.bridgeStyle;
  delete parsed.upperBridgeStyle;
  const legacyV3 = City.load(JSON.stringify(parsed));
  assert.equal(legacyV3.bridgeStyle[w1], 0);
  assert.equal(legacyV3.upperBridgeStyle[w1], 0);

  // Invalid style IDs in save data must throw
  const badSurface = { ...JSON.parse(saved), bridgeStyle: [6, N * N] };
  assert.throws(() => City.load(JSON.stringify(badSurface)), /bridgeStyle/);

  const badUpper = { ...JSON.parse(saved), upperBridgeStyle: [-1, N * N] };
  assert.throws(() => City.load(JSON.stringify(badUpper)), /upperBridgeStyle/);
});

test('Room relay forwards bridgeStyle, rejects invalid IDs, and handles per-player undo', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl, { Origin: srv.origin });
  const c2 = await connectClient(srv.wsUrl, { Origin: srv.origin });
  t.after(() => {
    c1.close();
    c2.close();
  });

  const base = new City(false);
  base.money = 100000;
  const [w1, w2] = findWaterRun(base, 2);

  c1.send({ op: 'create', name: 'Host', save: base.save(), speed: 0 });
  const s1 = await c1.nextMessage((m) => m.op === 'state');
  c2.send({ op: 'join', name: 'Peer', code: s1.code });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state' && m.players.length === 2),
    c2.nextMessage((m) => m.op === 'state' && m.players.length === 2),
  ]);

  // Invalid bridgeStyle rejected
  for (const bad of [-1, 6, 'Arch', null]) {
    c1.send({ op: 'build', tool: TILE.ROAD, indices: [w1], bridgeStyle: bad });
    const err = await c1.nextMessage((m) => m.op === 'error');
    assert.match(err.message, /bridge style/i);
  }

  // Valid build with bridgeStyle=2 synced to both clients
  c1.send({ op: 'build', tool: TILE.ROAD, indices: [w1], bridgeStyle: 2 });
  const [b1, b2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(b1.save).bridgeStyle[w1], 2);
  assert.equal(City.load(b2.save).bridgeStyle[w1], 2);

  // Upgrade without bridgeStyle preserves style=2
  c1.send({ op: 'build', tool: TILE.AVENUE, indices: [w1] });
  const [u1, u2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(u1.save).type[w1], TILE.AVENUE);
  assert.equal(City.load(u1.save).bridgeStyle[w1], 2);
  assert.equal(City.load(u2.save).bridgeStyle[w1], 2);

  // Peer restyles w1 to style=4 for free -> Host cannot undo over Peer's restyle
  c2.send({ op: 'build', tool: TILE.AVENUE, indices: [w1], bridgeStyle: 4 });
  const [r1, r2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(r1.save).bridgeStyle[w1], 4);
  assert.equal(City.load(r2.save).bridgeStyle[w1], 4);

  c1.send({ op: 'undo' });
  const conflict = await c1.nextMessage((m) => m.op === 'error');
  assert.match(conflict.message, /modified/i);

  // Peer undoes restyle -> restores bridgeStyle=2
  c2.send({ op: 'undo' });
  const [pu1, pu2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(pu1.save).bridgeStyle[w1], 2);
  assert.equal(City.load(pu2.save).bridgeStyle[w1], 2);

  // Elevated rail with upperBridgeStyle=5 and undo
  c1.send({ op: 'build', tool: TILE.ELEVATED_RAIL, indices: [w2], bridgeStyle: 5 });
  const [e1] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(e1.save).upperBridgeStyle[w2], 5);

  c1.send({ op: 'undo' });
  const [eu1] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(eu1.save).viaduct[w2], 0);
  assert.equal(City.load(eu1.save).upperBridgeStyle[w2], 0);
});

test('AwayService pilotEdit forwards bridgeStyle, rejects invalid IDs, and supports restyle + undo', (t) => {
  const service = new AwayService({ stepMs: 0 });
  t.after(() => service.close());
  const client: AwayClient = {};
  const send = (msg: Record<string, unknown>): PilotMsg =>
    service.handle(client, msg) as unknown as PilotMsg;

  const base = new City(false);
  base.money = 100000;
  const [w1] = findWaterRun(base, 1);

  const token = randomBytes(32).toString('hex');
  const started = send({
    op: 'awayStart',
    token,
    mode: 'local',
    limit: 6,
    speed: 0,
    save: base.save(),
  });
  assert.equal(started.op, 'awayState');

  // Invalid bridgeStyle rejected
  for (const bad of [-1, 6, 'Arch', null]) {
    const rej = send({
      op: 'pilotEdit',
      command: 'build',
      tool: TILE.ROAD,
      indices: [w1],
      size: 1,
      cost: 25,
      count: 1,
      cleared: 0,
      bridgeStyle: bad,
    });
    assert.equal(rej.op, 'pilotRejected');
    assert.match(rej.error, /bridge style/i);
  }

  // Build road bridge with style=2
  const built = send({
    op: 'pilotEdit',
    command: 'build',
    tool: TILE.ROAD,
    indices: [w1],
    size: 1,
    cost: 25,
    count: 1,
    cleared: 0,
    bridgeStyle: 2,
  });
  assert.equal(built.op, 'pilotUpdate');
  assert.equal(City.load(built.save).bridgeStyle[w1], 2);

  // Free restyle to style=4
  const restyled = send({
    op: 'pilotEdit',
    command: 'build',
    tool: TILE.ROAD,
    indices: [w1],
    size: 1,
    cost: 0,
    count: 1,
    cleared: 0,
    bridgeStyle: 4,
  });
  assert.equal(restyled.op, 'pilotUpdate');
  assert.equal(City.load(restyled.save).bridgeStyle[w1], 4);

  // Undo restores style=2
  const undone = send({ op: 'pilotEdit', command: 'undo' });
  assert.equal(undone.op, 'pilotUpdate');
  assert.equal(City.load(undone.save).bridgeStyle[w1], 2);
});
