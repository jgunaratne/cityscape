import {
  white,
  trim,
  red,
  plaster,
  sandStone,
  brick,
  windows,
  tealGlass,
  roofs,
  slate,
  copper,
  awnings,
  blooms,
  hedges,
} from './palette.ts';
import { pick } from '../../shared/util.ts';
import { hash } from '../../shared/world.ts';
import { towerHeight } from './towerHeight.ts';
import {
  blockStyle,
  botanicalPark,
  boutiqueCornerShop,
  curvedResort,
  historicClockMidrise,
  mediterraneanVilla,
  pairedTownhouse,
  terracedGlassOffice,
  workshopWarehouse,
} from './styles.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

function roofGarden(
  b: RecipeBuilder,
  x: number,
  y: number,
  z: number,
  w: number,
  d: number,
  seed: number,
  lod: number,
): void {
  b.add('lawn', x, y + 0.012, z, w * 0.78, 0.02, d * 0.78, 0x69b84a);
  if (lod) return;
  const g1 = pick(hedges, seed);
  b.add('shrub', x - w * 0.2, y + 0.055, z + d * 0.18, 0.09, 0.08, 0.09, g1);
  b.add('shrub', x + w * 0.22, y + 0.05, z - d * 0.16, 0.08, 0.07, 0.08, 0x85be3e);
  if (seed > 0.45) {
    // Timber pergola frame + warm patio bollard
    for (const dx of [-1, 1]) {
      for (const dz of [-1, 1]) {
        b.box(x + dx * w * 0.18, y + 0.06, z + dz * d * 0.16, 0.02, 0.1, 0.02, 0x9c6e46);
      }
    }
    b.box(x, y + 0.112, z, w * 0.42, 0.014, d * 0.38, 0xc79564);
    b.add('lamp', x + w * 0.24, y + 0.045, z + d * 0.22, 0.036, 0.036, 0.036, 0xffe6a3);
  }
}

function streetFront(
  b: RecipeBuilder,
  x: number,
  z: number,
  w: number,
  d: number,
  s: number,
  awnColor: number,
  lampColor: number,
): void {
  // Storefront base frame, projecting awnings, lit fascia sign, and sidewalk bollard
  b.box(x, 0.11, z, w + 0.055, 0.16, d + 0.055, 0x344656);
  b.box(x, 0.205, z, w + 0.085, 0.032, d + 0.085, trim);
  b.add('wedge', x, 0.165, z + d / 2 + 0.055, w * 0.56, 0.065, 0.09, awnColor);
  b.add('light', x, 0.23, z + d / 2 + 0.042, w * 0.34, 0.034, 0.024, lampColor);
  if (s > 0.42) {
    b.add('wedge', x + w / 2 + 0.05, 0.165, z, 0.09, 0.065, d * 0.48, awnColor, Math.PI / 2);
  }
  b.box(x - w * 0.36, 0.055, z + d / 2 + 0.09, 0.02, 0.07, 0.02, 0x3e4b59);
  b.add('lamp', x - w * 0.36, 0.1, z + d / 2 + 0.09, 0.038, 0.038, 0.038, 0xffe9a8);
}

