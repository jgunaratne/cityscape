import {
  white,
  trim,
  red,
  plaster,
  sandStone,
  brick,
  windows,
  tealGlass,
  slate,
  copper,
  hedges,
  blooms,
} from './palette.ts';
import { pick } from '../../shared/util.ts';
import { cottage, factory, tower } from './architecture.ts';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

const roofs = [0xe85c37, 0x346887, 0xeb8146, 0x437089, 0xb84837, 0x557ba0, 0xf79546, 0x3a9385];

// Muted architectural trims for mixed-use buildings (subtle dusty mauve, warm
// terracotta, slate, and sage-copper rather than saturated neon purple).
const purpleTrims = [0x8f7d96, 0x6f7e8c, 0xb67e6a, 0x7d9083];
const purpleAccents = [0x6e5f74, 0x52606e, 0x91604f, 0x5c6f63];
const awningColors = [0xe84b27, 0x2a8f9d, 0xeb8c2e, 0xc46d5e, 0x3b6fa0, 0x4d7c6f];

const noop: TreeFn = () => {};

function stripedAwning(
  b: RecipeBuilder,
  cx: number,
  y: number,
  cz: number,
  span: number,
  depth: number,
  height: number,
  color: number,
  angle: number,
  lod: number,
): void {
  if (lod === 2) return;
  const stripes = lod === 0 ? 5 : 3;
  const seg = span / stripes;
  const alongX = Math.abs(angle) < 0.1;
  for (let i = 0; i < stripes; i++) {
    const off = (i - (stripes - 1) / 2) * seg;
    const col = i % 2 === 0 ? color : white;
    b.add(
      'wedge',
      alongX ? cx + off : cx,
      y,
      alongX ? cz : cz + off,
      seg * 0.99,
      height,
      depth,
      col,
      angle,
    );
  }
}

function greenTerrace(
  b: RecipeBuilder,
  x: number,
  y: number,
  z: number,
  w: number,
  d: number,
  seed: number,
  lod: number,
): void {
  b.add('lawn', x, y + 0.012, z, w * 0.86, 0.022, d * 0.86, 0x62be49);
  if (lod === 2) return;
  b.add('shrub', x - w * 0.24, y + 0.055, z + d * 0.2, 0.095, 0.08, 0.095, pick(hedges, seed));
  b.add('shrub', x + w * 0.24, y + 0.05, z - d * 0.18, 0.085, 0.075, 0.085, 0x85be3e);
  if (!lod) {
    b.add('shrub', x + w * 0.18, y + 0.045, z + d * 0.22, 0.07, 0.055, 0.07, pick(blooms, seed));
    if (seed > 0.42) {
      for (const dx of [-1, 1]) {
        for (const dz of [-1, 1]) {
          b.box(x + dx * w * 0.16, y + 0.06, z + dz * d * 0.14, 0.018, 0.095, 0.018, 0x9c6e46);
        }
      }
      b.box(x, y + 0.11, z, w * 0.38, 0.014, d * 0.34, 0xc79564);
      b.add('lamp', x - w * 0.22, y + 0.045, z - d * 0.2, 0.034, 0.034, 0.034, 0xffe6a3);
    }
  }
}

