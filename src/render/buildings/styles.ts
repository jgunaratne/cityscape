import { white, trim, plaster, sandStone, slate, awnings, hedges, blooms } from './palette.ts';
import { pick } from '../../shared/util.ts';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

export interface BlockStyleInfo {
  isNew: boolean;
  bx: number;
  bz: number;
  blockHash: number;
  lotHash: number;
}

const darkSteel = 0x2e3b47;
const gold = 0xf0b83c;
const brightGold = 0xf8cf58;

const brick = [0xc85e44, 0xb84c38, 0xd46d4c, 0xa84332, 0xcf7a58];
const townColors = [0xc85e44, 0x627c92, 0xdfa75c, 0x5c8a78, 0xd67c5a, 0xefe2c6];
const glassCols = [0x2a8f9d, 0x359ea8, 0x1e7488, 0x4aa7c6, 0x3c91b5, 0x5480a3];
const terracotta = [0xd85a36, 0xe27245, 0xc94e32, 0xdf8248];
const workshopCols = [0x258db5, 0xeb9b38, 0xd4523b, 0x35699e, 0x389174];
const containerCols = [0xe45238, 0x258db5, 0xf2ab2e, 0x36a273, 0x3f69a8, 0xd87028];

// Deterministic block-level selector (~30% new styles, ~70% preserved existing design).
// Street grids align on coord % 5 === 3, so (coord - 3) / 5 indexes city blocks cleanly.
export function blockStyle(x: number, z: number, salt = 120): BlockStyleInfo {
  const bx = Math.floor((x - 3) / 5);
  const bz = Math.floor((z - 3) / 5);
  const bh = hash(bx, bz, salt);
  return {
    isNew: bh < 0.3,
    bx,
    bz,
    blockHash: bh,
    lotHash: hash(x, z, salt + 17),
  };
}

// Compact rooftop HVAC cabinet + silver ductwork pipes sitting flush on y.
export function roofDuctwork(
  b: RecipeBuilder,
  x: number,
  y: number,
  z: number,
  w: number,
  d: number,
  seed: number,
  lod: number,
): void {
  if (lod) return;
  const uw = Math.min(0.16, w * 0.28);
  const ud = Math.min(0.14, d * 0.26);
  const sgn = seed > 0.5 ? 1 : -1;
  const ux = x + sgn * w * 0.18;
  const uz = z - d * 0.16;
  b.add('siding', ux, y + 0.028, uz, uw, 0.056, ud, 0xc3cdd4);
  b.box(ux, y + 0.058, uz, uw * 0.72, 0.012, ud * 0.72, 0x4a5866);
  // Horizontal duct runs + vertical exhaust hood sitting flush on roof
  const ductLen = Math.min(0.28, w * 0.44);
  b.box(x - sgn * w * 0.04, y + 0.02, uz, ductLen, 0.028, 0.032, 0xb8c5ce);
  b.box(
    x - sgn * w * 0.2,
    y + 0.02,
    uz + d * 0.1,
    0.032,
    0.028,
    Math.min(0.18, d * 0.26),
    0xb8c5ce,
  );
  b.add('cylinder', ux - sgn * 0.02, y + 0.068, uz, 0.038, 0.022, 0.038, 0x8997a3);
}

// Tasteful perimeter hedges & sunshade accents
function hedgeStrip(
  b: RecipeBuilder,
  x: number,
  y: number,
  z: number,
  w: number,
  d: number,
  col: number,
  lod: number,
): void {
  if (lod === 2) return;
  b.add('bush', x, y + 0.032, z, w, 0.064, d, col);
}

function storefrontArcade(
  b: RecipeBuilder,
  x: number,
  z: number,
  w: number,
  d: number,
  hBase: number,
  s: number,
  awnCol: number,
  lod: number,
): void {
  b.box(x, hBase * 0.5 + 0.02, z, w, hBase, d, 0x334352);
  b.box(x, hBase + 0.034, z, w + 0.035, 0.028, d + 0.035, trim);
  b.add(
    'light',
    x,
    hBase * 0.46 + 0.02,
    z + d / 2 + 0.005,
    w * 0.68,
    hBase * 0.54,
    0.014,
    0xffe49e,
  );
  b.add('wedge', x, hBase * 0.72 + 0.02, z + d / 2 + 0.038, w * 0.72, 0.052, 0.072, awnCol);
  if (s > 0.4) {
    b.add(
      'wedge',
      x + w / 2 + 0.038,
      hBase * 0.72 + 0.02,
      z,
      d * 0.62,
      0.052,
      0.072,
      awnCol,
      Math.PI / 2,
    );
  }
  if (!lod) {
    for (const dx of [-0.24, 0, 0.24]) {
      b.box(
        x + dx * w,
        hBase * 0.46 + 0.02,
        z + d / 2 + 0.01,
        0.02,
        hBase * 0.56,
        0.018,
        darkSteel,
      );
    }
    b.add('lamp', x - w * 0.36, 0.09, z + d / 2 + 0.055, 0.032, 0.032, 0.032, 0xffe9a8);
  }
}

