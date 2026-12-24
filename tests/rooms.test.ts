import { deviceId, manageDevice } from '../server/devices.ts';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { WebSocket, WebSocketServer } from 'ws';
import { attachRooms } from '../server/rooms.ts';
import type { AttachRoomsOptions } from '../server/rooms.ts';
import { City, TILE, N } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water } = terrainFor();

interface RoomMsg {
  op: string;
  code: string;
  you: string;
  leader: string;
  players: Array<{ id: string; name: string }>;
  speed: number;
  bot: boolean;
  gemini: boolean;
  save: string;
  activity: string;
  message: string;
  error: string;
  plan: {
    id: string;
    source: string;
    cost: number;
    residents: number;
  };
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

function idxAt(x: number, z: number): number {
  return z * N + x;
}

function findClearLand(city: City, count = 1): number[] {
  const found: number[] = [];
  for (let z = 0; z < N && found.length < count; z++) {
    for (let x = 0; x < N && found.length < count; x++) {
      const idx = idxAt(x, z);
      if (
        city.type[idx] === TILE.CLEAR &&
        !water(x, z) &&
        city.quote(TILE.PARK, [idx]).error === ''
      ) {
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
  const addr = server.address() as AddressInfo;
  const port = addr.port;
  const wsUrl = `ws://127.0.0.1:${port}/city-room`;
  const origin = `http://127.0.0.1:${port}`;

  return {
    server,
    port,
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
      if (w) {
        w.resolve(msg);
      } else {
        queue.push(msg);
      }
    });

    ws.on('close', () => {
      while (waiters.length > 0) {
        waiters.shift()!.reject(new Error('Socket closed before expected message'));
      }
    });

    ws.once('open', () => {
      resolve({
        ws,
        send(obj: Record<string, unknown>) {
          ws.send(JSON.stringify(obj));
        },
        nextMessage(predicate: ((msg: RoomMsg) => boolean) | null = null, timeoutMs = 3000) {
          const checkQueue = (): RoomMsg | null => {
            for (let i = 0; i < queue.length; i++) {
              if (!predicate || predicate(queue[i])) {
                return queue.splice(i, 1)[0];
              }
            }
            return null;
          };

          const immediate = checkQueue();
          if (immediate) return Promise.resolve(immediate);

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

test('upgrade path leaves non-/city-room paths alone and enforces same-host Origin', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());

  // Simulate Vite HMR upgrade handler on /hmr
  const hmrWss = new WebSocketServer({ noServer: true });
  srv.server.on('upgrade', (req, socket, head) => {
    const pathname = new URL(req.url || '/', 'http://localhost').pathname;
    if (pathname === '/hmr') {
      hmrWss.handleUpgrade(req, socket, head, (ws) => {
        ws.send('hmr-ok');
      });
    }
  });
  t.after(() => hmrWss.close());

  // Non-/city-room path succeeds via /hmr handler
  const hmrClient = new WebSocket(`ws://127.0.0.1:${srv.port}/hmr`);
  const hmrMsg = await new Promise((resolve, reject) => {
    hmrClient.once('message', (d) => resolve(d.toString('utf8')));
    hmrClient.once('error', reject);
  });
  assert.equal(hmrMsg, 'hmr-ok');
  hmrClient.close();

  // Cross-origin upgrade to /city-room is rejected
  await assert.rejects(
    connectClient(srv.wsUrl, { Origin: 'https://evil.example' }),
    /403|Unexpected server response/,
  );

  // Same-host origin succeeds
  const okClient = await connectClient(srv.wsUrl, { Origin: srv.origin });
  okClient.send({ op: 'create', name: 'Alice' });
  const state = await okClient.nextMessage((m) => m.op === 'state');
  assert.equal(state.players.length, 1);
  okClient.close();
});

test('two-client sync, invite-only code, build, and per-player undo ownership', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl, { Origin: srv.origin });
  const c2 = await connectClient(srv.wsUrl, { Origin: srv.origin });
  t.after(() => {
    c1.close();
    c2.close();
  });

  c1.send({ op: 'create', name: 'MayorOne', speed: 0 });
  const s1 = await c1.nextMessage((m) => m.op === 'state');
  assert.ok(typeof s1.code === 'string' && s1.code.length >= 8);
  assert.equal(s1.you, s1.leader);
  assert.equal(s1.bot, false);
  assert.equal(s1.speed, 0);
  assert.deepEqual(
    s1.players.map((p) => p.name),
    ['MayorOne'],
  );

  // Bad room code fails cleanly
  c2.send({ op: 'join', name: 'Guest', code: 'WRONG123' });
  const badJoin = await c2.nextMessage((m) => m.op === 'error');
  assert.match(badJoin.message, /not found/i);

  // Join with lowercase/whitespace works
  c2.send({ op: 'join', name: 'GuestTwo', code: ` ${s1.code.toLowerCase()} ` });
  const [j1, j2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state' && m.players.length === 2),
    c2.nextMessage((m) => m.op === 'state' && m.players.length === 2),
  ]);
  assert.equal(j1.you, j1.leader);
  assert.notEqual(j2.you, j2.leader);
  assert.equal(j2.leader, j1.leader);

  const city0 = City.load(j1.save);
  const [tileA, tileB, tileC] = findClearLand(city0, 3);

  // C1 builds road at tileA -> synced to C2
  c1.send({ op: 'build', tool: TILE.ROAD, indices: [tileA] });
  const [b1, b2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(b1.save).type[tileA], TILE.ROAD);
  assert.equal(City.load(b2.save).type[tileA], TILE.ROAD);

  // C2 cannot undo C1's move
  c2.send({ op: 'undo' });
  const undoErr = await c2.nextMessage((m) => m.op === 'error');
  assert.match(undoErr.message, /no recent move/i);

  // C2 builds park at tileB
  c2.send({ op: 'build', tool: TILE.PARK, indices: [tileB] });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);

  // C1 undoes C1's road at tileA; C2's park at tileB remains intact
  c1.send({ op: 'undo' });
  const [u1, u2] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  const afterUndo = City.load(u2.save);
  assert.equal(afterUndo.type[tileA], TILE.CLEAR);
  assert.equal(afterUndo.type[tileB], TILE.PARK);
  assert.equal(City.load(u1.save).type[tileA], TILE.CLEAR);

  // C1 cannot undo a second time ("only undo own latest move")
  c1.send({ op: 'undo' });
  const secondUndoErr = await c1.nextMessage((m) => m.op === 'error');
  assert.match(secondUndoErr.message, /no recent move/i);

  // Overwrite guard: C1 builds RES at tileC, C2 demolishes tileC, C1 cannot undo over C2's demolish
  c1.send({ op: 'build', tool: TILE.RES, indices: [tileC] });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  c2.send({ op: 'build', tool: TILE.CLEAR, indices: [tileC] });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  c1.send({ op: 'undo' });
  const conflictErr = await c1.nextMessage((m) => m.op === 'error');
  assert.match(conflictErr.message, /modified/i);
});

test('leader permissions, server ticks, leader transfer, and pause when empty', async (t) => {
  const srv = await startTestServer({ tickIntervalMs: 240 });
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl);
  const c2 = await connectClient(srv.wsUrl);
  t.after(() => {
    c1.close();
    c2.close();
  });

  c1.send({ op: 'create', name: 'Lead', speed: 0 });
  const s1 = await c1.nextMessage((m) => m.op === 'state');
  c2.send({ op: 'join', name: 'Mate', code: s1.code });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state' && m.players.length === 2),
    c2.nextMessage((m) => m.op === 'state' && m.players.length === 2),
  ]);

  // Non-leader rejected for tax, speed, bot
  c2.send({ op: 'tax', value: 14 });
  assert.match((await c2.nextMessage((m) => m.op === 'error')).message, /leader/i);
  c2.send({ op: 'speed', value: 2 });
  assert.match((await c2.nextMessage((m) => m.op === 'error')).message, /leader/i);
  c2.send({ op: 'bot', value: true });
  assert.match((await c2.nextMessage((m) => m.op === 'error')).message, /leader/i);

  // Leader validates and updates tax
  c1.send({ op: 'tax', value: 25 });
  assert.match((await c1.nextMessage((m) => m.op === 'error')).message, /tax/i);
  c1.send({ op: 'tax', value: 13 });
  const taxState = await c2.nextMessage((m) => m.op === 'state');
  assert.equal(City.load(taxState.save).tax, 13);

  // Leader sets speed 3 (12x -> 240/12 = 20ms per tick) -> ticks broadcast and preserve latest player activity
  c1.send({ op: 'speed', value: 3 });
  const speedAck = await c2.nextMessage((m) => m.op === 'state' && m.speed === 3);
  const expectedActivity = speedAck.activity;
  const ticked = await c2.nextMessage((m) => m.op === 'state' && City.load(m.save).month >= 2);
  assert.ok(City.load(ticked.save).month >= 2);
  assert.equal(ticked.activity, expectedActivity, 'Tick must preserve latest player activity');

  // Leader disconnects -> C2 becomes leader
  c1.close();
  const promoted = await c2.nextMessage((m) => m.op === 'state' && m.leader === m.you);
  assert.equal(promoted.players.length, 1);
  assert.equal(promoted.leader, promoted.you);

  // C2 disconnects -> sim stops while room is empty. A running room would pass about 60
  // months in this time. A slow machine can queue a few before it notices the last player left.
  c2.close();
  const monthAtLeave = City.load(promoted.save).month;
  await new Promise((r) => setTimeout(r, 1200));

  const c3 = await connectClient(srv.wsUrl);
  t.after(() => c3.close());
  c3.send({ op: 'join', name: 'Rejoiner', code: s1.code });
  const rejoined = await c3.nextMessage((m) => m.op === 'state');
  assert.equal(rejoined.leader, rejoined.you);
  const monthOnRejoin = City.load(rejoined.save).month;
  assert.ok(
    monthOnRejoin - monthAtLeave <= 15,
    `Expected sim stopped while empty: ${monthAtLeave} -> ${monthOnRejoin}`,
  );
});