function shopPodium(
  b: RecipeBuilder,
  x: number,
  z: number,
  w: number,
  d: number,
  hBase: number,
  s: number,
  awnCol: number,
  purpleCol: number,
  lod: number,
): void {
  b.box(x, hBase * 0.5 + 0.02, z, w, hBase, d, 0x334454);
  b.box(x, hBase + 0.036, z, w + 0.05, 0.032, d + 0.05, trim);
  b.box(x, hBase + 0.058, z, w + 0.06, 0.018, d + 0.06, purpleCol);

  // Welcoming display windows & glowing signage
  const winH = hBase * 0.56;
  b.add('light', x, hBase * 0.46 + 0.02, z + d / 2 + 0.006, w * 0.68, winH, 0.018, 0xffe6a3);
  b.add('light', x + w / 2 + 0.006, hBase * 0.46 + 0.02, z, 0.018, winH, d * 0.56, 0xffdf94);

  const awnY = hBase * 0.72 + 0.02;
  stripedAwning(b, x, awnY, z + d / 2 + 0.044, w * 0.76, 0.088, 0.058, awnCol, 0, lod);
  if (s > 0.35) {
    stripedAwning(b, x + w / 2 + 0.044, awnY, z, d * 0.66, 0.088, 0.058, awnCol, Math.PI / 2, lod);
  }

  if (!lod) {
    // Storefront mullions, sign light, and sidewalk planters + bollard lamp
    for (const dx of [-0.26, 0, 0.26]) {
      b.box(x + dx * w, hBase * 0.46 + 0.02, z + d / 2 + 0.012, 0.022, winH + 0.01, 0.02, 0x24313d);
    }
    b.add('light', x, hBase + 0.02, z + d / 2 + 0.032, w * 0.4, 0.026, 0.018, 0xfff1be);
    b.box(x - w * 0.34, 0.05, z + d / 2 + 0.068, 0.07, 0.04, 0.07, 0xd8cbb8);
    b.add('shrub', x - w * 0.34, 0.086, z + d / 2 + 0.068, 0.075, 0.065, 0.075, pick(hedges, s));
    b.box(x + w * 0.36, 0.058, z + d / 2 + 0.068, 0.02, 0.075, 0.02, 0x3e4b59);
    b.add('lamp', x + w * 0.36, 0.105, z + d / 2 + 0.068, 0.036, 0.036, 0.036, 0xffe9a8);
  }
}

// Type 29: Medium-Density Residential
function mediumRes(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn,
): void {
  if (lv === 2 || lv === 3) {
    tower(b, x, z, 2, lv, r, q, lod, tree);
    return;
  }

  const s = hash(x, z, 41);
  const w = 0.62 + r * 0.18;
  const d = 0.58 + q * 0.18;

  if (lv === 1) {
    // Duplex / Walk-up Townhome Row (bridges cottage lv=1 and midRiseBlock lv=2)
    const h = 0.33 + q * 0.1;
    const wallA = pick(brick, r);
    const wallB = pick(plaster, q);
    const roofCol = pick(roofs, s);
    if (lod === 2) {
      b.add('house', x, h / 2, z, w, h, d, wallA);
      b.add('gable', x, h + 0.08, z, w + 0.06, 0.16, d + 0.06, roofCol);
      return;
    }
    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc7c9ba);
    b.add('house', x - w * 0.25, h / 2 + 0.03, z - 0.02, w * 0.48, h, d, wallA);
    b.add('house', x + w * 0.25, h * 0.54 + 0.03, z - 0.02, w * 0.48, h * 1.08, d, wallB);
    b.add('gable', x - w * 0.25, h + 0.1, z - 0.02, w * 0.53, 0.14, d + 0.06, roofCol);
    b.add(
      'gable',
      x + w * 0.25,
      h * 1.08 + 0.1,
      z - 0.02,
      w * 0.53,
      0.14,
      d + 0.06,
      pick(slate, r),
    );
    if (!lod) {
      for (const sx of [-w * 0.25, w * 0.25]) {
        b.box(x + sx, 0.042, z + d / 2 + 0.03, 0.14, 0.05, 0.09, 0xd8cdb8);
        b.add('wedge', x + sx, 0.16, z + d / 2 + 0.02, 0.16, 0.045, 0.075, roofCol);
        b.box(x + sx, 0.09, z + d / 2 - 0.01, 0.07, 0.12, 0.02, 0x6b3f35);
      }
      b.box(x, 0.045, z + 0.43, 0.72, 0.06, 0.06, pick(hedges, r));
      tree(b, x - 0.39, z + 0.36, 0.28, q, 0);
    }
    return;
  }

  // lv === 4 or 5: Mid-High Courtyard / Stepped Apartment Complex (capped below dense high-rises)
  const h = (0.78 + 0.33 * r) * (lv === 4 ? 2.05 : 2.55);
  const wall = pick(s > 0.5 ? brick : sandStone, q);
  const wingWall = pick(plaster, r);
  const acc = pick(slate, s);

  if (lod === 2) {
    b.add('house', x, h / 2, z, w, h, d, wall);
    b.add('house', x, h + 0.1, z, w * 0.65, 0.2, d * 0.65, acc);
    return;
  }

  b.box(x, 0.022, z, 0.97, 0.044, 0.97, 0xc4c6b5);
  b.box(x, 0.11, z, w + 0.04, 0.14, d + 0.04, acc);

  if (s > 0.5) {
    // U-shaped courtyard mid-rise with twin pitched wings & garden terrace
    b.add('house', x, h / 2 + 0.04, z - d * 0.24, w, h, d * 0.46, wall);
    b.add(
      'house',
      x - w * 0.32,
      h * 0.44 + 0.04,
      z + d * 0.14,
      w * 0.36,
      h * 0.88,
      d * 0.48,
      wingWall,
    );
    b.add(
      'house',
      x + w * 0.32,
      h * 0.44 + 0.04,
      z + d * 0.14,
      w * 0.36,
      h * 0.88,
      d * 0.48,
      wingWall,
    );
    b.box(x, h + 0.055, z - d * 0.24, w + 0.04, 0.036, d * 0.5, trim);
    greenTerrace(b, x, h + 0.072, z - d * 0.24, w * 0.82, d * 0.4, r, lod);
    if (!lod) {
      for (let y = 0.28; y < h - 0.08; y += 0.26) {
        b.box(x, y, z + d * 0.01, w * 0.42, 0.024, 0.05, white);
      }
      tree(b, x, z + d * 0.24, 0.3, s, 0);
    }
  } else {
    // Stepped twin-bay apartment block with mansard cap & roof garden
    const h1 = h * 0.72;
    b.add('house', x, h1 / 2 + 0.04, z, w, h1, d, wall);
    b.add(
      'house',
      x - 0.05,
      h1 + (h - h1) / 2 + 0.04,
      z - 0.04,
      w * 0.72,
      h - h1,
      d * 0.72,
      wingWall,
    );
    b.box(x - 0.05, h + 0.055, z - 0.04, w * 0.76, 0.036, d * 0.76, acc);
    greenTerrace(b, x, h1 + 0.05, z, w * 0.9, d * 0.9, q, lod);
    greenTerrace(b, x - 0.05, h + 0.074, z - 0.04, w * 0.62, d * 0.62, s, lod);
    if (!lod) {
      for (let y = 0.28; y < h1 - 0.06; y += 0.26) {
        b.box(x, y, z, w + 0.05, 0.024, d + 0.05, white);
      }
      tree(b, x - 0.4, z + 0.38, 0.28, r, 0);
    }
  }
}