function skyGardenDeck(
  b: RecipeBuilder,
  x: number,
  y: number,
  z: number,
  w: number,
  d: number,
  seed: number,
  lod: number,
): void {
  b.add('lawn', x, y + 0.011, z, w * 0.84, 0.02, d * 0.84, 0x62be49);
  if (lod === 2) return;
  b.add('wood', x + w * 0.14, y + 0.015, z + d * 0.14, w * 0.38, 0.018, d * 0.36, 0xc38e5a);
  hedgeStrip(b, x - w * 0.22, y + 0.018, z + d * 0.24, w * 0.34, 0.065, pick(hedges, seed), lod);
  b.add('bush', x + w * 0.22, y + 0.048, z - d * 0.2, 0.085, 0.07, 0.085, 0x4ca350);
  if (!lod) {
    b.add('shrub', x - w * 0.22, y + 0.045, z - d * 0.18, 0.07, 0.055, 0.07, pick(blooms, seed));
    b.add('lamp', x + w * 0.24, y + 0.042, z + d * 0.22, 0.034, 0.034, 0.034, 0xffe6a3);
    if (w > 0.26 && d > 0.26 && seed > 0.35) {
      // Elevated miniature terrace tree sitting flush on deck
      const tx = x - w * 0.16;
      const tz = z - d * 0.14;
      b.box(tx, y + 0.055, tz, 0.022, 0.08, 0.022, 0x75533a);
      b.add('crown', tx, y + 0.12, tz, 0.13, 0.13, 0.13, 0x58a845, seed * 6);
    }
  }
}

// 1. Paired Townhouse Row with Dormers (fits cottage lv=1 and residential midrise lv=2)
export function pairedTownhouse(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
  stories = 1,
): void {
  const s = hash(x, z, 137);
  const count = stories === 1 ? 2 : s > 0.45 ? 3 : 2;
  const totalW = stories === 1 ? 0.78 : 0.84;
  const unitW = totalW / count - 0.012;
  const d = stories === 1 ? 0.48 + q * 0.06 : 0.56 + q * 0.08;
  const baseH = stories === 1 ? 0.24 + q * 0.07 : 0.58 + q * 0.18;
  const roofH = stories === 1 ? 0.16 : 0.2;
  const roofCol = pick(s > 0.5 ? slate : terracotta, q);
  const altRoof = pick(slate, r);

  if (lod === 2) {
    const avgH = baseH * 1.04;
    b.add('house', x, avgH * 0.5, z, totalW, avgH, d, pick(townColors, r));
    b.add('gable', x, avgH + roofH * 0.5, z, totalW + 0.04, roofH, d + 0.04, roofCol);
    return;
  }

  b.add('paving', x, 0.016, z, 0.94, 0.032, 0.94, 0xcacbb9);

  for (let i = 0; i < count; i++) {
    const ux = x + (i - (count - 1) * 0.5) * (totalW / count);
    const uh = baseH * (i % 2 === 0 ? 1 : 1.08);
    const wall = pick(townColors, r + i * 0.31);
    const rc = i % 2 ? altRoof : roofCol;

    // Main townhouse body + cornice trim + steep pitched gable
    b.add('house', ux, uh * 0.5 + 0.03, z - 0.03, unitW, uh, d, wall);
    b.box(ux, uh + 0.038, z - 0.03, unitW + 0.025, 0.024, d + 0.035, white);
    b.add('gable', ux, uh + 0.048 + roofH * 0.5, z - 0.03, unitW + 0.032, roofH, d + 0.048, rc);

    // Projecting front roof dormer with cross-gable & lit window
    const dormW = Math.min(0.125, unitW * 0.42);
    const dormZ = z - 0.03 + d * 0.24;
    const dormY = uh + 0.048 + roofH * 0.34;
    b.add('house', ux, dormY, dormZ, dormW, 0.085, 0.11, white);
    b.add('gable', ux, dormY + 0.062, dormZ, 0.13, 0.052, dormW + 0.022, rc, Math.PI / 2);

    if (!lod) {
      b.add('light', ux, dormY + 0.004, dormZ + 0.058, dormW * 0.56, 0.042, 0.012, 0xffe9a8);
      // Brick chimney
      b.box(ux + unitW * 0.24, uh + roofH + 0.05, z - 0.1, 0.046, 0.11, 0.046, 0xb8583e);
      // Raised front stoop + door + Juliet balcony rail / sunshade
      const fz = z - 0.03 + d * 0.5;
      b.add('paving', ux - unitW * 0.16, 0.042, fz + 0.045, 0.1, 0.05, 0.09, 0xd8cdb8);
      b.box(ux - unitW * 0.16, 0.095, fz + 0.008, 0.065, 0.11, 0.018, i % 2 ? 0x2a6c7a : 0x5d372e);
      b.add('lamp', ux - unitW * 0.04, 0.125, fz + 0.02, 0.022, 0.022, 0.022, 0xffe599);
      if (stories >= 2) {
        b.box(ux + unitW * 0.12, uh * 0.58 + 0.03, fz + 0.022, unitW * 0.48, 0.022, 0.045, white);
        b.add(
          'wedge',
          ux + unitW * 0.12,
          uh * 0.8 + 0.03,
          fz + 0.026,
          unitW * 0.48,
          0.036,
          0.05,
          pick(awnings, s + i * 0.25),
        );
      } else {
        b.box(ux + unitW * 0.14, 0.075, fz + 0.018, 0.11, 0.028, 0.032, 0x5a3b2e);
        b.add(
          'shrub',
          ux + unitW * 0.14,
          0.098,
          fz + 0.018,
          0.085,
          0.034,
          0.034,
          pick(blooms, s + i * 0.3),
        );
      }
    }
  }

  if (!lod) {
    // Shared front hedge + rear garden tree
    const hedgeCol = pick(hedges, s);
    hedgeStrip(b, x - 0.24, 0.032, z + 0.39, 0.3, 0.065, hedgeCol, lod);
    hedgeStrip(b, x + 0.24, 0.032, z + 0.39, 0.3, 0.065, hedgeCol, lod);
    if (tree) tree(b, x + (s > 0.5 ? 0.35 : -0.35), z - 0.36, 0.26, q, 0);
  }
}