test('bot scheduler prevents concurrent calls, respects device approval & Gemini bounds, and reports source', async (t) => {
  const devices = mkdtempSync(join(tmpdir(), 'cityscape-room-devices-'));
  t.after(() => rmSync(devices, { recursive: true, force: true }));
  const device = 'c'.repeat(64);
  manageDevice(devices, 'approve', deviceId(device));
  const plannerCalls: Array<{
    enabled: boolean | undefined;
    hasKey: boolean;
    model: string | undefined;
  }> = [];
  let inFlight = 0;
  let maxInFlight = 0;
  let buildCursor = 0;

  const fakePlanTurn: NonNullable<AttachRoomsOptions['planTurn']> = async (city, opts) => {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    plannerCalls.push({ enabled: opts.enabled, hasKey: Boolean(opts.apiKey), model: opts.model });
    try {
      await new Promise((r) => setTimeout(r, 45));
      const clear = findClearLand(city, 50);
      const target = clear[buildCursor++ % clear.length];
      return {
        tool: TILE.PARK,
        indices: [target],
        source: opts.enabled ? 'gemini' : 'local',
        reason: opts.enabled ? 'Gemini park' : 'Local park',
      };
    } finally {
      inFlight--;
    }
  };

  const srv = await startTestServer({
    apiKey: 'super-secret-gemini-key',
    model: 'gemini-test-model',
    enabled: true,
    deviceDirectory: devices,
    botIntervalMs: 25,
    minGeminiIntervalMs: 0,
    maxGeminiCallsPerRoom: 1,
    planTurn: fakePlanTurn,
  });
  t.after(() => srv.stop());

  // 1. Room created without Gemini opt-in -> gemini=false, uses local fallback, never leaks secrets
  const cNoAuth = await connectClient(srv.wsUrl);
  t.after(() => cNoAuth.close());
  cNoAuth.send({ op: 'create', name: 'LocalHost', speed: 1 });
  const sNoAuth = await cNoAuth.nextMessage((m) => m.op === 'state');
  assert.equal(sNoAuth.gemini, false);
  assert.equal(sNoAuth.bot, false);

  cNoAuth.send({ op: 'bot', value: true });
  const localBotState = await cNoAuth.nextMessage(
    (m) => m.op === 'state' && m.activity.includes('AI (local)'),
  );
  assert.ok(!JSON.stringify(localBotState).includes('super-secret-gemini-key'));
  assert.ok(!JSON.stringify(localBotState).includes(device));
  assert.equal(plannerCalls[0].enabled, false);
  assert.equal(plannerCalls[0].hasKey, false);

  // Pausing (speed 0) stops the bot so it does not spend while paused
  cNoAuth.send({ op: 'speed', value: 0 });
  await cNoAuth.nextMessage((m) => m.op === 'state' && m.speed === 0);
  await new Promise((r) => setTimeout(r, 60));
  const callsWhilePaused = plannerCalls.length;
  await new Promise((r) => setTimeout(r, 80));
  assert.equal(plannerCalls.length, callsWhilePaused, 'Bot must not call planner while paused');

  cNoAuth.send({ op: 'bot', value: false });
  await cNoAuth.nextMessage((m) => m.op === 'state' && m.bot === false);
  cNoAuth.close();

  // 2. Room created with approved browser -> gemini=true, 1st turn uses gemini, 2nd turn hits budget cap -> local
  plannerCalls.length = 0;
  const cAuth = await connectClient(srv.wsUrl);
  const cObserver = await connectClient(srv.wsUrl);
  t.after(() => {
    cAuth.close();
    cObserver.close();
  });

  cAuth.send({ op: 'create', name: 'AuthHost', speed: 1, gemini: true, device });
  const sAuth = await cAuth.nextMessage((m) => m.op === 'state');
  assert.equal(sAuth.gemini, true);
  assert.ok(!JSON.stringify(sAuth).includes('super-secret-gemini-key'));
  assert.ok(!JSON.stringify(sAuth).includes(device));

  cObserver.send({ op: 'join', name: 'Watcher', code: sAuth.code });
  await Promise.all([
    cAuth.nextMessage((m) => m.op === 'state' && m.players.length === 2),
    cObserver.nextMessage((m) => m.op === 'state' && m.players.length === 2),
  ]);

  cAuth.send({ op: 'bot', value: true });
  const geminiState = await cObserver.nextMessage(
    (m) => m.op === 'state' && m.activity.includes('AI (gemini)'),
  );
  assert.match(geminiState.activity, /AI \(gemini\)/);

  const boundedLocalState = await cObserver.nextMessage(
    (m) => m.op === 'state' && m.activity.includes('AI (local)'),
  );
  assert.match(boundedLocalState.activity, /AI \(local\)/);
  assert.equal(maxInFlight, 1, 'Bot calls must never overlap concurrently');
  assert.equal(plannerCalls[0].enabled, true);
  assert.equal(plannerCalls[0].hasKey, true);
  assert.equal(plannerCalls[1].enabled, false);
  assert.equal(plannerCalls[1].hasKey, false);

  // Host disconnects -> Gemini room authorization disabled & bot stopped
  cAuth.close();
  const afterHostLeave = await cObserver.nextMessage((m) => m.op === 'state' && m.leader === m.you);
  assert.equal(afterHostLeave.gemini, false);
  assert.equal(afterHostLeave.bot, false);
  await new Promise((r) => setTimeout(r, 60));
  const callsAfterHostLeave = plannerCalls.length;
  await new Promise((r) => setTimeout(r, 80));
  assert.equal(
    plannerCalls.length,
    callsAfterHostLeave,
    'Bot must stay stopped after host disconnects',
  );
});

