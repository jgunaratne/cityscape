import { deviceId, manageDevice } from '../server/devices.ts';
import test from 'node:test';
import type { TestContext } from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { readFileSync, readdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { once } from 'node:events';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { WebSocket } from 'ws';
import { City } from '../src/shared/sim.ts';
import type { PilotReport, PlanStroke } from '../src/shared/protocol.ts';
import { AwayService } from '../server/away.ts';
import type { AwayClient, AwayJob, AwayServiceOptions, AwayTurnFn } from '../server/away.ts';
import { attachRooms } from '../server/rooms.ts';
import type { AttachRoomsOptions } from '../server/rooms.ts';
import type { MayorOptions, MayorTurnResult } from '../server/ai/mayor.ts';

interface AwayMsg {
  op?: string;
  code?: string;
  save?: string;
  speed?: number;
  mode?: string;
  limit?: number | null;
  turns?: number;
  paused?: string;
  report?: PilotReport | null;
  geminiCalls?: number;
  planning?: boolean;
  command?: string;
  cost?: number;
  error?: string;
  stroke?: PlanStroke;
}

function withResolvers<T>(): {
  promise: Promise<T>;
  resolve: (value: T | PromiseLike<T>) => void;
  reject: (reason?: unknown) => void;
} {
  let resolve!: (value: T | PromiseLike<T>) => void;
  let reject!: (reason?: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

const token = randomBytes(32).toString('hex');
const start = (
  city = new City(),
): { op: string; token: string; mode: string; limit?: number; speed: number; save: string } => ({
  op: 'awayStart',
  token,
  mode: 'local',
  limit: 6,
  speed: 1,
  save: city.save(),
});
const resume = { op: 'awayResume', token };
function setup(t: TestContext, options: AwayServiceOptions = {}) {
  const service = new AwayService({ stepMs: 0, ...options });
  t.after(() => service.close());
  const client: AwayClient = {};
  const send = (msg: Record<string, unknown>): AwayMsg =>
    service.handle(client, msg) as unknown as AwayMsg;
  return { service, client, send };
}

test('One timer while playing, disconnected and back; only Off cancels a pending plan', async (t) => {
  const pending = withResolvers<MayorTurnResult>();
  let signal: AbortSignal | undefined;
  let committed = false;
  const { service, client, send } = setup(t, {
    turn: (async (_city: City, args: MayorOptions) => {
      signal = args.signal;
      return pending.promise;
    }) as AwayTurnFn,
  });
  const initial = send(start());
  const job = client.away!;
  assert.ok(job.timer);
  const timer = job.timer;
  assert.equal((service.handle({}, resume) as unknown as AwayMsg).code, 'busy');
  assert.equal(
    (service.handle({}, { ...resume, token: 'a'.repeat(64) }) as unknown as AwayMsg).code,
    'missing',
  );
  service.detach(client);
  assert.equal(job.timer, timer);
  assert.equal(send(resume).save, initial.save);
  assert.equal(job.timer, timer);
  const running = service.run(job);
  assert.equal(signal!.aborted, false);
  service.detach(client);
  assert.equal(send(resume).planning, true);
  assert.equal(signal!.aborted, false);
  assert.equal(send({ op: 'awayStop' }).op, 'awayStopped');
  assert.equal(signal!.aborted, true);
  pending.resolve({
    action: 'late',
    commit: () => {
      committed = true;
      return true;
    },
  });
  await running;
  assert.equal(committed, false);
  assert.equal(job.turns, 0);
  assert.equal(job.save, initial.save);
  assert.equal(service.jobs.size, 0);
});

test('Playing with Autopilot streams work to the browser without double ticking or dropping player edits', async (t) => {
  const pushed: AwayMsg[] = [];
  const { service, client, send } = setup(t, {
    push: (_: AwayClient, msg: Record<string, unknown>) => pushed.push(msg as unknown as AwayMsg),
  });
  const city = new City();
  const before = send(start(city));
  const job = client.away!;
  const work = service.run(job);
  send({ op: 'pilotEdit', command: 'name', value: 'Still here' });
  send({ op: 'pilotEdit', command: 'tick' });
  await work;
  const result = pushed.at(-1)!;
  assert.equal(result.command, 'plan');
  assert.equal(result.turns, 1);
  const after = City.load(result.save!);
  assert.equal(after.name, 'Still here');
  assert.equal(after.month, 1);
  assert.ok(after.stats.roads > city.stats.roads);
  assert.equal(send({ op: 'awaySync', save: before.save, speed: 1 }).op, 'pilotRejected');
  service.detach(client);
  await service.run(job);
  assert.equal(send(resume).turns, 2);
  assert.equal(job.city.month, 5);
  assert.equal(job.city.name, 'Still here');
});

test('A new authorized session can keep building past both historical default counts', async (t) => {
  const { service, client, send } = setup(t, {
    ready: true,
    authorize: () => true,
    intervalMs: 60000,
    plannerOptions(job: AwayJob) {
      job.geminiCalls++;
      return { enabled: true };
    },
    turn: async () => ({ action: 'Save' }),
  });
  const message = start();
  delete message.limit;
  const state = send({ ...message, mode: 'gemini' });
  assert.equal(state.limit, null);
  const job = client.away!;
  for (const count of [60, 500]) {
    job.geminiCalls = job.turns = count;
    await service.run(job);
    assert.equal(job.geminiCalls, count + 1);
    assert.equal(job.turns, count + 1);
    assert.equal(job.paused, '');
    assert.ok(job.timer);
  }
  assert.equal(send({ op: 'awayStop' }).op, 'awayStopped');
});

test('Reconnecting during the final Gemini request neither cancels nor duplicates it', async (t) => {
  const pending = withResolvers<MayorTurnResult>();
  const { service, client, send } = setup(t, {
    ready: true,
    authorize: () => true,
    plannerOptions: (job: AwayJob) => {
      job.geminiCalls++;
      return { enabled: true };
    },
    turn: () => pending.promise,
  });
  send({ ...start(), mode: 'gemini' });
  const job = client.away!;
  job.geminiCalls = 5;
  service.detach(client);
  const work = service.run(job);
  const state = send(resume);
  assert.equal(state.geminiCalls, 6);
  assert.equal(state.planning, true);
  pending.resolve({ action: 'Save' });
  await work;
  assert.match(job.paused, /limit/);
  service.detach(client);
  await service.run(job);
  assert.equal(job.geminiCalls, 6);
  assert.equal(job.turns, 1);
});

test('Private recovery survives server restart, never stores access credentials and stops on request', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'cityscape-away-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const { service, client, send } = setup(t, { directory });
  send({ ...start(), device: 'e'.repeat(64) });
  const city = new City();
  city.name = 'My bay';
  city.tax = 11;
  city.refresh();
  const job = client.away!;
  send({ op: 'pilotEdit', command: 'name', value: city.name });
  send({ op: 'pilotEdit', command: 'speed', value: 0 });
  send({ op: 'pilotEdit', command: 'tax', value: city.tax });
  send({ op: 'awayRelease' });
  await service.run(job);
  const save = City.load(job.save);
  assert.equal(save.name, city.name);
  assert.equal(save.month, 4);
  assert.ok(job.report!.actions.length === 1);
  assert.notDeepEqual(save.type, city.type);
  service.close();
  const [file] = readdirSync(directory);
  const stored = readFileSync(join(directory, file), 'utf8');
  assert.ok(!stored.includes(token) && !file.includes(token) && !stored.includes('e'.repeat(64)));
  const again = setup(t, { directory });
  const recovered = again.send(resume);
  assert.equal(recovered.save, job.save);
  assert.match(recovered.paused!, /restarted/);
  assert.equal(recovered.speed, 0);
  again.send({ op: 'awayStop' });
  assert.equal(readdirSync(directory).length, 0);
});

test('Limits persist across visits, bad choices do not silently switch to local', async (t) => {
  const { service, client, send } = setup(t, { turn: async () => ({ action: 'Conserve funds' }) });
  assert.equal(send({ ...start(), limit: 999 }).code, 'invalid');
  assert.equal(send({ ...start(), mode: 'gemini' }).code, 'access');
  send(start());
  const job = client.away!;
  service.detach(client);
  for (let i = 0; i < 8; i++) await service.run(job);
  const state = send(resume);
  assert.equal(state.turns, 6);
  assert.equal(state.report!.months, 24);
  assert.match(state.paused!, /limit/);
  assert.equal(state.report!.actions.length, 5);
  const bad = setup(t, {
    ready: true,
    authorize: () => true,
    plannerOptions: () => ({ enabled: true }),
    turn: async () => ({ error: 'Gemini unavailable' }),
  });
  const before = bad.send({ ...start(), mode: 'gemini' });
  const blocked = bad.client.away!;
  bad.service.detach(bad.client);
  await bad.service.run(blocked);
  assert.equal(blocked.save, before.save);
  assert.equal(blocked.turns, 0);
  assert.match(blocked.paused, /unavailable/);
});

async function serve(t: TestContext, options: AttachRoomsOptions) {
  const server = createServer();
  const service = attachRooms(server, options);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => {
    service.close();
    server.close();
  });
  return async () => {
    const addr = server.address() as AddressInfo;
    const ws = new WebSocket(`ws://127.0.0.1:${addr.port}/city-room`);
    await once(ws, 'open');
    return {
      ws,
      send: async (message: Record<string, unknown>): Promise<AwayMsg> => {
        const next = once(ws, 'message');
        ws.send(JSON.stringify(message));
        return JSON.parse(String((await next)[0])) as AwayMsg;
      },
    };
  };
}

test(
  'Real socket close runs a bounded Gemini turn without a browser, then returns the server save',
  { timeout: 8000 },
  async (t) => {
    const devices = mkdtempSync(join(tmpdir(), 'cityscape-test-devices-'));
    t.after(() => rmSync(devices, { recursive: true, force: true }));
    const device = 'c'.repeat(64);
    manageDevice(devices, 'approve', deviceId(device));
    const called = withResolvers<{ url: string; data: unknown; body: string }>();
    let calls = 0;
    const open = await serve(t, {
      enabled: true,
      apiKey: 'test-only',
      model: 'gemini-4-neon',
      deviceDirectory: devices,
      awayDelayMs: 25,
      builderStepMs: 0,
      fetchImpl: async (url, args) => {
        calls++;
        const body = args.body as string;
        const request = JSON.parse(body) as { contents: Array<{ parts: Array<{ text: string }> }> };
        const data = JSON.parse(request.contents[0].parts[0].text) as {
          candidates: Array<{ optionId: number; category: string }>;
        };
        called.resolve({ url, data, body });
        const choice = data.candidates.find((c) => c.category === 'district') ?? data.candidates[0];
        return {
          ok: true,
          json: async () => ({
            candidates: [
              {
                content: {
                  parts: [{ text: JSON.stringify({ optionId: choice.optionId, reason: 'Grow' }) }],
                },
              },
            ],
          }),
        };
      },
    });
    const first = await open();
    const city = new City();
    city.name = 'Private name';
    const msg = { ...start(city), mode: 'gemini' };
    assert.equal((await first.send(msg)).code, 'access');
    const started = await first.send({ ...msg, device });
    assert.equal(started.op, 'awayState');
    assert.equal(calls, 0);
    assert.ok(!JSON.stringify(started).includes(device));
    assert.equal((await first.send({ op: 'create' })).op, 'error');
    first.ws.close();
    const { url, body } = await called.promise;
    assert.match(url, /models\/gemini-4-neon:generateContent$/);
    assert.doesNotMatch(body, /Private name|test-only/);
    assert.ok(!body.includes(device));
    const next = await open();
    const state = await next.send(resume);
    assert.equal(state.report!.turns, 1);
    assert.equal(state.mode, 'gemini');
    assert.equal(state.geminiCalls, 1);
    assert.equal(City.load(state.save!).month, 4);
    assert.notDeepEqual(City.load(state.save!).type, city.type);
    assert.equal((await next.send({ op: 'awayStop' })).op, 'awayStopped');
    assert.equal((await next.send(resume)).code, 'missing');
    next.ws.close();
  },
);

test('Nova paves connected road strokes and leaves human purchases in the undo history', async (t) => {
  const roads: number[][] = [];
  const { service, client, send } = setup(t, {
    push: (_: AwayClient, msg: Record<string, unknown>) => {
      const m = msg as unknown as AwayMsg;
      if (m.op === 'pilotStroke' && m.stroke?.tool === 1) roads.push(m.stroke.indices);
    },
  });
  const c = new City();
  send(start(c));
  const job = client.away!;
  const tile = 80 * 160 + 80;
  const move = send({
    op: 'pilotEdit',
    command: 'build',
    tool: 19,
    indices: [tile],
    size: 1,
    count: 1,
    cleared: 0,
    cost: 70,
  });
  assert.equal(move.cost, 70);
  await service.run(job);
  assert.ok(roads.length >= 2);
  const linked = new Set(Array.from(c.type, (v, i) => (v === 1 || (v >= 12 && v <= 14) ? i : -1)));
  for (const run of roads) {
    assert.ok(run.length <= 8);
    assert.ok([1, -1, 160, -160].some((d) => linked.has(run[0] + d)));
    for (let j = 1; j < run.length; j++)
      assert.ok([1, 160].includes(Math.abs(run[j] - run[j - 1])));
    run.forEach((i) => linked.add(i));
  }
  const beforeUndo = job.city.money;
  const next = City.load(send({ op: 'pilotEdit', command: 'undo' }).save!);
  assert.equal(next.under[tile], 0);
  assert.equal(next.money, beforeUndo + 70);
  for (const run of roads) for (const i of run) assert.equal(next.type[i], 1);
  assert.equal(send({ op: 'pilotEdit', command: 'undo' }).op, 'pilotRejected');
});

test('Nova skips conflicting work when a player claims a previewed road site', async (t) => {
  let claimed = -1;
  const { service, client, send } = setup(t, {
    push: (_: AwayClient, msg: Record<string, unknown>) => {
      const m = msg as unknown as AwayMsg;
      if (m.op !== 'pilotStroke' || m.stroke?.index !== 2) return;
      claimed = m.stroke.indices[0];
      const edit = send({
        op: 'pilotEdit',
        command: 'build',
        tool: 5,
        indices: [claimed],
        size: 1,
        count: 1,
        cleared: 0,
        cost: 30,
      });
      assert.equal(edit.cost, 30);
    },
  });
  send(start());
  const job = client.away!;
  await service.run(job);
  assert.equal(job.city.type[claimed], 5);
  assert.match(job.report!.actions[0], /skipped/);
  assert.equal(job.paused, '');
});