// Type 30: Medium-Density Commercial
function mediumCom(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn,
): void {
  if (lv === 2 || lv === 3) {
    tower(b, x, z, 3, lv, r, q, lod, tree);
    return;
  }

  const s = hash(x, z, 47);
  const w = 0.64 + r * 0.18;
  const d = 0.62 + q * 0.18;
  const gl = pick(tealGlass, r);
  const stone = pick(sandStone, q);
  const sl = pick(slate, s);

  if (lv === 1) {
    // 2-story boutique retail arcade
    const h = 0.32 + q * 0.1;
    if (lod === 2) {
      b.add('house', x, h / 2, z, w, h, d, stone);
      return;
    }
    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd);
    b.add('house', x, h / 2 + 0.03, z - 0.02, w, h, d, stone);
    b.box(x, h + 0.046, z - 0.02, w + 0.05, 0.034, d + 0.05, sl);
    stripedAwning(
      b,
      x,
      0.16,
      z + d / 2 + 0.03,
      w * 0.62,
      0.08,
      0.052,
      pick(awningColors, s),
      0,
      lod,
    );
    if (!lod) {
      b.add('light', x, 0.11, z + d / 2 - 0.01, w * 0.6, 0.1, 0.018, 0xffe49e);
      b.add('wedge', x, h + 0.095, z - 0.02, w * 0.5, 0.06, d * 0.44, 0x99d9ea);
    }
    return;
  }

  // lv === 4 or 5: Mid-Rise Business Campus / Atrium Center
  const h = (0.78 + 0.33 * r) * (lv === 4 ? 2.35 : 2.95);
  if (lod === 2) {
    b.add('glass', x, h / 2, z, w, h, d, gl);
    b.add('house', x - 0.12, h * 0.36, z - 0.1, w * 0.6, h * 0.72, d * 0.6, stone);
    return;
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5);
  b.box(x, 0.12, z, w + 0.06, 0.16, d + 0.06, sl);
  b.add('glass', x + 0.05, h / 2 + 0.04, z + 0.04, w * 0.74, h, d * 0.74, gl);
  b.add('house', x - 0.12, h * 0.36 + 0.04, z - 0.1, w * 0.56, h * 0.72, d * 0.56, stone);
  b.box(x + 0.05, h + 0.056, z + 0.04, w * 0.78, 0.036, d * 0.78, white);
  b.add('wedge', x + 0.05, h + 0.13, z + 0.04, w * 0.46, 0.11, d * 0.44, pick(copper, s));
  greenTerrace(b, x - 0.12, h * 0.72 + 0.05, z - 0.1, w * 0.5, d * 0.5, s, lod);

  if (!lod) {
    b.add('light', x, 0.14, z + d / 2 + 0.032, w * 0.62, 0.08, 0.018, 0xd8f6ff);
    b.box(x + 0.05, h * 0.5 + 0.06, z + 0.04 + d * 0.38, 0.035, h * 0.94, 0.028, white);
    b.add('lamp', x + 0.05, h + 0.21, z + 0.04, 0.045, 0.045, 0.045, 0xffe6a3);
    tree(b, x - 0.41, z + 0.4, 0.29, q, 0);
  }
}