export function cottage(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
  level = 1,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew) {
    mediterraneanVilla(b, x, z, r, q, lod, tree, 1);
    return;
  }

  const s = hash(x, z, 7);
  const t = hash(x, z, 11);
  const style = Math.floor(hash(x, z, 19) * 4);
  const flip = t > 0.5 ? 1 : -1;
  const wall = pick(style === 2 ? sandStone : plaster, r);
  const roofCol = pick(roofs, q);

  // ~45% of single-family homes sit on a smaller footprint with a generous lawn/yard.
  if (s < 0.45) {
    const hw = 0.3 + r * 0.09;
    const hd = 0.28 + q * 0.09;
    const hh = (q > 0.7 ? 0.26 : 0.2) + 0.012 * (level - 1);
    const hx = x - flip * (0.14 + (t % 0.08));
    const hz = z - 0.12;
    b.add('lawn', x, 0.009, z, 0.96, 0.018, 0.96, r > 0.5 ? 0x6ec04d : 0x63b347);
    b.add('house', hx, hh / 2 + 0.01, hz, hw, hh, hd, wall);
    b.add(
      style === 2 ? 'roof' : 'gable',
      hx,
      hh + 0.09,
      hz,
      hw + 0.07,
      0.16,
      hd + 0.07,
      roofCol,
    );
    if (lod === 2) return;
    if (!lod) {
      // Eave trim, front door, porch step, and warm porch light
      b.box(hx, hh + 0.012, hz, hw + 0.055, 0.02, hd + 0.055, white);
      b.box(hx, 0.075, hz + hd / 2 + 0.008, 0.062, 0.11, 0.018, 0x6b3f35);
      b.box(hx, 0.024, hz + hd / 2 + 0.055, 0.14, 0.028, 0.09, 0xdcd2be);
      b.add('lamp', hx + 0.055, 0.115, hz + hd / 2 + 0.02, 0.022, 0.022, 0.022, 0xffe599);
      if (style === 0 || style === 2) {
        b.box(hx - flip * hw * 0.26, hh + 0.13, hz - hd * 0.18, 0.048, 0.16, 0.048, 0xc88a70);
      }
      // Long garden walkway across the spacious front yard
      const walkStart = hz + hd / 2 + 0.09;
      const walkLen = Math.max(0.14, z + 0.46 - walkStart);
      b.add('paving', hx, 0.019, walkStart + walkLen * 0.5, 0.09, 0.012, walkLen, 0xe8d9b8);
      // Low white picket / timber fence framing the open yard
      const fenceCol = t > 0.35 ? 0xf2eee3 : 0xb3875a;
      b.box(x, 0.042, z - 0.45, 0.9, 0.048, 0.022, fenceCol);
      b.box(x + flip * 0.45, 0.042, z, 0.022, 0.048, 0.88, fenceCol);
      b.box(x + flip * 0.2, 0.042, z + 0.45, 0.46, 0.048, 0.022, fenceCol);
      // Side/backyard feature: sparkling pool, wooden patio deck, or flower garden
      const yx = x + flip * 0.22;
      const yz = z + 0.08;
      if (level >= 3 && q > 0.58) {
        b.add('paving', yx, 0.02, yz, 0.32, 0.012, 0.42, 0xe6e1d3);
        b.box(yx, 0.026, yz, 0.22, 0.01, 0.32, 0x3ec6e8);
      } else if (q > 0.32) {
        b.add('wood', yx, 0.022, yz + 0.04, 0.28, 0.018, 0.24, 0xc48f5c);
        b.add('shrub', yx + flip * 0.06, 0.055, yz - 0.22, 0.14, 0.08, 0.12, pick(blooms, r));
      } else {
        b.add('shrub', yx, 0.05, yz + 0.12, 0.18, 0.07, 0.12, pick(blooms, q));
        b.add('shrub', yx - flip * 0.06, 0.05, yz - 0.06, 0.14, 0.07, 0.14, pick(blooms, r));
      }
    }
    if (tree) {
      tree(b, x + flip * 0.28, z - 0.27, 0.34 + 0.18 * q, r, lod);
      if (!lod && r > 0.35) tree(b, x - flip * 0.31, z + 0.28, 0.26 + 0.14 * q, q, 0);
    }
    return;
  }

  const w = 0.46 + r * 0.14;
  const d = 0.44 + q * 0.14;
  const h = (q > 0.72 ? 0.32 : 0.24) + 0.014 * (level - 1);
  if (!lod && level >= 3) b.box(x - 0.22, 0.045, z - 0.38, 0.34, 0.09, 0.065, 0x458954);
  if (!lod && level >= 4) b.box(x + 0.19, 0.039, z + 0.36, 0.22, 0.052, 0.12, 0xc48b58);

  if (lod === 2) {
    b.add('house', x, h / 2, z, w, h, d, wall);
    b.add(style === 2 ? 'roof' : 'gable', x, h + 0.1, z, w + 0.08, 0.2, d + 0.08, roofCol);
    return;
  }

  if (style === 0) {
    // Gable Craftsman bungalow with cross-gable porch & stone chimney
    b.add('house', x, h / 2, z, w, h, d, wall);
    b.add('gable', x, h + 0.11, z, w + 0.09, 0.22, d + 0.09, roofCol);
    if (!lod) {
      b.box(x, h + 0.005, z, w + 0.07, 0.026, d + 0.08, white);
      // Front covered porch
      const pz = z + d / 2 + 0.085;
      b.box(x, 0.024, pz, w * 0.72, 0.048, 0.17, 0xd8cdb8);
      b.add('gable', x, 0.205, pz, w * 0.54, 0.095, 0.19, roofCol, Math.PI / 2);
      for (const px of [-1, 1]) {
        b.box(x + px * w * 0.24, 0.105, pz + 0.06, 0.022, 0.125, 0.022, white);
      }
      b.box(x, 0.09, z + d / 2 + 0.008, 0.08, 0.14, 0.02, 0x6b3f35);
      b.add('lamp', x + 0.07, 0.135, z + d / 2 + 0.022, 0.028, 0.028, 0.028, 0xffe599);
      b.box(x + flip * w * 0.28, h + 0.15, z - d * 0.2, 0.062, 0.22, 0.062, 0xc88a70);
    }
  } else if (style === 1) {
    // L-shaped suburban home with attached side wing/garage & porch
    b.add('house', x - flip * 0.06, h / 2, z - 0.04, w, h, d * 0.84, wall);
    b.add('gable', x - flip * 0.06, h + 0.1, z - 0.04, w + 0.08, 0.2, d * 0.84 + 0.08, roofCol);
    const wx = x + flip * 0.18;
    const wz = z + 0.11;
    b.add('house', wx, 0.105, wz, 0.24, 0.21, 0.3, s > 0.5 ? white : wall);
    b.add('gable', wx, 0.255, wz, 0.32, 0.095, 0.27, roofCol, Math.PI / 2);
    if (!lod) {
      b.box(wx, 0.085, wz + 0.155, 0.16, 0.13, 0.015, 0xdfe4e8);
      b.box(x - flip * 0.08, 0.02, z + d * 0.42 + 0.055, 0.22, 0.04, 0.12, 0xd8cdb8);
      b.add('wedge', x - flip * 0.08, 0.17, z + d * 0.42 + 0.055, 0.24, 0.055, 0.13, roofCol);
      b.box(x - flip * 0.08, 0.085, z + d * 0.38, 0.075, 0.13, 0.02, 0x704340);
      b.add('lamp', x - flip * 0.02, 0.13, z + d * 0.4 + 0.02, 0.026, 0.026, 0.026, 0xffe599);
    }
  } else if (style === 2) {
    // Storybook cottage with steep hip/gable roof + front dormer + flower box
    b.add('house', x, h / 2, z, w, h, d, wall);
    b.add('roof', x, h + 0.115, z, w + 0.1, 0.24, d + 0.1, roofCol);
    if (!lod) {
      b.box(x, h, z, w + 0.08, 0.032, d + 0.08, white);
      // Front roof dormer
      b.box(x - flip * 0.07, h + 0.07, z + d * 0.22, 0.14, 0.11, 0.14, wall);
      b.add(
        'gable',
        x - flip * 0.07,
        h + 0.15,
        z + d * 0.22,
        0.16,
        0.07,
        0.16,
        roofCol,
        Math.PI / 2,
      );
      b.box(x + flip * 0.12, 0.085, z + d / 2 + 0.01, 0.078, 0.13, 0.02, 0x6b3f35);
      b.box(x - flip * 0.1, 0.08, z + d / 2 + 0.022, 0.14, 0.035, 0.035, 0x5c3e31);
      b.add('shrub', x - flip * 0.1, 0.105, z + d / 2 + 0.022, 0.11, 0.04, 0.04, pick(blooms, s));
      b.box(x + flip * 0.1, h + 0.17, z - 0.1, 0.058, 0.2, 0.058, 0xf0dbc6);
    }
  } else {
    // Modernist split-level with shed/wedge roof & terrace deck
    b.add('house', x - flip * 0.06, 0.14, z, w * 0.88, 0.28, d * 0.92, wall);
    b.add('wedge', x - flip * 0.06, 0.325, z, w * 0.94, 0.09, d * 0.98, pick(slate, q));
    b.add('house', x + flip * 0.14, 0.105, z + 0.05, 0.25, 0.21, d * 0.74, pick(sandStone, q));
    if (!lod) {
      b.box(x + flip * 0.14, 0.22, z + 0.05, 0.28, 0.025, d * 0.78, white);
      b.box(x - flip * 0.04, 0.018, z + d / 2 + 0.07, 0.26, 0.036, 0.14, 0xb88656);
      b.add('lamp', x + 0.02, 0.13, z + d / 2 + 0.02, 0.026, 0.026, 0.026, 0xffe9a8);
    }
  }

  if (lod) {
    if (tree) tree(b, x + flip * 0.34, z - 0.3, 0.32 + 0.16 * q, r, 1);
    return;
  }

  // Garden walkway + trimmed hedges + yard trees
  b.box(x, 0.01, z + 0.37, 0.11, 0.02, 0.24, 0xe9d8b4);
  const hedgeCol = pick(hedges, s);
  b.box(x - 0.27, 0.045, z + 0.42, 0.28, 0.075, 0.075, hedgeCol);
  b.box(x + 0.27, 0.045, z + 0.42, 0.28, 0.075, 0.075, hedgeCol);
  if (s > 0.35) b.box(x - flip * 0.41, 0.045, z, 0.075, 0.075, 0.62, hedgeCol);
  b.add('shrub', x - flip * 0.28, 0.06, z + 0.32, 0.1, 0.08, 0.1, pick(blooms, r));
  if (tree) {
    tree(b, x + flip * 0.35, z - 0.31, 0.32 + 0.18 * q, r, 0);
    if (q > 0.3) tree(b, x - flip * 0.35, z + 0.26, 0.22 + 0.15 * r, q, 0);
  }
}

