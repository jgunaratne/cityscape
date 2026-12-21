import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { randomBytes } from 'node:crypto';
import test from 'node:test';
import { City } from '../src/shared/sim.js';
import { deadlineFor, pauseLabel, turnClock } from '../src/shared/pilotClock.js';
import { AwayService } from '../server/away.js';

test('Turn countdown uses server time, rounds up and skips any missed frames', () => {
  const status = { serverNow: 900000, nextAt: 960000, scheduledAt: 900000 };
  const end = deadlineFor(status, 2000);
  assert.equal(end, 62000);
  assert.equal(turnClock(end, 2000, 60000).text, '1:00');
  assert.equal(turnClock(end, 3001, 60000).text, '0:59');
  assert.equal(turnClock(end, 32000, 60000).progress, 0.5);
  assert.equal(turnClock(end, 61999, 60000).text, '0:01');
  assert.equal(turnClock(end, 65000, 60000).text, 'Starting…');
  for (const condition of [{ paused: 'Server restarted.' }, { planning: true }, { nextAt: null }]) {
    assert.equal(deadlineFor({ ...status, ...condition }, 2000), null);
  }
  assert.equal(pauseLabel('Server restarted.'), 'Server restarted');
  assert.equal(pauseLabel('Safety limit reached.'), 'Limit reached');
});

test('Resume after restart requires a trusted browser and keeps the existing call budget', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'cityscape-clock-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const token = randomBytes(32).toString('hex');
  const options = {
    directory,
    ready: true,
    authorize: (v) => v === 'test-only',
    delayMs: 15000,
    plannerOptions(job) {
      job.geminiCalls++;
      return { enabled: true };
    },
    turn: async () => ({ action: 'Save' }),
  };
  const first = new AwayService(options),
    original = {};
  t.after(() => first.close());
  const state = first.handle(original, {
    op: 'awayStart',
    mode: 'gemini',
    limit: 6,
    speed: 0,
    save: new City().save(),
    token,
    device: 'test-only',
  });
  assert.ok(state.nextAt > state.serverNow);
  await first.run(original.away);
  const prior = first.snapshot(original.away);
  first.close();
  const next = new AwayService(options),
    client = {};
  t.after(() => next.close());
  const stopped = next.handle(client, { op: 'awayResume', token });
  assert.equal(stopped.canResume, true);
  assert.equal(stopped.nextAt, null);
  assert.equal(stopped.geminiCalls, 1);
  assert.equal(next.handle({}, { op: 'awayContinue', device: 'test-only' }).code, 'missing');
  assert.equal(next.handle(client, { op: 'awayContinue', device: 'wrong' }).op, 'pilotRejected');
  assert.ok(!client.away.timer);
  const running = next.handle(client, { op: 'awayContinue', device: 'test-only' });
  assert.equal(running.save, prior.save);
  assert.equal(running.geminiCalls, 1);
  assert.equal(running.turns, 1);
  assert.equal(running.limit, 6);
  assert.equal(running.paused, '');
  assert.ok(running.nextAt > running.serverNow);
  const scheduled = client.away.timer;
  assert.equal(
    next.handle(client, { op: 'awayContinue', device: 'test-only' }).op,
    'pilotRejected',
  );
  assert.equal(client.away.timer, scheduled);
  assert.equal(next.handle(client, { op: 'awayStop' }).op, 'awayStopped');
});