// Type 31: Medium Industrial Complex
function mediumInd(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
): void {
  const style = Math.floor(hash(x, z, 53) * 3);
  const s = hash(x, z, 7);
  const h = (0.48 + q * 0.24) * (1 + (lv - 1) * 0.2);

  if (lod === 2) {
    b.add('house', x - 0.08, h * 0.5, z, 0.64, h, 0.62, style === 1 ? 0x62788a : 0xc97349);
    b.add('cylinder', x + 0.28, h * 0.55, z - 0.14, 0.24, h * 1.1, 0.24, 0xb8d4de);
    return;
  }

  b.box(x, 0.018, z, 0.97, 0.036, 0.97, 0x909aa2);

  if (style === 0) {
    // Multi-bay sawtooth production hall + tank cluster + striped stack
    const wall = r < 0.5 ? 0xd57a4e : 0xe4b05c;
    b.add('house', x - 0.13, h * 0.48 + 0.03, z - 0.02, 0.6, h * 0.96, 0.72, wall);
    for (let i = 0; i < 3; i++) {
      b.add(
        'sawtooth',
        x - 0.33 + i * 0.2,
        h + 0.07,
        z - 0.02,
        0.68,
        0.11,
        0.19,
        0xc3d5de,
        Math.PI / 2,
      );
    }
    const tankCoords = [
      [0.3, -0.24, 0.24, h * 0.92, white],
      [0.3, 0.08, 0.22, h * 0.78, 0xb8d4de],
      [0.3, 0.34, 0.18, h * 0.64, 0x4aa7c6],
    ];
    for (const [dx, dz, rad, th, col] of tankCoords) {
      b.add('cylinder', x + dx, th * 0.5 + 0.03, z + dz, rad, th, rad, col);
      b.add('dome', x + dx, th + 0.06, z + dz, rad, 0.07, rad, trim);
    }
    for (let k = 0; k < 5; k++) {
      b.add(
        'cylinder',
        x + 0.06,
        0.14 + k * (h * 0.24),
        z - 0.34,
        0.11 - k * 0.008,
        h * 0.24,
        0.11 - k * 0.008,
        k % 2 ? white : red,
      );
    }
    if (!lod) {
      b.add('lamp', x + 0.06, 0.08 + h * 1.24, z - 0.34, 0.042, 0.042, 0.042, red);
      for (let i = 0; i < 2; i++) {
        b.box(x - 0.26 + i * 0.24, 0.1, z + 0.35, 0.15, 0.15, 0.02, 0x3b4854);
      }
    }
  } else if (style === 1) {
    // High-bay automated logistics & cold-storage complex
    b.add('house', x - 0.14, h * 0.42 + 0.03, z - 0.04, 0.56, h * 0.84, 0.68, 0x5d7386);
    b.add('siding', x + 0.22, h * 0.56 + 0.03, z - 0.12, 0.34, h * 1.12, 0.52, 0x4b5f70);
    b.box(x - 0.14, h * 0.84 + 0.045, z - 0.04, 0.6, 0.034, 0.72, trim);
    for (const dx of [-0.28, -0.02]) {
      b.add('wedge', x + dx, h * 0.84 + 0.085, z - 0.04, 0.18, 0.055, 0.48, 0x22568a);
    }
    if (!lod) {
      for (let i = 0; i < 3; i++) {
        const bx = x - 0.3 + i * 0.2;
        b.box(bx, 0.095, z + 0.31, 0.13, 0.14, 0.022, 0x34424f);
        b.add('light', bx, 0.175, z + 0.325, 0.07, 0.02, 0.016, 0xffe49e);
      }
      b.box(x + 0.24, 0.08, z + 0.3, 0.26, 0.1, 0.14, s > 0.5 ? 0x2a8f9d : 0xe8a53c);
      b.box(x + 0.24, 0.18, z + 0.3, 0.24, 0.09, 0.13, 0xc9553c);
    }
  } else {
    // Processing & pipe-bridge plant
    b.add('house', x - 0.18, h * 0.48 + 0.03, z + 0.06, 0.5, h * 0.96, 0.62, 0xbd6543);
    b.add('ironGable', x - 0.18, h + 0.08, z + 0.06, 0.54, 0.12, 0.66, 0x4b5c6c);
    for (const [dx, dz, rad, th] of [
      [0.24, -0.22, 0.26, h * 1.05],
      [0.24, 0.18, 0.26, h * 0.9],
    ]) {
      b.add('cylinder', x + dx, th * 0.5 + 0.03, z + dz, rad, th, rad, 0xc5d6df);
      b.add('dome', x + dx, th + 0.06, z + dz, rad, 0.08, rad, 0x3a9385);
    }
    b.box(x + 0.02, h * 0.72, z - 0.06, 0.48, 0.04, 0.06, 0xe8a845);
    b.add('cylinder', x - 0.28, h * 0.7 + 0.15, z - 0.32, 0.095, h * 1.35, 0.095, 0x455361);
    b.add('cylinder', x - 0.28, h * 1.38 + 0.15, z - 0.32, 0.105, 0.06, 0.105, red);
    if (!lod) {
      b.add('lamp', x - 0.28, h * 1.44 + 0.16, z - 0.32, 0.04, 0.04, 0.04, 0xffd269);
      b.add('light', x - 0.18, h * 0.55, z + 0.375, 0.26, 0.04, 0.016, 0x43f2e6);
    }
  }
}

