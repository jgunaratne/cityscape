import assert from 'node:assert/strict';
import test from 'node:test';
import {
  backupName,
  cityKey,
  keepSave,
  makeBackup,
  readBackup,
  readSaves,
  restoreSave,
  savesKey,
} from '../src/session/saves.ts';
import { atlasKey, Regions } from '../src/shared/regions.ts';
import { City } from '../src/shared/sim.ts';

function memory(limit = Infinity) {
  const data = new Map<string, string>();
  return {
    data,
    getItem: (key: string) => data.get(key) ?? null,
    setItem(key: string, value: string) {
      const others = [...data].reduce((n, [k, v]) => n + (k === key ? 0 : v.length), 0);
      if (others + value.length > limit) throw new Error('QuotaExceededError');
      data.set(key, value);
    },
    removeItem: (key: string) => void data.delete(key),
  };
}
const named = (name: string): City => {
  const city = new City();
  city.name = name;
  return city;
};

test('Earlier saves keep the last six and survive a full browser', () => {
  const store = memory();
  for (let at = 1; at <= 8; at++) assert.ok(keepSave(store, named(`City ${at}`), { at }));
  assert.deepEqual(
    readSaves(store).map((s) => s.name),
    ['City 8', 'City 7', 'City 6', 'City 5', 'City 4', 'City 3'],
  );
  const one = JSON.stringify(readSaves(store).slice(0, 1)).length;
  const small = memory(one * 2.5);
  for (let at = 1; at <= 4; at++) assert.ok(keepSave(small, named(`City ${at}`), { at }));
  assert.deepEqual(
    readSaves(small).map((s) => s.name),
    ['City 4', 'City 3'],
  );
  assert.equal(keepSave(memory(10), named('No room')), false);
  store.data.set(savesKey, '{broken');
  assert.deepEqual(readSaves(store), []);
});

test('A backup restores the city and its regions, and keeps the replaced city', () => {
  const store = memory();
  const mine = named('My town');
  mine.money = 1234;
  const regions = new Regions(store, mine, () => new City(false));
  store.setItem(atlasKey, JSON.stringify(regions.data));
  const file = makeBackup(store, mine, new Date('2026-12-23T00:00:00Z'));
  assert.equal(
    backupName(mine, new Date('2026-12-23T00:00:00Z')),
    'my-town-2026-12-23.zoneborough.json',
  );

  const other = memory();
  const current = named('Other town');
  other.setItem(cityKey, current.save());
  other.setItem(atlasKey, store.getItem(atlasKey)!);
  const next = restoreSave(other, current, readBackup(file));
  assert.equal(next.name, 'My town');
  assert.equal(next.money, 1234);
  assert.equal(City.load(other.getItem(cityKey)).name, 'My town');
  assert.equal(readSaves(other).find((s) => s.replaced)?.name, 'Other town');

  // A city with no regions must not inherit the ones already in the browser.
  const lone = readBackup(makeBackup(memory(), mine));
  restoreSave(other, next, lone);
  assert.equal(other.getItem(atlasKey), null);
});

test('Damaged or unrelated files are refused before anything changes', () => {
  const store = memory();
  const good = JSON.parse(makeBackup(store, named('Town'))) as {
    format: string;
    entries: Record<string, string>;
  };
  for (const bad of [
    'not json',
    '{}',
    JSON.stringify({ ...good, format: 'something.else' }),
    JSON.stringify({ ...good, entries: { [cityKey]: '{"v":3}' } }),
    JSON.stringify({ ...good, entries: { ...good.entries, [atlasKey]: '{"regions":[]}' } }),
  ])
    assert.throws(() => readBackup(bad), /isn’t a Zoneborough backup/);
});

test('A restore that runs out of room puts the current city back', () => {
  const store = memory();
  const current = named('Current');
  store.setItem(cityKey, current.save());
  const save = readBackup(makeBackup(memory(), named('Next')));
  const { setItem } = store;
  store.setItem = (key, value) => {
    if (key === cityKey && value === save.city) throw new Error('QuotaExceededError');
    setItem(key, value);
  };
  assert.throws(() => restoreSave(store, current, save), /enough browser storage/);
  assert.equal(City.load(store.getItem(cityKey)).name, 'Current');
});
