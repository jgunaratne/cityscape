import { N } from './world.ts';

const GRID_LEN = N * N;

export type TileLayerKey =
  | 'type'
  | 'level'
  | 'buildMonths'
  | 'site'
  | 'viaduct'
  | 'fast'
  | 'crossing'
  | 'over'
  | 'bus'
  | 'under'
  | 'pipe'
  | 'dir'
  | 'bridgeStyle'
  | 'upperBridgeStyle';

export interface TileLayerDef {
  readonly key: TileLayerKey;
  readonly conflictCheck: boolean;
}

export interface TileSnapshot {
  idx: number;
  values: Uint8Array;
}

export interface TileLayerHolder {
  type: Uint8Array;
  level: Uint8Array;
  buildMonths: Uint8Array;
  site: Uint8Array;
  viaduct: Uint8Array;
  fast: Uint8Array;
  crossing: Uint8Array;
  over: Uint8Array;
  bus: Uint8Array;
  under: Uint8Array;
  pipe: Uint8Array;
  dir: Uint8Array;
  bridgeStyle: Uint8Array;
  upperBridgeStyle: Uint8Array;
}

// Single source of truth for mutable per-tile layers persisted in saves and
// captured/restored by undo. `conflictCheck: false` skips fields that change
// naturally during simulation ticks (growth stage and construction progress)
// when validating multiplayer undo.
export const TILE_LAYERS: readonly TileLayerDef[] = Object.freeze([
  Object.freeze({ key: 'type', conflictCheck: true }),
  Object.freeze({ key: 'level', conflictCheck: false }),
  Object.freeze({ key: 'buildMonths', conflictCheck: false }),
  Object.freeze({ key: 'site', conflictCheck: true }),
  Object.freeze({ key: 'viaduct', conflictCheck: true }),
  Object.freeze({ key: 'fast', conflictCheck: true }),
  Object.freeze({ key: 'crossing', conflictCheck: true }),
  Object.freeze({ key: 'over', conflictCheck: true }),
  Object.freeze({ key: 'bus', conflictCheck: true }),
  Object.freeze({ key: 'under', conflictCheck: true }),
  Object.freeze({ key: 'pipe', conflictCheck: true }),
  Object.freeze({ key: 'dir', conflictCheck: true }),
  Object.freeze({ key: 'bridgeStyle', conflictCheck: true }),
  Object.freeze({ key: 'upperBridgeStyle', conflictCheck: true }),
]);

export function createTileLayers<T extends object>(target: T): T & TileLayerHolder {
  const holder = target as T & Record<TileLayerKey, Uint8Array>;
  for (const { key } of TILE_LAYERS) {
    holder[key] = new Uint8Array(GRID_LEN);
  }
  return holder;
}

export function captureTile(city: Partial<TileLayerHolder>, idx: number): TileSnapshot {
  const values = new Uint8Array(TILE_LAYERS.length);
  for (let k = 0; k < TILE_LAYERS.length; k++) {
    const arr = city[TILE_LAYERS[k].key];
    values[k] = arr ? arr[idx] : 0;
  }
  return { idx, values };
}

export function restoreTile(city: Partial<TileLayerHolder>, snap: TileSnapshot): void {
  const { idx, values } = snap;
  for (let k = 0; k < TILE_LAYERS.length; k++) {
    const arr = city[TILE_LAYERS[k].key];
    if (arr) arr[idx] = values[k];
  }
}

export function matchesTile(city: Partial<TileLayerHolder>, snap: TileSnapshot): boolean {
  const { idx, values } = snap;
  for (let k = 0; k < TILE_LAYERS.length; k++) {
    const layer = TILE_LAYERS[k];
    if (!layer.conflictCheck) continue;
    const arr = city[layer.key];
    if (arr && arr[idx] !== values[k]) return false;
  }
  return true;
}

// Count occupied lots for routing, but include each development stage for
// rendering. Mix rail and site metadata separately so the fields fit without
// losing bits, even when a whole run of tracks changes at once.
export function gridSignature(city: TileLayerHolder, topology: boolean): number {
  const {
    type,
    level,
    over,
    bus,
    under,
    pipe,
    dir,
    crossing,
    site,
    fast,
    viaduct,
    bridgeStyle,
    upperBridgeStyle,
  } = city;
  let h = 2166136261;
  for (let i = 0; i < GRID_LEN; i++) {
    const lot = type[i] | ((topology ? Number(level[i] > 0) : level[i]) << 6);
    const network =
      lot |
      (over[i] << 9) |
      (bus[i] << 13) |
      (under[i] << 18) |
      (dir[i] << 24) |
      (crossing[i] << 26);
    const extra =
      (viaduct[i] << 1) |
      (site[i] << 7) |
      (pipe[i] << 21) |
      (fast[i] << 22) |
      (topology ? 0 : (bridgeStyle[i] << 15) | (upperBridgeStyle[i] << 18));
    h = Math.imul(h ^ network, 16777619);
    h = Math.imul(h ^ extra, 16777619);
  }
  return h >>> 0;
}
