import { City } from '../shared/sim.ts';
import { atlasKey, Regions } from '../shared/regions.ts';
import type { StorageLike } from '../shared/regions.ts';

export const cityKey = 'cityscape.city.v1';
export const prefsKey = 'cityscape.prefs.v1';
export const savesKey = 'cityscape.saves.v1';
// The iOS app writes the same file, so a city can move between the two.
const format = 'cityscape.ipad.backup.v1';
const maxSaves = 6;
const maxBackupChars = 40_000_000;

/** A city that can be brought back. `regions` holds the other cities on its map. */
export interface EarlierSave {
  readonly at: number;
  readonly name: string;
  readonly pop: number;
  readonly month: number;
  readonly city: string;
  readonly regions: string | null;
  /** Taken just before a restore replaced the city. Kept apart from the rolling saves. */
  readonly replaced?: boolean;
}

export const isEarlierSave = (value: unknown): value is EarlierSave => {
  const v = value as Partial<EarlierSave> | null;
  return (
    !!v &&
    typeof v === 'object' &&
    Number.isFinite(v.at) &&
    typeof v.name === 'string' &&
    Number.isFinite(v.pop) &&
    Number.isFinite(v.month) &&
    typeof v.city === 'string' &&
    (v.regions === null || typeof v.regions === 'string')
  );
};

export function readSaves(storage: StorageLike): EarlierSave[] {
  try {
    const list: unknown = JSON.parse(storage.getItem(savesKey) ?? '[]');
    return Array.isArray(list) ? list.filter(isEarlierSave) : [];
  } catch {
    return [];
  }
}

function describe(city: City, regions: string | null, at: number): EarlierSave {
  return {
    at,
    name: city.name,
    pop: city.stats.pop,
    month: city.month,
    city: city.save(),
    regions,
  };
}

/**
 * Keeps the last six saves plus the city replaced by the latest restore.
 * Browser storage is small, so older saves are dropped when it fills up.
 */
export function keepSave(
  storage: StorageLike,
  city: City,
  { replaced = false, at = Date.now() }: { replaced?: boolean; at?: number } = {},
): boolean {
  const entry = {
    ...describe(city, storage.getItem(atlasKey), at),
    ...(replaced && { replaced }),
  };
  const old = readSaves(storage);
  const previous = replaced ? [entry] : old.filter((s) => s.replaced);
  const rolling = old.filter((s) => !s.replaced);
  if (!replaced) rolling.unshift(entry);
  rolling.length = Math.min(rolling.length, maxSaves);
  for (;;) {
    try {
      storage.setItem(savesKey, JSON.stringify([...previous, ...rolling]));
      return true;
    } catch {
      if (rolling.length > (replaced ? 0 : 1)) rolling.pop();
      else if (!replaced && previous.length) previous.pop();
      else return false;
    }
  }
}

export function makeBackup(storage: StorageLike, city: City, at = new Date()): string {
  const entries: Record<string, string> = { [cityKey]: city.save() };
  for (const key of [atlasKey, prefsKey]) {
    const value = storage.getItem(key);
    if (value !== null) entries[key] = value;
  }
  return JSON.stringify({
    format,
    exportedAt: at.toISOString().replace(/\.\d+Z$/, 'Z'),
    cityName: city.name,
    entries,
  });
}

export function backupName(city: City, at = new Date()): string {
  const slug = city.name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  return `${slug || 'zoneborough'}-${at.toISOString().slice(0, 10)}.zoneborough.json`;
}

const refuse = (slot: string): never => {
  throw new Error(`Missing city: ${slot}`);
};
/** Load every city in a map, so a damaged file is refused before anything changes. */
function checkRegions(raw: string, city: City): void {
  const memory: StorageLike = {
    getItem: (key) => (key === atlasKey ? raw : null),
    setItem() {},
    removeItem() {},
  };
  const { data } = new Regions(memory, city, refuse);
  if (!Array.isArray(data.regions) || !data.regions.length) throw new Error('No regions');
  for (const region of data.regions) {
    if (typeof region.name !== 'string' || !Array.isArray(region.links)) throw new Error('Region');
    for (const save of Object.values(region.slots)) if (save !== null) City.load(save);
  }
}

export function readBackup(text: string, at = Date.now()): EarlierSave {
  try {
    if (text.length > maxBackupChars) throw new Error('Too large');
    const file = JSON.parse(text) as {
      format?: unknown;
      entries?: Record<string, unknown>;
    };
    if (file.format !== format || !file.entries) throw new Error('Unknown format');
    const regions = file.entries[atlasKey];
    let raw = file.entries[cityKey];
    if (typeof raw !== 'string' && typeof regions === 'string') {
      const atlas = JSON.parse(regions) as Regions['data'];
      raw = atlas.regions[atlas.current].slots[atlas.active];
    }
    const city = City.load(raw);
    if (typeof regions === 'string') checkRegions(regions, city);
    return describe(city, typeof regions === 'string' ? regions : null, at);
  } catch {
    throw new Error('That file isn’t a Zoneborough backup, or it’s damaged.');
  }
}

/** Swap in an earlier save. Nothing changes unless the current city was kept first. */
export function restoreSave(storage: StorageLike, current: City, save: EarlierSave): City {
  const next = City.load(save.city);
  if (save.regions !== null) checkRegions(save.regions, next);
  if (!keepSave(storage, current, { replaced: true }))
    throw new Error('There isn’t enough browser storage to keep a copy of your current city.');
  const before = [cityKey, atlasKey].map((key) => [key, storage.getItem(key)] as const);
  const write = (key: string, value: string | null): void =>
    value === null ? storage.removeItem(key) : storage.setItem(key, value);
  try {
    write(atlasKey, save.regions);
    write(cityKey, save.city);
  } catch {
    // Clear both first, so there is always room to put the old values back.
    for (const [key] of before) storage.removeItem(key);
    for (const [key, value] of before) write(key, value);
    throw new Error('There isn’t enough browser storage to restore this city.');
  }
  return next;
}