// 2. Mediterranean Courtyard Villa (fits cottage lv=1 and residential midrise lv=2)
export function mediterraneanVilla(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
  stories = 1,
): void {
  const s = hash(x, z, 149);
  const flip = s > 0.5 ? 1 : -1;
  const wall = pick(plaster, r);
  const roofCol = pick(terracotta, q);
  const hMain = stories === 1 ? 0.23 + q * 0.06 : 0.46 + q * 0.14;
  const hWing = hMain * 0.88;

  if (lod === 2) {
    b.add('house', x, hMain * 0.5, z, 0.78, hMain, 0.62, wall);
    b.add('roof', x, hMain + 0.08, z, 0.82, 0.16, 0.66, roofCol);
    return;
  }

  // Sunlit travertine courtyard pad + perimeter stucco walls
  b.add('paving', x, 0.016, z, 0.94, 0.032, 0.94, 0xe4d6b8);
  b.box(x - 0.31, 0.062, z + 0.4, 0.24, 0.065, 0.045, wall);
  b.box(x + 0.31, 0.062, z + 0.4, 0.24, 0.065, 0.045, wall);

  // Back main hall + left & right courtyard wings forming a U-plan
  b.add('house', x, hMain * 0.5 + 0.03, z - 0.16, 0.78, hMain, 0.28, wall);
  b.box(x, hMain + 0.038, z - 0.16, 0.81, 0.024, 0.31, white);
  b.add('gable', x, hMain + 0.115, z - 0.16, 0.82, 0.14, 0.33, roofCol);

  for (const side of [-1, 1]) {
    const wx = x + side * 0.27;
    b.add('house', wx, hWing * 0.5 + 0.03, z + 0.12, 0.24, hWing, 0.34, wall);
    b.box(wx, hWing + 0.038, z + 0.12, 0.27, 0.022, 0.37, white);
    b.add('gable', wx, hWing + 0.095, z + 0.12, 0.38, 0.11, 0.28, roofCol, Math.PI / 2);
  }

  // Corner belvedere tower (gives authentic Mediterranean silhouette!)
  const tx = x + flip * 0.27;
  const tz = z - 0.16;
  const th = hMain * 1.38;
  b.add('house', tx, th * 0.5 + 0.03, tz, 0.24, th, 0.24, wall);
  b.box(tx, th + 0.04, tz, 0.27, 0.024, 0.27, white);
  b.add('roof', tx, th + 0.11, tz, 0.29, 0.13, 0.29, roofCol);

  // Courtyard plunge pool / fountain + cedar pergola loggia
  b.box(x, 0.042, z + 0.14, 0.2, 0.028, 0.22, white);
  b.box(x, 0.048, z + 0.14, 0.15, 0.026, 0.17, 0x3ec5e3);

  if (!lod) {
    // Timber pergola loggia along inner courtyard edge
    b.add('wood', x, hWing * 0.65 + 0.03, z - 0.01, 0.3, 0.018, 0.09, 0xb87e4d);
    for (const px of [-0.11, 0.11]) {
      b.add('wood', x + px, hWing * 0.34 + 0.03, z + 0.02, 0.02, hWing * 0.64, 0.02, 0x9c673d);
    }
    // Terracotta window sunshades & courtyard bougainvillea / hedges
    b.add('wedge', x - flip * 0.27, hWing * 0.65 + 0.03, z + 0.31, 0.14, 0.04, 0.055, 0xe88a3c);
    hedgeStrip(b, x - 0.32, 0.032, z + 0.35, 0.16, 0.055, pick(hedges, r), lod);
    hedgeStrip(b, x + 0.32, 0.032, z + 0.35, 0.16, 0.055, pick(hedges, q), lod);
    b.add('shrub', x - flip * 0.13, 0.068, z + 0.06, 0.075, 0.065, 0.075, pick(blooms, s));
    b.add('lamp', x + flip * 0.12, 0.07, z + 0.28, 0.028, 0.028, 0.028, 0xffe599);
    if (tree) tree(b, x - flip * 0.36, z - 0.35, 0.25, s, 0);
  }
}