function lowCommercial(
  b: RecipeBuilder,
  x: number,
  z: number,
  h: number,
  r: number,
  q: number,
  s: number,
  lod: number,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew) {
    if (bs.lotHash < 0.68) boutiqueCornerShop(b, x, z, h, r, q, lod);
    else curvedResort(b, x, z, Math.max(0.32, h), r, q, lod, null);
    return;
  }

  const style = Math.floor(hash(x, z, 23) * 3);
  const awn = pick(awnings, s);
  const body = pick(sandStone, r);
  const glassCol = pick(tealGlass, q);

  if (lod === 2) {
    b.add(style === 2 ? 'roundGlass' : 'house', x, h / 2, z, 0.72, h, 0.7, body);
    return;
  }

  b.box(x, 0.018, z, 0.96, 0.036, 0.96, 0xc9cbbd);

  if (style === 0) {
    // Corner bistro / shopfront with warm brick + awning + roof skylight
    const w = 0.74,
      d = 0.68;
    b.add('house', x, h / 2 + 0.03, z - 0.03, w, h, d, pick(brick, r));
    b.box(x, h + 0.048, z - 0.03, w + 0.06, 0.042, d + 0.06, trim);
    if (!lod) {
      streetFront(b, x, z - 0.03, w, d, s, awn, 0xffe49e);
      b.add('light', x + 0.12, h + 0.08, z - 0.03, 0.24, 0.035, 0.22, 0xe2f6ff);
      b.box(x - 0.18, h + 0.09, z - 0.12, 0.14, 0.055, 0.14, white);
    }
  } else if (style === 1) {
    // Twin narrow row shops with contrasting facades & staggered parapets
    const h2 = h * (0.85 + 0.35 * s);
    b.add('house', x - 0.2, h / 2 + 0.03, z - 0.02, 0.36, h, 0.68, body);
    b.add('house', x + 0.2, h2 / 2 + 0.03, z - 0.02, 0.36, h2, 0.68, pick(plaster, q));
    b.box(x - 0.2, h + 0.045, z - 0.02, 0.39, 0.035, 0.72, pick(slate, r));
    b.box(x + 0.2, h2 + 0.045, z - 0.02, 0.39, 0.035, 0.72, pick(roofs, s));
    if (!lod) {
      b.add('wedge', x - 0.2, 0.16, z + 0.37, 0.28, 0.06, 0.09, awn);
      b.add('wedge', x + 0.2, 0.16, z + 0.37, 0.28, 0.06, 0.09, pick(awnings, q));
      b.add('light', x - 0.2, 0.22, z + 0.34, 0.2, 0.03, 0.02, 0xffd782);
      b.add('light', x + 0.2, 0.22, z + 0.34, 0.2, 0.03, 0.02, 0xd8f6ff);
    }
  } else {
    // Glass pavilion cafe with overhanging copper canopy
    const rad = 0.68;
    b.add('roundGlass', x, h / 2 + 0.03, z, rad, h, rad, glassCol);
    b.add('cylinder', x, h + 0.055, z, rad + 0.16, 0.042, rad + 0.16, pick(copper, s));
    if (!lod) {
      b.add('dome', x, h + 0.12, z, rad * 0.56, 0.12, rad * 0.56, 0xc9ecf5);
      b.add('lamp', x + 0.26, 0.08, z + 0.34, 0.038, 0.038, 0.038, 0xffe9a8);
      b.add('lamp', x - 0.26, 0.08, z + 0.34, 0.038, 0.038, 0.038, 0xffe9a8);
    }
  }
}

