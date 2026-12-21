import * as T from 'three';
import { powerPlant } from './plants.ts';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

const v3 = (x: number, y: number, z: number): T.Vector3 => new T.Vector3(x, y, z);

const white = 0xfbf9e6;
const cream = 0xeee5cf;
const slate = 0x3b4858;
const terracotta = 0xd94b2d;
const civicBlue = 0x3b5894;
const blooms = [0xf46d5b, 0xffcf4d, 0xf07da8, 0x63b2e8];

function plantTree(
  b: RecipeBuilder,
  tree: TreeFn | null,
  tx: number,
  tz: number,
  scale: number,
  r: number,
  lod: number,
  xMin: number,
  xMax: number,
  zMin: number,
  zMax: number,
): void {
  if (!tree) return;
  const pad = 0.68 * scale;
  const cx = Math.min(xMax - pad, Math.max(xMin + pad, tx));
  const cz = Math.min(zMax - pad, Math.max(zMin + pad, tz));
  tree(b, cx, cz, scale, r, lod);
}

function lampPost(b: RecipeBuilder, x: number, z: number, h = 0.16, color = 0xffe9a8): void {
  b.box(x, h * 0.5 + 0.02, z, 0.018, h, 0.018, slate);
  b.add('lamp', x, h + 0.032, z, 0.034, 0.034, 0.034, color);
}

function bench(b: RecipeBuilder, x: number, z: number, horizontal = true): void {
  const w = horizontal ? 0.12 : 0.044;
  const d = horizontal ? 0.044 : 0.12;
  b.box(x, 0.042, z, w, 0.026, d, 0x9c653d);
}

