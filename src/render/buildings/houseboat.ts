import { N, terrainOf } from '../../shared/world.ts';
import type { Terrain } from '../../shared/world.ts';
import { pick } from '../../shared/util.ts';
import type { RecipeBuilder } from '../types.ts';

export interface HouseboatCity {
  terrain?: Terrain;
  terrainId?: string;
}

const HULLS = [0x3d352e, 0x2f3b47, 0x4b3b30, 0x32424a];
const CABINS = [0xd95f43, 0x2f8f9d, 0xe8b44c, 0xf3ead8, 0x3b638c, 0x5c8f68, 0xc76b7b];
const ROOFS = [0x3b4856, 0x56687a, 0x8b4a3a, 0x2f5f68, 0x485648];
const TIMBER = 0x9b744b;
const PILING = 0x67472c;
const WHITE = 0xfbf9e6;
const GLASS = 0xffe49c;

function shoreDir(city: HouseboatCity, x: number, z: number): [number, number] {
  const { water } = terrainOf(city);
  const dirs: readonly [number, number][] = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
  ];
  for (const [dx, dz] of dirs) {
    const nx = x + dx;
    const nz = z + dz;
    if (nx >= 0 && nx < N && nz >= 0 && nz < N && !water(nx, nz)) return [dx, dz];
  }
  return [0, 1];
}

export function vacantMooring(
  b: RecipeBuilder,
  city: HouseboatCity,
  x: number,
  z: number,
  lod: number,
): void {
  const [sx, sz] = shoreDir(city, x, z);
  // Timber mooring dock extending from the shore into the water slip.
  const ew = sx !== 0;
  b.add(
    'wood',
    x + sx * 0.28,
    0.06,
    z + sz * 0.28,
    ew ? 0.56 : 0.22,
    0.04,
    ew ? 0.22 : 0.56,
    TIMBER,
  );
  if (lod < 2) {
    for (const dx of [-0.34, 0.34]) {
      for (const dz of [-0.34, 0.34]) {
        b.add('cylinder', x + dx, 0.04, z + dz, 0.045, 0.34, 0.045, PILING);
      }
    }
    b.box(x - sx * 0.16, 0.05, z - sz * 0.16, 0.12, 0.06, 0.12, 0xff7043);
  }
}

export function houseboat(
  b: RecipeBuilder,
  city: HouseboatCity,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
): void {
  const [sx, sz] = shoreDir(city, x, z);
  const angle = Math.atan2(sx, sz);
  const ew = sx !== 0;
  const hull = pick(HULLS, r);
  const cabin = pick(CABINS, q);
  const roof = pick(ROOFS, (r + q) % 1);
  const stories = lv >= 4 ? 2 : 1;

  // Gangway pier linking the floating home to the shoreline.
  b.add(
    'wood',
    x + sx * 0.38,
    0.08,
    z + sz * 0.38,
    ew ? 0.44 : 0.2,
    0.036,
    ew ? 0.2 : 0.44,
    TIMBER,
  );
  if (lod < 2) {
    for (const side of [-0.14, 0.14]) {
      b.add(
        'cylinder',
        x + sx * 0.44 + (ew ? 0 : side),
        0.02,
        z + sz * 0.44 + (ew ? side : 0),
        0.04,
        0.34,
        0.04,
        PILING,
      );
    }
  }

  // Floating barge hull + timber deck.
  const bx = x - sx * 0.04;
  const bz = z - sz * 0.04;
  const w = ew ? 0.66 : 0.56;
  const d = ew ? 0.56 : 0.66;
  b.box(bx, 0.035, bz, w + 0.08, 0.1, d + 0.08, hull);
  b.add('wood', bx, 0.095, bz, w + 0.1, 0.03, d + 0.1, TIMBER);

  // Main painted cabin (1 or 2 stories on higher-level houseboats).
  const cabinH = stories === 2 ? 0.46 : 0.26;
  b.add(
    'siding',
    bx - sx * 0.04,
    0.11 + cabinH * 0.5,
    bz - sz * 0.04,
    w * 0.84,
    cabinH,
    d * 0.84,
    cabin,
  );

  // Roof (sloped/pitched gable or modern flat terrace with trim).
  const roofY = 0.11 + cabinH;
  if (r > 0.45) {
    b.add(
      'gable',
      bx - sx * 0.04,
      roofY + 0.085,
      bz - sz * 0.04,
      w * 0.9,
      0.17,
      d * 0.9,
      roof,
      angle,
    );
  } else {
    b.box(bx - sx * 0.04, roofY + 0.025, bz - sz * 0.04, w * 0.92, 0.045, d * 0.92, WHITE);
    b.box(bx - sx * 0.04, roofY + 0.055, bz - sz * 0.04, w * 0.86, 0.03, d * 0.86, roof);
  }

  if (lod < 2) {
    // Glowing cabin windows along both sides.
    for (const side of [-1, 1]) {
      const wx = bx - sx * 0.04 + (ew ? 0 : side * w * 0.425);
      const wz = bz - sz * 0.04 + (ew ? side * d * 0.425 : 0);
      b.box(wx, 0.24, wz, ew ? 0.3 : 0.02, 0.1, ew ? 0.02 : 0.3, GLASS);
      if (stories === 2) {
        b.box(wx, 0.45, wz, ew ? 0.28 : 0.02, 0.09, ew ? 0.02 : 0.28, GLASS);
      }
    }
    // Front deck posts and warm lantern.
    const deckX = bx + sx * (ew ? w * 0.36 : 0.24);
    const deckZ = bz + sz * (ew ? 0.24 : d * 0.36);
    b.add('lamp', deckX, 0.24, deckZ, 0.04, 0.04, 0.04, 0xffd57a);
    if (lv >= 3 && lod === 0) {
      // Rooftop flower box / planter.
      b.box(bx - sx * 0.04, roofY + 0.09, bz - sz * 0.04, 0.18, 0.06, 0.18, 0x4ca350);
    }
  }
}