function midRiseBlock(
  b: RecipeBuilder,
  x: number,
  z: number,
  office: boolean,
  h: number,
  r: number,
  q: number,
  s: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew) {
    if (!office) {
      if (bs.lotHash < 0.34) pairedTownhouse(b, x, z, r, q, lod, tree, 2);
      else if (bs.lotHash < 0.6) mediterraneanVilla(b, x, z, r, q, lod, tree, 2);
      else if (bs.lotHash < 0.85) curvedResort(b, x, z, h * 0.9, r, q, lod, tree);
      else historicClockMidrise(b, x, z, false, h, r, q, lod, tree);
    } else if (bs.lotHash < 0.44) {
      historicClockMidrise(b, x, z, true, h, r, q, lod, tree);
    } else if (bs.lotHash < 0.78) {
      terracedGlassOffice(b, x, z, 2, h, r, q, lod);
    } else {
      curvedResort(b, x, z, h * 0.95, r, q, lod, tree);
    }
    return;
  }

  const style = Math.floor(hash(x, z, 29) * (office ? 3 : 4));
  const w = 0.62 + r * 0.2;
  const d = 0.6 + q * 0.18;

  if (lod === 2) {
    b.add(
      office && style === 2 ? 'roundGlass' : office && style === 1 ? 'glass' : 'house',
      x,
      h / 2,
      z,
      w,
      h,
      d,
      office ? pick(tealGlass, r) : pick(sandStone, q),
    );
    return;
  }

  b.box(x, 0.02, z, 0.97, 0.04, 0.97, 0xc6c8b8);

  if (!office) {
    // Mid-rise residential (k=2 lv=2, or k=10 lv=2)
    if (style === 0) {
      // Three colorful narrow brownstones/townhomes side-by-side
      const cols = [pick(brick, r), pick(sandStone, q), pick(slate, s)];
      for (let i = -1; i <= 1; i++) {
        const bx = x + i * 0.26;
        const bh = h * (0.9 + ((i + 2) % 2) * 0.14);
        b.add('house', bx, bh / 2 + 0.04, z - 0.02, 0.24, bh, d, cols[i + 1]);
        b.box(bx, bh + 0.055, z - 0.02, 0.265, 0.034, d + 0.05, trim);
        if (!lod) {
          b.box(bx, 0.04, z + d / 2 + 0.03, 0.11, 0.045, 0.08, 0xd8cdb8);
          b.add('wedge', bx, 0.15, z + d / 2 + 0.03, 0.13, 0.04, 0.07, pick(roofs, s + i * 0.3));
          b.box(bx, bh + 0.08, z - 0.02, 0.14, 0.04, 0.14, 0x768592);
        }
      }
      if (!lod) b.box(x, 0.045, z + 0.43, 0.78, 0.065, 0.065, pick(hedges, r));
    } else if (style === 1) {
      // U-shaped courtyard apartment with projecting balconies & pitched gable wings
      const wall = pick(plaster, q);
      const rc = pick(roofs, r);
      b.add('house', x, h / 2 + 0.04, z - d * 0.24, w, h, d * 0.48, wall);
      b.add('house', x - w * 0.32, h / 2 + 0.04, z + d * 0.12, w * 0.36, h, d * 0.48, wall);
      b.add('house', x + w * 0.32, h / 2 + 0.04, z + d * 0.12, w * 0.36, h, d * 0.48, wall);
      b.add('gable', x, h + 0.11, z - d * 0.24, w + 0.06, 0.14, d * 0.54, rc);
      if (!lod) {
        for (const side of [-1, 1]) {
          for (let y = 0.26; y < h - 0.05; y += 0.22) {
            b.box(x + side * (w / 2 + 0.02), y, z - 0.02, 0.05, 0.024, d * 0.48, white);
          }
        }
        if (tree) tree(b, x, z + d * 0.24, 0.28, s, 0);
      }
    } else if (style === 2) {
      // Curved-bay corner apartment + copper dome + cornice bands
      const wall = pick(brick, r);
      b.add('house', x - 0.08, h / 2 + 0.04, z - 0.04, w * 0.82, h, d * 0.86, wall);
      b.add('roundHouse', x + w * 0.28, h / 2 + 0.04, z + d * 0.24, 0.34, h + 0.08, 0.34, wall);
      b.add('dome', x + w * 0.28, h + 0.19, z + d * 0.24, 0.36, 0.16, 0.36, pick(copper, s));
      b.box(x - 0.08, h + 0.055, z - 0.04, w * 0.86, 0.036, d * 0.9, trim);
      if (!lod) {
        for (let y = 0.24; y < h; y += 0.22) {
          b.box(x - 0.08, y, z - 0.04, w * 0.85, 0.022, d * 0.89, white);
        }
        b.add('wedge', x - 0.08, 0.16, z + d * 0.43, 0.24, 0.05, 0.08, pick(awnings, q));
      }
    } else {
      // Modernist stepped loft with balcony bands & roof garden
      const wall = pick(sandStone, r);
      b.add('house', x - 0.07, h / 2 + 0.04, z, w * 0.86, h, d * 0.88, wall);
      b.add(
        'glass',
        x + w * 0.26,
        h * 0.68 + 0.04,
        z + 0.05,
        w * 0.38,
        h * 0.52,
        d * 0.55,
        0x3b86a8,
      );
      b.box(x - 0.07, h + 0.052, z, w * 0.9, 0.032, d * 0.92, pick(slate, s));
      roofGarden(b, x - 0.07, h + 0.068, z, w * 0.78, d * 0.8, s, lod);
      if (!lod) {
        for (let y = 0.22; y < h - 0.05; y += 0.2) {
          b.box(x - 0.07, y, z + d * 0.46, w * 0.65, 0.024, 0.06, white);
        }
      }
    }
  } else {
    // Mid-rise commercial (k=3 or 11, lv=2)
    if (style === 0) {
      // Main-Street Arcade with vertical pilasters, cornices & storefront awnings
      const wall = pick(sandStone, q);
      b.add('house', x, h / 2 + 0.04, z, w, h, d, wall);
      b.box(x, h + 0.06, z, w + 0.07, 0.048, d + 0.07, pick(slate, r));
      if (!lod) {
        streetFront(b, x, z, w, d, s, pick(awnings, s), 0xffe49e);
        for (const dx of [-1, 0, 1]) {
          b.box(x + dx * w * 0.36, h / 2 + 0.08, z + d / 2 + 0.014, 0.034, h * 0.72, 0.028, white);
        }
        b.add('gable', x, h + 0.13, z, w * 0.68, 0.11, d * 0.66, pick(copper, q));
      }
    } else if (style === 1) {
      // Glass & Copper Loft with sloped wedge skylight & terrace
      const gl = pick(tealGlass, r);
      b.add('house', x, 0.15, z, w + 0.04, 0.22, d + 0.04, pick(slate, s));
      b.add('glass', x - 0.05, h * 0.55 + 0.12, z, w * 0.86, h * 0.85, d * 0.86, gl);
      b.add(
        'wedge',
        x - 0.05,
        h + 0.12,
        z,
        w * 0.86,
        0.18,
        d * 0.86,
        pick(copper, q),
        s > 0.5 ? Math.PI / 2 : 0,
      );
      if (!lod) streetFront(b, x, z, w + 0.04, d + 0.04, s, pick(awnings, r), 0xd8f6ff);
    } else {
      // Rounded Art-Moderne Emporium
      const gl = pick(tealGlass, q);
      b.add('roundGlass', x + 0.07, h / 2 + 0.04, z + 0.06, w * 0.72, h, d * 0.72, gl);
      b.add(
        'house',
        x - 0.12,
        h * 0.42 + 0.04,
        z - 0.08,
        w * 0.56,
        h * 0.84,
        d * 0.68,
        pick(sandStone, r),
      );
      b.add('cylinder', x + 0.07, h + 0.06, z + 0.06, w * 0.76, 0.04, d * 0.76, white);
      if (!lod) {
        roofGarden(b, x - 0.12, h * 0.84 + 0.05, z - 0.08, w * 0.5, d * 0.6, s, lod);
        streetFront(b, x, z, w * 0.86, d * 0.86, s, pick(awnings, q), 0xffdfa0);
      }
    }
  }
  if (!lod && r > 0.45 && tree) tree(b, x - 0.4, z + 0.4, 0.28, q, 0);
}