/** Builds a unified school campus with civic hall, clock tower, wings, courtyard, and athletics. */
function schoolCampus(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const xMin = x - 0.5;
  const xMax = x + size - 0.5;
  const zMin = z - 0.5;
  const zMax = z + size - 0.5;
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const is3 = size >= 3;
  const seed = hash(x, z, 17);
  const brickMain = seed > 0.5 ? 0xe89968 : 0xdf895c;
  const roofMain = seed > 0.5 ? terracotta : 0xc8452a;

  // Campus lawn base
  b.add('lawn', cx, 0.01, cz, size - 0.025, 0.02, size - 0.025, 0x7bc450);

  // Main Civic / Academic Building (North-Center/West)
  const mx = xMin + size * 0.42;
  const mz = zMin + size * 0.22;
  const mw = size * 0.52;
  const md = size * 0.25;
  const mh = is3 ? 0.56 : 0.46;

  if (lod === 2) {
    b.add('house', mx, mh * 0.5 + 0.03, mz, mw, mh, md, brickMain);
    b.add('gable', mx, mh + 0.13, mz, mw + 0.06, 0.2, md + 0.06, roofMain);
    const tx = mx;
    const tz = mz + md * 0.22;
    b.box(tx, mh * 0.72 + 0.04, tz, 0.22, mh * 1.44, 0.22, white);
    b.add('roof', tx, mh * 1.44 + 0.18, tz, 0.25, 0.28, 0.25, civicBlue);
    const wx = xMin + size * 0.19;
    const wz = zMin + size * 0.52;
    b.add('house', wx, 0.21, wz, size * 0.19, 0.36, size * 0.44, 0xf2b57e);
    b.add('gable', wx, 0.46, wz, size * 0.46, 0.14, size * 0.22, roofMain, Math.PI / 2);
    const gx = xMin + size * 0.81;
    const gz = zMin + size * 0.22;
    b.add('house', gx, 0.2, gz, size * 0.26, 0.34, size * 0.24, 0xe6c8a8);
    b.add('gable', gx, 0.44, gz, size * 0.28, 0.14, size * 0.26, 0x46658c);
    b.add(
      'paving',
      xMin + size * 0.44,
      0.025,
      zMin + size * 0.54,
      size * 0.26,
      0.012,
      size * 0.3,
      cream,
    );
    b.add(
      'paving',
      xMin + size * 0.72,
      0.025,
      zMin + size * 0.77,
      size * 0.42,
      0.012,
      size * 0.25,
      0xc86342,
    );
    b.add(
      'lawn',
      xMin + size * 0.72,
      0.032,
      zMin + size * 0.77,
      size * 0.34,
      0.008,
      size * 0.18,
      0x52ad47,
    );
    plantTree(b, tree, xMin + size * 0.14, zMax - 0.26, 0.48, 0.45, 2, xMin, xMax, zMin, zMax);
    plantTree(b, tree, xMax - 0.26, zMin + size * 0.46, 0.48, 0.72, 2, xMin, xMax, zMin, zMax);
    return;
  }

  // Main civic hall plinth, masonry facade, cornice & steep shingled roof
  b.box(mx, 0.036, mz, mw + 0.05, 0.036, md + 0.05, 0xe0d6c1);
  b.add('house', mx, 0.052 + mh * 0.5, mz, mw, mh, md, brickMain);
  b.box(mx, 0.052 + mh + 0.014, mz, mw + 0.045, 0.028, md + 0.045, white);
  b.add('gable', mx, 0.066 + mh + 0.105, mz, mw + 0.07, 0.21, md + 0.07, roofMain);

  // Grand South Portico facing central courtyard
  const pz = mz + md * 0.5 + 0.085;
  const pCols = is3 ? [-0.14, -0.05, 0.05, 0.14] : [-0.105, -0.035, 0.035, 0.105];
  const pw = is3 ? 0.38 : 0.3;
  b.box(mx, 0.038, pz, pw, 0.04, 0.17, 0xe6dcc8);
  for (const dx of pCols) {
    b.add('cylinder', mx + dx, 0.058 + mh * 0.34, pz + 0.055, 0.024, mh * 0.68, 0.024, white);
  }
  b.box(mx, 0.058 + mh * 0.69, pz + 0.01, pw + 0.02, 0.026, 0.18, white);
  b.add(
    'gable',
    mx,
    0.07 + mh * 0.72 + 0.048,
    pz + 0.01,
    0.19,
    0.095,
    pw + 0.03,
    roofMain,
    Math.PI / 2,
  );
  b.add('light', mx, 0.13, mz + md * 0.5 + 0.008, 0.13, 0.14, 0.016, 0xffebb3);

  // Iconic Clock Tower
  const tx = mx;
  const tz = mz + md * 0.18;
  const tBaseH = mh * 1.32;
  b.box(tx, 0.052 + tBaseH * 0.5, tz, 0.22, tBaseH, 0.22, white);
  const bellBase = 0.052 + tBaseH;
  b.box(tx, bellBase + 0.018, tz, 0.25, 0.036, 0.25, roofMain);
  b.box(tx, bellBase + 0.13, tz, 0.19, 0.19, 0.19, white);
  b.add('roof', tx, bellBase + 0.355, tz, 0.24, 0.27, 0.24, civicBlue);
  b.add('lamp', tx, bellBase + 0.505, tz, 0.036, 0.036, 0.036, 0xffdb6e);
  b.add('light', tx, bellBase + 0.13, tz + 0.098, 0.095, 0.095, 0.014, 0xfff3be);
  b.add('light', tx, bellBase + 0.13, tz - 0.098, 0.095, 0.095, 0.014, 0xfff3be);
  b.add('light', tx + 0.098, bellBase + 0.13, tz, 0.014, 0.095, 0.095, 0xfff3be);
  b.add('light', tx - 0.098, bellBase + 0.13, tz, 0.014, 0.095, 0.095, 0xfff3be);
  if (lod === 0) {
    b.box(tx + 0.012, bellBase + 0.135, tz + 0.107, 0.034, 0.012, 0.008, slate);
    b.box(tx, bellBase + 0.148, tz + 0.107, 0.012, 0.038, 0.008, slate);
    for (const sx of [-1, 1]) {
      b.box(tx + sx * 0.102, 0.052 + tBaseH * 0.5, tz + 0.102, 0.024, tBaseH, 0.024, 0xe8b588);
    }
  }

  // West Classroom Wing + glazed corridor link
  const wx = xMin + size * 0.185;
  const wz = zMin + size * 0.54;
  const ww = size * 0.19;
  const wd = size * 0.43;
  const wh = is3 ? 0.39 : 0.32;
  const linkZ = (mz + md * 0.5 + wz - wd * 0.5) * 0.5;
  const linkLen = Math.max(0.12, wz - wd * 0.5 - (mz + md * 0.5) + 0.08);
  b.add('glass', wx + 0.02, 0.05 + wh * 0.42, linkZ, ww * 0.68, wh * 0.84, linkLen, 0x3b8fb3);
  b.box(wx + 0.02, 0.05 + wh * 0.85, linkZ, ww * 0.76, 0.025, linkLen + 0.02, white);

  b.box(wx, 0.034, wz, ww + 0.04, 0.032, wd + 0.04, 0xe0d6c1);
  b.add('house', wx, 0.05 + wh * 0.5, wz, ww, wh, wd, 0xf2b57e);
  b.box(wx, 0.05 + wh + 0.012, wz, ww + 0.04, 0.024, wd + 0.04, white);
  b.add('gable', wx, 0.062 + wh + 0.075, wz, wd + 0.06, 0.15, ww + 0.06, roofMain, Math.PI / 2);
  if (lod === 0) {
    b.add('wedge', wx + ww * 0.5 + 0.045, 0.17, wz, 0.09, 0.05, 0.18, civicBlue, Math.PI / 2);
    b.add('light', wx + ww * 0.5 + 0.008, 0.1, wz, 0.014, 0.1, 0.1, 0xffe9aa);
    b.add('light', wx, 0.062 + wh + 0.15, wz, 0.03, 0.018, wd * 0.55, 0xdcf7ff);
  }

  // North-East Gymnasium / Library Hall + glazed bridge to main hall
  const gx = xMin + size * 0.81;
  const gz = zMin + size * 0.22;
  const gw = size * 0.26;
  const gd = size * 0.25;
  const gh = is3 ? 0.36 : 0.29;
  const gLinkX = (mx + mw * 0.5 + gx - gw * 0.5) * 0.5;
  const gLinkW = Math.max(0.1, gx - gw * 0.5 - (mx + mw * 0.5) + 0.08);
  b.add('glass', gLinkX, 0.05 + gh * 0.38, mz, gLinkW, gh * 0.76, gd * 0.52, 0x3b8fb3);

  b.box(gx, 0.034, gz, gw + 0.04, 0.032, gd + 0.04, 0xdcd3be);
  b.add('house', gx, 0.05 + gh * 0.5, gz, gw, gh, gd, 0xe8caa7);
  b.add('gable', gx, 0.05 + gh + 0.075, gz, gw + 0.05, 0.15, gd + 0.05, 0x45638c);
  if (lod === 0) {
    b.add('light', gx, 0.05 + gh - 0.04, gz + gd * 0.5 + 0.008, gw * 0.68, 0.042, 0.014, 0xffe8ad);
    b.add('light', gx, 0.05 + gh - 0.04, gz - gd * 0.5 - 0.008, gw * 0.68, 0.042, 0.014, 0xffe8ad);
  }

  // Academic Courtyard & Entrance Walkways
  const qx = xMin + size * 0.43;
  const qz = zMin + size * 0.56;
  const qw = size * 0.28;
  const qd = size * 0.34;
  b.add('paving', qx, 0.024, qz, qw, 0.014, qd, 0xeddcc0);
  const walkW = is3 ? 0.22 : 0.18;
  const southLen = zMax - 0.02 - (qz + qd * 0.5) + 0.04;
  b.add('paving', qx, 0.024, zMax - 0.02 - southLen * 0.5, walkW, 0.014, southLen, 0xf2e3c8);
  const eastWalkLen = xMin + size * 0.66 - (qx + qw * 0.5) + 0.06;
  if (eastWalkLen > 0.02) {
    b.add(
      'paving',
      qx + qw * 0.5 + eastWalkLen * 0.5 - 0.02,
      0.024,
      qz,
      eastWalkLen,
      0.014,
      0.13,
      0xf2e3c8,
    );
  }

  // Central Courtyard Medallion & Flagpole Planter
  const medD = is3 ? 0.28 : 0.22;
  b.add('cylinder', qx, 0.036, qz, medD, 0.024, medD, white);
  b.add('cylinder', qx, 0.046, qz, medD - 0.05, 0.012, medD - 0.05, 0x67b84b);
  if (lod === 0) {
    b.add('cylinder', qx, 0.19, qz, 0.016, 0.3, 0.016, 0xe8e2d0);
    b.box(qx + 0.042, 0.305, qz, 0.075, 0.042, 0.01, roofMain);
    b.add('lamp', qx, 0.348, qz, 0.024, 0.024, 0.024, 0xffdc70);
    bench(b, qx - qw * 0.32, qz + 0.12, false);
    bench(b, qx + qw * 0.32, qz - 0.12, false);
    lampPost(b, qx - walkW * 0.68, zMax - 0.1, 0.17);
    lampPost(b, qx + walkW * 0.68, zMax - 0.1, 0.17);
    b.add('shrub', qx - qw * 0.34, 0.052, qz - qd * 0.34, 0.085, 0.06, 0.085, blooms[0]);
    b.add('shrub', qx + qw * 0.34, 0.052, qz + qd * 0.34, 0.085, 0.06, 0.085, blooms[1]);
  }

  // Basketball Court (East-Center)
  const bx = xMin + size * 0.78;
  const bz = zMin + size * 0.49;
  const bw = size * 0.28;
  const bd = size * 0.21;
  b.add('paving', bx, 0.024, bz, bw, 0.014, bd, 0xcf6a46);
  b.box(bx, 0.032, bz, bw - 0.05, 0.008, bd - 0.045, 0x2e7b91);
  if (lod === 0) {
    b.box(bx, 0.038, bz, 0.012, 0.004, bd - 0.05, white);
    b.add('cylinder', bx, 0.038, bz, 0.09, 0.004, 0.09, white);
    for (const sgn of [-1, 1]) {
      const hx = bx + sgn * (bw * 0.5 - 0.042);
      b.box(hx, 0.088, bz, 0.014, 0.11, 0.014, 0xdbe2e8);
      b.box(hx - sgn * 0.012, 0.135, bz, 0.01, 0.052, 0.075, white);
      b.box(hx - sgn * 0.03, 0.122, bz, 0.026, 0.008, 0.026, 0xe85c27);
    }
  }

  // Playing Field & Running Track (South-East)
  const fx = xMin + size * 0.71;
  const fz = zMin + size * 0.78;
  const fw = size * 0.4;
  const fd = size * 0.26;
  const capOffset = is3 ? fd * 0.5 : 0;
  b.add('paving', fx, 0.024, fz, fw - capOffset * 2, 0.014, fd, 0xc86342);
  if (is3) {
    b.add('cylinder', fx - fw * 0.5 + capOffset, 0.024, fz, fd, 0.014, fd, 0xc86342);
    b.add('cylinder', fx + fw * 0.5 - capOffset, 0.024, fz, fd, 0.014, fd, 0xc86342);
  }
  const turfW = fw - (is3 ? 0.12 : 0.09);
  const turfD = fd - (is3 ? 0.09 : 0.07);
  b.add('lawn', fx, 0.032, fz, turfW, 0.008, turfD, 0x4ca643);
  if (lod === 0) {
    const stripes = is3 ? 5 : 3;
    const sw = turfW / stripes;
    for (let i = 0; i < stripes; i += 2) {
      b.add(
        'lawn',
        fx - turfW * 0.5 + (i + 0.5) * sw,
        0.034,
        fz,
        sw * 0.9,
        0.006,
        turfD - 0.01,
        0x62c250,
      );
    }
    b.box(fx, 0.039, fz, 0.012, 0.004, turfD - 0.01, white);
    for (const sgn of [-1, 1]) {
      const gxPos = fx + sgn * (turfW * 0.5 - 0.015);
      b.box(gxPos, 0.06, fz - 0.055, 0.012, 0.05, 0.012, white);
      b.box(gxPos, 0.06, fz + 0.055, 0.012, 0.05, 0.012, white);
      b.box(gxPos, 0.084, fz, 0.012, 0.012, 0.12, white);
    }
    for (let tier = 0; tier < 3; tier++) {
      b.box(
        fx,
        0.042 + tier * 0.022,
        fz - fd * 0.5 - 0.03 - tier * 0.024,
        fw * 0.55,
        0.02,
        0.024,
        tier % 2 ? 0xc28a56 : 0xa87143,
      );
    }
  }

  // School Bus Drop-Off & Entrance Gate Piers (South-West)
  if (lod === 0) {
    const busX = xMin + size * 0.2;
    const busZ = zMax - 0.11;
    b.add('asphalt', busX, 0.024, busZ, size * 0.28, 0.014, 0.15, 0x454e59);
    b.box(busX - 0.04, 0.066, busZ, 0.22, 0.072, 0.082, 0xf2b531);
    b.box(busX + 0.072, 0.056, busZ, 0.03, 0.05, 0.078, 0xf2b531);
    b.box(busX + 0.065, 0.078, busZ, 0.018, 0.028, 0.072, 0x26323d);
    b.add('lamp', busX + 0.09, 0.052, busZ - 0.024, 0.014, 0.014, 0.014, 0xfff0b0);
    b.add('lamp', busX + 0.09, 0.052, busZ + 0.024, 0.014, 0.014, 0.014, 0xfff0b0);

    b.box(qx - walkW * 0.65, 0.062, zMax - 0.04, 0.055, 0.095, 0.055, 0xe8dec6);
    b.box(qx + walkW * 0.65, 0.062, zMax - 0.04, 0.055, 0.095, 0.055, 0xe8dec6);
    b.add('lamp', qx - walkW * 0.65, 0.122, zMax - 0.04, 0.034, 0.034, 0.034, 0xffe8a3);
    b.add('lamp', qx + walkW * 0.65, 0.122, zMax - 0.04, 0.034, 0.034, 0.034, 0xffe8a3);
  }

  // Campus shade trees
  const treeSpots = is3
    ? [
        [xMin + 0.34, zMin + 0.34, 0.52, 0.42],
        [xMin + 0.36, zMax - 0.48, 0.48, 0.68],
        [xMin + 1.04, zMax - 0.42, 0.44, 0.51],
        [xMax - 0.32, zMin + 1.12, 0.46, 0.25],
        [xMax - 0.34, zMin + 0.32, 0.42, 0.77],
      ]
    : [
        [xMin + 0.26, zMax - 0.32, 0.4, 0.55],
        [xMax - 0.28, zMin + 0.72, 0.38, 0.22],
        [xMin + 1.12, zMin + 0.72, 0.36, 0.64],
      ];
  for (const [txp, tzp, sc, r] of treeSpots) {
    plantTree(b, tree, txp, tzp, sc, (r + seed * 0.2) % 1, lod, xMin, xMax, zMin, zMax);
  }
}