// Type 32: High Industrial Mega-Complex
function highInd(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
): void {
  const style = Math.floor(hash(x, z, 61) * 3);
  const s = hash(x, z, 11);
  const h = (0.86 + q * 0.32) * (1 + (lv - 1) * 0.24);

  if (lod === 2) {
    b.add('house', x - 0.06, h * 0.5, z, 0.66, h, 0.66, style === 2 ? 0x526575 : 0xc26944);
    b.add('cylinder', x + 0.28, h * 0.65, z - 0.2, 0.2, h * 1.3, 0.2, style === 0 ? red : 0x9ec0d1);
    return;
  }

  b.box(x, 0.02, z, 0.98, 0.04, 0.98, 0x869099);

  if (style === 0) {
    // Heavy Mega-Foundry: tall clerestory production hall + 4-tank battery + twin stacks
    b.add('house', x - 0.12, h * 0.5 + 0.04, z, 0.62, h, 0.72, 0xb85e3c);
    b.add('ironGable', x - 0.12, h + 0.1, z, 0.66, 0.16, 0.76, 0x465666);
    b.add('siding', x - 0.12, h + 0.18, z, 0.34, 0.14, 0.56, 0x5c6e7e);
    for (const dz of [-0.26, -0.04, 0.18]) {
      b.add('cylinder', x + 0.3, h * 0.38 + 0.04, z + dz, 0.2, h * 0.76, 0.2, 0xc3d5de);
      b.add('dome', x + 0.3, h * 0.76 + 0.07, z + dz, 0.2, 0.07, 0.2, trim);
    }
    for (const dz of [-0.24, 0.08]) {
      b.add('cylinder', x + 0.08, h * 0.68 + 0.16, z + dz, 0.105, h * 1.36, 0.105, 0x3f4c59);
      b.add('cylinder', x + 0.08, h * 1.36 + 0.18, z + dz, 0.112, 0.08, 0.112, red);
      if (!lod) b.add('lamp', x + 0.08, h * 1.41 + 0.2, z + dz, 0.042, 0.042, 0.042, red);
    }
    if (!lod) {
      b.box(x - 0.12, 0.08, z + 0.38, 0.28, 0.1, 0.12, 0x2a8f9d);
      b.box(x + 0.2, 0.08, z + 0.38, 0.26, 0.1, 0.12, 0xe8a53c);
      b.add('light', x - 0.12, h * 0.58, z + 0.365, 0.42, 0.04, 0.018, 0xffaa38);
    }
  } else if (style === 1) {
    // High-bay advanced manufacturing & clean-tech plant
    b.add('siding', x - 0.16, h * 0.52 + 0.04, z - 0.12, 0.54, h * 1.04, 0.56, 0x4d6273);
    b.add('glass', x - 0.16, h * 0.52 + 0.04, z + 0.17, 0.44, h * 0.88, 0.04, 0x2a8f9d);
    b.add('house', x + 0.18, h * 0.36 + 0.04, z + 0.06, 0.38, h * 0.72, 0.68, 0x697f92);
    for (let i = 0; i < 3; i++) {
      b.add('sawtooth', x + 0.18, h * 0.72 + 0.08, z - 0.16 + i * 0.22, 0.34, 0.1, 0.2, 0xc3d5de);
    }
    b.box(x - 0.16, h * 1.04 + 0.06, z - 0.12, 0.58, 0.04, 0.6, trim);
    for (const dx of [-0.28, -0.04]) {
      b.add('cylinder', x + dx, h * 1.04 + 0.14, z - 0.12, 0.14, 0.12, 0.14, 0x8fa3b0);
    }
    if (!lod) {
      b.box(x, h * 0.54, z + 0.02, 0.52, 0.042, 0.055, 0xe8a845);
      b.add('light', x + 0.18, 0.14, z + 0.41, 0.28, 0.036, 0.018, 0x43f2e6);
      b.add('lamp', x - 0.16, h * 1.04 + 0.23, z - 0.12, 0.042, 0.042, 0.042, 0x43f2e6);
    }
  } else {
    // Petrochemical refinery & tall fractionating columns
    b.add('siding', x - 0.16, h * 0.36 + 0.04, z + 0.12, 0.52, h * 0.72, 0.52, 0x526575);
    b.box(x - 0.16, h * 0.72 + 0.055, z + 0.12, 0.56, 0.036, 0.56, trim);
    const cols = [
      [0.24, -0.22, 0.18, h * 1.32, 0xb8d4de],
      [0.02, -0.28, 0.15, h * 1.15, white],
      [0.26, 0.18, 0.28, h * 0.78, 0x9ec0d1],
    ];
    for (const [dx, dz, rad, th, col] of cols) {
      b.add('cylinder', x + dx, th * 0.5 + 0.04, z + dz, rad, th, rad, col);
      b.add('cone', x + dx, th + 0.09, z + dz, rad * 1.05, 0.1, rad * 1.05, 0x465666);
      if (th > h) {
        b.add('cylinder', x + dx, th * 0.72, z + dz, rad + 0.04, 0.026, rad + 0.04, red);
      }
    }
    b.box(x + 0.04, h * 0.62, z - 0.05, 0.48, 0.04, 0.055, 0xe8a845);
    if (!lod) {
      b.add('lamp', x + 0.24, h * 1.32 + 0.16, z - 0.22, 0.044, 0.044, 0.044, red);
      b.add('light', x - 0.16, h * 0.42, z + 0.39, 0.34, 0.036, 0.018, 0xffaa38);
    }
  }
}

