import * as T from 'three';
import type { RecipeBuilder } from '../types.ts';

export interface SkylineCity {
  terrainId?: string | null;
}

// Original miniature silhouettes attached to ordinary, editable city lots.
// Each piece of the strait bridge belongs to its own tile so removing a road
// also removes the corresponding deck, towers, hangers and cables.
export function straitBridge(b: RecipeBuilder, x: number, z: number, lod: number): void {
  const red = 0xe34c2f,
    dark = 0x9c3426,
    cable = (t: number): number => {
      const s = Math.abs(t - 51);
      return s < 3 ? 0.92 + 2.45 * (s / 3) ** 2 : 3.37 - 1.96 * (s - 3);
    };
  for (const side of [-1, 1]) {
    const edge = x + side * 0.49;
    b.box(edge, 0.15, z, 0.05, 0.16, 1, red);
    if (z === 48 || z === 54) {
      b.box(edge, 1.6, z, 0.155, 3.9, 0.21, red);
      b.box(edge, 0.02, z, 0.26, 0.48, 0.41, 0xbac4c5);
      b.add('lamp', edge, 3.57, z, 0.062, 0.068, 0.062, 0xff5942);
    }
    const n = lod ? 3 : 6;
    for (let j = 0; j < n; j++) {
      const t = z - 0.5 + j / n,
        y = cable(t);
      b.rod(
        new T.Vector3(edge, y, t),
        new T.Vector3(edge, cable(t + 1 / n), t + 1 / n),
        0.055,
        red,
      );
      if (!lod || !(j % 2)) b.box(edge, (y + 0.19) / 2, t, 0.023, y - 0.19, 0.023, dark);
    }
  }
  if (z === 48 || z === 54)
    for (const h of [0.92, 1.49, 2.1, 2.7, 3.36]) b.box(x, h, z, 1.1, 0.09, 0.16, red);
}

export function skylineFeature(
  b: RecipeBuilder,
  city: SkylineCity,
  x: number,
  z: number,
  t: number,
  lod: number,
): boolean {
  const id = city.terrainId;
  if (id === 'sea' && t === 43 && x === 74 && z === 74) {
    x++;
    z++;
    b.add('paving', x, 0.038, z, 2.95, 0.076, 2.95, 0xd9d7cb);
    b.add('cylinder', x, 0.135, z, 2.2, 0.17, 2.2, 0xecc396);
    b.add('roundGlass', x, 0.33, z, 1.6, 0.24, 1.6, 0x578795);
    b.add('cylinder', x, 2.48, z, 0.21, 4.28, 0.21, 0xcedade);
    for (let i = 0; i < 3; i++) {
      const a = (i * 2 * Math.PI) / 3;
      const point = (r: number, y: number): T.Vector3 =>
        new T.Vector3(x + Math.sin(a) * r, y, z + Math.cos(a) * r);
      b.rod(point(0.75, 0.16), point(0.17, 2.6), 0.14, 0xf2f0e5);
      b.rod(point(0.17, 2.6), point(0.6, 4.6), 0.11, 0xf2f0e5);
    }
    const rings: [number, number, number, number, string?][] = [
      [2.62, 0.85, 0.13, 0xf2f0e5],
      [4.55, 1.06, 0.19, 0xe2e1d4],
      [4.7, 1.55, 0.11, 0xffb13e],
      [4.87, 1.61, 0.22, 0x30637c, 'roundGlass'],
      [5.02, 1.96, 0.1, 0xfffbf0],
      [5.13, 1.51, 0.14, 0xf68530],
      [5.22, 1.05, 0.07, 0xffb55f],
      [5.62, 0.054, 0.81, 0xdfe8ec],
    ];
    for (const [height, d, h, col, shape = 'cylinder'] of rings)
      b.add(shape, x, height, z, d, h, d, col);
    b.add('lamp', x, 6.04, z, 0.09, 0.09, 0.09, 0xff5942);
    return true;
  }
  const civic = id === 'la' && t === 38 && x === 81 && z === 64;
  const office = id === 'nyc' && t === 11 && x === 79 && z === 93;
  if (!civic && !office) return false;
  if (civic) {
    x += 0.5;
    z += 0.5;
  }
  const stone = civic ? 0xffefd3 : 0xdbceaf;
  b.add('paving', x, 0.04, z, civic ? 1.98 : 0.98, 0.08, civic ? 1.98 : 0.98, 0xcfc8ba);
  const tiers = civic
    ? [
        [1.76, 0.62],
        [1.31, 0.39],
        [0.95, 2.32],
        [0.79, 0.37],
        [0.64, 0.21],
      ]
    : [
        [0.92, 0.95],
        [0.79, 1.46],
        [0.68, 3.18],
        [0.52, 0.54],
        [0.38, 0.34],
        [0.26, 0.24],
      ];
  let y = 0.08;
  for (const [w, h] of tiers) {
    b.add('house', x, y + h / 2, z, w, h, w, stone);
    if (!lod)
      for (const side of [-1, 1])
        for (const edge of [-0.41, 0, 0.41]) {
          b.box(x + w * edge, y + h / 2, z + (side * w) / 2, 0.042, h, 0.034, 0xfff0ca);
          b.box(x + (side * w) / 2, y + h / 2, z + w * edge, 0.034, h, 0.042, 0xfff0ca);
        }
    y += h;
    b.box(x, y, z, w + 0.025, 0.045, w + 0.025, 0x8e9e9b);
  }
  if (civic) b.add('roof', x, y + 0.21, z, 0.72, 0.42, 0.72, 0x998a66);
  else {
    b.add('cylinder', x, y + 0.31, z, 0.12, 0.65, 0.12, 0xe9a451);
    b.add('cylinder', x, y + 0.86, z, 0.032, 0.75, 0.032, 0xe2e6e8);
    b.add('lamp', x, y + 1.26, z, 0.065, 0.065, 0.065, 0xff8d50);
  }
  return true;
}