/** Builds an intermodal transit hub campus with vaulted concourse, rail spur, bays, and plaza. */
function transitCampus(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const xMin = x - 0.5;
  const xMax = x + size - 0.5;
  const zMin = z - 0.5;
  const zMax = z + size - 0.5;
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const is3 = size >= 3;

  // Granite plaza base
  b.add('paving', cx, 0.011, cz, size - 0.025, 0.022, size - 0.025, 0x9aa3b2);

  // Main Station Concourse (North-Center/West)
  const sx = xMin + size * 0.44;
  const sz = zMin + size * 0.26;
  const sw = size * 0.66;
  const sd = size * 0.31;
  const sh = is3 ? 0.54 : 0.44;

  // Transit drive apron (South-East)
  const ax = xMin + size * 0.58;
  const az = zMin + size * 0.69;
  const aw = size * 0.62;
  const ad = size * 0.48;

  if (lod === 2) {
    b.add('asphalt', ax, 0.025, az, aw, 0.01, ad, 0x3d4652);
    b.add('glass', sx, 0.04 + sh * 0.5, sz, sw * 0.9, sh, sd * 0.78, 0x1c5aa3);
    b.box(sx, 0.04 + sh + 0.03, sz, sw + 0.06, 0.055, sd + 0.08, 0x3bc2cf);
    b.add('dome', sx, 0.04 + sh + 0.14, sz, sw * 0.62, 0.2, sd * 0.58, 0x8ee6f0);
    const bays = is3 ? 4 : 3;
    for (let i = 0; i < bays; i++) {
      const bx = ax - aw * 0.36 + (i / (bays - 1)) * aw * 0.72;
      b.box(bx, 0.16, az, 0.16, 0.04, ad * 0.76, 0x3ec4d0);
    }
    plantTree(b, tree, xMin + 0.3, zMax - 0.3, 0.44, 0.6, 2, xMin, xMax, zMin, zMax);
    return;
  }

  // Asphalt transit drive apron & slate forecourt inlay
  b.add('asphalt', ax, 0.026, az, aw, 0.012, ad, 0x3d4652);
  b.box(xMin + size * 0.16, 0.024, zMin + size * 0.7, size * 0.24, 0.008, size * 0.36, 0x7e8897);

  // Elevated concourse plinth & glass curtain-wall atrium
  b.box(sx, 0.036, sz, sw + 0.06, 0.032, sd + 0.06, 0xcfd6de);
  b.add('glass', sx, 0.05 + sh * 0.5, sz, sw * 0.9, sh, sd * 0.76, 0x1c5aa3);
  const ribs = is3 ? 6 : 4;
  for (let i = 0; i < ribs; i++) {
    const rx = sx - sw * 0.42 + (i / (ribs - 1)) * sw * 0.84;
    b.box(rx, 0.05 + sh * 0.5, sz, 0.036, sh + 0.02, sd * 0.84, 0xe8eff4);
  }

  // Overhanging cyan-teal roof deck + vaulted glass skylight dome
  const roofY = 0.05 + sh + 0.03;
  b.box(sx, roofY, sz, sw + 0.08, 0.05, sd + 0.12, 0x3bc2cf);
  b.box(sx, roofY + 0.03, sz, sw + 0.02, 0.022, sd + 0.04, 0xdde5ec);
  b.add('dome', sx, roofY + 0.135, sz, sw * 0.6, 0.19, sd * 0.56, 0x8ee6f0);
  b.add('light', sx, roofY - 0.004, sz + sd * 0.5 + 0.062, sw * 0.74, 0.032, 0.016, 0xc7f8ff);

  // Canted south entrance canopy & lit entry doors
  const entZ = sz + sd * 0.5 + 0.07;
  b.add('wedge', sx - sw * 0.14, 0.24, entZ, sw * 0.44, 0.065, 0.16, 0xe4ecf2);
  b.add('light', sx - sw * 0.14, 0.14, sz + sd * 0.39, sw * 0.34, 0.14, 0.02, 0xdbf8ff);

  // Commuter Rail Spur & Platform along East edge
  const railX = xMax - 0.19;
  b.box(railX, 0.028, cz, 0.24, 0.014, size - 0.14, 0x626b76);
  for (const dx of [-0.055, 0.055]) {
    b.box(railX + dx, 0.04, cz, 0.016, 0.014, size - 0.18, 0x9aa4b0);
  }
  const carCount = is3 ? 3 : 2;
  for (let c = 0; c < carCount; c++) {
    const czPos = zMin + 0.42 + c * 0.66;
    if (czPos + 0.28 > zMax - 0.06) break;
    b.box(railX, 0.095, czPos, 0.14, 0.095, 0.54, 0xeef3f6);
    b.box(railX, 0.095, czPos, 0.146, 0.026, 0.52, 0x2299b8);
    if (lod === 0) {
      b.add('light', railX - 0.072, 0.105, czPos, 0.01, 0.032, 0.42, 0xdbf8ff);
    }
  }

  // Covered Transit Bus Bays connected to concourse via covered spine
  const spineZ = az - ad * 0.5 + 0.06;
  b.add('paving', ax, 0.038, spineZ, aw, 0.024, 0.14, 0xd7dde3);
  b.box(ax, 0.2, spineZ, aw * 0.94, 0.024, 0.15, 0x3ec4d0);

  const numBays = is3 ? 4 : 3;
  for (let i = 0; i < numBays; i++) {
    const bx = ax - aw * 0.36 + (i / (numBays - 1)) * aw * 0.72;
    const islandW = 0.13;
    const islandD = ad * 0.74;
    b.add('paving', bx, 0.038, az + 0.03, islandW, 0.024, islandD, 0xd7dde3);
    b.add(
      'wedge',
      bx,
      0.21,
      az + 0.03,
      islandW + 0.06,
      0.045,
      islandD + 0.04,
      0x3bc2cf,
      Math.PI / 2,
    );
    if (lod === 0) {
      b.box(bx + islandW * 0.46, 0.052, az + 0.03, 0.014, 0.006, islandD - 0.02, 0xf0b838);
      b.add('light', bx, 0.184, az + 0.03, 0.04, 0.012, islandD * 0.76, 0xcff8ff);
      for (const dz of [-islandD * 0.32, islandD * 0.32]) {
        b.rod(v3(bx, 0.05, az + 0.03 + dz), v3(bx - 0.04, 0.19, az + 0.03 + dz), 0.016, 0xe8eff4);
        b.rod(v3(bx, 0.05, az + 0.03 + dz), v3(bx + 0.04, 0.19, az + 0.03 + dz), 0.016, 0xe8eff4);
      }
    }
    if (i < numBays - 1) {
      const busX = bx + aw * (0.72 / (numBays - 1)) * 0.5;
      const busZ = az + 0.04 + (i % 2 ? -0.05 : 0.06);
      const busCol = i % 2 === 0 ? 0x27a3b4 : 0xe56838;
      b.box(busX, 0.072, busZ, 0.092, 0.076, 0.25, busCol);
      b.box(busX, 0.114, busZ, 0.076, 0.014, 0.19, white);
      if (lod === 0) {
        b.box(busX, 0.082, busZ + 0.126, 0.078, 0.032, 0.01, 0x22303c);
        b.add('lamp', busX - 0.028, 0.054, busZ + 0.128, 0.014, 0.014, 0.014, 0xfff2b2);
        b.add('lamp', busX + 0.028, 0.054, busZ + 0.128, 0.014, 0.014, 0.014, 0xfff2b2);
      }
    }
  }

  // South-West Civic Forecourt Plaza: Clock Pylon, Benches & Planters
  const fx = xMin + size * 0.16;
  const fz = zMin + size * 0.72;
  b.box(fx, 0.22, fz - 0.08, 0.065, 0.4, 0.065, 0x344250);
  b.add('light', fx, 0.36, fz - 0.08, 0.09, 0.06, 0.09, 0x8ef5ff);
  b.add('lamp', fx, 0.435, fz - 0.08, 0.03, 0.03, 0.03, 0xc9faff);

  if (lod === 0) {
    bench(b, fx - 0.1, fz + 0.12, true);
    bench(b, fx + 0.1, fz + 0.12, true);
    lampPost(b, fx - 0.14, fz - 0.16, 0.18, 0xb8f6ff);
    lampPost(b, fx + 0.14, zMax - 0.12, 0.18, 0xb8f6ff);
    b.box(xMin + 0.22, 0.042, zMin + size * 0.48, 0.2, 0.04, 0.2, 0xd4dbe2);
  }
  plantTree(b, tree, xMin + 0.22, zMin + size * 0.48, 0.38, 0.48, lod, xMin, xMax, zMin, zMax);
  plantTree(b, tree, xMin + 0.24, zMax - 0.24, 0.42, 0.75, lod, xMin, xMax, zMin, zMax);
  if (is3) {
    plantTree(b, tree, xMin + 0.68, zMax - 0.26, 0.42, 0.31, lod, xMin, xMax, zMin, zMax);
  }
}

