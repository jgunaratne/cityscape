import { pick } from '../../shared/util.ts';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';
import {
  white,
  plaster,
  sandStone,
  roofs,
  slate,
  blooms,
  hedges,
  copper,
} from './palette.ts';

const LAWNS = [0x6ec04d, 0x62b447, 0x76c554, 0x5ca944];
const CLAPBOARD = [0xf7f5ee, 0xdbe8f0, 0xdbe8d8, 0xf5e8cf, 0xf2dfd5, 0xe4e2ea];
const DARK_TIMBER = 0x4b3629;
const CEDAR = 0xb88454;
const WALKWAY = 0xe6d9bc;
const POOL = 0x3ec6e8;
const DOOR = 0x6b3f35;
const WARM_LAMP = 0xffe599;

/**
 * Draws one of 8 distinct single-family residential home styles set on a
 * spacious green yard (compact footprint leaving 65-80% open lawn, trees,
 * walkways, fences, gardens, decks, sheds, or pools).
 */
export function yardHome(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null,
  level: number,
): void {
  const s = hash(x, z, 23);
  const t = hash(x, z, 41);
  const v = hash(x, z, 67);
  const variant = Math.floor(hash(x, z, 83) * 8);
  const flip = t > 0.5 ? 1 : -1;
  const lawnCol = pick(LAWNS, r);
  const roofCol = pick(roofs, q);
  const slateCol = pick(slate, v);
  const wallCol = pick(CLAPBOARD, s);
  const hedgeCol = pick(hedges, t);
  const bloomCol = pick(blooms, v);

  // Full spacious green lawn covering the entire lot.
  b.add('lawn', x, 0.009, z, 0.96, 0.018, 0.96, lawnCol);

  const hx = x - flip * (0.14 + (t % 0.07));
  const hz = z - 0.13;
  const lvBoost = 0.01 * (level - 1);

  if (variant === 0) {
    // 1. A-Frame Woodland Cabin with cedar deck & pine grove
    const w = 0.34 + r * 0.06;
    const d = 0.34 + q * 0.06;
    const h = 0.28 + lvBoost;
    b.add('wood', hx, 0.024, hz + d * 0.45, w + 0.06, 0.022, 0.16, CEDAR);
    b.add('gable', hx, h * 0.5 + 0.02, hz, w, h, d, pick(slate, r));
    b.add('wood', hx, 0.11, hz + d * 0.502, w * 0.46, 0.15, 0.015, 0x8f623d);
    if (lod === 2) return;
    if (!lod) {
      b.add('glass', hx, 0.14, hz + d * 0.51, w * 0.32, 0.14, 0.016, 0x2f6c8a);
      b.add('lamp', hx + 0.08, 0.12, hz + d * 0.52, 0.022, 0.022, 0.022, WARM_LAMP);
      // Stone stepping path & backyard campfire ring
      for (let k = 0; k < 3; k++) {
        b.add('paving', hx + k * 0.03 * flip, 0.019, hz + d * 0.65 + k * 0.12, 0.08, 0.01, 0.07, 0xd4cfc2);
      }
      b.add('cylinderFar', x + flip * 0.24, 0.028, z + 0.16, 0.14, 0.03, 0.14, 0x7e858c);
      b.add('lamp', x + flip * 0.24, 0.042, z + 0.16, 0.04, 0.03, 0.04, 0xff9a3c);
    }
  } else if (variant === 1) {
    // 2. Colonial Two-Story with symmetrical dormers, brick chimney & picket fence
    const w = 0.38 + r * 0.06;
    const d = 0.28 + q * 0.05;
    const h = 0.27 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, wallCol);
    b.add('gable', hx, h + 0.09, hz, w + 0.06, 0.15, d + 0.06, slateCol);
    if (lod === 2) return;
    if (!lod) {
      b.box(hx, h + 0.012, hz, w + 0.05, 0.018, d + 0.05, white);
      for (const sgn of [-1, 1]) {
        b.box(hx + sgn * w * 0.25, h + 0.055, hz + d * 0.25, 0.075, 0.07, 0.08, wallCol);
        b.add('gable', hx + sgn * w * 0.25, h + 0.105, hz + d * 0.25, 0.09, 0.045, 0.09, slateCol, Math.PI / 2);
      }
      b.box(hx + flip * (w * 0.5 + 0.015), h * 0.65, hz, 0.05, h * 1.18, 0.07, 0xb85944);
      b.box(hx, 0.075, hz + d * 0.508, 0.06, 0.11, 0.016, 0x254b6e);
      b.box(hx, 0.024, hz + d * 0.56, 0.14, 0.026, 0.08, 0xe5dfd2);
      b.add('paving', hx, 0.019, (hz + d * 0.6 + z + 0.46) * 0.5, 0.085, 0.012, Math.max(0.14, z + 0.46 - (hz + d * 0.6)), WALKWAY);
      // Crisp white picket fence
      b.box(x, 0.04, z - 0.45, 0.9, 0.046, 0.02, white);
      b.box(x + flip * 0.45, 0.04, z, 0.02, 0.046, 0.88, white);
      b.box(x + flip * 0.2, 0.04, z + 0.45, 0.44, 0.046, 0.02, white);
    }
  } else if (variant === 2) {
    // 3. Mid-Century Modern Ranch with shed roof, carport & turquoise pool
    const w = 0.42 + r * 0.06;
    const d = 0.26 + q * 0.05;
    const h = 0.18 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, pick(sandStone, r));
    b.add('wedge', hx, h + 0.045, hz, w + 0.08, 0.075, d + 0.08, slateCol);
    if (lod === 2) return;
    if (!lod) {
      b.add('wood', hx - flip * w * 0.25, h * 0.5 + 0.01, hz + d * 0.505, w * 0.4, h * 0.85, 0.014, CEDAR);
      b.add('glass', hx + flip * w * 0.18, h * 0.52, hz + d * 0.505, w * 0.42, h * 0.72, 0.014, 0x3b8eb5);
      // Spacious backyard patio & swimming pool
      const px = x + flip * 0.2;
      const pz = z + 0.12;
      b.add('paving', px, 0.019, pz, 0.36, 0.012, 0.46, 0xe8e4da);
      b.box(px, 0.025, pz, 0.25, 0.01, 0.35, POOL);
      b.box(px - flip * 0.14, 0.032, pz - 0.05, 0.045, 0.016, 0.11, 0xff7b54);
      b.add('shrub', x - flip * 0.36, 0.05, z + 0.3, 0.14, 0.08, 0.14, hedgeCol);
    }
  } else if (variant === 3) {
    // 4. Victorian Turret Cottage with conical corner tower & flower garden
    const w = 0.32 + r * 0.06;
    const d = 0.3 + q * 0.05;
    const h = 0.25 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, wallCol);
    b.add('gable', hx, h + 0.09, hz, w + 0.06, 0.16, d + 0.06, roofCol);
    const tx = hx + flip * (w * 0.46);
    const tz = hz + d * 0.34;
    b.add('cylinder', tx, h * 0.58 + 0.01, tz, 0.17, h * 1.16, 0.17, wallCol);
    b.add('cone', tx, h * 1.16 + 0.11, tz, 0.21, 0.2, 0.21, pick(copper, q));
    if (lod === 2) return;
    if (!lod) {
      b.box(hx, 0.024, hz + d * 0.56, w * 0.85, 0.026, 0.1, 0xddd4c2);
      b.box(hx, 0.075, hz + d * 0.508, 0.058, 0.11, 0.016, DOOR);
      b.add('lamp', hx - flip * 0.06, 0.115, hz + d * 0.52, 0.022, 0.022, 0.022, WARM_LAMP);
      // Curved-look flower parterres in the big side yard
      const gx = x + flip * 0.24;
      b.add('shrub', gx, 0.048, z + 0.16, 0.18, 0.07, 0.12, bloomCol);
      b.add('shrub', gx - flip * 0.06, 0.048, z + 0.32, 0.16, 0.07, 0.11, pick(blooms, r));
      b.add('paving', hx, 0.019, (hz + d * 0.62 + z + 0.46) * 0.5, 0.08, 0.012, Math.max(0.12, z + 0.46 - (hz + d * 0.62)), WALKWAY);
    }
  } else if (variant === 4) {
    // 5. Tudor Half-Timber Storybook Home with cross-gable & manicured hedges
    const w = 0.36 + r * 0.06;
    const d = 0.3 + q * 0.05;
    const h = 0.24 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, pick(plaster, r));
    b.add('gable', hx, h + 0.105, hz, w + 0.06, 0.19, d + 0.06, 0x4b3f39);
    if (lod === 2) return;
    if (!lod) {
      // Dark half-timber framing bands
      b.box(hx, h * 0.52, hz, w + 0.014, 0.02, d + 0.014, DARK_TIMBER);
      b.box(hx, h + 0.008, hz, w + 0.02, 0.022, d + 0.02, DARK_TIMBER);
      // Projecting front cross-gable entry vestibule
      b.box(hx + flip * 0.06, 0.1, hz + d * 0.52, 0.13, 0.17, 0.1, pick(sandStone, q));
      b.add('gable', hx + flip * 0.06, 0.23, hz + d * 0.52, 0.15, 0.08, 0.12, 0x4b3f39, Math.PI / 2);
      b.box(hx - flip * w * 0.32, h + 0.14, hz - d * 0.14, 0.055, 0.2, 0.055, 0xa8644c);
      // Manicured garden hedges enclosing the lawn
      b.box(x + flip * 0.42, 0.055, z, 0.07, 0.085, 0.82, hedgeCol);
      b.box(x, 0.055, z - 0.43, 0.84, 0.085, 0.07, hedgeCol);
      b.add('paving', hx + flip * 0.06, 0.019, (hz + d * 0.58 + z + 0.46) * 0.5, 0.085, 0.012, Math.max(0.12, z + 0.46 - (hz + d * 0.58)), 0xc9c2b4);
    }
  } else if (variant === 5) {
    // 6. Cape Cod Cottage with detached backyard garden shed & raised garden beds
    const w = 0.34 + r * 0.06;
    const d = 0.26 + q * 0.05;
    const h = 0.2 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, wallCol);
    b.add('gable', hx, h + 0.09, hz, w + 0.06, 0.16, d + 0.06, roofCol);
    // Detached little timber garden shed in the opposite corner of the big yard
    const sx = x + flip * 0.28;
    const sz = z - 0.28;
    b.add('wood', sx, 0.075, sz, 0.15, 0.13, 0.14, CEDAR);
    b.add('gable', sx, 0.175, sz, 0.17, 0.07, 0.16, roofCol);
    if (lod === 2) return;
    if (!lod) {
      b.box(hx, 0.07, hz + d * 0.508, 0.055, 0.105, 0.016, DOOR);
      b.add('paving', hx, 0.019, (hz + d * 0.54 + z + 0.46) * 0.5, 0.08, 0.012, Math.max(0.14, z + 0.46 - (hz + d * 0.54)), WALKWAY);
      // Raised vegetable / flower garden beds in the sunlit open yard
      for (const gz of [0.1, 0.28]) {
        b.add('wood', x + flip * 0.22, 0.028, z + gz, 0.22, 0.032, 0.1, 0x8f623d);
        b.add('shrub', x + flip * 0.22, 0.052, z + gz, 0.18, 0.042, 0.075, gz > 0.2 ? bloomCol : 0x4ca64a);
      }
    }
  } else if (variant === 6) {
    // 7. Prairie Hip-Roof Bungalow with cedar backyard pergola & deck
    const w = 0.38 + r * 0.06;
    const d = 0.3 + q * 0.05;
    const h = 0.21 + lvBoost;
    b.add('house', hx, h * 0.5 + 0.01, hz, w, h, d, pick(sandStone, q));
    b.add('roof', hx, h + 0.075, hz, w + 0.12, 0.13, d + 0.12, roofCol);
    if (lod === 2) return;
    if (!lod) {
      b.box(hx, h + 0.008, hz, w + 0.09, 0.022, d + 0.09, DARK_TIMBER);
      // Side cedar patio deck + timber pergola
      const dx = x + flip * 0.23;
      const dz = z + 0.1;
      b.add('wood', dx, 0.022, dz, 0.28, 0.018, 0.28, CEDAR);
      for (const px of [-0.11, 0.11]) {
        for (const pz of [-0.11, 0.11]) {
          b.box(dx + px, 0.085, dz + pz, 0.02, 0.12, 0.02, DARK_TIMBER);
        }
      }
      b.add('wood', dx, 0.148, dz, 0.26, 0.014, 0.26, CEDAR);
      b.add('lamp', dx, 0.135, dz, 0.028, 0.028, 0.028, WARM_LAMP);
      b.add('paving', hx, 0.019, (hz + d * 0.54 + z + 0.46) * 0.5, 0.085, 0.012, Math.max(0.14, z + 0.46 - (hz + d * 0.54)), WALKWAY);
    }
  } else {
    // 8. Scandinavian Minimalist Gable Home with sun terrace & wildflower border
    const w = 0.32 + r * 0.06;
    const d = 0.32 + q * 0.05;
    const h = 0.23 + lvBoost;
    b.add('wood', hx, h * 0.5 + 0.01, hz, w, h, d, r > 0.5 ? 0xeae5d9 : 0xd2b48c);
    b.add('gable', hx, h + 0.095, hz, w + 0.04, 0.17, d + 0.04, 0x323d4a);
    if (lod === 2) return;
    if (!lod) {
      b.add('glass', hx, h * 0.52, hz + d * 0.506, w * 0.55, h * 0.65, 0.015, 0x3b8eb5);
      b.add('wood', hx + flip * (w * 0.5 + 0.11), 0.022, hz + 0.04, 0.2, 0.018, 0.26, 0xd8be96);
      b.add('lamp', hx + flip * 0.09, 0.12, hz + d * 0.52, 0.022, 0.022, 0.022, WARM_LAMP);
      // Wildflower border along the front lawn
      b.add('shrub', x + flip * 0.22, 0.046, z + 0.36, 0.26, 0.065, 0.1, bloomCol);
      b.add('shrub', x - flip * 0.24, 0.046, z + 0.36, 0.18, 0.06, 0.09, pick(blooms, s));
    }
  }

  // Lush yard trees placed cleanly in the open green space around the home.
  if (tree) {
    tree(b, x + flip * 0.3, z - 0.29, 0.36 + 0.18 * q, r, lod);
    if (!lod) {
      if (r > 0.28) tree(b, x - flip * 0.34, z + 0.3, 0.28 + 0.15 * v, q, 0);
      if (q > 0.62) tree(b, x + flip * 0.33, z + 0.31, 0.24 + 0.12 * s, v, 0);
    }
  }
}
