import { N } from './world.js';

const GRID_LEN = N * N;

// Single source of truth for mutable per-tile layers persisted in saves and
// captured/restored by undo. `conflictCheck: false` skips fields that change
// naturally during simulation ticks (growth stage and construction progress)
// when validating multiplayer undo.
export const TILE_LAYERS = Object.freeze([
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
  Object.freeze({ key: 'dir', conflictCheck: true }),
  Object.freeze({ key: 'bridgeStyle', conflictCheck: true }),
  Object.freeze({ key: 'upperBridgeStyle', conflictCheck: true }),
]);

export function createTileLayers(target) {
  for (const { key } of TILE_LAYERS) {
    target[key] = new Uint8Array(GRID_LEN);
  }
  return target;
}

export function captureTile(city, idx) {
  const values = new Uint8Array(TILE_LAYERS.length);
  for (let k = 0; k < TILE_LAYERS.length; k++) {
    const arr = city[TILE_LAYERS[k].key];
    values[k] = arr ? arr[idx] : 0;
  }
  return { idx, values };
}

export function restoreTile(city, snap) {
  const { idx, values } = snap;
  for (let k = 0; k < TILE_LAYERS.length; k++) {
    const arr = city[TILE_LAYERS[k].key];
    if (arr) arr[idx] = values[k];
  }
}

export function matchesTile(city, snap) {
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
export function gridSignature(city, topology) {
  const {
    type,
    level,
    over,
    bus,
    under,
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
      fast[i] |
      (viaduct[i] << 1) |
      (site[i] << 7) |
      (topology ? 0 : (bridgeStyle[i] << 15) | (upperBridgeStyle[i] << 18));
    h = Math.imul(h ^ network, 16777619);
    h = Math.imul(h ^ extra, 16777619);
  }
  return h >>> 0;
}
