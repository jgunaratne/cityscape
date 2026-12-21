import { pick } from '../../shared/util.ts';
import type { RecipeBuilder } from '../types.ts';

export interface WindowRecipeDataSet {
  m?: ArrayLike<number>;
  c?: ArrayLike<number>;
}

export interface WindowRecipeBuilder extends RecipeBuilder {
  data?: Record<string, WindowRecipeDataSet | undefined>;
}

interface FacadeVolume {
  isGlass: boolean;
  cx: number;
  cy: number;
  cz: number;
  sx: number;
  sy: number;
  sz: number;
  ux0: number;
  ux1: number;
  uz0: number;
  uz1: number;
  angle: number;
  bottomY: number;
  lum: number;
  rows: number;
  colsZ: number;
  colsX: number;
  rowH: number;
  edgeX: number;
  edgeY: number;
  h0: number;
  h1: number;
  sillCol: number;
  mullionCol: number;
  finCol: number;
  canopyCol: number;
}

interface DetailBudget {
  left: number;
}

type RowDetailKind = 'sill' | 'topReveal' | 'mullion' | 'sideReveals';
const BLACK_REVEAL = 0x1a2028;
const STONE_SILLS = [0xe4dcc8, 0xd8cdb8, 0xeae2d2];
const METAL_SILLS = [0x94a1ad, 0x5c6a78, 0xb8c3cc];
const MULLIONS = [0xf4f5ef, 0xd6dfe6];
const FINS_LIGHT = [0xf0f2ec, 0xcad4dc, 0xcfb28c];
const FINS_DARK = [0x3d4b59, 0x566473, 0x9c8266];
const CANOPIES = [0x2f3c48, 0x3f4f5e, 0x7b8894, 0xb8764c];

const MAX_LOW_DETAIL = 18;
const MAX_HIGH_DETAIL = 110;

