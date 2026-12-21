import assert from 'node:assert/strict';
import test from 'node:test';
import { City, N, TILE } from '../src/shared/sim.ts';
import { AwayService } from '../server/away.ts';
import { mayorTurn } from '../server/ai/mayor.ts';
import { civicTint, civicLayers } from '../src/ui/reports.ts';

const i = 75 * N + 75;
function district() {
  const city = new City(false);
  city.money = 100000;
  for (const [t, j] of [
    [TILE.ROAD, i + N],
    [TILE.RES, i],
    [TILE.POWER, i + 3],
    [TILE.WATER, i + 4],
    [TILE.SCHOOL, i + 6],
    [TILE.HOSPITAL, i - 4],
    [TILE.FIRE, i - 3 * N],
    [TILE.POLICE, i + 4 + 2 * N],
    [TILE.COAL, i + 2 * N],
  ])
    assert.equal(city.build(t, [j]).error, '');
  for (let n = 0; n < 4; n++) city.tick();
  return city;
}

test('Budget choices change operating costs, coverage, air quality and land values', () => {
  const city = district();
  const before = city.stats;
  assert.equal(before.conditions.education, 100);
  assert.equal(before.conditions.health, 100);
  assert.equal(before.conditions.safety, 100);
  for (const layer of Object.keys(civicLayers))
    assert.ok(
      Number.isFinite((civicTint as (c: City, l: string, idx: number) => number)(city, layer, i)),
    );
  assert.ok(city.setPolicy('cleanAir', true));
  assert.ok(city.stats.conditions.pollution < before.conditions.pollution);
  assert.ok(city.stats.conditions.landValue > before.conditions.landValue);
  assert.equal(city.stats.expenses, before.expenses + before.conditions.cleanAirCost);
  assert.ok(city.setPolicy('education', 50));
  assert.equal(city.stats.conditions.education, 0);
  assert.equal(city.stats.conditions.costs.education, 40);
  assert.ok(city.setPolicy('education', 150));
  assert.equal(city.stats.conditions.costs.education, 120);
  assert.equal(city.stats.conditions.education, 100);
  assert.equal(city.setPolicy('health', 0), false);
  assert.equal(city.setPolicy('cleanAir', 1), false);
  const loaded = City.load(city.save());
  assert.deepEqual(loaded.stats, city.stats);
  assert.deepEqual(loaded.funding, city.funding);
});

test('Borrowing pays out once, charges exactly 36 months and preserves two years of history', () => {
  const city = new City(false),
    initial = city.money;
  assert.ok(city.setPolicy('bond', true));
  assert.equal(city.money, initial + 5000);
  assert.ok(!city.setPolicy('bond', true));
  for (let m = 0; m < 20; m++) city.tick();
  const next = City.load(city.save());
  assert.equal(next.bondMonths, 16);
  for (let m = 0; m < 16; m++) next.tick();
  assert.equal(next.money, initial - 400);
  assert.equal(next.stats.debtPayment, 0);
  assert.equal(next.bondMonths, 0);
  assert.equal(next.history.length, 24);
  assert.equal(next.history[0][0], 13);
  assert.equal(next.history.at(-1)?.[0], 36);
  next.tick();
  assert.equal(next.money, initial - 400);
  assert.ok(next.setPolicy('bond', true));
});

test('Legacy saves get standard funding; invalid fiscal data is rejected', () => {
  const raw = JSON.parse(district().save());
  delete raw.history;
  delete raw.bondMonths;
  delete raw.funding;
  const city = City.load(JSON.stringify(raw));
  assert.equal(city.funding.safety, 100);
  assert.equal(city.bondMonths, 0);
  assert.deepEqual(city.history, []);
  for (const patch of [
    { funding: { health: -1 } },
    { funding: { parks: '100' } },
    { bondMonths: 200 },
    { history: [[1, 3, 'x', 4, 5, 6]] },
  ])
    assert.throws(() => City.load(JSON.stringify({ ...raw, ...patch })));
});

test('The connected Autopilot player can manage services without starting the AI', (t) => {
  const service = new AwayService({
    delayMs: 60000,
  } as unknown as ConstructorParameters<typeof AwayService>[0]);
  t.after(() => service.close());
  const client = {};
  service.handle(client, {
    op: 'awayStart',
    token: '2'.repeat(64),
    mode: 'local',
    speed: 0,
    save: district().save(),
  });
  const apply = (key: string, value: unknown): { op: string; save?: string } => {
    const res = service.handle(client, { op: 'pilotEdit', command: 'policy', key, value });
    assert.ok(res);
    return res as { op: string; save?: string };
  };
  assert.equal(City.load(apply('safety', 75).save).funding.safety, 75);
  assert.equal(City.load(apply('bond', true).save).bondMonths, 36);
  assert.equal(apply('bond', true).op, 'pilotRejected');
});

test('Nova builds an actual rail commute on a transport turn without removing player lots', async () => {
  const city = new City();
  city.money = 25000;
  const prev = city.stats;
  const lots = city.type.slice();
  const move = await mayorTurn(city, { mode: 'local', deferCommit: true, transit: true });
  assert.equal(move.error, undefined);
  assert.ok(move.commit);
  assert.ok(move.strokes);
  for (const [index, stroke] of move.strokes.entries()) assert.ok(move.commit(city, stroke, index));
  assert.ok(city.stats.railCommuters > 0);
  assert.ok(city.stats.activeStops >= 2);
  assert.ok(city.stats.peakTrips < prev.peakTrips);
  assert.ok(lots.every((t, j) => !t || city.type[j] === t));
});
