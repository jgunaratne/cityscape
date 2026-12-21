import { BRIDGE_STYLES } from './bridgeStyles.ts';
import { GRID_LEN, MAX_SAVE_CHARS, TILE, VALID_SURFACE_TYPES, isRoadType } from './catalog.ts';
import { readNeighbors } from './intercity.ts';
import { restoreCivicData } from './municipal.ts';
import { validateSites } from './sites.ts';
import { N } from './world.ts';
import type { City } from './sim.ts';

export type CityConstructor = new (starter?: boolean, terrainId?: string) => City;

export function encodeRle(arr: ArrayLike<number>): number[] {
  const out: number[] = [];
  let cur = arr[0];
  let count = 1;
  for (let i = 1; i < GRID_LEN; i++) {
    if (arr[i] === cur) {
      count++;
    } else {
      out.push(cur, count);
      cur = arr[i];
      count = 1;
    }
  }
  out.push(cur, count);
  return out;
}

export function decodeLayerRle(
  rle: unknown,
  target: Uint8Array,
  validator: (v: number) => boolean,
  label: string,
): void {
  if (
    !Array.isArray(rle) ||
    rle.length === 0 ||
    (rle.length & 1) !== 0 ||
    rle.length > GRID_LEN * 2
  ) {
    throw new Error(`Invalid RLE array for ${label}`);
  }
  let offset = 0;
  for (let i = 0; i < rle.length; i += 2) {
    const val: unknown = rle[i];
    const count: unknown = rle[i + 1];
    if (typeof val !== 'number' || !Number.isInteger(val) || !validator(val)) {
      throw new Error(`Invalid value in ${label}`);
    }
    if (
      typeof count !== 'number' ||
      !Number.isInteger(count) ||
      count <= 0 ||
      offset + count > GRID_LEN
    ) {
      throw new Error(`Invalid run length in ${label}`);
    }
    target.fill(val, offset, offset + count);
    offset += count;
  }
  if (offset !== GRID_LEN) {
    throw new Error(`Incomplete RLE data for ${label}`);
  }
}

export function encodeCity(city: City, rng: number): string {
  const packed = new Uint16Array(GRID_LEN);
  for (let i = 0; i < GRID_LEN; i++) {
    packed[i] = (city.type[i] & 0x3f) | ((city.level[i] & 0x07) << 6);
  }

  return JSON.stringify({
    v: 3,
    neighbors: city.neighbors,
    terrainId: city.terrainId,
    center: city.center,
    site: encodeRle(city.site),
    fast: encodeRle(city.fast),
    viaduct: encodeRle(city.viaduct),
    name: city.name,
    month: city.month,
    money: city.money,
    tax: city.tax,
    history: city.history,
    funding: city.funding,
    bondMonths: city.bondMonths,
    peak: city.peak,
    revision: city.revision,
    rng: rng >>> 0,
    rle: encodeRle(packed),
    buildMonths: encodeRle(city.buildMonths),
    crossing: encodeRle(city.crossing),
    over: encodeRle(city.over),
    bus: encodeRle(city.bus),
    under: encodeRle(city.under),
    pipe: encodeRle(city.pipe),
    dir: encodeRle(city.dir),
    bridgeStyle: encodeRle(city.bridgeStyle),
    upperBridgeStyle: encodeRle(city.upperBridgeStyle),
  });
}