function tileHash(x: number, z: number, seed = 0): number {
  let h =
    Math.imul((x * 100) | 0, 1597334677) ^
    Math.imul((z * 100) | 0, 3812015801) ^
    Math.imul(seed, 2798796415);
  h = Math.imul(h ^ (h >>> 16), 2246822519);
  h = Math.imul(h ^ (h >>> 13), 3266489917);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

function collectVolumes(
  b: WindowRecipeBuilder | null | undefined,
  first: Record<string, number | undefined> | null | undefined,
  lift: number,
): FacadeVolume[] {
  const vols: FacadeVolume[] = [];
  const data = b?.data;
  if (!data) return vols;

  for (const [key, isGlass] of [
    ['house', false],
    ['glass', true],
  ] as const) {
    const set = data[key];
    if (!set || !set.m || !set.c) continue;
    const total = (set.c.length / 3) | 0;
    const start = Math.max(0, Math.min(total, (first?.[key] ?? 0) | 0));
    const rateX = isGlass ? 8.0 : 5.7;
    const rateY = isGlass ? 6.7 : 5.4;
    const edgeX = isGlass ? 0.465 : 0.285;
    const edgeY = isGlass ? 0.433 : 0.29;

    for (let i = start; i < total; i++) {
      const mo = i * 16;
      const co = i * 3;
      const m0 = set.m[mo];
      const m1 = set.m[mo + 1];
      const m2 = set.m[mo + 2];
      const m4 = set.m[mo + 4];
      const m5 = set.m[mo + 5];
      const m6 = set.m[mo + 6];
      const m8 = set.m[mo + 8];
      const m9 = set.m[mo + 9];
      const m10 = set.m[mo + 10];

      const sx = Math.hypot(m0, m1, m2);
      const sy = Math.hypot(m4, m5, m6);
      const sz = Math.hypot(m8, m9, m10);

      // Skip tiny/inconvenient shapes (dormers, thin strips, portal supports) and tilted boxes.
      if (!(sx >= 0.18 && sy >= 0.16 && sz >= 0.18)) continue;
      if (Math.abs(m5 / sy) < 0.99) continue;

      const cx = set.m[mo + 12];
      const cy = set.m[mo + 13];
      const cz = set.m[mo + 14];
      const bottomY = cy - sy * 0.5 - lift;

      // Skip thin upper ziggurat crown bands and roof lanterns.
      if (sy < 0.21 && bottomY > 0.6) continue;

      const ux0 = m0 / sx;
      const ux1 = m2 / sx;
      const uz0 = m8 / sz;
      const uz1 = m10 / sz;
      const angle = Math.atan2(-m2, m0);

      const lum = 0.2126 * set.c[co] + 0.7152 * set.c[co + 1] + 0.0722 * set.c[co + 2];
      const rows = Math.max(1, Math.floor(Math.fround(sy) * rateY + 0.45));
      const colsZ = Math.max(1, Math.floor(Math.fround(sx) * rateX + 0.45));
      const colsX = Math.max(1, Math.floor(Math.fround(sz) * rateX + 0.45));

      const h0 = tileHash(cx, cz, i * 17 + 3);
      const h1 = tileHash(cx, cz, i * 31 + 11);

      vols.push({
        isGlass,
        cx,
        cy,
        cz,
        sx,
        sy,
        sz,
        ux0,
        ux1,
        uz0,
        uz1,
        angle,
        bottomY,
        lum,
        rows,
        colsZ,
        colsX,
        rowH: sy / rows,
        edgeX,
        edgeY,
        h0,
        h1,
        sillCol: isGlass
          ? pick(METAL_SILLS, h0)
          : lum > 0.42
            ? pick(STONE_SILLS, h0)
            : pick(h1 > 0.45 ? STONE_SILLS : METAL_SILLS, h0),
        mullionCol: pick(MULLIONS, h1),
        finCol: lum > 0.45 ? pick(FINS_DARK, h0) : pick(FINS_LIGHT, h0),
        canopyCol: pick(CANOPIES, h0),
      });
    }
  }

  return vols;
}

function emitLocal(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  lx: number,
  ly: number,
  lz: number,
  bw: number,
  bh: number,
  bd: number,
  color: number,
  shape = 'box',
): void {
  const wx = v.cx + lx * v.ux0 + lz * v.uz0;
  const wz = v.cz + lx * v.ux1 + lz * v.uz1;
  b.add(shape, wx, v.cy + ly - lift, wz, bw, bh, bd, color, v.angle);
}

function emitWall(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  u: number,
  ly: number,
  proj: number,
  embed: number,
  bw: number,
  bh: number,
  color: number,
  shape = 'box',
): void {
  const bd = proj + embed;
  const off = (proj - embed) * 0.5;
  if (wall === 0) emitLocal(b, v, lift, u, ly, v.sz * 0.5 + off, bw, bh, bd, color, shape);
  else if (wall === 1) emitLocal(b, v, lift, u, ly, -v.sz * 0.5 - off, bw, bh, bd, color, shape);
  else if (wall === 2) emitLocal(b, v, lift, v.sx * 0.5 + off, ly, u, bd, bh, bw, color, shape);
  else emitLocal(b, v, lift, -v.sx * 0.5 - off, ly, u, bd, bh, bw, color, shape);
}

function emitPerimeterBand(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  ly: number,
  proj: number,
  bh: number,
  color: number,
): void {
  emitLocal(b, v, lift, 0, ly, 0, v.sx + proj * 2, bh, v.sz + proj * 2, color, 'box');
}

function wallMetrics(
  v: FacadeVolume,
  wall: number,
): { span: number; cols: number; cellW: number; paneW: number } {
  const span = wall < 2 ? v.sx : v.sz;
  const cols = wall < 2 ? v.colsZ : v.colsX;
  const cellW = span / cols;
  const paneW = 2 * v.edgeX * cellW;
  return { span, cols, cellW, paneW };
}

const uCell = (c: number, cols: number, span: number): number => ((c + 0.5) / cols - 0.5) * span;
const uDiv = (c: number, cols: number, span: number): number => (c / cols - 0.5) * span;
const yRow = (v: FacadeVolume, r: number): number => ((r + 0.5) / v.rows - 0.5) * v.sy;
const yBottom = (v: FacadeVolume, r: number): number => ((r + 0.5 - v.edgeY) / v.rows - 0.5) * v.sy;
const yTop = (v: FacadeVolume, r: number): number => ((r + 0.5 + v.edgeY) / v.rows - 0.5) * v.sy;
const yDiv = (v: FacadeVolume, r: number): number => (r / v.rows - 0.5) * v.sy;

function addEntranceCanopy(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  budget: DetailBudget,
): void {
  if (budget.left < 3) return;
  const { span, cols, cellW } = wallMetrics(v, wall);
  const midC = Math.floor(cols * 0.5);
  const u = uCell(midC, cols, span);
  const cw = Math.min(span * 0.56, Math.max(0.14, cellW * 1.35));
  const topR0 = yTop(v, 0);
  const bottom = -v.sy * 0.5;
  const canopyY = Math.min(topR0 + 0.008, bottom + 0.22);
  const proj = 0.056;
  const embed = 0.004;

  emitWall(b, v, lift, wall, u, canopyY, proj, embed, cw, 0.011, v.canopyCol, 'siding');
  budget.left--;

  const postH = Math.max(0.05, canopyY - bottom);
  const postY = canopyY - postH * 0.5;
  const postOut = proj - 0.008;
  for (const sgn of [-1, 1]) {
    const px = u + sgn * cw * 0.4;
    if (wall === 0)
      emitLocal(b, v, lift, px, postY, v.sz * 0.5 + postOut, 0.009, postH, 0.009, v.mullionCol);
    else if (wall === 1)
      emitLocal(b, v, lift, px, postY, -v.sz * 0.5 - postOut, 0.009, postH, 0.009, v.mullionCol);
    else if (wall === 2)
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, postY, px, 0.009, postH, 0.009, v.mullionCol);
    else emitLocal(b, v, lift, -v.sx * 0.5 - postOut, postY, px, 0.009, postH, 0.009, v.mullionCol);
    budget.left--;
  }
}

