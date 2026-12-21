import { N, hash } from '../../shared/world.ts';
import { towerHeight } from './towerHeight.ts';
import type { RecipeBuilder } from '../types.ts';

export interface TowerParcelCity {
  type: ArrayLike<number>;
  level: ArrayLike<number>;
  site: ArrayLike<number>;
  over: ArrayLike<number>;
  viaduct: ArrayLike<number>;
  terrainId?: string | null;
}

export interface TowerSite {
  anchor: number;
  tiles: number[];
  width: number;
  depth: number;
  level: number;
}

export interface LargeTowerSite {
  anchor: number;
  width: number;
  depth: number;
  level: number;
}

// Lots remain individually zoned and simulated. Pack mature lots in a stable
// order, taking full squares before pairs, including across renderer chunks.
// The low bits give the site's extent and the member's offset from its anchor.
export function towerParcels(city: TowerParcelCity): Uint8Array {
  const parcels = new Uint8Array(N * N);
  const eligible: number[] = [];
  for (let i = 0; i < parcels.length; i++) {
    const t = city.type[i];
    if ((t !== 10 && t !== 11 && t !== 35) || city.level[i] < 3) continue;
    if (city.site[i] || city.over[i] || city.viaduct[i]) continue;
    if (
      t === 11 &&
      ((city.terrainId === 'nyc' && i === 93 * N + 79) ||
        (city.terrainId === 'azure' && i === 77 * N + 79))
    )
      continue;
    eligible.push(i);
    parcels[i] = 1;
  }
  function available(i: number, j: number): boolean {
    return parcels[j] === 1 && city.type[i] === city.type[j];
  }
  function group(i: number, shape: number, level: number): void {
    const code = (level << 4) | shape;
    parcels[i] = code;
    if (shape & 1) parcels[i + 1] = code | 4;
    if (shape & 2) parcels[i + N] = code | 8;
    if (shape === 3) parcels[i + N + 1] = code | 12;
  }
  const lv = city.level;
  for (const i of eligible) {
    if (parcels[i] !== 1 || i % N === N - 1) continue;
    if (available(i, i + 1) && available(i, i + N) && available(i, i + N + 1)) {
      group(i, 3, Math.round((lv[i] + lv[i + 1] + lv[i + N] + lv[i + N + 1]) / 4));
    }
  }
  for (const i of eligible) {
    if (parcels[i] !== 1) continue;
    if (i % N !== N - 1 && available(i, i + 1)) group(i, 1, Math.round((lv[i] + lv[i + 1]) / 2));
    else if (available(i, i + N)) group(i, 2, Math.round((lv[i] + lv[i + N]) / 2));
    else parcels[i] = 0;
  }
  return parcels;
}

export function towerSite(
  parcels: ArrayLike<number> | null | undefined,
  i: number,
): TowerSite | null {
  const code = parcels?.[i];
  if (!code) return null;
  const anchor = i - (code & 4 ? 1 : 0) - (code & 8 ? N : 0);
  const tiles = [anchor];
  if (code & 1) tiles.push(anchor + 1);
  if (code & 2) tiles.push(anchor + N);
  if ((code & 3) === 3) tiles.push(anchor + N + 1);
  return { anchor, tiles, width: 1 + (code & 1), depth: 1 + ((code >> 1) & 1), level: code >> 4 };
}