function residentialTower(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  h: number,
  r: number,
  q: number,
  s: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew && bs.lotHash < 0.65) {
    curvedResort(b, x, z, h * 0.92, r, q, lod, tree);
    return;
  }

  const style = Math.floor(hash(x, z, 37) * 3);
  const w = 0.58 + r * 0.22;
  const d = 0.58 + q * 0.2;
  const wall = pick(style === 1 ? sandStone : plaster, q);
  const acc = pick(slate, r);

  if (lod === 2) {
    b.add(style === 0 ? 'roundHouse' : 'house', x, h / 2, z, w, h, d, wall);
    return;
  }

  b.box(x, 0.022, z, 0.98, 0.044, 0.98, 0xc4c6b5);
  b.box(x, 0.13, z, w + 0.06, 0.18, d + 0.06, acc);

  if (style === 0) {
    // Curved-Bay Balcony Residential Tower
    b.add('house', x - 0.05, h / 2 + 0.04, z - 0.04, w * 0.82, h, d * 0.82, wall);
    b.add('roundHouse', x + w * 0.22, h / 2 + 0.04, z + d * 0.2, 0.42, h + 0.12, 0.42, wall);
    b.add('cylinder', x + w * 0.22, h + 0.18, z + d * 0.2, 0.46, 0.04, 0.46, white);
    b.add('dome', x + w * 0.22, h + 0.27, z + d * 0.2, 0.36, 0.15, 0.36, pick(copper, s));
    if (!lod) {
      const step = 0.34;
      for (let y = 0.36; y < h - 0.05; y += step) {
        b.box(x - 0.05, y, z - d * 0.44, w * 0.56, 0.026, 0.065, white);
        b.box(x - w * 0.44, y, z - 0.04, 0.065, 0.026, d * 0.56, white);
      }
      roofGarden(b, x - 0.05, h + 0.05, z - 0.04, w * 0.72, d * 0.72, s, lod);
    }
  } else if (style === 1) {
    // Stepped Terrace Condo with lush terrace gardens & warm facade ribs
    const h1 = h * 0.68;
    b.add('house', x, h1 / 2 + 0.04, z, w, h1, d, wall);
    b.add('house', x - 0.06, h1 + (h - h1) / 2 + 0.04, z - 0.05, w * 0.7, h - h1, d * 0.7, wall);
    b.box(x - 0.06, h + 0.055, z - 0.05, w * 0.75, 0.04, d * 0.75, white);
    roofGarden(b, x, h1 + 0.05, z, w * 0.92, d * 0.92, s, lod);
    roofGarden(b, x - 0.06, h + 0.075, z - 0.05, w * 0.62, d * 0.62, r, lod);
    if (!lod) {
      for (let y = 0.36; y < h1 - 0.06; y += 0.32) {
        b.box(x, y, z, w + 0.06, 0.028, d + 0.06, white);
      }
      streetFront(b, x, z, w, d, s, pick(awnings, r), 0xffe49e);
    }
  } else {
    // Twin-Wing Brick/Slate High-Rise with Sky-Bridge Crown
    const wingW = w * 0.42;
    b.add('house', x - w * 0.25, h / 2 + 0.04, z, wingW, h, d * 0.88, pick(brick, r));
    b.add('house', x + w * 0.25, h * 0.46 + 0.04, z, wingW, h * 0.92, d * 0.88, wall);
    b.box(x, h * 0.84, z, w * 0.85, 0.14, d * 0.46, acc);
    b.box(x - w * 0.25, h + 0.055, z, wingW + 0.05, 0.04, d * 0.92, white);
    if (!lod) {
      for (let y = 0.38; y < h * 0.8; y += 0.34) {
        b.box(x, y, z + d * 0.45, w * 0.8, 0.026, 0.05, white);
      }
      roofGarden(b, x + w * 0.25, h * 0.92 + 0.05, z, wingW * 0.9, d * 0.8, s, lod);
    }
  }
  if (!lod && lv >= 4) {
    b.add('lamp', x, h + 0.24, z, 0.045, 0.045, 0.045, 0xffe6a3);
  }
  if (!lod && r > 0.35 && tree) tree(b, x - 0.4, z + 0.4, 0.3, q, 0);
}