// 3. Curved Modernist White Resort with Rooftop Pool & Awning (midrise & tower)
export function curvedResort(
  b: RecipeBuilder,
  x: number,
  z: number,
  h: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  const s = hash(x, z, 163);
  const flip = s > 0.5 ? 1 : -1;
  const w = 0.68 + r * 0.1;
  const d = 0.64 + q * 0.1;
  const awnCol = pick(awnings, s);
  const gl = pick(glassCols, q);

  if (lod === 2) {
    b.add('roundHouse', x, h * 0.5, z, w, h, d, white);
    b.add('cylinder', x, h + 0.03, z, w * 0.8, 0.05, d * 0.8, 0x30cae8);
    return;
  }

  b.add('paving', x, 0.02, z, 0.95, 0.04, 0.95, 0xe4e0d0);
  // Sweeping curved ground podium + porte-cochère canopy
  b.add('roundHouse', x, 0.11, z, w + 0.06, 0.14, d + 0.06, white);
  b.add('cylinder', x, 0.19, z, w + 0.1, 0.028, d + 0.1, trim);

  // Main curved white resort body + intersecting curved aqua glass wing
  b.add('roundHouse', x - flip * 0.04, h * 0.5 + 0.04, z - 0.03, w * 0.86, h, d * 0.86, white);
  b.add('roundGlass', x + flip * 0.12, h * 0.42 + 0.04, z + 0.09, w * 0.54, h * 0.84, d * 0.52, gl);

  // Wrap-around cantilevered modernist white balcony ribbons
  const step = h > 1.8 ? 0.34 : 0.24;
  for (let y = 0.32; y < h - 0.06; y += step) {
    b.add('cylinder', x - flip * 0.04, y, z - 0.03, w * 0.94, 0.026, d * 0.94, white);
  }

  // Rooftop pool deck + turquoise pool + striped/bright cabana awning!
  const roofY = h + 0.045;
  b.add('cylinder', x - flip * 0.04, roofY, z - 0.03, w * 0.9, 0.032, d * 0.9, white);
  b.add('wood', x - flip * 0.04, roofY + 0.022, z - 0.03, w * 0.54, 0.018, d * 0.52, 0xc99460);
  // Turquoise pool + coping
  const px = x - flip * 0.09;
  const pz = z + 0.04;
  b.box(px, roofY + 0.034, pz, w * 0.32, 0.022, d * 0.26, white);
  b.box(px, roofY + 0.038, pz, w * 0.27, 0.022, d * 0.21, 0x2ec7e6);
  // Resort poolside sunshade awning / cabana
  const ax = x + flip * 0.11;
  const az = z - 0.08;
  b.add('wedge', ax, roofY + 0.11, az, w * 0.24, 0.055, d * 0.24, awnCol);
  if (lod === 0) {
    b.add('light', px, roofY + 0.042, pz, w * 0.2, 0.012, d * 0.08, 0x8af2ff);
    for (const dx of [-1, 1]) {
      for (const dz of [-1, 1]) {
        b.add(
          'wood',
          ax + dx * w * 0.09,
          roofY + 0.065,
          az + dz * d * 0.09,
          0.016,
          0.075,
          0.016,
          0x9c6e46,
        );
      }
    }
    b.add('bush', x - flip * 0.24, roofY + 0.055, z - 0.16, 0.08, 0.065, 0.08, 0x4ca350);
    b.add('lamp', x + flip * 0.12, roofY + 0.055, z + 0.12, 0.032, 0.032, 0.032, 0xffe9a8);
    // Ground porte-cochère awning & perimeter hedges
    b.add('wedge', x, 0.17, z + d * 0.45, w * 0.44, 0.045, 0.08, awnCol);
    b.add('light', x, 0.11, z + d * 0.44, w * 0.34, 0.06, 0.016, 0xffe49e);
    hedgeStrip(b, x - 0.32, 0.04, z + 0.4, 0.2, 0.06, pick(hedges, r), lod);
    hedgeStrip(b, x + 0.32, 0.04, z + 0.4, 0.2, 0.06, pick(hedges, q), lod);
    if (tree) tree(b, x - flip * 0.39, z + 0.38, 0.26, q, 0);
  }
}