// A shared multistory lobby and wings fill the parcel. Use actual windowed
// volumes instead of stretching a one-lot building (or its window texture).
export function drawLargeTower(
  b: RecipeBuilder,
  site: LargeTowerSite,
  kind: number,
  lod: number,
): void {
  const { anchor, width, depth, level } = site;
  const x = anchor % N,
    z = Math.floor(anchor / N);
  const square = width === depth;
  const turn = width === 1 || (square && hash(x, z, 863) < 0.5);
  const cx = x + (width - 1) / 2,
    cz = z + (depth - 1) / 2;
  const finish = hash(x, z, 864);
  const style = Math.floor(hash(x, z, 865) * 4);
  const top = towerHeight(x, z, level, width * depth);
  const wide = square ? 1.84 : 0.91;
  const plinth = square ? 1.21 : 0.84;
  const glass = [0x207e96, 0x224274, 0x417d88, 0x816279, 0x36a99b][Math.floor(finish * 5)];
  const stone = [0xf4daa4, 0xc06a49, 0xc1d6d9, 0xefede2][Math.floor(hash(x, z, 866) * 4)];
  const trim = finish < 0.5 ? 0xf9f5db : 0xe39f54;
  const dark = 0x25394b;
  const far = lod === 2;
  const s = hash(x, z, 867) < 0.5 ? 1 : -1;
  function part(
    key: string,
    dx: number,
    y: number,
    dz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    rot = 0,
  ): void {
    b.add(
      key,
      cx + (turn ? dz : dx) * s,
      y + h / 2,
      cz + (turn ? -dx : dz) * s,
      w,
      h,
      d,
      color,
      (turn ? Math.PI / 2 : 0) + rot,
    );
  }
  function antenna(dx: number, y: number, h: number): void {
    part('box', dx, y, 0, 0.038, h, 0.038, trim);
    if (!far) part('lamp', dx, y + h - 0.03, 0, 0.076, 0.076, 0.076, 0xff4838);
  }
  part(kind === 10 ? 'house' : 'glass', 0, 0, 0, 1.84, plinth, wide, kind === 10 ? stone : dark);
  if (!far) {
    part('paving', 0, 0, 0, 1.98, 0.05, depth === width ? 1.98 : 0.985, 0xbac4bf);
    part('box', 0, plinth - 0.063, 0, 1.91, 0.064, wide + 0.04, kind === 35 ? 0x9454df : trim);
    part('lawn', 0, plinth, 0, 1.8, 0.025, wide - 0.04, 0x68b449);
    if (!lod)
      for (const side of [-1, 1]) {
        part('box', 0, 0.255, side * (wide / 2 + 0.008), 0.9, 0.045, 0.066, trim);
        part('light', 0, 0.056, (side * wide) / 2, 0.7, 0.19, 0.016, 0xffdf94);
        for (const u of [-0.39, 0.39])
          part('box', u, 0.042, side * (wide / 2 + 0.022), 0.038, 0.215, 0.038, dark);
      }
  }
  const rise = top - plinth;
  const d = square ? 1.23 : 0.71;
  if (style === 0) {
    // A stepped limestone crown, with inset glazed galleries and a beacon.
    let y = plinth;
    for (const [w, h] of [
      [1.59, 0.47],
      [1.22, 0.3],
      [0.85, 0.16],
      [0.54, 0.07],
    ]) {
      const height = rise * h;
      const depth = d * (0.46 + w * 0.34);
      part(w < 0.6 ? 'glass' : 'house', 0, y, 0, w, height, depth, w < 0.6 ? glass : stone);
      if (!far) {
        part('box', 0, y + height - 0.055, 0, w + 0.06, 0.055, depth + 0.06, trim);
        for (const side of [-1, 1])
          part('glass', 0, y, (side * depth) / 2, w * 0.34, height - 0.055, 0.065, glass);
      }
      y += height;
    }
    part('roof', 0, top, 0, 0.57, 0.51, 0.58, 0x359080);
    antenna(0, top + 0.46, 0.88);
  } else if (style === 1) {
    // Divided towers with two inhabited skybridges and a cutaway crown.
    for (const side of [-1, 1]) {
      const h = rise * (side > 0 ? 1 : 0.81);
      part('slopeGlass', side * 0.471, plinth, 0, 0.67, h, d, glass, side > 0 ? 0 : Math.PI);
      part('box', side * 0.804, plinth, 0, 0.052, h + 0.08, d * 0.24, trim);
    }
    for (const t of [0.29, 0.52]) {
      part('glass', 0, plinth + t * rise, 0, 0.46, 0.28, d * 0.64, dark);
      if (!far) part('light', 0, plinth + t * rise - 0.03, 0, 0.34, 0.03, d * 0.66, 0xffdb8e);
    }
  } else if (style === 2) {
    // Offset garden wing against a tapering, full-height central needle.
    part('taperGlass', 0.236, plinth, 0, 1.17, rise, d, glass);
    part('house', -0.51, plinth, 0, 0.63, rise * 0.49, d * 0.92, stone);
    part('glass', -0.41, plinth + rise * 0.49, 0, 0.43, rise * 0.17, d * 0.65, dark);
    part('roof', 0.236, top, 0, 0.41, 0.43, d * 0.36, trim);
    antenna(0.236, top + 0.4, 0.69);
    if (!far)
      for (const t of [0.21, 0.49, 0.76, 0.94]) {
        const k = 1 - 0.68 * t;
        part('box', 0.236, plinth + t * rise, 0, 1.17 * k + 0.06, 0.065, d * k + 0.06, trim);
      }
  } else {
    // Three interlocking bays overlook a circular sky lounge.
    for (const side of [-1, 0, 1]) {
      const h = rise * (side === 0 ? 1 : side < 0 ? 0.73 : 0.53);
      const w = side ? 0.79 : 0.98;
      part(
        far ? 'roundGlassFar' : 'roundGlass',
        side * 0.49,
        plinth,
        0,
        w,
        h,
        d * (side ? 0.8 : 1),
        glass,
      );
      if (!far) {
        part(
          'cylinder',
          side * 0.49,
          plinth + h,
          0,
          w + 0.05,
          0.061,
          d * (side ? 0.8 : 1) + 0.05,
          trim,
        );
        for (let i = 1; i < (lod ? 3 : 6); i++)
          part(
            'cylinder',
            side * 0.49,
            plinth + (i * h) / (lod ? 3 : 6),
            0,
            w + 0.035,
            0.037,
            d * (side ? 0.8 : 1) + 0.035,
            trim,
          );
      }
    }
    part(far ? 'roundGlassFar' : 'roundGlass', 0, top, 0, 0.74, 0.38, d * 0.76, dark);
    antenna(0, top + 0.38, 0.55);
  }
}