function officeTower(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  h: number,
  r: number,
  q: number,
  s: number,
  lod: number,
  tree: TreeFn | null,
): void {
  const bs = blockStyle(x, z);
  if (lv < 5 && bs.isNew) {
    if (lv === 3 && bs.lotHash < 0.3) {
      historicClockMidrise(b, x, z, true, h * 0.72, r, q, lod, tree);
    } else if (bs.lotHash < 0.76) {
      terracedGlassOffice(b, x, z, lv, h, r, q, lod);
    } else {
      curvedResort(b, x, z, h * 0.86, r, q, lod, tree);
    }
    return;
  }

  const w = 0.58 + r * 0.24;
  const d = 0.6 + q * 0.2;
  const gl = pick(tealGlass, r);
  const sand = pick(sandStone, q);
  const sl = pick(slate, s);
  const cop = pick(copper, q);

  // Lv 5 landmark towers have 3 bespoke crown silhouettes (height <= h + 1.95)
  const variant =
    lv === 5 ? [0, 1, 2][Math.floor(hash(x, z, 29) * 3)] : Math.floor(hash(x, z, 19) * 5);

  if (lod === 2) {
    if (variant === 0) {
      b.add('roundGlass', x, h / 2, z, w, h, d, gl);
      if (lv >= 4) b.add('roundGlass', x, h + 0.2, z, w * 0.66, 0.4, d * 0.66, gl);
    } else if (variant === 2 && lv >= 4) {
      b.add('house', x, h / 2, z, w, h, d, sand);
      b.add('cone', x, h + 0.4, z, w * 0.5, 0.8, d * 0.5, cop);
    } else {
      b.add('glass', x, h / 2, z, w, h, d, gl);
      if (variant === 1 && lv >= 4) {
        b.add('glass', x + 0.14, h * 0.38, z + 0.12, w * 0.55, h * 0.76, d * 0.55, gl);
      }
    }
    return;
  }

  // Ground plaza
  b.box(x, 0.022, z, 0.99, 0.044, 0.99, 0xc4c6b5);

  if (variant === 0) {
    // 0: Rounded Curtain Wall / Multi-Step Cylinder Tower
    const oval = s > 0.45 ? 1 : 0.82;
    const rw = w * 0.94;
    const rd = d * 0.94 * oval;
    const h1 = h * 0.72;
    const h2 = h * 0.28;
    b.add('roundHouse', x, 0.12, z, rw + 0.06, 0.18, rd + 0.06, sl);
    b.add('cylinder', x, 0.22, z, rw + 0.1, 0.036, rd + 0.1, white);
    b.add('roundGlass', x, h1 / 2 + 0.04, z, rw, h1, rd, gl);
    b.add('cylinder', x, h1 + 0.06, z, rw + 0.05, 0.045, rd + 0.05, white);
    b.add('roundGlass', x, h1 + h2 / 2 + 0.06, z, rw * 0.76, h2, rd * 0.76, gl);
    b.add('cylinder', x, h + 0.08, z, rw * 0.8, 0.045, rd * 0.8, cop);
    // Crown rotunda + dome/spire (capped well below h + 1.95)
    b.add('roundGlass', x, h + 0.22, z, rw * 0.52, 0.26, rd * 0.52, gl);
    b.add('cylinder', x, h + 0.36, z, rw * 0.56, 0.036, rd * 0.56, white);
    b.add('dome', x, h + 0.49, z, rw * 0.46, 0.24, rd * 0.46, cop);
    if (lv >= 4) {
      const mastH = lv === 5 ? 0.95 : 0.55;
      b.add('cylinder', x, h + 0.61 + mastH / 2, z, 0.03, mastH, 0.03, white);
      b.add('lamp', x, h + 0.61 + mastH, z, 0.06, 0.06, 0.06, red);
    }
    if (!lod) {
      for (const a of [0, 1.57, 3.14, 4.71]) {
        b.add(
          'shrub',
          x + Math.cos(a) * rw * 0.42,
          h1 + 0.11,
          z + Math.sin(a) * rd * 0.42,
          0.08,
          0.07,
          0.08,
          0x61b34b,
        );
      }
      b.add('light', x, 0.2, z + rd / 2 + 0.04, rw * 0.36, 0.032, 0.025, 0xd8f6ff);
      b.add('lamp', x, h + 0.37, z + rd * 0.27, 0.04, 0.04, 0.04, 0xffe6a3);
    }
  } else if (variant === 1) {
    // 1: Sleek Glass with Offset Volumes & Roof Terrace Gardens
    const mainW = w * 0.64;
    const mainD = d * 0.66;
    const ox = s > 0.5 ? -0.1 : 0.1;
    const oz = q > 0.5 ? -0.09 : 0.09;
    b.add('glass', x + ox, h / 2 + 0.04, z + oz, mainW, h, mainD, gl);
    b.box(x + ox, h + 0.055, z + oz, mainW + 0.05, 0.04, mainD + 0.05, sl);
    // Offset mid volume
    const hMid = h * 0.66;
    b.add(
      'glass',
      x - ox * 1.4,
      hMid / 2 + 0.04,
      z - oz * 1.2,
      w * 0.56,
      hMid,
      d * 0.56,
      pick(windows, q),
    );
    b.box(x - ox * 1.4, hMid + 0.055, z - oz * 1.2, w * 0.6, 0.038, d * 0.6, white);
    // Low cantilevered terrace podium
    const hLow = Math.max(0.45, h * 0.34);
    b.add('house', x + ox * 0.4, hLow / 2 + 0.04, z - oz * 1.4, w * 0.8, hLow, d * 0.44, sand);
    b.box(x + ox * 0.4, hLow + 0.055, z - oz * 1.4, w * 0.84, 0.036, d * 0.48, white);
    // Roof terrace gardens on all stepped roofs!
    roofGarden(b, x - ox * 1.4, hMid + 0.074, z - oz * 1.2, w * 0.52, d * 0.52, s, lod);
    roofGarden(b, x + ox, h + 0.075, z + oz, mainW * 0.92, mainD * 0.92, r, lod);
    if (!lod) {
      // Vertical slate/white architectural fins & angled skylight
      for (const dx of [-1, 1]) {
        b.box(
          x + ox + (dx * mainW) / 2,
          h / 2 + 0.06,
          z + oz,
          0.038,
          h + 0.04,
          mainD + 0.04,
          white,
        );
      }
      b.add('wedge', x + ox, h + 0.14, z + oz, mainW * 0.48, 0.14, mainD * 0.46, 0x99d9ea);
      b.add(
        'light',
        x + ox,
        h + 0.06,
        z + oz + mainD / 2 + 0.025,
        mainW * 0.65,
        0.028,
        0.02,
        0xdff8ff,
      );
      streetFront(b, x, z, w * 0.88, d * 0.88, s, pick(awnings, r), 0xd8f6ff);
    }
    if (lv >= 4) {
      b.add('cylinder', x + ox, h + 0.42, z + oz, 0.028, 0.65, 0.028, sl);
      b.add('lamp', x + ox, h + 0.75, z + oz, 0.055, 0.055, 0.055, red);
    }
  } else if (variant === 2) {
    // 2: Art-Deco Spire + Vertical Fins + Stepped Copper/Sand Ziggurat Crown
    const bodyCol = lv === 5 || q < 0.5 ? sand : sl;
    const isGlass = bodyCol === sl;
    b.box(x, 0.13, z, w + 0.07, 0.18, d + 0.07, sl);
    b.box(x, 0.23, z, w + 0.11, 0.04, d + 0.11, cop);
    b.add(isGlass ? 'glass' : 'house', x, h / 2 + 0.04, z, w, h, d, bodyCol);
    b.box(x, h + 0.055, z, w + 0.05, 0.042, d + 0.05, white);

    // Vertical Art-Deco corner & center fins
    if (!lod) {
      for (const dx of [-1, 1]) {
        for (const dz of [-1, 1]) {
          b.box(x + (dx * w) / 2, h / 2 + 0.08, z + (dz * d) / 2, 0.048, h + 0.1, 0.048, white);
        }
      }
      for (const dir of [-1, 1]) {
        b.box(x, h * 0.52 + 0.04, z + (dir * d) / 2, 0.055, h * 0.96, 0.042, cop);
        b.box(x + (dir * w) / 2, h * 0.52 + 0.04, z, 0.042, h * 0.96, 0.055, cop);
      }
      streetFront(b, x, z, w, d, s, cop, 0xffe49e);
    }

    // Stepped ziggurat crown (3-4 tiers at lv=5, 2-3 tiers at lv=3..4)
    const tiers = lv === 5 ? 4 : lv === 4 ? 3 : 2;
    let topY = h + 0.075;
    for (let j = 0; j < tiers; j++) {
      const kScale = 0.8 - j * 0.16;
      const th = lv === 5 ? 0.18 : 0.16;
      b.add(
        j % 2 === 0 ? 'glass' : 'house',
        x,
        topY + th / 2,
        z,
        w * kScale,
        th,
        d * kScale,
        j % 2 === 0 ? gl : bodyCol,
      );
      b.box(
        x,
        topY + th + 0.018,
        z,
        w * kScale + 0.045,
        0.036,
        d * kScale + 0.045,
        j === tiers - 1 ? cop : white,
      );
      if (!lod && j < 2) {
        b.add(
          'light',
          x,
          topY + th + 0.02,
          z + (d * kScale) / 2 + 0.024,
          w * kScale * 0.5,
          0.024,
          0.018,
          0xffe9a8,
        );
      }
      topY += th + 0.036;
    }
    const coneH = lv === 5 ? 0.32 : 0.24;
    b.add('cone', x, topY + coneH / 2, z, w * 0.34, coneH, d * 0.34, cop);
    topY += coneH;
    const spireH = lv === 5 ? 0.54 : lv === 4 ? 0.42 : 0.28;
    b.add('cylinder', x, topY + spireH / 2, z, 0.032, spireH, 0.032, white);
    b.add('lamp', x, topY + spireH, z, 0.062, 0.062, 0.062, red);
  } else if (variant === 3) {
    // 3: Twin-Blade Teal/Slate Atrium Tower with Sloped Wedge Crowns & Skybridge
    const bladeW = w * 0.34;
    const gap = w * 0.27;
    const hLeft = h;
    const hRight = h * (0.84 + 0.14 * s);
    // Dark recessed atrium core
    b.add('glass', x, h * 0.42 + 0.04, z, w * 0.46, h * 0.84, d * 0.62, sl);
    // Twin blades
    b.add('glass', x - gap, hLeft / 2 + 0.04, z, bladeW, hLeft, d * 0.9, gl);
    b.add('glass', x + gap, hRight / 2 + 0.04, z, bladeW, hRight, d * 0.9, pick(windows, q));
    // Skybridge linking blades near top
    b.box(x, hRight * 0.82, z, gap * 2, 0.16, d * 0.42, white);
    // Sloped wedge crowns
    b.add('wedge', x - gap, hLeft + 0.12, z, bladeW, 0.18, d * 0.9, cop, Math.PI / 2);
    b.add('wedge', x + gap, hRight + 0.11, z, bladeW, 0.16, d * 0.9, white, -Math.PI / 2);
    if (!lod) {
      b.add('light', x, hRight * 0.82, z + d * 0.22, gap * 1.4, 0.035, 0.02, 0xd8f6ff);
      for (let y = 0.38; y < h * 0.85; y += 0.42) {
        b.box(x - gap, y, z, bladeW + 0.04, 0.028, d * 0.94, white);
        b.box(x + gap, y, z, bladeW + 0.04, 0.028, d * 0.94, white);
      }
      streetFront(b, x, z, w * 0.92, d * 0.92, s, pick(awnings, q), 0xd8f6ff);
      roofGarden(b, x, h * 0.84 + 0.05, z, w * 0.42, d * 0.56, s, lod);
    }
    if (lv >= 4) {
      b.add('cylinder', x - gap, hLeft + 0.45, z, 0.026, 0.52, 0.026, sl);
      b.add('lamp', x - gap, hLeft + 0.72, z, 0.05, 0.05, 0.05, red);
    }
  } else {
    // 4: 45-Degree Faceted Crystal & Copper Tower
    const rotW = Math.min(w, d) * 0.74;
    b.box(x, 0.16, z, w + 0.06, 0.24, d + 0.06, sl);
    b.box(x, 0.295, z, w + 0.1, 0.042, d + 0.1, white);
    b.add('glass', x, h * 0.35 + 0.04, z, w * 0.86, h * 0.7, d * 0.86, pick(windows, q));
    b.add('glass', x, h / 2 + 0.04, z, rotW, h, rotW, gl, Math.PI / 4);
    b.box(x, h + 0.055, z, rotW + 0.05, 0.04, rotW + 0.05, cop, Math.PI / 4);
    // Top glass lantern drum
    b.add('roundGlass', x, h + 0.2, z, rotW * 0.72, 0.26, rotW * 0.72, gl);
    b.add('cylinder', x, h + 0.34, z, rotW * 0.76, 0.036, rotW * 0.76, white);
    if (!lod) {
      roofGarden(b, x, h * 0.7 + 0.05, z, w * 0.82, d * 0.82, s, lod);
      streetFront(b, x, z, w + 0.06, d + 0.06, s, pick(awnings, s), 0xffe49e);
    }
    if (lv >= 4) {
      b.add('cylinder', x, h + 0.65, z, 0.028, 0.6, 0.028, white);
      b.add('lamp', x, h + 0.96, z, 0.055, 0.055, 0.055, red);
    }
  }

  if (!lod && r > 0.38 && tree) tree(b, x - 0.41, z + 0.4, 0.31, q, 0);
}

