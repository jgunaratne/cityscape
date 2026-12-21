import { test } from 'node:test';
import assert from 'node:assert/strict';
import { City, N, TILE } from '../src/shared/sim.js';
import { growthNeeds } from '../src/shared/capacity.js';
import { chooseRecovery, recoveryChoices } from '../server/ai/recovery.js';

function shortage() {
  const c = new City();
  c.name = 'Hidden city name';
  for (let i = 0; i < c.type.length; i++) if ([6, 7].includes(c.type[i])) c.build(0, [i]);
  return c;
}
const gemini = { enabled: true, model: 'gemini-4-neon', apiKey: 'test-only', silent: true };

test('Gemini selects a verified recovery site; preview is read-only and building is undoable', async () => {
  const city = shortage(),
    before = city.save(),
    cash = city.money;
  const { choices } = recoveryChoices(city);
  assert.ok(choices.length >= 2);
  assert.ok(
    choices.every((c) =>
      c.indices.every(
        (i) =>
          !city.type[i] &&
          !city.terrain.water(i % N, Math.floor(i / N)) &&
          !city.terrain.rugged(i % N, Math.floor(i / N)),
      ),
    ),
  );
  let requests = 0;
  const plan = await chooseRecovery(city, choices, {
    ...gemini,
    fetchImpl: async (url, init) => {
      requests++;
      assert.doesNotMatch(init.body, /Hidden city name|test-only/);
      const payload = JSON.parse(init.body);
      assert.match(payload.systemInstruction.parts[0].text, /growth blocker/);
      const input = JSON.parse(payload.contents[0].parts[0].text);
      assert.ok(
        input.candidates.every(
          (c) =>
            c.category === 'recovery' && c.summary.includes('power') && c.summary.includes('water'),
        ),
      );
      return Response.json({
        candidates: [{ content: { parts: [{ text: '{"optionId":"2"}' }] } }],
      });
    },
  });
  assert.equal(requests, 1);
  assert.equal(plan.source, 'gemini');
  assert.deepEqual(plan.center, choices[1].plan.center);
  assert.equal(city.save(), before);
  assert.equal(city.buildDistrict(plan).error, '');
  assert.equal(city.stats.power, plan.addedPower);
  assert.equal(city.stats.water, plan.addedWater);
  assert.equal(growthNeeds(city), null);
  assert.equal(city.money, cash - plan.cost);
  city.undo();
  assert.equal(city.money, cash);
  assert.equal(city.stats.power, 0);
  assert.equal(city.stats.water, 0);
});

test('No duplicate capacity purchase, destructive fallback or arbitrary model choice', async () => {
  const city = shortage();
  const { choices } = recoveryChoices(city);
  const invalid = await chooseRecovery(city, choices, {
    ...gemini,
    fetchImpl: async () =>
      Response.json({ candidates: [{ content: { parts: [{ text: '{"optionId":999}' }] } }] }),
  });
  assert.match(invalid.error, /Nothing was built/);
  const plan = await chooseRecovery(city, choices, { enabled: false });
  assert.equal(plan.source, 'local');
  assert.equal(city.buildDistrict(choices[1].plan).error, '');
  const after = city.save();
  assert.match(city.buildDistrict(plan).error, /changed/);
  assert.equal(city.save(), after);
  assert.match(recoveryChoices(city).error, /No growth shortage/);
  const broke = shortage();
  broke.money = 1;
  assert.match(recoveryChoices(broke).error, /affordable/);
});

test('Recovery anticipates connected vacant lots and solves access separately', async () => {
  const city = new City(false),
    i = 80 * N + 80;
  city.build(1, [i]);
  city.build(TILE.DENSE_RES, [i + 1]);
  assert.equal(growthNeeds(city).target, 140);
  const plan = recoveryChoices(city).choices[0].plan;
  assert.equal(city.buildDistrict(plan).error, '');
  assert.equal(city.constructionBlocker(i + 1), '');
  assert.equal(city.build(TILE.RES, [i + 6]).error, '');
  const road = recoveryChoices(city).choices[0].plan;
  assert.equal(road.recovery, 'access');
  assert.equal(city.buildDistrict(road).error, '');
  assert.equal(city.access[i + 6], 1);
});
