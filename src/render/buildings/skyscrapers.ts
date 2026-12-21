import { Euler, Quaternion } from 'three';
import { hash } from '../../shared/world.ts';
import { towerHeight } from './towerHeight.ts';
import { CUT, TAPER, TWIST } from './towerShapes.ts';
import type { RecipeBuilder } from '../types.ts';

const pearl = 0xf9f6e8;
const steel = 0x293b50;
const brass = 0xeeb05c;
const copper = 0xb56642;
const green = 0x67b442;
const frost = 0xb6f6ff;
const regions: Record<string, number> = { azure: 0, nyc: 1, sf: 2, sea: 3, la: 4 };
const distantShapes: Record<string, string> = {
  roundGlass: 'roundGlassFar',
  twistGlass: 'twistGlassFar',
  cylinder: 'cylinderFar',
};
const glassColors = [
  0x0c5a6a, 0x222f65, 0x3c9ed9, 0x81517f, 0x149574, 0x26334b, 0x75cecc, 0xc47948,
];
const masonry = [0xc96143, 0xffdcad, 0xb0523d, 0xf0dcc4, 0xe08b57, 0x9e5647];

// Assign adjacent lots disjoint lists, including across zone and chunk
// boundaries. Each list mixes homes, workplaces and multi-use designs.
const styles = [
  ['cascade', 'organ', 'loft', 'gate', 'sail', 'lattice'],
  ['drum', 'stack', 'lantern', 'club', 'helix', 'pinnacle'],
];

export function skyscraperStyle(
  terrain: string | null | undefined,
  x: number,
  z: number,
  kind: number,
  level: number,
): string | null {
  if (level < 1 || (kind !== 10 && kind !== 11 && kind !== 35)) return null;
  if (terrain === 'azure' && x === 79 && z === 77 && kind === 11) return null;
  const region = terrain ? (regions[terrain] ?? 0) : 0;
  // Keep a share of the established skyline, including neighborhood styles.
  if (hash(x, z, 831 + region) >= 0.74) return null;
  const group = styles[(x + z + region) & 1];
  const seed = hash(x, z, 840 + region);
  // Give residential blocks more balconies and office blocks more curtain walls.
  const offset = kind === 10 ? 0 : kind === 11 ? 3 : 1;
  const choice = (Math.floor(seed * 8) + offset) % group.length;
  // Very young buildings are still compact; reserve tall crowns for later.
  if (level === 1 && choice >= 2) return null;
  if (level === 2 && choice >= 4) return null;
  return group[choice];
}