/** Builds a formal botanical park campus with tiered fountain, pond, footbridge, pavilion, and paths. */
function parkCampus(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const xMin = x - 0.5;
  const xMax = x + size - 0.5;
  const zMin = z - 0.5;
  const zMax = z + size - 0.5;
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const is3 = size >= 3;
  const seed = hash(x, z, 31);

  // Manicured emerald lawn base
  b.add('lawn', cx, 0.01, cz, size - 0.025, 0.02, size - 0.025, 0x76c54a);

  // Grand cross-axial sandstone promenades & circular central plaza
  const pathW = is3 ? 0.22 : 0.17;
  const plazaD = size * 0.4;
  b.add('paving', cx, 0.024, cz, pathW, 0.012, size - 0.04, 0xf2dfc0);
  b.add('paving', cx, 0.025, cz, size - 0.04, 0.012, pathW, 0xf2dfc0);
  b.add('cylinder', cx, 0.026, cz, plazaD, 0.014, plazaD, 0xf5e5ca);

  // Grand Central Tiered Fountain
  const basinD = size * 0.26;
  b.add('cylinder', cx, 0.06, cz, basinD, 0.065, basinD, white);
  b.add('cylinder', cx, 0.095, cz, basinD - 0.06, 0.016, basinD - 0.06, 0x38c7e8);
  b.add('cylinder', cx, 0.145, cz, 0.09, 0.11, 0.09, white);
  b.add('cylinder', cx, 0.195, cz, basinD * 0.42, 0.024, basinD * 0.42, white);

  if (lod === 2) {
    const px = cx + size * 0.24;
    const pz = cz + size * 0.24;
    b.box(px, 0.028, pz, size * 0.28, 0.02, size * 0.22, 0x2caad0);
    const gx = cx - size * 0.24;
    const gz = cz - size * 0.24;
    b.add('cylinder', gx, 0.04, gz, size * 0.2, 0.04, size * 0.2, cream);
    b.add('dome', gx, 0.22, gz, size * 0.2, 0.14, size * 0.2, 0x3c9c89);
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        plantTree(
          b,
          tree,
          cx + sx * (size * 0.37),
          cz + sz * (size * 0.37),
          0.54,
          ((sx + sz + 5) * 0.17 + seed) % 1,
          2,
          xMin,
          xMax,
          zMin,
          zMax,
        );
      }
    }
    return;
  }

  // Inset perimeter promenade loop
  const inset = size * 0.39;
  const loopLen = inset * 2 + 0.11;
  b.add('paving', cx, 0.023, cz - inset, loopLen, 0.01, 0.11, 0xedd8b7);
  b.add('paving', cx, 0.023, cz + inset, loopLen, 0.01, 0.11, 0xedd8b7);
  b.add('paving', cx - inset, 0.023, cz, 0.11, 0.01, loopLen, 0xedd8b7);
  b.add('paving', cx + inset, 0.023, cz, 0.11, 0.01, loopLen, 0xedd8b7);

  // Central fountain upper plume & plaza benches
  b.add('cylinder', cx, 0.25, cz, 0.048, 0.11, 0.048, white);
  b.add('lamp', cx, 0.32, cz, 0.065, 0.065, 0.065, 0xb5f8ff);
  if (lod === 0) {
    for (const a of [0.78, 2.35, 3.92, 5.49]) {
      const rB = plazaD * 0.44;
      bench(b, cx + Math.cos(a) * rB, cz + Math.sin(a) * rB, Math.abs(Math.sin(a)) > 0.7);
      const rF = basinD * 0.62;
      b.add(
        'shrub',
        cx + Math.cos(a) * rF,
        0.05,
        cz + Math.sin(a) * rF,
        0.08,
        0.055,
        0.08,
        blooms[Math.floor(a) % 4],
      );
    }
  }

  // Ornamental Reflecting Pond & Arched Cedar Footbridge (South-East Quadrant)
  const px = cx + size * 0.23;
  const pz = cz + size * 0.23;
  const pondW = size * 0.28;
  const pondD = size * 0.22;
  b.add('paving', px, 0.026, pz, pondW + 0.06, 0.016, pondD + 0.06, 0xe8dcc4);
  b.box(px, 0.032, pz, pondW, 0.014, pondD, 0x2caad0);
  b.add('wood', px, 0.06, pz, 0.11, 0.024, pondD + 0.08, 0xb67642);
  b.add('wood', px, 0.072, pz, 0.11, 0.018, pondD * 0.48, 0xc78752);
  if (lod === 0) {
    for (const dx of [-0.048, 0.048]) {
      b.rod(v3(px + dx, 0.088, pz - pondD * 0.48), v3(px + dx, 0.104, pz), 0.012, 0x8d572e);
      b.rod(v3(px + dx, 0.104, pz), v3(px + dx, 0.088, pz + pondD * 0.48), 0.012, 0x8d572e);
    }
    b.add('shrub', px - pondW * 0.34, 0.045, pz + pondD * 0.28, 0.08, 0.04, 0.08, 0x4eb456);
    b.add('shrub', px + pondW * 0.32, 0.048, pz - pondD * 0.26, 0.075, 0.045, 0.075, 0xf595b4);
    lampPost(b, px - pondW * 0.56, pz + pondD * 0.52, 0.15);
  }

  // Classical Garden Pavilion / Rotunda (North-West Quadrant)
  const gx = cx - size * 0.23;
  const gz = cz - size * 0.23;
  const gDiam = is3 ? 0.38 : 0.3;
  b.add('cylinder', gx, 0.036, gz, gDiam, 0.034, gDiam, cream);
  const cols = is3 ? 8 : 6;
  for (let i = 0; i < cols; i++) {
    const a = (i / cols) * Math.PI * 2;
    const cr = gDiam * 0.38;
    b.add(
      'cylinder',
      gx + Math.cos(a) * cr,
      0.13,
      gz + Math.sin(a) * cr,
      0.022,
      0.16,
      0.022,
      white,
    );
  }
  b.add('cylinder', gx, 0.215, gz, gDiam * 0.94, 0.026, gDiam * 0.94, white);
  b.add('dome', gx, 0.295, gz, gDiam * 0.9, 0.14, gDiam * 0.9, 0x3c9c89);
  b.add('lamp', gx, 0.375, gz, 0.034, 0.034, 0.034, 0xffe599);
  if (lod === 0) {
    b.add('lamp', gx, 0.17, gz, 0.04, 0.04, 0.04, 0xffe599);
  }

  // Formal Parterre Flower Gardens (North-East & South-West Quadrants)
  const parterres = [
    [cx + size * 0.23, cz - size * 0.23, 0, 1],
    [cx - size * 0.23, cz + size * 0.23, 2, 3],
  ];
  for (const [qx, qz, cA, cB] of parterres) {
    const pSpan = size * 0.24;
    b.box(qx, 0.04, qz - pSpan * 0.45, pSpan, 0.048, 0.035, 0x348244);
    b.box(qx, 0.04, qz + pSpan * 0.45, pSpan, 0.048, 0.035, 0x348244);
    b.box(qx - pSpan * 0.45, 0.04, qz, 0.035, 0.048, pSpan, 0x348244);
    b.box(qx + pSpan * 0.45, 0.04, qz, 0.035, 0.048, pSpan, 0x348244);
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        b.add(
          'shrub',
          qx + sx * pSpan * 0.2,
          0.046,
          qz + sz * pSpan * 0.2,
          0.095,
          0.055,
          0.095,
          sx * sz > 0 ? blooms[cA] : blooms[cB],
        );
      }
    }
    b.add('cylinder', qx, 0.06, qz, 0.08, 0.08, 0.08, white);
    if (lod === 0) {
      b.add('cone', qx, 0.125, qz, 0.055, 0.065, 0.055, 0xd8a848);
    }
  }

  // Promenade lamp posts & outer corner specimen groves
  if (lod === 0) {
    for (const sgn of [-1, 1]) {
      lampPost(b, cx + sgn * (pathW * 0.65), cz - size * 0.34, 0.16);
      lampPost(b, cx + sgn * (pathW * 0.65), cz + size * 0.34, 0.16);
    }
  }

  const groveOffsets = is3
    ? [
        [-0.41, -0.41, 0.62, 0.48],
        [-0.41, -0.17, 0.5, 0.21],
        [0.41, -0.41, 0.58, 0.72],
        [0.41, -0.17, 0.46, 0.58],
        [-0.41, 0.41, 0.6, 0.81],
        [-0.17, 0.41, 0.48, 0.15],
        [0.41, 0.41, 0.56, 0.63],
        [0.17, 0.41, 0.46, 0.39],
      ]
    : [
        [-0.4, -0.4, 0.48, 0.48],
        [0.4, -0.4, 0.46, 0.72],
        [-0.4, 0.4, 0.48, 0.25],
        [0.4, 0.4, 0.44, 0.63],
      ];
  for (const [ux, uz, sc, r] of groveOffsets) {
    plantTree(
      b,
      tree,
      cx + ux * size,
      cz + uz * size,
      sc,
      (r + seed * 0.3) % 1,
      lod,
      xMin,
      xMax,
      zMin,
      zMax,
    );
  }
}