test('empty room expires after idle TTL and invalid payloads are rejected cleanly', async (t) => {
  const srv = await startTestServer({
    roomIdleTtlMs: 60,
    heartbeatIntervalMs: 30,
    maxMessageBytes: 4096,
  });
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl);
  c1.send({ op: 'create', name: 'Temp' });
  const s1 = await c1.nextMessage((m) => m.op === 'state');
  c1.close();

  await new Promise((r) => setTimeout(r, 150));

  const c2 = await connectClient(srv.wsUrl);
  t.after(() => c2.close());
  c2.send({ op: 'join', name: 'Late', code: s1.code });
  const err = await c2.nextMessage((m) => m.op === 'error');
  assert.match(err.message, /not found/i);

  // Malformed JSON is handled without crashing server
  c2.ws.send('{bad-json');
  const jsonErr = await c2.nextMessage((m) => m.op === 'error');
  assert.match(jsonErr.message, /invalid json/i);
});

test('real local planner.js integrates cleanly with attachRooms when no apiKey is set', async (t) => {
  const srv = await startTestServer({ botIntervalMs: 25 });
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl);
  t.after(() => c1.close());
  c1.send({ op: 'create', name: 'Solo', speed: 1 });
  const initial = await c1.nextMessage((m) => m.op === 'state');
  assert.equal(initial.gemini, false);
  const rev0 = City.load(initial.save).revision;

  c1.send({ op: 'bot', value: true });
  const botBuilt = await c1.nextMessage(
    (m) => m.op === 'state' && m.activity.includes('AI (local)'),
  );
  assert.match(botBuilt.activity, /^AI \(local\):/);
  assert.ok(City.load(botBuilt.save).revision > rev0);
});

