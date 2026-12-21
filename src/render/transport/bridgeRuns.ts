import { N } from '../../shared/world.ts';
import { isStreet, isRail, axis } from './transport.ts';
import type { TransportGrid } from './transport.ts';

export interface SpanInfo {
  style: number;
  ew: boolean;
  start: number;
  length: number;
  edge: number;
  deck: number;
}

// Span markers are renderer-only. A crossing is divided at turns, junctions,
// changes of deck width or height, and at the ends of the chosen finish.
export const AZURE_SPAN = 6;
export const STRAIT_SPAN = 7;
const route: (((t: number) => boolean) | null)[] = [
  null,
  isStreet,
  isStreet,
  isRail,
  (t: number): boolean => t === 15,
  (t: number): boolean => t === 46 || t === 18 || t === 62,
];

function original(
  city: TransportGrid,
  x: number,
  start: number,
  end: number,
  requireRoad: (t: number) => boolean,
): boolean {
  for (let z = start; z <= end; z++) {
    const i = z * N + x;
    if (
      !requireRoad(city.type[i]) ||
      city.over?.[i] ||
      city.viaduct?.[i] ||
      city.crossing?.[i] ||
      city.bridgeStyle?.[i]
    )
      return false;
  }
  return true;
}

export function bridgeRuns(city: TransportGrid): Uint16Array {
  const runs = new Uint16Array(N * N);
  const surface = city.bridgeStyle,
    upper = city.upperBridgeStyle;
  for (let i = 0; i < runs.length; i++) {
    if (!surface?.[i] && !upper?.[i]) continue;
    const high = city.over?.[i] || city.viaduct?.[i];
    const style = high ? upper?.[i] : surface?.[i];
    if (!style || (!high && city.crossing?.[i]) || city.railRamps?.[i]) continue;
    const type = high || city.type[i];
    const mode = city.over?.[i] ? 4 : city.viaduct?.[i] ? 5 : isRail(type) ? 3 : type === 1 ? 1 : 2;
    const layer = city.over?.[i] ? city.over : city.viaduct?.[i] ? city.viaduct : city.type;
    const connects = route[mode];
    if (!connects || !layer) continue;
    const x = i % N,
      z = Math.floor(i / N);
    const east = (x > 0 && connects(layer[i - 1])) || (x < N - 1 && connects(layer[i + 1]));
    const south = (z > 0 && connects(layer[i - N])) || (z < N - 1 && connects(layer[i + N]));
    if (east && south) continue;
    const ew = mode === 5 ? east || !south : axis(city, x, z, i, type);
    runs[i] = (mode << 12) | (ew ? 8 : 0) | style;
  }
  // Split long sea crossings into evenly sized spans. Storing position and
  // length on every tile makes a remote edit invalidate both ends of a cable.
  for (let i = 0; i < runs.length; i++) {
    const key = runs[i];
    if (!key || key & 0xf00) continue;
    const ew = key & 8,
      step = ew ? 1 : N;
    const available = ew ? N - (i % N) : N - Math.floor(i / N);
    let count = 1;
    while (count < available && runs[i + count * step] === key) count++;
    const spans = Math.ceil(count / 12);
    let first = 0;
    for (let n = 1; n <= spans; n++) {
      const end = Math.round((n * count) / spans);
      for (let j = first; j < end; j++)
        runs[i + j * step] |= ((j - first) << 4) | ((end - first) << 8);
      first = end;
    }
  }
  if (city.terrainId === 'sf' && original(city, 47, 47, 55, isStreet))
    for (let z = 47; z <= 55; z++) runs[z * N + 47] = STRAIT_SPAN;
  if (city.terrainId === 'azure' && original(city, 78, 84, 90, (t) => t === 1))
    for (let z = 84; z <= 90; z++) runs[z * N + 78] = AZURE_SPAN;
  return runs;
}

export function spanInfo(code: number): SpanInfo | null {
  const mode = code >> 12;
  if (!mode) return null;
  return {
    style: code & 7,
    ew: Boolean(code & 8),
    start: (code >> 4) & 15,
    length: (code >> 8) & 15,
    edge: [0, 0.349, 0.45, 0.42, 0.45, 0.393][mode],
    deck: [0, 0.055, 0.07, 0.108, 0.93, 0.928][mode],
  };
}