function addPorchRailing(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  budget: DetailBudget,
): void {
  if (budget.left < 3) return;
  const { span, cols, cellW, paneW } = wallMetrics(v, wall);
  const c = cols >= 3 ? (v.h0 > 0.5 ? 0 : cols - 1) : 0;
  const r = v.rows >= 2 ? 1 : 0;
  const u = uCell(c, cols, span);
  const rw = Math.min(cellW * 0.86, paneW + 0.016);
  const base = yBottom(v, r);
  const railH = Math.min(0.042, v.rowH * 0.28);
  const proj = 0.026;
  const col = v.lum > 0.5 ? BLACK_REVEAL : v.mullionCol;

  // Top horizontal rail
  emitWall(b, v, lift, wall, u, base + railH, proj, -(proj - 0.007), rw, 0.007, col);
  budget.left--;

  // End vertical posts
  const postOut = proj - 0.0035;
  for (const sgn of [-1, 1]) {
    const pu = u + sgn * (rw * 0.5 - 0.0035);
    const py = base + railH * 0.5;
    if (wall === 0) emitLocal(b, v, lift, pu, py, v.sz * 0.5 + postOut, 0.007, railH, 0.007, col);
    else if (wall === 1)
      emitLocal(b, v, lift, pu, py, -v.sz * 0.5 - postOut, 0.007, railH, 0.007, col);
    else if (wall === 2)
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, py, pu, 0.007, railH, 0.007, col);
    else emitLocal(b, v, lift, -v.sx * 0.5 - postOut, py, pu, 0.007, railH, 0.007, col);
    budget.left--;
  }

  // Center baluster if budget allows
  if (budget.left > 0) {
    const py = base + railH * 0.5;
    if (wall === 0) emitLocal(b, v, lift, u, py, v.sz * 0.5 + postOut, 0.006, railH, 0.006, col);
    else if (wall === 1)
      emitLocal(b, v, lift, u, py, -v.sz * 0.5 - postOut, 0.006, railH, 0.006, col);
    else if (wall === 2)
      emitLocal(b, v, lift, v.sx * 0.5 + postOut, py, u, 0.006, railH, 0.006, col);
    else emitLocal(b, v, lift, -v.sx * 0.5 - postOut, py, u, 0.006, railH, 0.006, col);
    budget.left--;
  }
}