test('layered transport undo handles over, bus, under, dir and rejects conflicting overlay builds', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());

  const c1 = await connectClient(srv.wsUrl);
  const c2 = await connectClient(srv.wsUrl);
  t.after(() => {
    c1.close();
    c2.close();
  });

  const base = new City(true);
  base.money = 100000;
  const [t0, t1] = findClearLand(base, 2);
  // Make sure t0 and t1 are adjacent or independent valid tiles
  c1.send({ op: 'create', name: 'Transit1', save: base.save(), speed: 0 });
  const s1 = await c1.nextMessage((m) => m.op === 'state');
  c2.send({ op: 'join', name: 'Transit2', code: s1.code });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state' && m.players.length === 2),
    c2.nextMessage((m) => m.op === 'state' && m.players.length === 2),
  ]);

  // C1 builds ONE_WAY along [t0, t0+1] (sets dir), then undoes it cleanly
  const adj = t0 + 1;
  c1.send({ op: 'build', tool: TILE.ONE_WAY, indices: [t0, adj] });
  const [ow1] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(ow1.save).type[t0], TILE.ONE_WAY);

  c1.send({ op: 'undo' });
  const [owUndo] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  const afterOwUndo = City.load(owUndo.save);
  assert.equal(afterOwUndo.type[t0], TILE.CLEAR);
  assert.equal(afterOwUndo.dir[t0], 0);

  // C1 builds ROAD at t1, C2 adds BUS_STOP on t1 -> C1 cannot undo ROAD under C2's bus stop
  c1.send({ op: 'build', tool: TILE.ROAD, indices: [t1] });
  await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  c2.send({ op: 'build', tool: TILE.BUS_STOP, indices: [t1] });
  const [, busBuilt] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(busBuilt.save).bus[t1], TILE.BUS_STOP);

  c1.send({ op: 'undo' });
  const conflict = await c1.nextMessage((m) => m.op === 'error');
  assert.match(conflict.message, /modified/i);

  // C2 undoes BUS_STOP -> bus cleared while C1's ROAD stays intact
  c2.send({ op: 'undo' });
  const [, busUndone] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  const afterBusUndo = City.load(busUndone.save);
  assert.equal(afterBusUndo.bus[t1], 0);
  assert.equal(afterBusUndo.type[t1], TILE.ROAD);

  // C1 builds ELEVATED_FREEWAY over t1 road and SUBWAY_TUNNEL under t1, undoes SUBWAY_TUNNEL cleanly
  c1.send({ op: 'build', tool: TILE.ELEVATED_FREEWAY, indices: [t1] });
  const [overBuilt] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(overBuilt.save).over[t1], TILE.ELEVATED_FREEWAY);

  c1.send({ op: 'build', tool: TILE.SUBWAY_TUNNEL, indices: [t1] });
  const [underBuilt] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  assert.equal(City.load(underBuilt.save).under[t1], TILE.SUBWAY_TUNNEL);

  c1.send({ op: 'undo' });
  const [underUndone] = await Promise.all([
    c1.nextMessage((m) => m.op === 'state'),
    c2.nextMessage((m) => m.op === 'state'),
  ]);
  const afterUnderUndo = City.load(underUndone.save);
  assert.equal(afterUnderUndo.under[t1], 0);
  assert.equal(afterUnderUndo.over[t1], TILE.ELEVATED_FREEWAY);
  assert.equal(afterUnderUndo.type[t1], TILE.ROAD);
});