// Local coordinates start at the bottom of each piece. Turn the entire
// building, including entrances, roof gardens and tilted steelwork, as a unit.
export function skyscraper(
  b: RecipeBuilder,
  style: string,
  x: number,
  z: number,
  kind: number,
  level: number,
  lod: number,
): void {
  const seed = hash(x, z, 852);
  const yaw = (Math.floor(hash(x, z, 853) * 4) * Math.PI) / 2;
  const sin = Math.round(Math.sin(yaw));
  const cos = Math.round(Math.cos(yaw));
  const glass = glassColors[Math.floor(hash(x, z, 854) * glassColors.length)];
  const brick = masonry[Math.floor(hash(x, z, 855) * masonry.length)];
  const metal = [brass, pearl, 0x9cbfce, 0xbb7752][Math.floor(hash(x, z, 856) * 4)];
  const finish = hash(x, z, 857);
  const mixed = kind === 35;
  const far = lod === 2;
  const close = lod === 0;
  const top = towerHeight(x, z, level) * (mixed ? 0.92 : kind === 11 ? 1.05 : 1);
  const base = far ? 0 : mixed ? 0.35 : 0.24;
  const rise = top - base;
  function part(
    shape: string,
    dx: number,
    bottom: number,
    dz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    turn = 0,
  ): void {
    b.add(
      far ? (distantShapes[shape] ?? shape) : shape,
      x + dx * cos + dz * sin,
      bottom + h / 2,
      z + dz * cos - dx * sin,
      w,
      h,
      d,
      color,
      yaw + turn,
    );
  }
  // Slender rectangular beams with a pitch in the local facade plane.
  function beam(
    dx: number,
    y: number,
    dz: number,
    span: number,
    climb: number,
    thickness: number,
    depth: number,
    color: number,
    side = false,
  ): void {
    const angle = yaw + (side ? Math.PI / 2 : 0);
    const rotation = new Quaternion().setFromEuler(
      new Euler(0, angle, Math.atan2(climb, span), 'YXZ'),
    );
    b.add(
      'box',
      x + dx * cos + dz * sin,
      y,
      z + dz * cos - dx * sin,
      Math.hypot(span, climb),
      thickness,
      depth,
      color,
      0,
      rotation,
    );
  }
  function mast(dx: number, bottom: number, dz: number, h: number): void {
    part('box', dx, bottom, dz, 0.024, h, 0.024, pearl);
    if (!far) part('lamp', dx, bottom + h - 0.02, dz, 0.05, 0.05, 0.05, 0xff5541);
  }
  function garden(dx: number, y: number, dz: number, w: number, d: number): void {
    part('lawn', dx, y, dz, w, 0.022, d, green);
    if (close)
      for (const s of [-1, 1]) {
        part(
          'shrub',
          dx + s * w * 0.29,
          y + 0.015,
          dz,
          0.11,
          0.11 + (s + 1) * 0.032,
          0.11,
          s < 0 ? 0x298855 : 0x89c749,
        );
      }
  }
  if (!far) {
    part('paving', 0, 0, 0, 0.96, 0.04, 0.96, 0xd5cfc0);
    part(mixed ? 'glass' : 'box', 0, 0.04, 0, 0.8, base - 0.07, 0.77, steel);
    part('box', 0, base - 0.03, 0, 0.85, 0.03, 0.82, mixed ? 0x9454df : metal);
    if (close) {
      part('light', 0, 0.05, 0.385, mixed ? 0.65 : 0.31, 0.11, 0.014, mixed ? 0xffda87 : frost);
      part('box', 0, 0.16, 0.42, mixed ? 0.7 : 0.39, 0.022, 0.13, mixed ? 0x7947bb : pearl);
      for (const s of [-1, 1]) part('box', s * 0.14, 0.04, 0.397, 0.021, 0.12, 0.022, steel);
    }
  }
  switch (style) {
    case 'helix': {
      // The maintenance decks follow the rotating floor plates.
      const w = 0.54 + 0.07 * seed;
      part('twistGlass', 0, base, 0, w, rise, w, glass);
      if (!far)
        for (let i = 1; i < 6; i++) {
          const t = i / 6;
          part('box', 0, base + t * rise - 0.02, 0, w + 0.05, 0.04, w + 0.05, metal, t * TWIST);
        }
      part('box', 0, top, 0, w + 0.055, 0.055, w + 0.055, metal, TWIST);
      part('glass', 0, top + 0.055, 0, 0.36, 0.19, 0.36, glass, TWIST);
      if (!far) {
        part('light', 0, top + 0.245, 0, 0.38, 0.025, 0.38, finish < 0.5 ? frost : 0xffd68a, TWIST);
      }
      if (finish > 0.6)
        part('roof', 0, top + (far ? 0.245 : 0.27), 0, 0.39, 0.29, 0.39, steel, TWIST);
      break;
    }
    case 'sail': {
      const drop = CUT * rise;
      part('slopeGlass', 0, base, 0, 0.67, rise, 0.52, glass);
      beam(0, top - drop / 2, 0, 0.71, (drop * 0.71) / 0.67, 0.052, 0.57, pearl);
      part('box', 0.337, base, 0, 0.05, rise + 0.14, 0.09, metal);
      if (!far) {
        part('house', -0.254, base, 0.03, 0.272, rise * 0.56, 0.58, 0xe3e1cb);
        for (const side of [-1, 1])
          beam(0, top - drop / 2 - 0.13, side * 0.264, 0.67, drop, 0.026, 0.026, frost);
        part('lamp', 0.337, top + 0.13, 0, 0.044, 0.044, 0.044, frost);
      }
      break;
    }
    case 'pinnacle': {
      const w = 0.78;
      part('taperGlass', 0, base, 0, w, rise, w, glass);
      part('roof', 0, top, 0, w * TAPER + 0.018, 0.35, w * TAPER + 0.018, metal);
      mast(0, top + 0.3, 0, 0.34 + seed * 0.44);
      if (!far) {
        for (const side of [-1, 1]) {
          const center = (side * w * (1 + TAPER)) / 4;
          const shift = (side * w * (1 - TAPER)) / 2;
          beam(center, base + rise / 2, 0, shift, -rise, 0.04, 0.08, pearl);
          beam(0, base + rise / 2, center, shift, rise, 0.04, 0.08, pearl, true);
        }
        for (const t of [0.32, 0.68, 1]) {
          const size = w * (1 - (1 - TAPER) * t) + 0.04;
          part('box', 0, base + rise * t - 0.04, 0, size, 0.04, size, metal);
        }
      }
      break;
    }
    case 'lattice': {
      const w = 0.606;
      part('glass', 0, base, 0, w, rise, w, 0x254867);
      const bays = Math.max(2, Math.round(rise / 1.35));
      if (!far)
        for (let i = 0; i < bays; i++) {
          const y = base + (rise * (i + 0.5)) / bays;
          for (const s of [-1, 1])
            for (const dir of [-1, 1]) {
              beam(0, y, s * 0.311, w, (dir * rise) / bays, 0.035, 0.04, metal);
              beam(s * 0.311, y, 0, w, (dir * rise) / bays, 0.035, 0.04, metal, true);
            }
        }
      part('box', 0, top, 0, 0.67, 0.08, 0.67, metal);
      part('glass', 0, top + 0.08, 0, 0.41, 0.16, 0.41, glass);
      for (const s of [-1, 1]) mast(s * 0.16, top + 0.24, 0, 0.48 + 0.19 * seed);
      break;
    }
    case 'gate': {
      // Leave a real opening between the wings, even in the distant model.
      for (const s of [-1, 1]) {
        part('glass', s * 0.274, base, 0, 0.229, rise, 0.46, glass);
        if (!far)
          for (const edge of [-1, 1]) {
            part('box', s * 0.39, base, edge * 0.22, 0.049, rise, 0.07, metal);
          }
      }
      part('glass', 0, top - 0.36, 0, 0.78, 0.36, 0.51, steel);
      part('box', 0, top, 0, 0.84, 0.07, 0.55, metal);
      if (!far) {
        part('light', 0, top - 0.4, 0, 0.78, 0.04, 0.52, 0xffcd69);
        part('house', 0, base, 0, 0.51, rise * 0.29, 0.42, brick);
        if (finish < 0.55) garden(0, top + 0.07, 0, 0.65, 0.36);
        else {
          part('glass', -0.165, top + 0.07, 0, 0.36, 0.16, 0.37, glass);
          part('wedge', -0.165, top + 0.23, 0, 0.38, 0.14, 0.39, steel);
          garden(0.18, top + 0.07, 0, 0.32, 0.36);
        }
      }
      break;
    }
    case 'cascade': {
      // Each setback leaves a continuous planted terrace facing the street.
      const tiers = 3 + Number(level >= 4);
      for (let i = 0; i < tiers; i++) {
        const d = 0.78 - i * 0.151;
        const dz = -0.075 * i;
        const y = base + (rise * i) / tiers;
        const step = rise / tiers;
        part(i % 2 ? 'glass' : 'house', 0, y, dz, 0.694, step, d, i % 2 ? glass : brick);
        if (far) continue;
        part('box', 0, y + step - 0.039, dz, 0.75, 0.046, d + 0.06, pearl);
        garden(0, y + step + 0.007, dz + d / 2 - 0.06, 0.67, 0.13);
      }
      break;
    }
    case 'drum': {
      // Sweeping balconies and a rooftop pool, garden or penthouse.
      const rim = finish < 0.5 ? pearl : metal;
      part('roundGlass', 0, base, 0, 0.64, rise, 0.54, glass);
      if (!far) {
        const floors = Math.min(11, Math.ceil(rise / 0.44));
        for (let i = 1; i < floors; i++) {
          part(
            'cylinder',
            Math.sin(i * 1.6) * 0.055,
            base + (rise * i) / floors,
            0,
            0.777,
            0.044,
            0.68,
            rim,
          );
        }
      }
      part('cylinder', 0, top, 0, 0.76, 0.07, 0.68, rim);
      if (far) break;
      if (finish < 0.4) {
        part('cylinder', 0.036, top + 0.07, 0, 0.51, 0.012, 0.42, 0x19c5d6);
        part('wood', -0.234, top + 0.07, 0, 0.11, 0.085, 0.32, 0xc47441);
      } else if (finish < 0.72) {
        garden(0, top + 0.07, 0, 0.53, 0.41);
        part('box', 0, top + 0.092, 0, 0.02, 0.16, 0.02, steel);
        part('cone', 0, top + 0.25, 0, 0.235, 0.075, 0.235, 0xf4603c);
      } else {
        part('roundGlass', 0, top + 0.07, 0, 0.46, 0.21, 0.41, glass);
        part('cylinder', 0, top + 0.28, 0, 0.49, 0.032, 0.44, rim);
      }
      break;
    }
    case 'stack': {
      const n = level >= 4 ? 4 : 3;
      const h = rise / n;
      part('house', 0, base, 0, 0.33, rise, 0.32, steel);
      for (let i = 0; i < n; i++) {
        const px = i % 2 ? -0.096 : 0.096;
        const y = base + i * h;
        part('glass', px, y, 0, 0.61, 0.84 * h, 0.56, glass);
        if (!far) {
          part('box', px, y + 0.84 * h, 0, 0.65, 0.033, 0.59, metal);
          if (h > 0.5 || i === n - 1) garden(px, y + 0.84 * h + 0.033, 0.222, 0.59, 0.11);
        }
      }
      break;
    }
    case 'organ': {
      // Three fluted bays step down from a central glass shaft.
      for (let i = 0; i < 3; i++) {
        const dx = [0, -0.19, 0.19][i];
        const dz = i ? 0.137 : -0.12;
        const h = rise * (1 - 0.168 * i);
        const d = i ? 0.414 : 0.52;
        part('roundGlass', dx, base, dz, d, h, d, i === 1 ? 0x286985 : glass);
        if (!far) {
          part('cylinder', dx, base + h, dz, d + 0.04, 0.047, d + 0.04, metal);
          part(
            'cylinder',
            dx,
            base + h + 0.047,
            dz,
            d * 0.77,
            0.053,
            d * 0.77,
            finish < 0.45 ? steel : 0x468d79,
          );
          part('box', dx, base, dz + ((i ? 1 : -1) * d) / 2, 0.049, h, 0.043, metal);
        }
        if (i === 0 && finish > 0.64) mast(dx, top, dz, 0.46);
      }
      break;
    }
    case 'lantern': {
      const step = rise * 0.72;
      part('house', 0, base, 0, 0.71, step, 0.65, brick);
      part('house', 0, base + step, 0, 0.5, rise - step, 0.46, 0xffe4bc);
      part('roof', 0, top, 0, 0.555, 0.38, 0.515, finish < 0.6 ? 0x318378 : copper);
      part('box', 0, top + 0.31, 0, 0.1, 0.185, 0.1, brass);
      if (!far) {
        part('box', 0, base + step - 0.048, 0, 0.78, 0.07, 0.71, pearl);
        part('light', 0, top - 0.067, 0, 0.526, 0.05, 0.49, 0xffce72);
        for (const s of [-1, 1])
          for (const t of [-1, 1]) {
            part('box', s * 0.33, base, t * 0.305, 0.085, step + 0.11, 0.082, 0xffd8ae);
          }
        part('lamp', 0, top + 0.48, 0, 0.085, 0.09, 0.085, 0xffc04c);
      }
      break;
    }
    case 'loft': {
      part('house', 0, base, 0, 0.745, rise, 0.622, finish < 0.5 ? brick : 0x964439);
      part('box', 0, top, 0, 0.807, 0.071, 0.68, steel);
      part('cylinder', -0.144, top + 0.071, 0, 0.25, 0.24, 0.25, copper);
      part('cone', -0.144, top + 0.311, 0, 0.278, 0.108, 0.278, steel);
      if (!far) {
        part('house', 0.16, top + 0.071, -0.06, 0.225, 0.15, 0.33, brick);
        for (const s of [-1, 1]) {
          part('cylinder', -0.144, top + 0.193 + s * 0.071, 0, 0.26, 0.018, 0.26, steel);
          for (const dx of [-0.344, 0, 0.344])
            part('box', dx, base, s * 0.319, 0.048, rise, 0.054, 0xec9d63);
          part('box', s * 0.369, base, 0, 0.041, rise, 0.145, steel);
        }
        if (close)
          for (let i = 0.26; i < rise; i += 0.37)
            part('box', 0.157, base + i, 0.35, 0.24, 0.023, 0.094, steel);
      }
      break;
    }
    case 'club': {
      // A cantilevered rooftop restaurant, on a narrower glazed neck.
      part('house', 0, base, 0, 0.475, rise * 0.85, 0.47, brick);
      part('glass', 0, base + rise * 0.85, 0, 0.374, rise * 0.15, 0.374, glass);
      part('roundGlass', 0, top, 0, 0.814, 0.265, 0.814, glass);
      part('cylinder', 0, top + 0.265, 0, 0.86, 0.048, 0.86, metal);
      if (!far) {
        part('cylinder', 0, top - 0.067, 0, 0.86, 0.067, 0.86, metal);
        part('cylinder', 0, top + 0.313, 0, 0.517, 0.112, 0.517, steel);
        part('glass', -0.22, base, 0.09, 0.206, rise * 0.6, 0.54, glass);
        for (const s of [-1, 1])
          for (const edge of [-1, 1]) {
            part('box', s * 0.227, base, edge * 0.23, 0.053, rise * 0.85, 0.056, pearl);
          }
      }
      mast(0, top + 0.313, 0, 0.462);
      break;
    }
  }
}