// Types 33/34/35: Low / Medium / High Mixed Commercial & Residential
function mixedZone(
  b: RecipeBuilder,
  x: number,
  z: number,
  kind: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn,
): void {
  const s = hash(x, z, 67);
  const awnCol = pick(awningColors, s);
  const purpleCol = pick(purpleTrims, r);
  const purpleCap = pick(purpleAccents, q);
  const wall = pick(s > 0.6 ? brick : s > 0.3 ? plaster : sandStone, q);

  if (kind === 33) {
    // Low Mixed: Inviting street-level shops + striped awnings + apartments with purple roof trim
    const h = (0.36 + 0.12 * r) * (1 + (lv - 1) * 0.2);
    const hBase = 0.18;
    const hApt = Math.max(0.18, h - hBase);
    const w = 0.66 + r * 0.1;
    const d = 0.62 + q * 0.1;

    if (lod === 2) {
      b.add('house', x, h / 2, z, w, h, d, wall);
      b.box(x, h + 0.025, z, w + 0.05, 0.05, d + 0.05, purpleCol);
      return;
    }

    b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd);
    shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod);
    b.add('house', x, hBase + hApt * 0.5 + 0.04, z - 0.02, w * 0.92, hApt, d * 0.9, wall);
    // Purple rooftop trim & small rooftop garden
    b.box(x, hBase + hApt + 0.058, z - 0.02, w * 0.98, 0.042, d * 0.96, purpleCol);
    greenTerrace(b, x, hBase + hApt + 0.078, z - 0.02, w * 0.78, d * 0.74, s, lod);
    if (!lod && r > 0.48) tree(b, x - 0.4, z + 0.39, 0.25, q, 0);
    return;
  }

  if (kind === 34) {
    // Medium Mixed: Retail podium + striped awnings + green podium terrace + mid-rise apartments + purple roof trim
    const h = (0.62 + 0.22 * r) * (1 + (lv - 1) * 0.26);
    const hBase = 0.22;
    const hApt = Math.max(0.36, h - hBase);
    const w = 0.7 + r * 0.08;
    const d = 0.68 + q * 0.08;

    if (lod === 2) {
      b.add('house', x, hBase / 2, z, w, hBase, d, 0x334454);
      b.add('house', x - 0.04, hBase + hApt / 2, z - 0.04, w * 0.8, hApt, d * 0.78, wall);
      b.box(x - 0.04, hBase + hApt + 0.03, z - 0.04, w * 0.84, 0.06, d * 0.82, purpleCol);
      return;
    }

    b.box(x, 0.02, z, 0.97, 0.04, 0.97, 0xc7c9ba);
    shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod);
    // Green setback terrace on podium roof
    greenTerrace(b, x, hBase + 0.066, z - 0.02, w * 0.94, d * 0.94, q, lod);

    // Mid-rise apartment massing offset toward back-left to expose front-right green terrace
    const aw = w * 0.76;
    const ad = d * 0.72;
    const ax = x - 0.05;
    const az = z - 0.07;
    b.add('house', ax, hBase + hApt * 0.5 + 0.06, az, aw, hApt, ad, wall);
    if (s > 0.45) {
      b.add(
        'glass',
        ax + aw * 0.36,
        hBase + hApt * 0.5 + 0.06,
        az + ad * 0.2,
        aw * 0.26,
        hApt,
        ad * 0.46,
        pick(tealGlass, r),
      );
    }
    // Purple rooftop trim & penthouse cap
    b.box(ax, hBase + hApt + 0.078, az, aw + 0.06, 0.048, ad + 0.06, purpleCol);
    b.box(ax, hBase + hApt + 0.12, az, aw * 0.52, 0.04, ad * 0.48, purpleCap);
    greenTerrace(b, ax, hBase + hApt + 0.1, az, aw * 0.86, ad * 0.84, r, lod);

    if (!lod) {
      for (let y = hBase + 0.24; y < hBase + hApt - 0.04; y += 0.22) {
        b.box(ax, y, az + ad / 2 + 0.018, aw * 0.64, 0.022, 0.045, white);
      }
      tree(b, x - 0.4, z + 0.4, 0.28, s, 0);
    }
    return;
  }

  // Type 35: High Mixed Tower: Grand retail arcade + striped awnings + sky terrace + purple-crowned apartment tower
  const h = (0.78 + 0.33 * r) * [0.25, 0.72, 1.15, 1.85, 2.75, 3.85][lv];
  const hBase = 0.26;
  const hApt = Math.max(0.48, h - hBase);
  const w = 0.7 + r * 0.08;
  const d = 0.68 + q * 0.08;

  if (lod === 2) {
    b.add('house', x, hBase / 2, z, w, hBase, d, 0x334454);
    b.add('house', x - 0.03, hBase + hApt / 2, z - 0.04, w * 0.76, hApt, d * 0.74, wall);
    b.box(x - 0.03, hBase + hApt + 0.05, z - 0.04, w * 0.8, 0.1, d * 0.78, purpleCol);
    return;
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5);
  shopPodium(b, x, z - 0.02, w, d, hBase, s, awnCol, purpleCol, lod);
  // Lush green sky-terrace on podium roof
  greenTerrace(b, x, hBase + 0.068, z - 0.02, w * 0.95, d * 0.95, s, lod);

  // Tall apartment tower rising above podium
  const tw = w * 0.72;
  const td = d * 0.7;
  const tx = x - 0.04;
  const tz = z - 0.06;
  const style = Math.floor(hash(x, z, 73) * 2);

  if (style === 0) {
    b.add('house', tx, hBase + hApt * 0.5 + 0.06, tz, tw, hApt, td, wall);
    b.add(
      'roundHouse',
      tx + tw * 0.3,
      hBase + hApt * 0.5 + 0.06,
      tz + td * 0.25,
      0.28,
      hApt + 0.08,
      0.28,
      wall,
    );
    b.add('dome', tx + tw * 0.3, hBase + hApt + 0.18, tz + td * 0.25, 0.26, 0.12, 0.26, purpleCap);
  } else {
    const hMain = hApt * 0.76;
    b.add('house', tx, hBase + hMain * 0.5 + 0.06, tz, tw, hMain, td, wall);
    b.add(
      'house',
      tx - 0.03,
      hBase + hMain + (hApt - hMain) * 0.5 + 0.06,
      tz - 0.03,
      tw * 0.76,
      hApt - hMain,
      td * 0.76,
      pick(plaster, r),
    );
    greenTerrace(b, tx, hBase + hMain + 0.07, tz, tw * 0.9, td * 0.9, q, lod);
  }

  // Signature purple rooftop trim & crown
  const crownW = style === 0 ? tw : tw * 0.76;
  const crownD = style === 0 ? td : td * 0.76;
  const crownX = style === 0 ? tx : tx - 0.03;
  const crownZ = style === 0 ? tz : tz - 0.03;
  const topY = hBase + hApt + 0.06;
  b.box(crownX, topY + 0.025, crownZ, crownW + 0.07, 0.055, crownD + 0.07, purpleCol);
  b.box(crownX, topY + 0.075, crownZ, crownW * 0.7, 0.05, crownD * 0.7, purpleCap);
  greenTerrace(b, crownX, topY + 0.1, crownZ, crownW * 0.6, crownD * 0.6, r, lod);

  if (lv >= 4) {
    b.add('cylinder', crownX, topY + 0.28, crownZ, 0.026, 0.36, 0.026, purpleCol);
    b.add('lamp', crownX, topY + 0.47, crownZ, 0.048, 0.048, 0.048, 0xe0b3ff);
  }

  if (!lod) {
    for (let y = hBase + 0.32; y < topY - 0.1; y += 0.32) {
      b.box(tx, y, tz + td / 2 + 0.018, tw * 0.68, 0.024, 0.048, white);
    }
    tree(b, x - 0.41, z + 0.4, 0.3, r, 0);
  }
}

export function developedLot(
  b: RecipeBuilder,
  x: number,
  z: number,
  kind: number,
  level: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  const lv = Math.max(1, Math.min(5, level || 1));
  const safeTree = tree || noop;

  if (kind === 29) {
    mediumRes(b, x, z, lv, r, q, lod, safeTree);
  } else if (kind === 30) {
    mediumCom(b, x, z, lv, r, q, lod, safeTree);
  } else if (kind === 31) {
    mediumInd(b, x, z, lv, r, q, lod);
  } else if (kind === 32) {
    highInd(b, x, z, lv, r, q, lod);
  } else if (kind === 33 || kind === 34 || kind === 35) {
    mixedZone(b, x, z, kind, lv, r, q, lod, safeTree);
  } else if (kind === 4) {
    factory(b, x, z, lv, r, q, lod);
  } else if (kind === 2) {
    cottage(b, x, z, r, q, lod, safeTree, lv);
  } else {
    tower(b, x, z, kind, lv, r, q, lod, safeTree);
  }
}