test('Shared undo restores a whole campus, and separately restores elevated and express track', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());
  const client = await connectClient(srv.wsUrl);
  t.after(() => client.close());
  const base = new City(false);
  const i = idxAt(80, 65);
  base.money = 20000;
  assert.equal(base.build(TILE.COAL, [i], 4).error, '');
  const act = async (message: Record<string, unknown>) => {
    client.send(message);
    const reply = await client.nextMessage((m) => m.op === 'state' || m.op === 'error');
    assert.equal(reply.op, 'state', reply.message);
    return City.load(reply.save);
  };
  await act({ op: 'create', name: 'Builder', save: base.save(), speed: 0 });
  const cut = await act({ op: 'build', tool: TILE.ROAD, indices: [i + N + 1] });
  assert.equal(cut.stats.coalPlants, 0);
  assert.equal(cut.money, base.money - 90);
  const restored = await act({ op: 'undo' });
  assert.deepEqual(restored.type, base.type);
  assert.deepEqual(restored.site, base.site);
  assert.equal(restored.money, base.money);
  for (const tool of [TILE.ELEVATED_RAIL, TILE.HIGH_SPEED]) {
    const built = await act({ op: 'build', tool, indices: [i - 3, i - 2] });
    assert.equal(built.stats.fastTrack + built.stats.elevatedRails, 2);
    const rolledBack = await act({ op: 'undo' });
    assert.equal(rolledBack.stats.fastTrack + rolledBack.stats.elevatedRails, 0);
    assert.equal(rolledBack.money, base.money);
  }
});