/** Builds a coal power plant campus around powerPlant() with cooling bank, stockpile yard, rail spur, and substation. */
function coalPlantCampus(b: RecipeBuilder, x: number, z: number, size: number, lod: number): void {
  const xMin = x - 0.5;
  const xMax = x + size - 0.5;
  const zMin = z - 0.5;
  const zMax = z + size - 0.5;
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const is3 = size >= 3;

  // Industrial concrete campus yard (top 0.020, cleanly below powerPlant pad 0.030)
  b.add('paving', cx, 0.01, cz, size - 0.025, 0.02, size - 0.025, 0x525961);

  // Core Coal Powerhouse placed in North-West pad
  const px = xMin + 0.52;
  const pz = zMin + 0.52;
  powerPlant(b, px, pz, 21, lod);

  // East: Mechanical-Draft Cooling Tower Bank & Condenser Basin
  const coolX = xMax - (is3 ? 0.68 : 0.48);
  const coolZ = zMin + (is3 ? 0.58 : 0.48);
  const coolW = is3 ? 1.06 : 0.76;
  const coolD = is3 ? 0.76 : 0.7;

  // South-East: Large Bulk Coal Stockpile Yard & Crusher House
  const yardX = xMax - (is3 ? 0.88 : 0.48);
  const yardZ = zMax - (is3 ? 0.66 : 0.48);
  const yardW = is3 ? 1.48 : 0.78;
  const yardD = is3 ? 1.04 : 0.78;

  // South-West: Step-Up Substation & Operations Building
  const subX = xMin + (is3 ? 0.56 : 0.48);
  const subZ = zMax - (is3 ? 0.58 : 0.46);

  if (lod === 2) {
    b.add('siding', coolX, 0.16, coolZ - coolD * 0.14, coolW * 0.86, 0.28, coolD * 0.42, 0x4b5661);
    b.box(coolX, 0.032, coolZ + coolD * 0.22, coolW * 0.82, 0.02, coolD * 0.3, 0x2b8996);
    b.add('asphalt', yardX, 0.026, yardZ, yardW, 0.012, yardD, 0x282e35);
    b.add(
      'cone',
      yardX - yardW * 0.18,
      0.16,
      yardZ + 0.06,
      yardW * 0.44,
      0.28,
      yardD * 0.56,
      0x1b2027,
    );
    b.add(
      'cone',
      yardX + yardW * 0.2,
      0.13,
      yardZ - 0.06,
      yardW * 0.36,
      0.22,
      yardD * 0.46,
      0x232a32,
    );
    b.add('cylinder', coolX - coolW * 0.28, 0.22, cz + 0.12, 0.24, 0.4, 0.24, 0xd4dbe0);
    b.add('house', subX, 0.12, subZ + 0.14, 0.44, 0.2, 0.28, 0x5c342e);
    return;
  }

  // Cooling Tower Bank & Basin
  b.box(coolX, 0.03, coolZ + coolD * 0.2, coolW * 0.9, 0.022, coolD * 0.38, 0x87919a);
  b.box(coolX, 0.04, coolZ + coolD * 0.2, coolW * 0.82, 0.012, coolD * 0.28, 0x2b8996);
  const bankW = coolW * 0.88;
  const bankD = coolD * 0.42;
  const bankZ = coolZ - coolD * 0.16;
  b.add('siding', coolX, 0.16, bankZ, bankW, 0.26, bankD, 0x4b5661);
  b.box(coolX, 0.295, bankZ, bankW + 0.03, 0.02, bankD + 0.03, 0x353e47);
  const fanCells = is3 ? 4 : 3;
  for (let i = 0; i < fanCells; i++) {
    const fx = coolX - bankW * 0.36 + (i / (fanCells - 1)) * bankW * 0.72;
    b.add('cylinder', fx, 0.33, bankZ, 0.14, 0.055, 0.14, 0x2f3842);
    if (lod === 0) {
      b.add('light', fx, 0.355, bankZ, 0.08, 0.01, 0.08, 0x6ce8dc);
    }
  }
  b.rod(v3(coolX - bankW * 0.46, 0.16, bankZ), v3(px + 0.12, 0.16, pz + 0.08), 0.04, 0x7e8a96);

  // Flue-Gas Scrubber / Ash Silos
  const siloX = is3 ? coolX - 0.16 : xMax - 0.24;
  const siloZ = is3 ? cz - 0.02 : cz + 0.06;
  for (const dx of is3 ? [-0.18, 0.14] : [0]) {
    b.add('cylinder', siloX + dx, 0.22, siloZ, 0.22, 0.4, 0.22, 0xd4dbe0);
    b.add('dome', siloX + dx, 0.45, siloZ, 0.22, 0.075, 0.22, 0x89949e);
    b.add('cylinder', siloX + dx, 0.35, siloZ, 0.23, 0.032, 0.23, 0xe84b27);
  }
  b.rod(v3(siloX, 0.34, siloZ), v3(px + 0.27, 0.34, pz - 0.01), 0.034, 0x9aa4ae);

  // Bulk Coal Stockpile Yard, Retaining Walls & Conveyor Bridge
  b.add('asphalt', yardX, 0.026, yardZ, yardW, 0.012, yardD, 0x282e35);
  b.box(yardX, 0.056, yardZ + yardD * 0.48, yardW, 0.06, 0.03, 0x767f88);
  b.box(yardX + yardW * 0.48, 0.056, yardZ, 0.03, 0.06, yardD, 0x767f88);

  const hM1 = is3 ? 0.32 : 0.22;
  const hM2 = is3 ? 0.26 : 0.18;
  b.add(
    'cone',
    yardX - yardW * 0.14,
    hM1 * 0.46 + 0.03,
    yardZ + 0.06,
    yardW * 0.46,
    hM1,
    yardD * 0.56,
    0x1a2026,
  );
  b.add(
    'cone',
    yardX + yardW * 0.2,
    hM2 * 0.46 + 0.03,
    yardZ - 0.06,
    yardW * 0.36,
    hM2,
    yardD * 0.48,
    0x232a32,
  );
  if (lod === 0) {
    b.add(
      'shrub',
      yardX - yardW * 0.24,
      0.12,
      yardZ + 0.14,
      yardW * 0.24,
      0.14,
      yardD * 0.28,
      0x14191e,
      0.5,
    );
    b.add(
      'shrub',
      yardX + yardW * 0.1,
      0.11,
      yardZ + 0.16,
      yardW * 0.22,
      0.12,
      yardD * 0.26,
      0x272e36,
      1.1,
    );
  }

  // Crusher / Transfer House + Inclined Coal Conveyor Bridge to powerPlant boiler
  const crushX = yardX - yardW * 0.32;
  const crushZ = yardZ - yardD * 0.28;
  b.add('siding', crushX, 0.13, crushZ, 0.24, 0.2, 0.24, 0x45505c);
  b.rod(v3(crushX, 0.18, crushZ), v3(px - 0.08, 0.38, pz - 0.18), 0.065, 0x5d6874);
  if (lod === 0) {
    const midX = (crushX + px - 0.08) * 0.5;
    const midZ = (crushZ + pz - 0.18) * 0.5;
    b.box(midX, 0.14, midZ, 0.04, 0.26, 0.04, 0x7c8691);
    b.add('lamp', crushX, 0.25, crushZ, 0.03, 0.03, 0.03, 0xffaa38);
  }

  // Coal Rail-Unloading Spur along South edge on 3x3
  if (is3) {
    const railZ = zMax - 0.13;
    const railX0 = xMin + 1.25;
    const railX1 = xMax - 0.15;
    const rLen = railX1 - railX0;
    const rMid = (railX0 + railX1) * 0.5;
    b.box(rMid, 0.028, railZ, rLen, 0.012, 0.14, 0x424a54);
    for (let c = 0; c < 3; c++) {
      const cxCar = railX0 + 0.26 + c * 0.42;
      b.box(cxCar, 0.072, railZ, 0.34, 0.068, 0.1, 0x363e47);
      b.add('shrub', cxCar, 0.108, railZ, 0.28, 0.04, 0.08, 0x161b21);
    }
  }

  // South-West Step-Up Substation & Control House
  b.add('paving', subX, 0.026, subZ - 0.12, is3 ? 0.84 : 0.66, 0.012, is3 ? 0.46 : 0.36, 0x6f757c);
  const numTx = is3 ? 3 : 2;
  for (let i = 0; i < numTx; i++) {
    const tx = subX - (numTx - 1) * 0.11 + i * 0.22;
    const tz = subZ - 0.12;
    b.box(tx, 0.088, tz, 0.13, 0.11, 0.11, 0x4a5562);
    if (lod === 0) {
      b.add('cylinder', tx - 0.03, 0.165, tz, 0.018, 0.05, 0.018, 0xedf4f5);
      b.add('cylinder', tx + 0.03, 0.165, tz, 0.018, 0.05, 0.018, 0xedf4f5);
    }
  }
  const gx = subX;
  const gz = subZ - 0.26;
  b.box(gx - 0.22, 0.18, gz, 0.025, 0.32, 0.025, 0x9aa4ae);
  b.box(gx + 0.22, 0.18, gz, 0.025, 0.32, 0.025, 0x9aa4ae);
  b.box(gx, 0.32, gz, 0.52, 0.024, 0.024, 0x9aa4ae);

  const ox = subX;
  const oz = zMax - 0.18;
  b.add('house', ox, 0.105, oz, is3 ? 0.56 : 0.44, 0.17, 0.22, 0x5c342e);
  b.box(ox, 0.195, oz, is3 ? 0.59 : 0.47, 0.02, 0.25, 0x353c45);
  if (lod === 0) {
    b.add('light', ox, 0.12, oz + 0.114, 0.3, 0.045, 0.012, 0x43f2e6);
    lampPost(b, xMin + 0.18, zMax - 0.14, 0.16, 0xffc864);
    lampPost(b, xMax - 0.18, zMax - 0.14, 0.16, 0xffc864);
  }
}