// 4. Red Brick Historic Clock / Library-Inspired Midrise with Gold Spire (lv=2..3)
export function historicClockMidrise(
  b: RecipeBuilder,
  x: number,
  z: number,
  office: boolean,
  h: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  const s = hash(x, z, 179);
  const w = 0.72 + r * 0.08;
  const d = 0.62 + q * 0.06;
  const bodyH = h * 0.68;
  const wall = pick(brick, r);
  const stone = pick(sandStone, q);
  const roofCol = pick(slate, s);

  if (lod === 2) {
    b.add('house', x, bodyH * 0.5, z, w, bodyH, d, wall);
    b.add('roof', x, bodyH + 0.1, z, w + 0.05, 0.2, d + 0.05, roofCol);
    b.add('cone', x, bodyH + 0.36, z, 0.14, 0.32, 0.14, gold);
    return;
  }

  // Limestone plaza + raised stone plinth
  b.add('paving', x, 0.02, z, 0.96, 0.04, 0.96, 0xc9cbbd);
  b.box(x, 0.1, z, w + 0.04, 0.12, d + 0.04, stone);

  // Main red-brick classical hall
  b.add('house', x, bodyH * 0.5 + 0.04, z - 0.02, w, bodyH, d, wall);
  b.box(x, bodyH + 0.056, z - 0.02, w + 0.06, 0.04, d + 0.06, white);
  b.add('roof', x, bodyH + 0.155, z - 0.02, w + 0.04, 0.17, d + 0.04, roofCol);

  // Classical stone portico with triangular pediment & columns
  const portZ = z - 0.02 + d * 0.5 + 0.042;
  b.add('gable', x, 0.295, portZ, 0.09, 0.085, 0.32, trim, Math.PI / 2);
  b.box(x, 0.24, portZ, 0.33, 0.028, 0.095, white);
  for (const cx of [-0.12, -0.04, 0.04, 0.12]) {
    b.add('cylinder', x + cx, 0.145, portZ + 0.02, 0.024, 0.17, 0.024, white);
  }
  if (office || !lod) {
    b.add('light', x, 0.14, z - 0.02 + d * 0.5 + 0.008, 0.22, 0.12, 0.015, 0xffe49e);
  }

  // Central brick & stone clock tower + 4-sided clock faces + gold cupola + gold spire
  const tw = 0.23;
  const shaftBase = bodyH + 0.06;
  const shaftH = Math.min(0.19, h * 0.16);
  b.add('house', x, shaftBase + shaftH * 0.5, z - 0.02, tw, shaftH, tw, wall);
  const belfryY = shaftBase + shaftH;
  const belfryH = 0.13;
  b.box(x, belfryY + belfryH * 0.5, z - 0.02, tw + 0.02, belfryH, tw + 0.02, stone);
  b.box(x, belfryY + belfryH + 0.014, z - 0.02, tw + 0.055, 0.028, tw + 0.055, white);

  // Glowing clock faces on all 4 sides
  const clockY = belfryY + belfryH * 0.52;
  const cOff = (tw + 0.024) * 0.5;
  b.add('light', x, clockY, z - 0.02 + cOff, 0.095, 0.095, 0.014, 0xfff3c4);
  b.add('light', x, clockY, z - 0.02 - cOff, 0.095, 0.095, 0.014, 0xfff3c4);
  b.add('light', x + cOff, clockY, z - 0.02, 0.014, 0.095, 0.095, 0xfff3c4);
  b.add('light', x - cOff, clockY, z - 0.02, 0.014, 0.095, 0.095, 0xfff3c4);

  // Gold cupola dome & slender gold spire (kept within midrise height bounds)
  const domeBase = belfryY + belfryH + 0.028;
  b.add('dome', x, domeBase + 0.045, z - 0.02, 0.19, 0.09, 0.19, gold);
  const spireH = Math.min(0.2, Math.max(0.12, h * 0.15));
  b.add(
    'cone',
    x,
    domeBase + 0.085 + spireH * 0.45,
    z - 0.02,
    0.055,
    spireH * 0.9,
    0.055,
    brightGold,
  );
  b.add('lamp', x, domeBase + 0.09 + spireH * 0.9, z - 0.02, 0.032, 0.032, 0.032, 0xffe9a8);

  if (!lod) {
    // Stone pilasters, cornice bands, roof dormers, and manicured front hedges
    for (const dx of [-1, 1]) {
      b.box(x + dx * w * 0.46, bodyH * 0.5 + 0.04, z - 0.02, 0.045, bodyH, d + 0.025, stone);
      b.box(
        x + dx * w * 0.24,
        bodyH * 0.5 + 0.04,
        z - 0.02 + d * 0.5,
        0.032,
        bodyH * 0.92,
        0.024,
        stone,
      );
    }
    b.add('paving', x, 0.045, z + 0.39, 0.26, 0.03, 0.14, 0xdad4c0);
    hedgeStrip(b, x - 0.28, 0.04, z + 0.38, 0.22, 0.065, pick(hedges, r), lod);
    hedgeStrip(b, x + 0.28, 0.04, z + 0.38, 0.22, 0.065, pick(hedges, q), lod);
    for (const dx of [-1, 1]) {
      b.add('lamp', x + dx * 0.17, 0.12, z + 0.36, 0.032, 0.032, 0.032, 0xffe9a8);
    }
    if (tree && r > 0.4) tree(b, x - 0.4, z - 0.36, 0.26, q, 0);
  }
}