function addWindowSill(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  u: number,
  r: number,
  cellW: number,
  paneW: number,
): void {
  const sillH = Math.min(0.013, v.rowH * 0.08);
  const sillW = Math.min(cellW * 0.88, paneW + 0.014);
  const ly = yBottom(v, r) - sillH * 0.4;
  emitWall(b, v, lift, wall, u, ly, 0.011, 0.004, sillW, sillH, v.sillCol);
}

function addWindowTopReveal(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  u: number,
  r: number,
  cellW: number,
  paneW: number,
): void {
  const revH = Math.min(0.009, v.rowH * 0.06);
  const revW = Math.min(cellW * 0.84, paneW + 0.004);
  const ly = yTop(v, r) + revH * 0.35;
  emitWall(b, v, lift, wall, u, ly, 0.006, 0.003, revW, revH, BLACK_REVEAL);
}

function addWindowSideReveals(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  u: number,
  r: number,
  paneW: number,
): void {
  const paneH = 2 * v.edgeY * v.rowH;
  const ly = yRow(v, r);
  const off = paneW * 0.5 + 0.0025;
  emitWall(b, v, lift, wall, u - off, ly, 0.005, 0.003, 0.005, paneH, BLACK_REVEAL);
  emitWall(b, v, lift, wall, u + off, ly, 0.005, 0.003, 0.005, paneH, BLACK_REVEAL);
}

function addHouseCenterMullion(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  wall: number,
  u: number,
  r: number,
  paneW: number,
): void {
  const paneH = 2 * v.edgeY * v.rowH;
  const mulW = Math.min(0.007, paneW * 0.09);
  emitWall(b, v, lift, wall, u, yRow(v, r), 0.005, 0.003, mulW, paneH, v.mullionCol);
}

function dividerIndices(cols: number, maxPerWall: number): number[] {
  if (cols <= 1 || maxPerWall <= 0) return [];
  const count = cols - 1;
  if (count <= maxPerWall) {
    const out = [];
    for (let c = 1; c < cols; c++) out.push(c);
    return out;
  }
  const picked = new Set<number>();
  const pairs = Math.floor(maxPerWall / 2);
  const step = Math.max(1, Math.floor(cols / 2 / Math.max(1, pairs)));
  for (let c = 1; c <= Math.floor(cols / 2) && picked.size < maxPerWall; c += step) {
    picked.add(c);
    if (picked.size < maxPerWall) picked.add(cols - c);
  }
  if (maxPerWall % 2 === 1 && cols % 2 === 0 && picked.size < maxPerWall) {
    picked.add(cols / 2);
  }
  return [...picked].sort((a, b) => a - b);
}