export function tower(
  b: RecipeBuilder,
  x: number,
  z: number,
  kind: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  const office = kind === 3 || kind === 11;
  // A newly occupied high-density building is already a mid-rise. Its
  // development stage still controls occupancy, improvements and final height.
  if (kind === 10 || kind === 11) lv = [0, 2, 3, 3, 4, 5][lv];
  const s = hash(x, z, 7);
  const h =
    (kind === 10 || kind === 11) && lv >= 3 && !(x === 79 && z === 77)
      ? towerHeight(x, z, lv)
      : (0.78 + 0.33 * r) * [0.25, 0.5, 1.03, 1.87, 2.95, 4.38][lv] * (kind > 9 ? 1.23 : 1);

  if (lv === 1) {
    lowCommercial(b, x, z, h, r, q, s, lod);
    return;
  }
  if (lv === 2) {
    midRiseBlock(b, x, z, office, h, r, q, s, lod, tree);
    return;
  }
  if (!office) {
    residentialTower(b, x, z, lv, h, r, q, s, lod, tree);
    return;
  }
  officeTower(b, x, z, lv, h, r, q, s, lod, tree);
}

export function factory(
  b: RecipeBuilder,
  x: number,
  z: number,
  lv: number,
  r: number,
  q: number,
  lod: number,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew) {
    workshopWarehouse(b, x, z, lv, r, q, lod);
    return;
  }

  const style = Math.floor(hash(x, z, 23) * 4);
  const s = hash(x, z, 7);
  const h = (0.24 + q * 0.28) * (1 + Math.max(0, lv - 1) * 0.22);

  if (lod === 2) {
    b.add(
      'house',
      x,
      h * 0.5,
      z,
      0.82,
      h,
      0.72,
      style === 2 ? 0x8fa3b0 : r < 0.4 ? 0xeab660 : 0xd58052,
    );
    return;
  }

  b.box(x, 0.015, z, 0.96, 0.03, 0.96, 0x9aa2a8);

  if (style === 0) {
    // 0: Sawtooth Daylight Mill + striped smokestack
    const wall = r < 0.5 ? 0xd87a4e : 0xeab660;
    b.add('house', x - 0.04, h * 0.5 + 0.02, z, 0.74, h, 0.72, wall);
    for (let i = 0; i < 3; i++) {
      b.add('sawtooth', x - 0.27 + i * 0.23, h + 0.08, z, 0.22, 0.12, 0.68, 0xc3d5de, Math.PI / 2);
    }
    for (let k = 0; k < 5; k++) {
      b.add(
        'cylinder',
        x + 0.31,
        0.12 + k * 0.15,
        z - 0.24,
        0.13 - k * 0.01,
        0.15,
        0.13 - k * 0.01,
        k % 2 ? white : red,
      );
    }
    if (!lod) {
      b.add('lamp', x + 0.31, 0.82, z - 0.24, 0.042, 0.042, 0.042, red);
      for (let i = 0; i < 3; i++) {
        b.box(x - 0.26 + i * 0.22, 0.095, z + 0.37, 0.14, 0.16, 0.02, 0x45535f);
      }
    }
  } else if (style === 1) {
    // 1: Tank & Silo Farm with domed storage vessels + control house
    b.add('house', x - 0.21, h * 0.45 + 0.02, z + 0.18, 0.38, h * 0.9, 0.4, 0x5c7182);
    b.box(x - 0.21, h * 0.9 + 0.03, z + 0.18, 0.41, 0.03, 0.43, trim);
    const tankCols = [white, 0xb8d4de, 0x4aa7c6];
    const coords = [
      [0.2, -0.18, 0.34, h + 0.14],
      [-0.18, -0.2, 0.3, h + 0.08],
      [0.2, 0.2, 0.28, h * 0.95],
    ];
    coords.forEach(([dx, dz, rad, th], idx) => {
      b.add('cylinder', x + dx, th / 2 + 0.02, z + dz, rad, th, rad, tankCols[idx]);
      b.add('dome', x + dx, th + 0.06, z + dz, rad, 0.09, rad, trim);
    });
    if (!lod) {
      b.box(x, h * 0.65, z - 0.02, 0.52, 0.032, 0.032, 0xe8a845);
      b.add('lamp', x + 0.2, h + 0.22, z - 0.18, 0.04, 0.04, 0.04, 0xffd269);
    }
  } else if (style === 2) {
    // 2: Modern Logistics Warehouse with rooftop solar & lit dock bays
    b.add('house', x, h * 0.45 + 0.02, z - 0.04, 0.84, h * 0.9, 0.66, 0x62788a);
    b.add('siding', x, h * 0.9 + 0.035, z - 0.04, 0.88, 0.04, 0.7, trim);
    for (const dx of [-0.24, 0.04, 0.28]) {
      b.add('wedge', x + dx, h * 0.9 + 0.085, z - 0.04, 0.2, 0.06, 0.48, 0x22568a);
    }
    if (!lod) {
      for (let i = 0; i < 3; i++) {
        const dx = x - 0.25 + i * 0.25;
        b.box(dx, 0.09, z + 0.3, 0.16, 0.15, 0.022, 0x384654);
        b.box(dx, 0.18, z + 0.33, 0.18, 0.022, 0.07, 0x3a9385);
        b.add('light', dx, 0.168, z + 0.315, 0.08, 0.02, 0.02, 0xffe49e);
      }
    }
  } else {
    // 3: Heavy Foundry with clerestory monitor + twin stacks + cargo yard
    b.add('house', x - 0.06, h * 0.5 + 0.02, z - 0.06, 0.72, h, 0.58, 0xc96942);
    b.add('ironGable', x - 0.06, h + 0.09, z - 0.06, 0.76, 0.14, 0.62, 0x526373);
    for (const dz of [-0.22, 0.06]) {
      b.add('cylinder', x + 0.34, h * 0.8 + 0.12, z + dz, 0.09, h * 1.1 + 0.24, 0.09, 0x455361);
      b.add('cylinder', x + 0.34, h * 1.35 + 0.22, z + dz, 0.098, 0.06, 0.098, red);
    }
    if (!lod) {
      // Colorful shipping containers in yard
      b.box(x - 0.2, 0.07, z + 0.34, 0.28, 0.1, 0.14, s > 0.5 ? 0x2a8f9d : 0xe8a53c);
      b.box(x + 0.14, 0.07, z + 0.34, 0.28, 0.1, 0.14, 0xc9553c);
      b.box(x - 0.04, 0.17, z + 0.34, 0.26, 0.09, 0.13, 0x3b6fa0);
    }
  }
}