// 5. Bold Terraced Glass Office with Sky Garden & Asymmetric Setbacks (lv=2..4)
export function terracedGlassOffice(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  h: number,
  r: number,
  q: number,
  lod: number,
): void {
  const s = hash(x, z, 193);
  const fx = s > 0.5 ? 1 : -1;
  const fz = q > 0.5 ? 1 : -1;
  const w = 0.68 + r * 0.14;
  const d = 0.68 + q * 0.12;
  const glDark = pick(glassCols, r);
  const glLight = 0x52b8d1;

  if (lod === 2) {
    b.add('glass', x, h * 0.3, z, w, h * 0.6, d, glDark);
    b.add('glass', x + fx * 0.12, h * 0.72, z - fz * 0.1, w * 0.6, h * 0.56, d * 0.6, glLight);
    return;
  }

  b.add('paving', x, 0.022, z, 0.96, 0.044, 0.96, 0xc2c6bc);
  storefrontArcade(b, x, z, w * 0.92, d * 0.92, 0.16, s, pick(awnings, r), lod);

  // Tier 1: Wide asymmetric base block
  const h1 = h * 0.46;
  b.add('glass', x, h1 * 0.5 + 0.04, z, w, h1, d, glDark);
  b.box(x, h1 + 0.056, z, w + 0.04, 0.036, d + 0.04, white);

  // Tier 2: Offset mid volume leaving an L-shaped mid-level sky garden
  const h2 = h * 0.78;
  const w2 = w * 0.66;
  const d2 = d * 0.66;
  const x2 = x + fx * (w - w2) * 0.45;
  const z2 = z - fz * (d - d2) * 0.45;
  b.add('glass', x2, (h1 + h2) * 0.5 + 0.04, z2, w2, h2 - h1, d2, glLight);
  b.box(x2, h2 + 0.056, z2, w2 + 0.04, 0.036, d2 + 0.04, darkSteel);

  // Tier 3: Bold cantilevered upper crown + sloped glass skylight
  const h3 = h;
  const w3 = w * 0.44;
  const d3 = d * 0.44;
  const x3 = x2 + fx * (w2 - w3) * 0.36;
  const z3 = z2 - fz * (d2 - d3) * 0.36;
  b.add('glass', x3, (h2 + h3) * 0.5 + 0.04, z3, w3, h3 - h2, d3, glDark);
  b.box(x3, h3 + 0.056, z3, w3 + 0.04, 0.034, d3 + 0.04, white);
  b.add('wedge', x3, h3 + 0.13, z3, w3 * 0.88, 0.12, d3 * 0.88, 0x8be0f2, fx > 0 ? 0 : Math.PI);

  // Sky gardens on both asymmetric setback terraces!
  const sg1x = x - fx * w * 0.22;
  const sg1z = z + fz * d * 0.22;
  skyGardenDeck(b, sg1x, h1 + 0.074, sg1z, w * 0.48, d * 0.48, s, lod);
  skyGardenDeck(
    b,
    x2 - fx * w2 * 0.18,
    h2 + 0.074,
    z2 + fz * d2 * 0.18,
    w2 * 0.52,
    d2 * 0.52,
    q,
    lod,
  );

  if (!lod) {
    // Crisp white vertical structural fins & horizontal sunshade eyebrows
    for (const dir of [-1, 1]) {
      b.box(x + dir * (w * 0.5 + 0.014), h1 * 0.5 + 0.06, z, 0.026, h1, d * 0.85, white);
    }
    for (let y = 0.34; y < h2 - 0.12; y += 0.34) {
      b.box(x2, y, z2 + (d2 * 0.5 + 0.022), w2 * 0.88, 0.022, 0.042, white);
    }
    // Neat rooftop HVAC ductwork on upper terrace
    roofDuctwork(b, x2 - fx * 0.06, h2 + 0.074, z2 - fz * 0.05, w2 * 0.5, d2 * 0.5, s, lod);
    b.add('light', x3, h3 + 0.06, z3 + d3 * 0.5 + 0.014, w3 * 0.6, 0.024, 0.014, 0xd8f6ff);
  }

  if (lv >= 4) {
    b.add('cylinder', x3, h3 + 0.36, z3, 0.026, 0.5, 0.026, white);
    b.add('lamp', x3, h3 + 0.62, z3, 0.05, 0.05, 0.05, 0x9ef3ff);
  }
}