/** Builds a companion hyperboloid cooling tower matching the plants.js aesthetic. */
function companionCoolingTower(
  b: RecipeBuilder,
  x: number,
  z: number,
  topY: number,
  neckR: number,
  lod: number,
): void {
  const basinD = neckR * 3.1;
  b.add('cylinder', x, 0.042, z, basinD, 0.045, basinD, 0x899aa2);
  b.add(
    lod === 0 ? 'light' : 'cylinder',
    x,
    0.056,
    z,
    basinD - 0.07,
    0.022,
    basinD - 0.07,
    0x27d6c0,
  );

  const yStart = 0.135;
  const tNeck = 0.64;
  const k = 3.2;
  const diamAt = (t: number): number => 2 * neckR * Math.sqrt(1 + k * (t - tNeck) ** 2);

  if (lod < 2) {
    const pairs = lod === 0 ? 12 : 6;
    const rFoot = basinD * 0.47;
    const rCollar = diamAt(0) * 0.48;
    for (let i = 0; i < pairs; i++) {
      const a0 = (i / pairs) * Math.PI * 2;
      const a1 = ((i + 0.5) / pairs) * Math.PI * 2;
      const a2 = ((i + 1) / pairs) * Math.PI * 2;
      const pTop = v3(x + Math.cos(a1) * rCollar, yStart + 0.005, z + Math.sin(a1) * rCollar);
      b.rod(v3(x + Math.cos(a0) * rFoot, 0.052, z + Math.sin(a0) * rFoot), pTop, 0.016, 0xd4dfe3);
      b.rod(v3(x + Math.cos(a2) * rFoot, 0.052, z + Math.sin(a2) * rFoot), pTop, 0.016, 0xd4dfe3);
    }
  }

  const rings = lod === 0 ? 14 : lod === 1 ? 8 : 4;
  const stepH = (topY - yStart) / rings;
  for (let i = 0; i < rings; i++) {
    const t = (i + 0.5) / rings;
    const d = diamAt(t);
    const y = yStart + (i + 0.5) * stepH;
    const col = i === 0 || i === rings - 1 ? 0xeef3f4 : i % 2 === 0 ? 0xe5eced : 0xdbe3e6;
    b.add('cylinder', x, y, z, d, stepH * 1.09, d, col);
  }
  b.add(
    'cylinder',
    x,
    yStart + 0.045,
    z,
    diamAt(0.04) + 0.015,
    0.032,
    diamAt(0.04) + 0.015,
    0x20a89c,
  );
  b.add(
    'cylinder',
    x,
    topY - 0.055,
    z,
    diamAt(0.95) + 0.015,
    0.045,
    diamAt(0.95) + 0.015,
    0x25bfa9,
  );
  if (lod === 0) {
    b.add('light', x, topY - 0.022, z, diamAt(1) * 0.72, 0.016, diamAt(1) * 0.72, 0x4ee8d8);
    b.add('lamp', x + diamAt(1) * 0.48, topY + 0.02, z, 0.028, 0.028, 0.028, 0x3ef0d8);
    b.add('lamp', x - diamAt(1) * 0.48, topY + 0.02, z, 0.028, 0.028, 0.028, 0x3ef0d8);
  }
}