function emitVerticalStripsAllWalls(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  maxTotal: number,
  proj: number,
  width: number,
  height: number,
  color: number,
  stepFin: boolean,
  budget: DetailBudget,
): void {
  if (budget.left < 4) return;
  const cap = Math.min(budget.left, maxTotal);
  const perWallCap = Math.floor(cap / 4);
  if (perWallCap < 1) return;

  for (let wall = 0; wall < 4; wall++) {
    const { span, cols, cellW } = wallMetrics(v, wall);
    const wStrip = Math.min(width, cellW * (v.isGlass ? 0.075 : 0.14));
    let idxs = dividerIndices(cols, perWallCap);
    if (stepFin && idxs.length > 2) {
      idxs = idxs.filter((_, k) => k % 2 === 0);
    }
    if (idxs.length === 0 && perWallCap >= 2) {
      // Single-column narrow wall: frame outer piers cleanly outside the window pane.
      const edgeOff = Math.max(v.edgeX * span + wStrip, span * 0.5 - 0.016);
      if (edgeOff < span * 0.5 - wStrip * 0.5) {
        emitWall(b, v, lift, wall, -edgeOff, 0, proj, 0.004, wStrip, height, color);
        emitWall(b, v, lift, wall, edgeOff, 0, proj, 0.004, wStrip, height, color);
        budget.left -= 2;
      }
      continue;
    }
    for (const c of idxs) {
      if (budget.left <= 0) return;
      emitWall(b, v, lift, wall, uDiv(c, cols, span), 0, proj, 0.004, wStrip, height, color);
      budget.left--;
    }
  }
}

function detailLowBudget(b: RecipeBuilder, vols: FacadeVolume[], lift: number): void {
  let primary = vols[0];
  let bestScore = -1;
  for (const v of vols) {
    const groundBonus = v.bottomY < 0.28 ? 1.35 : 1.0;
    const score = (v.sx + v.sz) * Math.min(v.sy, 3.0) * groundBonus;
    if (score > bestScore) {
      bestScore = score;
      primary = v;
    }
  }

  const budget = { left: MAX_LOW_DETAIL };
  if (primary.sy >= 0.85) {
    // Tall building: 4 crisp vertical facade fins (1 per wall) + optional perimeter sill band.
    for (let wall = 0; wall < 4 && budget.left > 0; wall++) {
      const { span, cols, cellW } = wallMetrics(primary, wall);
      const u =
        cols >= 2
          ? uDiv(Math.floor(cols * 0.5), cols, span)
          : (primary.h0 > 0.5 ? 1 : -1) *
            Math.max(primary.edgeX * span + 0.012, span * 0.5 - 0.018);
      const fw = Math.min(0.016, cellW * 0.12);
      emitWall(b, primary, lift, wall, u, 0, 0.018, 0.004, fw, primary.sy * 0.96, primary.finCol);
      budget.left--;
    }
    if (budget.left > 0 && primary.rows >= 3) {
      const midR = Math.floor(primary.rows * 0.5);
      const ly = primary.isGlass ? yDiv(primary, midR) : yBottom(primary, midR);
      emitPerimeterBand(b, primary, lift, ly, 0.012, 0.012, primary.sillCol);
      budget.left--;
    }
    return;
  }

  // House or small office: entrance canopy/railing + up to 2 projecting window sills.
  const wall = Math.floor(primary.h0 * 4) % 4;
  if (primary.bottomY < 0.28) {
    if (!primary.isGlass && primary.sy < 0.45 && primary.h1 > 0.42) {
      addPorchRailing(b, primary, lift, wall, budget);
    } else {
      addEntranceCanopy(b, primary, lift, wall, budget);
    }
  }
  const frontWall = (wall + (primary.bottomY < 0.28 ? 2 : 0)) % 4;
  const { span, cols, cellW, paneW } = wallMetrics(primary, frontWall);
  for (let c = 0; c < cols && budget.left > 0; c++) {
    addWindowSill(b, primary, lift, frontWall, uCell(c, cols, span), 0, cellW, paneW);
    budget.left--;
  }
}

