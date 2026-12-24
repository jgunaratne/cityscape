import assert from 'node:assert/strict';
import test from 'node:test';
import { MILESTONES, TOOLS, milestonesPassed } from '../src/shared/catalog.ts';
import { City } from '../src/shared/sim.ts';

test('Milestones pay once, when the peak population passes them', () => {
  assert.deepEqual(
    milestonesPassed(400, 1200).map((m) => m.pop),
    [500, 1000],
  );
  assert.deepEqual(milestonesPassed(500, 999), []);
  for (const m of MILESTONES) assert.equal(TOOLS[m.unlocks].unlock, m.pop);

  // A month that lifts the peak past a milestone pays the grant on top of income.
  const city = new City();
  while (city.peak < 500 && city.month < 240) {
    const { peak, money } = city;
    const net = city.stats.net;
    city.tick();
    const grants = milestonesPassed(peak, city.peak).reduce((sum, m) => sum + m.grant, 0);
    assert.equal(city.money, money + net + grants);
  }

  // Reopening a grown city doesn't pay it again.
  const grown = new City();
  grown.peak = 6000;
  const reopened = City.load(grown.save());
  const { money } = reopened;
  const { net } = reopened.stats;
  reopened.tick();
  assert.equal(reopened.money, money + net);
});