// 6. Colorful Shipping / Workshop Warehouse (fits factory lv=1..5)
export function workshopWarehouse(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
): void {
  const s = hash(x, z, 211);
  const h = (0.28 + q * 0.22) * (1 + Math.max(0, lv - 1) * 0.2);
  const hallCol = pick(workshopCols, r);
  const awnCol = pick(awnings, s);

  if (lod === 2) {
    b.add('siding', x - 0.06, h * 0.5, z - 0.08, 0.72, h, 0.54, hallCol);
    b.add('siding', x + 0.16, 0.1, z + 0.28, 0.3, 0.14, 0.16, pick(containerCols, q));
    return;
  }

  b.add('paving', x, 0.016, z, 0.95, 0.032, 0.95, 0x9ba3aa);

  // Main colorful corrugated metal workshop hall + clerestory / sawtooth roof
  b.add('siding', x - 0.06, h * 0.5 + 0.02, z - 0.1, 0.74, h, 0.54, hallCol);
  b.box(x - 0.06, h + 0.032, z - 0.1, 0.77, 0.026, 0.57, white);
  if (s > 0.45) {
    b.add('ironGable', x - 0.06, h + 0.095, z - 0.1, 0.76, 0.11, 0.56, darkSteel);
    b.box(x - 0.06, h + 0.15, z - 0.1, 0.44, 0.045, 0.14, trim);
    if (!lod) b.add('light', x - 0.06, h + 0.15, z - 0.025, 0.36, 0.025, 0.016, 0xdff8ff);
  } else {
    for (let i = 0; i < 3; i++) {
      b.add(
        'sawtooth',
        x - 0.28 + i * 0.22,
        h + 0.08,
        z - 0.1,
        0.5,
        0.095,
        0.2,
        0xc3d5de,
        Math.PI / 2,
      );
    }
  }

  // Flat side office/dispatch annex with rooftop HVAC ductwork
  const annexH = Math.max(0.18, h * 0.62);
  b.add('siding', x + 0.34, annexH * 0.5 + 0.02, z - 0.12, 0.16, annexH, 0.46, trim);
  roofDuctwork(b, x - 0.08, h + 0.045, z - 0.1, 0.54, 0.38, s, lod);

  // Colorful shipping containers stacked in front yard
  const c1 = pick(containerCols, r);
  const c2 = pick(containerCols, q + 0.37);
  const c3 = pick(containerCols, s + 0.61);
  b.add('siding', x - 0.2, 0.08, z + 0.3, 0.32, 0.1, 0.14, c1);
  b.add('siding', x + 0.18, 0.08, z + 0.3, 0.3, 0.1, 0.14, c2);
  b.add('siding', x - 0.04, 0.18, z + 0.3, 0.28, 0.095, 0.13, c3);

  if (!lod) {
    // Container steel end-frames
    for (const [cx, cy] of [
      [-0.36, 0.08],
      [0.33, 0.08],
      [-0.18, 0.18],
    ]) {
      b.box(x + cx, cy, z + 0.3, 0.016, 0.09, 0.12, darkSteel);
    }
    // Workshop loading bay doors + sunshade rain awnings + warm dock lamps
    for (let i = 0; i < 2; i++) {
      const bx = x - 0.22 + i * 0.28;
      b.box(bx, 0.095, z + 0.174, 0.17, 0.15, 0.018, darkSteel);
      b.add('wedge', bx, 0.185, z + 0.2, 0.19, 0.04, 0.06, awnCol);
      b.add('light', bx, 0.172, z + 0.184, 0.09, 0.02, 0.016, 0xffe49e);
    }
    // Cedar pallet crate & safety lamp
    b.add('wood', x + 0.36, 0.055, z + 0.22, 0.08, 0.05, 0.08, 0xc38e5a);
    b.add('lamp', x + 0.34, annexH + 0.045, z + 0.05, 0.032, 0.032, 0.032, 0xffd269);
  }
}