test('Only host may plan and approve, server owns the district, and a single undo restores all lots', async (t) => {
  const srv = await startTestServer();
  t.after(() => srv.stop());
  const a = await connectClient(srv.wsUrl),
    b = await connectClient(srv.wsUrl);
  a.send({ op: 'create', speed: 0 });
  const initial = await a.nextMessage();
  b.send({ op: 'join', code: initial.code });
  await b.nextMessage();
  await a.nextMessage();
  const request = { op: 'district', blocks: 2, priority: 'homes' };
  b.send(request);
  assert.match((await b.nextMessage()).error, /host/);
  a.send(request);
  const { plan } = await a.nextMessage();
  assert.equal(plan.source, 'local');
  const confirm = { op: 'approveDistrict', id: plan.id, actions: [], cost: 0 };
  b.send(confirm);
  assert.match((await b.nextMessage()).error, /host/);
  a.send(confirm);
  const update = await b.nextMessage();
  const oldCity = City.load(initial.save),
    newCity = City.load(update.save);
  assert.equal(newCity.money, oldCity.money - plan.cost);
  assert.equal(newCity.stats.pop, oldCity.stats.pop);
  assert.ok(newCity.buildMonths.some((months) => months > 0));
  for (let m = 0; m < 4; m++) newCity.tick();
  assert.ok(newCity.stats.pop >= oldCity.stats.pop + plan.residents);
  a.send({ op: 'undo' });
  assert.deepEqual(City.load((await b.nextMessage()).save).type, oldCity.type);
  a.close();
  b.close();
});