export function park(
  b: RecipeBuilder,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
  tree: TreeFn | null = null,
): void {
  const bs = blockStyle(x, z);
  if (bs.isNew && bs.lotHash < 0.5) {
    botanicalPark(b, x, z, r, q, lod, tree);
    return;
  }

  const theme = Math.floor(hash(x, z, 31) * 4);
  b.add('lawn', x, 0.01, z, 0.993, 0.022, 0.993, 0x83cc4d);
  b.box(x, 0.026, z, 0.15, 0.018, 1, 0xfbe1a1);
  b.box(x, 0.025, z, 1, 0.017, 0.136, 0xfbe1a1);

  if (tree) {
    for (const dx of [-0.29, 0.29]) {
      for (const dz of [-0.29, 0.29]) {
        tree(b, x + dx, z + dz, 0.38 + q * 0.28, (r + dx + dz * 2 + 3) % 1, lod);
      }
    }
  }

  if (lod === 2) return;

  if (theme === 0) {
    // Fountain Plaza Park
    b.add('cylinder', x, 0.065, z, 0.36, 0.08, 0.36, white);
    b.add('cylinder', x, 0.11, z, 0.29, 0.018, 0.29, 0x4ccce9);
    b.add('cylinder', x, 0.19, z, 0.055, 0.16, 0.055, white);
    if (!lod) {
      b.add('lamp', x, 0.29, z, 0.06, 0.06, 0.06, 0x9ef3ff);
      for (const sgn of [-1, 1]) {
        b.add('shrub', x + sgn * 0.18, 0.055, z - sgn * 0.18, 0.09, 0.06, 0.09, pick(blooms, r));
        b.box(x + sgn * 0.2, 0.048, z + sgn * 0.16, 0.12, 0.032, 0.045, 0x9c653e);
      }
    }
  } else if (theme === 1) {
    // Gazebo Pavilion Park
    b.add('cylinder', x, 0.042, z, 0.34, 0.045, 0.34, 0xe8ddc1);
    b.add('roof', x, 0.28, z, 0.36, 0.16, 0.36, pick(copper, q));
    if (!lod) {
      for (const dx of [-0.11, 0.11]) {
        for (const dz of [-0.11, 0.11]) {
          b.box(x + dx, 0.13, z + dz, 0.022, 0.14, 0.022, white);
        }
      }
      b.add('lamp', x, 0.18, z, 0.046, 0.046, 0.046, 0xffe6a3);
      b.add('shrub', x - 0.18, 0.05, z + 0.36, 0.12, 0.06, 0.08, pick(blooms, q));
    }
  } else if (theme === 2) {
    // Pond & Footbridge Park
    b.box(x, 0.028, z, 0.44, 0.022, 0.34, 0x35b6d6);
    b.box(x, 0.05, z, 0.12, 0.038, 0.42, 0xb87643);
    if (!lod) {
      b.add('shrub', x + 0.22, 0.055, z - 0.16, 0.1, 0.07, 0.1, 0x56ad49);
      b.add('lamp', x - 0.18, 0.08, z + 0.22, 0.036, 0.036, 0.036, 0xffe9a8);
    }
  } else {
    // Sports Court & Picnic Park
    b.box(x, 0.034, z, 0.4, 0.018, 0.28, q > 0.5 ? 0x328a9e : 0xd66845);
    b.box(x, 0.045, z, 0.02, 0.006, 0.26, white);
    if (!lod) {
      b.box(x - 0.19, 0.09, z, 0.018, 0.11, 0.018, white);
      b.box(x + 0.19, 0.09, z, 0.018, 0.11, 0.018, white);
      b.add('lamp', x - 0.34, 0.1, z - 0.34, 0.038, 0.038, 0.038, 0xffe9a8);
    }
  }
}

export function sidewalkAccent(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  r: number,
  q: number,
): void {
  const side = r > 0.5 ? 1 : -1;
  const off = side * 0.355;
  const px = along ? x + (q - 0.5) * 0.4 : x + off;
  const pz = along ? z + off : z + (q - 0.5) * 0.4;
  if (r > 0.72) {
    // Sidewalk planter with miniature shrub
    b.box(px, 0.068, pz, 0.08, 0.045, 0.08, 0xd8cbb8);
    b.add('shrub', px, 0.11, pz, 0.09, 0.08, 0.09, pick(hedges, q));
  } else {
    // Sidewalk bench or bollard
    b.box(px, 0.062, pz, along ? 0.11 : 0.045, 0.035, along ? 0.045 : 0.11, 0xa86b42);
  }
}