// 7. Boutique Corner Market & Rooftop Terrace (lowCommercial 3:lv1)
export function boutiqueCornerShop(
  b: RecipeBuilder,
  x: number,
  z: number,
  h: number,
  r: number,
  q: number,
  lod: number,
): void {
  const s = hash(x, z, 227);
  const w = 0.72;
  const d = 0.66;
  const wall = pick(s > 0.5 ? brick : plaster, r);
  const awnCol = pick(awnings, q);

  if (lod === 2) {
    b.add('house', x, h * 0.5, z, w, h, d, wall);
    return;
  }

  b.add('paving', x, 0.018, z, 0.95, 0.036, 0.95, 0xc9cbbd);
  b.add('house', x, h * 0.5 + 0.03, z - 0.03, w, h, d, wall);
  b.box(x, h + 0.045, z - 0.03, w + 0.04, 0.034, d + 0.04, white);
  storefrontArcade(b, x, z - 0.03, w + 0.01, d + 0.01, Math.min(0.18, h * 0.55), s, awnCol, lod);

  // Rooftop dining cedar terrace + sunshade canopy + HVAC ductwork
  b.add('wood', x - 0.06, h + 0.07, z - 0.01, w * 0.56, 0.018, d * 0.54, 0xc48e5a);
  b.add('wedge', x - 0.12, h + 0.135, z + 0.04, 0.2, 0.045, 0.18, awnCol);
  roofDuctwork(b, x + 0.16, h + 0.062, z - 0.1, 0.36, 0.36, s, lod);

  if (!lod) {
    hedgeStrip(b, x - 0.26, 0.035, z + 0.4, 0.22, 0.06, pick(hedges, r), lod);
    b.add('bush', x - 0.18, h + 0.095, z - 0.14, 0.07, 0.06, 0.07, 0x4ca350);
    b.add('lamp', x - 0.02, h + 0.095, z + 0.08, 0.03, 0.03, 0.03, 0xffe9a8);
  }
}

// 8. Botanical Pergola & Floral Terrace Park (park 5:lv1)
export function botanicalPark(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  b.add('lawn', x, 0.01, z, 0.993, 0.022, 0.993, 0x7bc64a);
  b.add('paving', x, 0.024, z, 0.15, 0.016, 0.98, 0xe8ddc2);
  b.add('paving', x, 0.024, z, 0.98, 0.016, 0.14, 0xe8ddc2);

  if (tree) {
    for (const dx of [-0.3, 0.3]) {
      for (const dz of [-0.3, 0.3]) {
        tree(b, x + dx, z + dz, 0.36 + q * 0.24, (r + dx + dz * 2 + 3) % 1, lod);
      }
    }
  }

  if (lod === 2) return;

  b.add('paving', x, 0.038, z, 0.36, 0.028, 0.36, 0xebe2cb);
  b.add('wood', x, 0.18, z, 0.32, 0.022, 0.32, 0xb87e4d);

  if (!lod) {
    for (const dx of [-0.12, 0.12]) {
      for (const dz of [-0.12, 0.12]) {
        b.add('wood', x + dx, 0.11, z + dz, 0.024, 0.13, 0.024, 0x9c673d);
      }
    }
    b.add('lamp', x, 0.155, z, 0.042, 0.042, 0.042, 0xffe9a8);
    for (const sgn of [-1, 1]) {
      b.add('bush', x + sgn * 0.2, 0.055, z - sgn * 0.14, 0.1, 0.065, 0.1, pick(hedges, r));
      b.add(
        'shrub',
        x + sgn * 0.14,
        0.052,
        z + sgn * 0.2,
        0.085,
        0.055,
        0.085,
        pick(blooms, q + sgn * 0.25),
      );
    }
  }
}
