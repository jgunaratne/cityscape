import test from 'node:test';
import assert from 'node:assert/strict';
import { City, isZone, N, TILE } from '../src/shared/sim.js';
import { expansionChoices, expansionReserve } from '../server/ai/expansion.js';
import { AwayService } from '../server/away.js';
import { mayorTurn } from '../server/ai/mayor.js';
import { buildMegacity } from './benchmark.js';

function nearCapacityCity() {
  const c = buildMegacity();
  // Mature neighborhoods competing for the last few thousand utility slots.
  for (let i = 0; i < c.type.length; i++) if (c.type[i] === TILE.DENSE_RES) c.level[i] = 5;
  c.refresh();
  // The stress grid contains buildings stranded by mountains. Remove those
  // unrelated sources of decline so we isolate opening-day utility capacity.
  for (let i = 0; i < c.type.length; i++)
    if (c.type[i] === TILE.DENSE_RES && !c.access[i]) {
      c.type[i] = TILE.CLEAR;
      c.level[i] = 0;
    }
  c.refresh();
  for (const [type, perTile] of [
    [TILE.POWER, 4000],
    [TILE.WATER, 7000],
  ]) {
    let keep = Math.floor(c.stats.pop / perTile);
    for (let i = 0; i < c.type.length; i++)
      if (c.type[i] === type && keep-- <= 0) c.type[i] = c.level[i] = 0;
  }
  c.refresh();
  return c;
}

test('A capacity-limited metropolis gets streets, mixed demand and room to grow in one Gemini decision', async () => {
  const city = nearCapacityCity();
  const start = city.stats;
  assert.ok(start.pop > 1_000_000 && start.power <= start.pop && start.water <= start.pop);
  const before = city.type.slice();
  let calls = 0;
  const plan = await mayorTurn(city, {
    mode: 'gemini',
    apiKey: 'test-only',
    enabled: true,
    model: 'gemini-4-neon',
    deferCommit: true,
    expand: true,
    fetchImpl: async (_, args) => {
      calls++;
      const { candidates } = JSON.parse(JSON.parse(args.body).contents[0].parts[0].text);
      assert.ok(candidates.length >= 2);
      for (const option of candidates) {
        assert.equal(option.category, 'district');
        assert.match(option.summary, /road tiles.*new zones/);
        assert.match(option.summary, /Wind Turbine/);
        assert.match(option.summary, /Water Tower/);
      }
      const chosen = candidates.find((c) => c.toolName === 'Market district');
      return Response.json({
        candidates: [
          { content: { parts: [{ text: JSON.stringify({ optionId: String(chosen.optionId) }) }] } },
        ],
      });
    },
  });
  assert.equal(calls, 1);
  assert.equal(plan.error, undefined);
  const zones = [];
  for (const [k, s] of plan.strokes.entries()) {
    assert.ok(plan.commit(city, s, k));
    if (isZone(s.tool)) zones.push(...s.indices);
  }
  assert.ok(city.stats.roads > start.roads);
  assert.ok(zones.length > 20 && zones.every((i) => city.access[i] && !city.level[i]));
  assert.ok(city.stats.power > start.pop + 15000 && city.stats.water > start.pop + 15000);
  assert.ok(before.every((t, i) => !t || t === city.type[i]));
  for (let n = 0; n < 4; n++) city.tick();
  assert.ok(zones.every((i) => city.level[i] > 0));
  assert.ok(city.stats.pop > start.pop);
});

test('The access street connects stranded lots without replacing them, and one undo restores the map', () => {
  const city = new City(false);
  city.money = 100000;
  const idx = 70 * N + 70;
  assert.equal(city.build(TILE.ROAD, [idx]).error, '');
  const lots = Array.from({ length: 4 }, (_, k) => idx + 9 + k * N);
  assert.equal(city.build(TILE.RES, lots).error, '');
  assert.ok(lots.every((i) => !city.access[i]));
  const before = city.save();
  const layouts = expansionChoices(city, expansionReserve(city));
  assert.ok(layouts.length >= 2);
  assert.equal(city.save(), before);
  for (const { plan, cost } of layouts) {
    const money = city.money;
    assert.equal(city.buildDistrict(plan).error, '');
    assert.equal(money - city.money, cost);
    assert.ok(lots.every((i) => city.access[i] && city.type[i] === TILE.RES));
    assert.ok(city.undo());
    assert.deepEqual(city.type, City.load(before).type);
  }
});

test('Expand now honors the reserve before requesting Gemini and does not spend a call on an impossible layout', async (t) => {
  let calls = 0;
  const service = new AwayService({
    ready: true,
    authorize: () => true,
    plannerOptions: () => {
      calls++;
      return { enabled: false };
    },
  });
  t.after(() => service.close());
  const city = new City();
  city.money = 5;
  const client = {};
  const state = service.handle(client, {
    op: 'awayStart',
    token: 'a'.repeat(64),
    mode: 'gemini',
    speed: 1,
    save: city.save(),
  });
  assert.equal(state.op, 'awayState');
  const result = service.handle(client, { op: 'awayExpand' });
  assert.equal(result.op, 'pilotRejected');
  assert.match(result.error, /land and budget/);
  assert.equal(calls, 0);
  assert.equal(client.away.city.money, 5);
});

test('Expansion and maintenance alternate, and Expand now can request a district between turns', async (t) => {
  const decisions = [];
  const done = Promise.withResolvers();
  const service = new AwayService({
    stepMs: 0,
    turn: async (_, opts) => {
      decisions.push(opts.expand);
      return { action: 'Tested' };
    },
    push: (_, msg) => {
      if (msg.turns === 4) done.resolve();
    },
  });
  t.after(() => service.close());
  const c = new City(),
    client = {};
  service.handle(client, {
    op: 'awayStart',
    token: 'b'.repeat(64),
    mode: 'local',
    speed: 1,
    save: c.save(),
  });
  for (let k = 0; k < 3; k++) await service.run(client.away);
  assert.equal(service.handle(client, { op: 'awayExpand' }), null);
  await done.promise;
  assert.deepEqual(decisions, [true, false, true, true]);
});