export function decodeCity(
  CityClass: CityConstructor,
  jsonString: unknown,
): { city: City; rng: number } {
  if (typeof jsonString !== 'string' || jsonString.length === 0) {
    throw new Error('Save data must be a non-empty string');
  }
  if (jsonString.length > MAX_SAVE_CHARS) {
    throw new Error('Save data exceeds maximum allowed size');
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(jsonString);
  } catch {
    throw new Error('Malformed JSON save data');
  }

  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('Invalid save payload');
  }
  const data = parsed as Record<string, unknown>;
  if (typeof data.v !== 'number' || ![1, 2, 3].includes(data.v)) {
    throw new Error(`Unsupported save version: ${String(data.v)}`);
  }

  const city = new CityClass(false, (data.terrainId ?? 'azure') as string);
  if (data.center != null) {
    if (
      !Array.isArray(data.center) ||
      data.center.length !== 2 ||
      !data.center.every(
        (n): n is number => typeof n === 'number' && Number.isFinite(n) && n >= 0 && n < N,
      )
    )
      throw new Error('Invalid city center');
    city.center = [data.center[0], data.center[1]];
  }

  // Decode surface type + level (v1: 4-bit type, v2: 5-bit type, v3: 6-bit type).
  const { rle } = data;
  if (
    !Array.isArray(rle) ||
    rle.length === 0 ||
    (rle.length & 1) !== 0 ||
    rle.length > GRID_LEN * 2
  ) {
    throw new Error('Invalid RLE grid data');
  }

  let offset = 0;
  const bits = data.v + 3;
  for (let i = 0; i < rle.length; i += 2) {
    const val: unknown = rle[i];
    const count: unknown = rle[i + 1];
    if (
      typeof val !== 'number' ||
      !Number.isInteger(val) ||
      val < 0 ||
      val > (data.v === 3 ? 511 : 255)
    ) {
      throw new Error('Invalid packed tile value');
    }
    if (
      typeof count !== 'number' ||
      !Number.isInteger(count) ||
      count <= 0 ||
      offset + count > GRID_LEN
    ) {
      throw new Error('Corrupted RLE grid data');
    }
    const t = val & ((1 << bits) - 1);
    const lv = val >>> bits;
    if (!VALID_SURFACE_TYPES.has(t) || lv > 5) {
      throw new Error('Invalid tile type or level in save data');
    }
    city.type.fill(t, offset, offset + count);
    city.level.fill(lv, offset, offset + count);
    offset += count;
  }

  if (offset !== GRID_LEN) {
    throw new Error(`Incomplete grid data: expected ${GRID_LEN}, got ${offset}`);
  }

  if (data.v === 3 && data.viaduct !== undefined)
    decodeLayerRle(
      data.viaduct,
      city.viaduct,
      (v: number) => v === 0 || v === 18 || v === 46 || v === 62,
      'viaduct',
    );
  if (data.v === 3 && data.fast !== undefined)
    decodeLayerRle(data.fast, city.fast, (v: number) => v >= 0 && v <= 2, 'fast');
  if (data.v === 3 && data.pipe !== undefined)
    decodeLayerRle(data.pipe, city.pipe, (v: number) => v === 0 || v === 1, 'pipe');
  if (data.v === 3 && data.bridgeStyle !== undefined)
    decodeLayerRle(
      data.bridgeStyle,
      city.bridgeStyle,
      (v: number) => v >= 0 && v < BRIDGE_STYLES.length,
      'bridgeStyle',
    );
  if (data.v === 3 && data.upperBridgeStyle !== undefined)
    decodeLayerRle(
      data.upperBridgeStyle,
      city.upperBridgeStyle,
      (v: number) => v >= 0 && v < BRIDGE_STYLES.length,
      'upperBridgeStyle',
    );
  if (data.v === 3) {
    decodeLayerRle(data.site, city.site, (v: number) => v >= 0 && v <= 254, 'site');
    validateSites(city);
  }
  if (data.v >= 2) {
    if (data.buildMonths !== undefined)
      decodeLayerRle(
        data.buildMonths,
        city.buildMonths,
        (v: number) => v >= 0 && v <= 4,
        'buildMonths',
      );
    if (data.crossing !== undefined) {
      decodeLayerRle(data.crossing, city.crossing, (v: number) => v >= 0 && v <= 2, 'crossing');
      for (let i = 0; i < GRID_LEN; i++)
        if (city.crossing[i] && !isRoadType(city.type[i])) throw new Error('Invalid road overpass');
    }
    decodeLayerRle(
      data.over,
      city.over,
      (v: number) => v === 0 || v === TILE.ELEVATED_FREEWAY,
      'over',
    );
    decodeLayerRle(data.bus, city.bus, (v: number) => v === 0 || v === TILE.BUS_STOP, 'bus');
    decodeLayerRle(
      data.under,
      city.under,
      (v: number) =>
        v === 0 || v === TILE.SUBWAY_TUNNEL || v === TILE.SUBWAY_STATION || v === TILE.PORTAL,
      'under',
    );
    decodeLayerRle(data.dir, city.dir, (v: number) => v >= 0 && v <= 3, 'dir');
  }

  for (let i = 0; i < GRID_LEN; i++) {
    if (
      (city.bridgeStyle[i] || city.upperBridgeStyle[i]) &&
      (!city.terrain.water(i % N, Math.floor(i / N)) ||
        (city.bridgeStyle[i] && !isRoadType(city.type[i]) && city.type[i] !== TILE.RAIL) ||
        (city.upperBridgeStyle[i] && !city.over[i] && !city.viaduct[i]))
    )
      throw new Error('Invalid bridge style location');
    if (city.fast[i] && city.type[i] !== 17 && city.type[i] !== 18 && !city.crossing[i])
      throw new Error('Invalid express track');
    if (city.under[i] === 37 && city.type[i] !== 17) throw new Error('Invalid rail portal');
    if (
      city.viaduct[i] &&
      (city.over[i] ||
        city.site[i] ||
        city.crossing[i] ||
        (city.type[i] && !isRoadType(city.type[i]) && city.type[i] !== TILE.RAIL))
    )
      throw new Error('Invalid elevated rail');
  }
  if (data.name !== undefined && typeof data.name !== 'string') {
    throw new Error('Invalid city name in save data');
  }
  city.name =
    typeof data.name === 'string' && data.name.length > 0 ? data.name.slice(0, 64) : 'Port Azure';

  for (const key of ['month', 'money', 'tax', 'peak', 'revision'] as const) {
    if (data[key] !== undefined && (typeof data[key] !== 'number' || !Number.isFinite(data[key]))) {
      throw new Error(`Invalid numeric field: ${key}`);
    }
  }

  city.month =
    typeof data.month === 'number' && Number.isFinite(data.month) && data.month >= 0
      ? Math.floor(data.month)
      : 0;
  city.money = typeof data.money === 'number' && Number.isFinite(data.money) ? data.money : 4500;
  city.tax = typeof data.tax === 'number' && Number.isFinite(data.tax) ? data.tax : 9;
  city.peak =
    typeof data.peak === 'number' && Number.isFinite(data.peak) && data.peak >= 0
      ? Math.floor(data.peak)
      : 0;
  city.revision =
    typeof data.revision === 'number' && Number.isFinite(data.revision) && data.revision >= 0
      ? Math.floor(data.revision)
      : 0;
  const rng =
    typeof data.rng === 'number' && Number.isInteger(data.rng) ? data.rng >>> 0 : 0x51a7c0de;

  city.neighbors = readNeighbors(data.neighbors);
  restoreCivicData(city, data);
  return { city, rng };
}