/** Builds a nuclear power plant campus around powerPlant() with dual cooling towers, reservoir, switchyard, and helipad. */
function nuclearPlantCampus(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const xMin = x - 0.5;
  const xMax = x + size - 0.5;
  const zMin = z - 0.5;
  const zMax = z + size - 0.5;
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const is3 = size >= 3;

  // Landscaped security buffer lawn + crisp concrete inner campus apron (top 0.024 < 0.030)
  b.add('lawn', cx, 0.009, cz, size - 0.025, 0.018, size - 0.025, 0x68b673);
  b.add('paving', cx, 0.017, cz, size - 0.22, 0.014, size - 0.22, 0xc2ccd0);

  // Core Nuclear Powerhouse Pad
  const px = is3 ? xMin + 1.12 : xMin + 0.54;
  const pz = is3 ? zMin + 0.58 : zMin + 0.54;
  powerPlant(b, px, pz, 22, lod);

  // Companion Giant Hyperboloid Cooling Tower (East)
  const ctX = xMax - (is3 ? 0.56 : 0.48);
  const ctZ = zMin + (is3 ? 0.62 : 0.48);
  companionCoolingTower(b, ctX, ctZ, is3 ? 1.42 : 1.26, is3 ? 0.165 : 0.145, lod);

  // Cooling Water Retention Reservoir (South-East)
  const resX = xMax - (is3 ? 0.68 : 0.48);
  const resZ = zMax - (is3 ? 0.62 : 0.46);
  const resW = is3 ? 0.96 : 0.68;
  const resD = is3 ? 0.72 : 0.56;

  // South-West EHV Switchyard + Operations Center + Helipad
  const swX = xMin + (is3 ? 0.54 : 0.48);
  const swZ = zMax - (is3 ? 0.56 : 0.46);

  if (lod === 2) {
    b.add('paving', resX, 0.032, resZ, resW, 0.02, resD, 0xd6e0e3);
    b.box(resX, 0.044, resZ, resW - 0.08, 0.012, resD - 0.08, 0x22baa8);
    if (is3) {
      b.add('siding', xMin + 0.4, 0.17, zMin + 0.62, 0.44, 0.28, 0.62, 0xdbe3e7);
    }
    b.add('glass', swX + (is3 ? 0.65 : 0.04), 0.12, zMax - 0.34, 0.42, 0.18, 0.24, 0x1e6f7c);
    plantTree(b, tree, xMin + 0.22, zMax - 0.22, 0.42, 0.55, 2, xMin, xMax, zMin, zMax);
    plantTree(b, tree, xMax - 0.22, zMax - 0.22, 0.42, 0.72, 2, xMin, xMax, zMin, zMax);
    return;
  }

  // Cooling Water Reservoir + elevated coolant pipe bridge
  b.add('paving', resX, 0.032, resZ, resW, 0.022, resD, 0xd6e0e3);
  b.box(resX, 0.045, resZ, resW - 0.08, 0.012, resD - 0.08, 0x22baa8);
  b.rod(v3(ctX, 0.14, ctZ + 0.22), v3(resX, 0.14, resZ - resD * 0.36), 0.04, 0x23b5a6);
  if (lod === 0) {
    for (const dx of [-resW * 0.22, 0, resW * 0.22]) {
      b.add('lamp', resX + dx, 0.064, resZ, 0.028, 0.028, 0.028, 0x9cf7ee);
    }
  }

  // Auxiliary Reactor / Fuel-Handling Annex on 3x3
  if (is3) {
    const auxX = xMin + 0.39;
    const auxZ = zMin + 0.64;
    b.add('siding', auxX, 0.18, auxZ, 0.44, 0.3, 0.66, 0xdbe3e7);
    b.box(auxX, 0.34, auxZ, 0.47, 0.026, 0.69, 0x21a89c);
    b.add('glass', auxX, 0.18, auxZ + 0.332, 0.28, 0.14, 0.014, 0x1e6f7c);
    b.rod(v3(auxX + 0.2, 0.22, auxZ), v3(px - 0.24, 0.22, pz), 0.045, 0x9cb0ba);
  }

  // EHV Switchyard with transformers & steel portal gantries
  const syX = swX;
  const syZ = swZ - (is3 ? 0.16 : 0.1);
  b.add('paving', syX, 0.028, syZ, is3 ? 0.78 : 0.64, 0.014, is3 ? 0.44 : 0.34, 0xa8b5bc);
  const txCount = is3 ? 3 : 2;
  for (let i = 0; i < txCount; i++) {
    const tx = syX - (txCount - 1) * 0.11 + i * 0.22;
    b.box(tx, 0.09, syZ, 0.12, 0.11, 0.1, 0x5b6e7a);
    b.box(tx, 0.15, syZ, 0.1, 0.014, 0.08, 0x24b5a6);
    if (lod === 0) {
      b.add('cylinder', tx - 0.026, 0.178, syZ, 0.016, 0.046, 0.016, 0xedf4f5);
      b.add('cylinder', tx + 0.026, 0.178, syZ, 0.016, 0.046, 0.016, 0xedf4f5);
    }
  }
  b.box(syX - 0.2, 0.18, syZ + 0.14, 0.024, 0.32, 0.024, 0xb8c7ce);
  b.box(syX + 0.2, 0.18, syZ + 0.14, 0.024, 0.32, 0.024, 0xb8c7ce);
  b.box(syX, 0.32, syZ + 0.14, 0.48, 0.024, 0.024, 0xb8c7ce);

  // Operations / Visitor Center & Emergency Helipad
  const visX = is3 ? cx : swX + 0.08;
  const visZ = zMax - 0.22;
  b.add('glass', visX, 0.115, visZ, is3 ? 0.52 : 0.42, 0.17, 0.2, 0x1e6f7c);
  b.box(visX, 0.21, visZ, is3 ? 0.58 : 0.46, 0.026, 0.25, 0xedf4f5);
  b.box(visX, 0.225, visZ, is3 ? 0.56 : 0.44, 0.012, 0.23, 0x21a89c);
  if (lod === 0) {
    b.add('light', visX, 0.19, visZ + 0.102, 0.34, 0.018, 0.012, 0x3ef0d8);
  }

  if (is3) {
    const hx = cx + 0.48;
    const hz = zMax - 0.34;
    b.add('cylinder', hx, 0.03, hz, 0.36, 0.016, 0.36, 0x596670);
    b.add('cylinder', hx, 0.039, hz, 0.3, 0.006, 0.3, 0xedf4f5);
    b.add('cylinder', hx, 0.041, hz, 0.25, 0.006, 0.25, 0x596670);
    if (lod === 0) {
      b.box(hx - 0.045, 0.045, hz, 0.02, 0.005, 0.13, 0x24b5a6);
      b.box(hx + 0.045, 0.045, hz, 0.02, 0.005, 0.13, 0x24b5a6);
      b.box(hx, 0.045, hz, 0.09, 0.005, 0.02, 0x24b5a6);
      for (const a of [0, 1.57, 3.14, 4.71]) {
        b.add(
          'lamp',
          hx + Math.cos(a) * 0.17,
          0.046,
          hz + Math.sin(a) * 0.17,
          0.02,
          0.02,
          0.02,
          0x3ef0d8,
        );
      }
    }
  }

  // Green buffer trees on outer corners
  const treeCoords = is3
    ? [
        [xMin + 0.2, zMin + 0.2, 0.38, 0.45],
        [xMin + 0.22, zMax - 0.2, 0.4, 0.62],
        [xMax - 0.2, zMax - 0.2, 0.38, 0.78],
        [xMax - 0.2, zMin + 0.2, 0.36, 0.22],
      ]
    : [
        [xMin + 0.22, zMax - 0.2, 0.34, 0.55],
        [xMax - 0.22, zMax - 0.2, 0.34, 0.72],
      ];
  for (const [txp, tzp, sc, r] of treeCoords) {
    plantTree(b, tree, txp, tzp, sc, r, lod, xMin, xMax, zMin, zMax);
  }
}

/** Builds a unified 2x2 or 3x3 civic, transit, park, or power-plant campus. */
export function campus(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  kind: number,
  lod = 0,
  tree: TreeFn | null = null,
): void {
  if (kind === 8) schoolCampus(b, x, z, size, lod, tree);
  else if (kind === 9) transitCampus(b, x, z, size, lod, tree);
  else if (kind === 5) parkCampus(b, x, z, size, lod, tree);
  else if (kind === 21) coalPlantCampus(b, x, z, size, lod);
  else if (kind === 22) nuclearPlantCampus(b, x, z, size, lod, tree);
}
