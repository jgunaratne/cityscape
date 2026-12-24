import assert from 'node:assert/strict';
import test from 'node:test';
import { City, TILE } from '../src/shared/sim.ts';
import { Tour, steps } from '../src/ui/tour.ts';
import type { TourGame } from '../src/ui/tour.ts';

const tryBuild = (city: City, tool: number, size?: number): void => {
  for (let i = 0; i < city.type.length; i++) if (!city.build(tool, [i], size).error) return;
  assert.fail(`Nowhere to build ${tool}`);
};

test('The tour follows real building, and never changes the city', () => {
  const city = new City();
  const tour = new Tour();
  const game = (extra: Partial<TourGame> = {}): TourGame => ({
    city,
    speed: 1,
    group: null,
    inspecting: false,
    busy: false,
    ...extra,
  });
  assert.equal(tour.check(game()), false);
  tour.start(city);
  const save = city.save();
  assert.equal(tour.check(game()), false);
  assert.deepEqual(tour.help(game()).action, ['roads', 'Choose Roads']);
  assert.equal(tour.help(game({ group: 1 })).action, undefined);
  assert.equal(city.save(), save);

  for (const tool of [TILE.ROAD, TILE.RES, TILE.COM]) {
    tryBuild(city, tool);
    assert.equal(tour.check(game()), true);
  }
  assert.equal(tour.step, 3);
  tryBuild(city, TILE.POWER);
  // A town that is short of water still needs a tower after its turbine.
  if (!tour.check(game())) {
    tryBuild(city, TILE.WATER);
    assert.equal(tour.check(game()), true);
  }
  assert.equal(tour.step, 4);
  assert.deepEqual(tour.help(game({ speed: 0 })).action, ['faster', 'Speed up']);
  tour.skip(city);
  assert.equal(tour.help(game({ busy: true })).action?.[0], 'putAway');
  assert.equal(tour.check(game({ inspecting: true })), true);
  assert.equal(tour.done, true);
  assert.equal(tour.step, steps.length);
  tour.stop();
  assert.equal(tour.active, false);
});
