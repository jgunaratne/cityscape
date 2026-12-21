import { test } from 'node:test';
import assert from 'node:assert/strict';
import { City } from '../src/shared/sim.ts';
import { planDistrict } from '../server/ai/district.ts';
import type { FetchLike } from '../server/ai/planner.ts';

const configured = { model: 'gemini-4-neon', apiKey: 'test-only', enabled: true, silent: true };

test('One Gemini selection plans a multi-block expansion, preview is read-only, undo is atomic', async () => {
  const city = new City();
  city.name = 'Not sent to model';
  const before = city.save();
  let requests = 0;
  const fetchImpl: FetchLike = async (url, init) => {
    requests++;
    assert.match(url, /gemini-4-neon:generateContent$/);
    assert.ok(typeof init.body === 'string');
    assert.doesNotMatch(init.body, /Not sent to model|test-only/);
    const payload = JSON.parse(init.body) as {
      contents: Array<{ parts: Array<{ text: string }> }>;
    };
    const { candidates: choices } = JSON.parse(payload.contents[0].parts[0].text) as {
      candidates: Array<{ category: string; tileCount: number }>;
    };
    assert.ok(
      choices.length >= 2 && choices.every((c) => c.category === 'district' && c.tileCount >= 64),
    );
    const answer = { optionId: 2, reason: 'Connect homes and offices.' };
    return Response.json({
      candidates: [{ content: { parts: [{ text: JSON.stringify(answer) }] } }],
    });
  };
  const plan = await planDistrict(city, 4, 'jobs', {
    ...configured,
    fetchImpl,
  });
  assert.equal(requests, 1);
  assert.ok('actions' in plan);
  assert.equal(plan.source, 'gemini');
  assert.equal(plan.reason, 'Connect homes and offices.');
  assert.equal(city.save(), before);
  const pop = city.stats.pop,
    jobs = city.stats.jobs,
    cash = city.money;
  assert.equal(city.buildDistrict(plan).error, '');
  assert.equal(city.stats.pop, pop);
  assert.equal(city.stats.jobs, jobs);
  const future = City.load(city.save());
  for (let month = 0; month < 4; month++) future.tick();
  assert.ok(future.stats.pop >= pop + plan.residents && future.stats.jobs >= jobs + plan.jobs);
  for (const a of plan.actions)
    for (const i of a.indices)
      if (a.tool >= 2 && a.tool <= 4) {
        assert.equal(city.access[i], 1);
        assert.equal(city.level[i], 0);
        assert.ok(future.level[i] > 0);
      }
  assert.equal(city.money, cash - plan.cost);
  assert.ok(city.undo());
  assert.equal(city.money, cash);
  assert.deepEqual(city.type, City.load(before).type);
  assert.equal(city.undo(), false);
});

test('Untrusted plan choices fall back; stale previews cannot overwrite lots or partially spend', async () => {
  const city = new City();
  const plan = await planDistrict(city, 2, 'homes', {
    ...configured,
    fetchImpl: async () =>
      Response.json({ candidates: [{ content: { parts: [{ text: '{"optionId":-1}' }] } }] }),
  });
  assert.ok('actions' in plan);
  assert.equal(plan.source, 'fallback');
  const lastAction = plan.actions.at(-1);
  assert.ok(lastAction);
  assert.equal(city.build(5, [lastAction.indices[0]]).error, '');
  const before = city.save();
  assert.ok(city.buildDistrict(plan).error);
  assert.equal(city.save(), before);
});

test('Local plan supports empty cities, limited budgets and growth priorities', async () => {
  const city = new City(false);
  const homes = await planDistrict(city, 2, 'homes');
  const jobs = await planDistrict(city, 2, 'jobs');
  assert.ok('actions' in homes);
  assert.ok('actions' in jobs);
  assert.ok(homes.residents > jobs.residents);
  assert.ok(jobs.jobs > homes.jobs);
  assert.equal(city.buildDistrict(homes).error, '');
  assert.ok(city.stats.power >= city.stats.pop && city.stats.water >= city.stats.pop);
  city.money = 10;
  assert.ok((await planDistrict(city, 4, 'jobs')).error);
  assert.ok((await planDistrict(city, 99, 'other')).error);
});