function detailRowAllWalls(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  r: number,
  kind: RowDetailKind,
  budget: DetailBudget,
): boolean {
  const rowWins = 2 * (v.colsZ + v.colsX);
  const cost = kind === 'sideReveals' ? rowWins * 2 : rowWins;
  if (budget.left < cost) return false;

  for (let wall = 0; wall < 4; wall++) {
    const { span, cols, cellW, paneW } = wallMetrics(v, wall);
    for (let c = 0; c < cols; c++) {
      const u = uCell(c, cols, span);
      if (kind === 'sill') addWindowSill(b, v, lift, wall, u, r, cellW, paneW);
      else if (kind === 'topReveal') addWindowTopReveal(b, v, lift, wall, u, r, cellW, paneW);
      else if (kind === 'mullion') addHouseCenterMullion(b, v, lift, wall, u, r, paneW);
      else if (kind === 'sideReveals') addWindowSideReveals(b, v, lift, wall, u, r, paneW);
    }
  }
  budget.left -= cost;
  return true;
}

function detailVolumeHigh(
  b: RecipeBuilder,
  v: FacadeVolume,
  lift: number,
  maxAlloc: number,
): number {
  const budget = { left: maxAlloc };
  const groundWall = Math.floor(v.h0 * 4) % 4;

  // 1. Ground-level entrance canopy or porch railing on houses & small offices.
  if (v.bottomY < 0.28 && v.sy < 1.15 && budget.left >= 4) {
    if (!v.isGlass && v.sy < 0.48 && v.h1 > 0.45) {
      addPorchRailing(b, v, lift, groundWall, budget);
    } else {
      addEntranceCanopy(b, v, lift, groundWall, budget);
    }
  }

  if (v.isGlass) {
    // 2. Slim white/silver curtain-wall mullions aligned to uDiv across all 4 walls.
    if (budget.left >= 8) {
      const mullionCap = Math.min(24, Math.floor(budget.left * 0.42));
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        mullionCap,
        0.008,
        0.01,
        v.sy * 0.98,
        v.mullionCol,
        false,
        budget,
      );
    }

    // 3. Deeper facade fins on taller glass buildings.
    if (v.sy >= 0.85 && budget.left >= 8) {
      const finCap = Math.min(12, Math.floor(budget.left * 0.35));
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        finCap,
        0.021,
        0.014,
        v.sy * 0.96,
        v.finCol,
        true,
        budget,
      );
    }

    // 4. Horizontal spandrel ledges + paired black shadow reveals inside the spandrel band.
    if (v.rows >= 2 && budget.left >= 2) {
      const maxBands = Math.min(7, Math.floor(budget.left * 0.25));
      const step = Math.max(1, Math.ceil((v.rows - 1) / Math.max(1, maxBands)));
      const sillH = Math.min(0.009, v.rowH * 0.055);
      const revH = Math.min(0.007, v.rowH * 0.045);
      for (let r = step; r < v.rows && budget.left >= 1; r += step) {
        const yd = yDiv(v, r);
        emitPerimeterBand(b, v, lift, yd + sillH * 0.35, 0.012, sillH, v.sillCol);
        budget.left--;
        if (budget.left >= 1) {
          emitPerimeterBand(b, v, lift, yd - revH * 0.55, 0.007, revH, BLACK_REVEAL);
          budget.left--;
        }
      }
    } else if (v.rows === 1 && budget.left >= 2) {
      emitPerimeterBand(b, v, lift, yBottom(v, 0) - 0.005, 0.011, 0.01, v.sillCol);
      emitPerimeterBand(b, v, lift, yTop(v, 0) + 0.004, 0.006, 0.008, BLACK_REVEAL);
      budget.left -= 2;
    }

    // 5. Ground-row sills & black reveals with remaining budget.
    if (v.bottomY < 0.28) {
      detailRowAllWalls(b, v, lift, 0, 'sill', budget);
      detailRowAllWalls(b, v, lift, 0, 'topReveal', budget);
    }
    return maxAlloc - budget.left;
  }

  // Masonry / residential ('house')
  if (v.sy >= 0.82) {
    // Tall masonry/apartment building: vertical facade fins + perimeter sill/reveal bands + street-level windows.
    if (budget.left >= 8) {
      const finCap = Math.min(16, Math.floor(budget.left * 0.36));
      emitVerticalStripsAllWalls(
        b,
        v,
        lift,
        finCap,
        0.018,
        0.018,
        v.sy * 0.96,
        v.finCol,
        false,
        budget,
      );
    }

    const maxBands = Math.min(6, Math.floor(budget.left * 0.25));
    const step = Math.max(2, Math.ceil(v.rows / Math.max(1, maxBands)));
    for (let r = 1; r < v.rows && budget.left >= 1; r += step) {
      emitPerimeterBand(b, v, lift, yBottom(v, r) - 0.005, 0.011, 0.011, v.sillCol);
      budget.left--;
      if (budget.left >= 1 && r + 1 < v.rows) {
        emitPerimeterBand(b, v, lift, yTop(v, r) + 0.004, 0.006, 0.008, BLACK_REVEAL);
        budget.left--;
      }
    }

    for (let r = 0; r < Math.min(2, v.rows) && budget.left >= 4; r++) {
      if (!detailRowAllWalls(b, v, lift, r, 'sill', budget)) break;
      detailRowAllWalls(b, v, lift, r, 'topReveal', budget);
      detailRowAllWalls(b, v, lift, r, 'mullion', budget);
    }
    return maxAlloc - budget.left;
  }

  // Low/mid-low house or small office: per-window sills, black reveals, and slim mullions across all 4 walls.
  for (let r = 0; r < v.rows; r++) {
    if (!detailRowAllWalls(b, v, lift, r, 'sill', budget)) {
      if (budget.left >= 1) {
        emitPerimeterBand(b, v, lift, yBottom(v, r) - 0.005, 0.011, 0.011, v.sillCol);
        budget.left--;
      }
    }
  }
  for (let r = 0; r < v.rows; r++) {
    if (!detailRowAllWalls(b, v, lift, r, 'topReveal', budget)) {
      if (budget.left >= 1) {
        emitPerimeterBand(b, v, lift, yTop(v, r) + 0.004, 0.006, 0.008, BLACK_REVEAL);
        budget.left--;
      }
    }
  }
  for (let r = 0; r < v.rows; r++) {
    detailRowAllWalls(b, v, lift, r, 'mullion', budget);
  }
  for (let r = 0; r < v.rows; r++) {
    if (!detailRowAllWalls(b, v, lift, r, 'sideReveals', budget)) break;
  }

  return maxAlloc - budget.left;
}

export function windowDetails(
  b: WindowRecipeBuilder | null | undefined,
  first: Record<string, number | undefined> | null | undefined,
  lod: number,
  high: boolean,
): void {
  if (lod > 0 || !b || !b.data) return;
  const lift = b.lift || 0;
  const vols = collectVolumes(b, first, lift);
  if (!vols.length) return;

  if (!high) {
    detailLowBudget(b, vols, lift);
    return;
  }

  // Distribute ~70-instance per-tile budget proportionally across all valid volumes.
  const weights = vols.map((v) => Math.max(0.2, (v.sx + v.sz) * Math.min(v.sy, 2.5)));
  let remWeight = weights.reduce((a, w) => a + w, 0);
  let remBudget = MAX_HIGH_DETAIL;

  for (let i = 0; i < vols.length && remBudget > 0; i++) {
    const leftCount = vols.length - i;
    const minShare = remBudget >= leftCount * 6 ? 6 : 1;
    const share =
      i === vols.length - 1
        ? remBudget
        : Math.min(remBudget, Math.max(minShare, Math.round((remBudget * weights[i]) / remWeight)));
    const used = detailVolumeHigh(b, vols[i], lift, share);
    remBudget -= used;
    remWeight -= weights[i];
  }
}
