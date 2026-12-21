import * as T from 'three';
import { N, terrainOf } from '../../shared/world.ts';
import { isStreet } from '../../shared/roadTopology.ts';
import type { RecipeBuilder } from '../types.ts';
import type { TransportGrid } from './transport.ts';

export const OVERPASS_HEIGHT = 0.52;
const CENTER_HALF = 0.22;

const TAR_ROAD = 0x536077;
const TAR_ARTERIAL = 0x425270;
const WHITE_ROAD = 0xfbf9e6;
const WHITE_INFRA = 0xfefef2;
const YELLOW_DASH = 0xffe091;
const YELLOW_DIVIDER = 0xffc140;
const GREEN_MEDIAN = 0x8bb83e;
const CONCRETE_DECK = 0xb2bcc2;
const CONCRETE_ABUT = 0xa2adb7;
const CONCRETE_WALL = 0x9aa4ae;
const CONCRETE_RIB = 0x85909b;
const BARRIER = 0xced4d5;
const STEEL_GIRDER = 0x58697d;
const STEEL_DARK = 0x435163;
const PAVING = 0xc7c9bb;

const AXIS_X = new T.Vector3(1, 0, 0);
const AXIS_Z = new T.Vector3(0, 0, 1);

function cellKind(city: TransportGrid, x: number, z: number, along: boolean): number {
  if (x < 0 || x >= N || z < 0 || z >= N) return 0;
  const i = z * N + x;
  const t = city.type[i];
  if (!isStreet(t)) return 0;
  const c = city.crossing?.[i] || 0;
  if (c) return c === (along ? 2 : 1) ? 2 : 0;
  if (terrainOf(city).water(x, z)) return 0;
  if (t === 12 && !((city.dir?.[i] ?? 0) % 2) !== along) return 0;
  if (along) {
    if ((z > 0 && isStreet(city.type[i - N])) || (z < N - 1 && isStreet(city.type[i + N]))) {
      return 0;
    }
  } else if ((x > 0 && isStreet(city.type[i - 1])) || (x < N - 1 && isStreet(city.type[i + 1]))) {
    return 0;
  }
  return 1;
}

function seamHeight(city: TransportGrid, x: number, z: number, along: boolean): number {
  const dx = along ? 1 : 0;
  const dz = along ? 0 : 1;
  const k0 = cellKind(city, x, z, along);
  const k1 = cellKind(city, x + dx, z + dz, along);
  if (k0 === 0 || k1 === 0) return 0;
  if (k0 === 2 || k1 === 2) return OVERPASS_HEIGHT;
  const kPrev = cellKind(city, x - dx, z - dz, along);
  const kNext = cellKind(city, x + 2 * dx, z + 2 * dz, along);
  if (kPrev === 2 && kNext === 2) return OVERPASS_HEIGHT;
  if (kPrev === 2 || kNext === 2) return OVERPASS_HEIGHT * 0.5;
  return 0;
}

export function roadHeight(city: TransportGrid, x: number, z: number, along: boolean): number {
  const tx = Math.round(x);
  const tz = Math.round(z);
  if (!(tx >= 0 && tx < N && tz >= 0 && tz < N)) return 0;
  const i = tz * N + tx;
  if (!isStreet(city.type[i])) return 0;
  const c = city.crossing?.[i] || 0;
  if (c) {
    if ((c === 2) !== along) return 0;
  } else if (cellKind(city, tx, tz, along) === 0) {
    return 0;
  }
  const dx = along ? 1 : 0;
  const dz = along ? 0 : 1;
  const y0 = seamHeight(city, tx - dx, tz - dz, along);
  const y1 = seamHeight(city, tx, tz, along);
  if (!c && y0 === 0 && y1 === 0) return 0;
  const s = Math.max(-0.5, Math.min(0.5, along ? x - tx : z - tz));
  if (!c) return y0 + (y1 - y0) * (s + 0.5);
  if (y0 === OVERPASS_HEIGHT && y1 === OVERPASS_HEIGHT) return OVERPASS_HEIGHT;
  if (s < -CENTER_HALF) {
    return y0 + (OVERPASS_HEIGHT - y0) * ((s + 0.5) / (0.5 - CENTER_HALF));
  }
  if (s > CENTER_HALF) {
    return OVERPASS_HEIGHT + (y1 - OVERPASS_HEIGHT) * ((s - CENTER_HALF) / (0.5 - CENTER_HALF));
  }
  return OVERPASS_HEIGHT;
}

function addLocal(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a: number,
  y: number,
  o: number,
  lenA: number,
  h: number,
  lenO: number,
  color: number,
  rot: T.Quaternion | null = null,
): void {
  if (along) b.add(shape, x + a, y, z + o, lenA, h, lenO, color, 0, rot);
  else b.add(shape, x + o, y, z + a, lenO, h, lenA, color, 0, rot);
}

function slopeQuat(along: boolean, theta: number): T.Quaternion | null {
  if (theta === 0) return null;
  return along
    ? new T.Quaternion().setFromAxisAngle(AXIS_Z, theta)
    : new T.Quaternion().setFromAxisAngle(AXIS_X, -theta);
}

function emitSpan(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a0: number,
  a1: number,
  ySurf0: number,
  ySurf1: number,
  yOff: number,
  o: number,
  thick: number,
  width: number,
  color: number,
  extend = 0.012,
): void {
  const da = a1 - a0;
  const dy = ySurf1 - ySurf0;
  const slopeLen = Math.hypot(da, dy);
  const cos = da / slopeLen;
  const sin = dy / slopeLen;
  const aMid = (a0 + a1) * 0.5 - sin * yOff;
  const yMid = (ySurf0 + ySurf1) * 0.5 + cos * yOff;
  const rot = slopeQuat(along, dy === 0 ? 0 : Math.atan2(dy, da));
  addLocal(
    b,
    x,
    z,
    along,
    shape,
    aMid,
    yMid,
    o,
    slopeLen + (dy === 0 ? 0 : extend),
    thick,
    width,
    color,
    rot,
  );
}

function emitPatch(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a: number,
  a0: number,
  a1: number,
  ySurf0: number,
  ySurf1: number,
  yOff: number,
  o: number,
  len: number,
  thick: number,
  width: number,
  color: number,
): void {
  const da = a1 - a0;
  const dy = ySurf1 - ySurf0;
  const slopeLen = Math.hypot(da, dy);
  const cos = da / slopeLen;
  const sin = dy / slopeLen;
  const t = (a - a0) / da;
  const ySurf = ySurf0 + dy * t;
  const rot = slopeQuat(along, dy === 0 ? 0 : Math.atan2(dy, da));
  addLocal(
    b,
    x,
    z,
    along,
    shape,
    a - sin * yOff,
    ySurf + cos * yOff,
    o,
    len,
    thick,
    width,
    color,
    rot,
  );
}

function emitWedge(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  aMid: number,
  yBase: number,
  spanLen: number,
  height: number,
  width: number,
  highPlus: boolean,
  color: number,
): void {
  if (height <= 0.002) return;
  const angle = along ? (highPlus ? -Math.PI / 2 : Math.PI / 2) : highPlus ? Math.PI : 0;
  const wx = along ? x + aMid : x;
  const wz = along ? z : z + aMid;
  b.add('wedge', wx, yBase + height * 0.5, wz, width, height, spanLen, color, angle);
}

function emitDeckSegment(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  t: number,
  along: boolean,
  a0: number,
  a1: number,
  y0: number,
  y1: number,
  elevated: boolean,
  lod: number,
): void {
  const flatTop = t === 1 ? 0.054 : 0.07;
  const ySurf0 = flatTop + y0;
  const ySurf1 = flatTop + y1;
  const tar = t === 1 ? TAR_ROAD : TAR_ARTERIAL;
  const roadW = t === 1 ? 0.57 : 0.94;
  const deckW = t === 1 ? 0.82 : 0.98;
  const curbO = t === 1 ? 0.34 : 0.454;
  const girderO = t === 1 ? 0.365 : 0.468;
  const asphaltThick = t === 1 ? 0.018 : 0.046;
  const deckThick = elevated ? (t === 1 ? 0.068 : 0.06) : 0.036;

  emitSpan(
    b,
    x,
    z,
    along,
    'asphalt',
    a0,
    a1,
    ySurf0,
    ySurf1,
    -asphaltThick * 0.5,
    0,
    asphaltThick,
    roadW,
    tar,
  );
  emitSpan(
    b,
    x,
    z,
    along,
    'box',
    a0,
    a1,
    ySurf0,
    ySurf1,
    -asphaltThick - deckThick * 0.5,
    0,
    deckThick,
    deckW,
    CONCRETE_DECK,
  );

  for (const side of [-1, 1]) {
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      a0,
      a1,
      ySurf0,
      ySurf1,
      0.04,
      side * curbO,
      0.088,
      0.043,
      BARRIER,
    );
    if (lod < 2) {
      emitSpan(
        b,
        x,
        z,
        along,
        'box',
        a0,
        a1,
        ySurf0,
        ySurf1,
        0.088,
        side * curbO,
        0.016,
        0.032,
        STEEL_GIRDER,
      );
    }
    if (elevated) {
      emitSpan(
        b,
        x,
        z,
        along,
        'box',
        a0,
        a1,
        ySurf0,
        ySurf1,
        -0.046,
        side * girderO,
        0.092,
        0.052,
        STEEL_GIRDER,
      );
      if (lod < 2) {
        emitSpan(
          b,
          x,
          z,
          along,
          'box',
          a0,
          a1,
          ySurf0,
          ySurf1,
          -0.094,
          side * girderO,
          0.018,
          0.066,
          STEEL_DARK,
        );
      }
    } else {
      emitSpan(
        b,
        x,
        z,
        along,
        'box',
        a0,
        a1,
        ySurf0,
        ySurf1,
        -0.024,
        side * girderO,
        0.052,
        0.042,
        CONCRETE_RIB,
      );
    }
  }

  if (lod === 2) return;

  const edgeO = t === 1 ? 0.257 : 0.407;
  const edgeCol = t === 1 ? WHITE_ROAD : WHITE_INFRA;
  for (const side of [-1, 1]) {
    if (lod === 0 || t !== 1) {
      emitSpan(
        b,
        x,
        z,
        along,
        'box',
        a0,
        a1,
        ySurf0,
        ySurf1,
        0.003,
        side * edgeO,
        0.006,
        0.014,
        edgeCol,
        0.006,
      );
    }
    if (t === 13 || t === 14) {
      for (let k = -1; k <= 1; k++) {
        const ac = k * 0.333;
        if (ac >= a0 + 0.08 && ac <= a1 - 0.08) {
          emitPatch(
            b,
            x,
            z,
            along,
            'box',
            ac,
            a0,
            a1,
            ySurf0,
            ySurf1,
            0.004,
            side * 0.213,
            0.163,
            0.008,
            0.018,
            WHITE_INFRA,
          );
        }
      }
    }
  }

  if (t === 1) {
    for (let j = -1; j <= 1; j++) {
      const ac = j / 3;
      if (ac >= a0 + 0.08 && ac <= a1 - 0.08) {
        emitPatch(
          b,
          x,
          z,
          along,
          'box',
          ac,
          a0,
          a1,
          ySurf0,
          ySurf1,
          0.003,
          0,
          0.171,
          0.006,
          0.021,
          YELLOW_DASH,
        );
      }
    }
  } else if (t === 12) {
    const mid = (a0 + a1) * 0.5;
    if (a1 - a0 >= 0.42 && Math.abs(mid) < 0.05) {
      const sign = (city.dir?.[i] ?? 0) >= 2 ? -1 : 1;
      const sc = a1 - a0 < 0.9 ? 0.68 : 1;
      emitPatch(
        b,
        x,
        z,
        along,
        'box',
        -sign * 0.07 * sc,
        a0,
        a1,
        ySurf0,
        ySurf1,
        0.005,
        0,
        0.44 * sc,
        0.01,
        0.059 * sc,
        WHITE_INFRA,
      );
      for (let k = 0; k < 5; k++) {
        emitPatch(
          b,
          x,
          z,
          along,
          'box',
          sign * (0.087 + k * 0.04) * sc,
          a0,
          a1,
          ySurf0,
          ySurf1,
          0.005,
          0,
          0.044 * sc,
          0.011,
          (0.272 - k * 0.052) * sc,
          WHITE_INFRA,
        );
      }
    }
  } else {
    const medCol = t === 13 ? GREEN_MEDIAN : YELLOW_DIVIDER;
    const medW = t === 13 ? 0.076 : 0.045;
    emitSpan(b, x, z, along, 'box', a0, a1, ySurf0, ySurf1, 0.012, 0, 0.027, medW, medCol, 0.006);
  }
}

function emitEmbankment(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  t: number,
  a0: number,
  a1: number,
  y0: number,
  y1: number,
  lod: number,
): void {
  const flatTop = t === 1 ? 0.054 : 0.07;
  const deckDrop = (t === 1 ? 0.018 : 0.046) + 0.024;
  const h0 = Math.max(0, flatTop + y0 - deckDrop);
  const h1 = Math.max(0, flatTop + y1 - deckDrop);
  const span = a1 - a0;
  const aMid = (a0 + a1) * 0.5;
  const wallW = t === 1 ? 0.78 : 0.94;
  const hBase = Math.min(h0, h1);
  if (hBase > 0.004) {
    addLocal(b, x, z, along, 'box', aMid, hBase * 0.5, 0, span, hBase, wallW, CONCRETE_WALL);
  }
  const dh = Math.abs(h1 - h0);
  if (dh > 0.004) {
    emitWedge(b, x, z, along, aMid, hBase, span, dh, wallW, h1 > h0, CONCRETE_WALL);
  }
  if (t === 1 && span >= 0.95) {
    addLocal(b, x, z, along, 'paving', aMid, 0.018, 0, span, 0.043, 0.83, PAVING);
  }
  if (lod === 0 && span >= 0.95) {
    for (const pa of [-0.32, 0.32]) {
      const hp = h0 + (h1 - h0) * (pa + 0.5);
      if (hp > 0.08) {
        addLocal(b, x, z, along, 'box', pa, hp * 0.5, 0, 0.055, hp, wallW + 0.026, CONCRETE_RIB);
      }
    }
  }
}

function emitPiers(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  a: number,
  deckBot: number,
  baseY: number,
  deckW: number,
  pierO: number,
  lod: number,
): void {
  const h = deckBot - baseY;
  if (h <= 0.02) return;
  for (const side of [-1, 1]) {
    addLocal(
      b,
      x,
      z,
      along,
      'box',
      a,
      baseY + h * 0.5,
      side * pierO,
      0.095,
      h,
      0.095,
      CONCRETE_DECK,
    );
    if (lod === 0) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        a,
        baseY + 0.025,
        side * pierO,
        0.125,
        0.05,
        0.125,
        CONCRETE_RIB,
      );
    }
  }
  addLocal(b, x, z, along, 'box', a, deckBot - 0.024, 0, 0.11, 0.048, deckW + 0.02, CONCRETE_RIB);
}

function emitAbutment(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  dir: number,
  deckBot: number,
  baseY: number,
  deckW: number,
  lod: number,
): void {
  const a = dir * 0.435;
  const h = deckBot - baseY;
  if (h <= 0.02) return;
  addLocal(b, x, z, along, 'box', a, baseY + h * 0.5, 0, 0.13, h, deckW + 0.02, CONCRETE_ABUT);
  addLocal(
    b,
    x,
    z,
    along,
    'box',
    dir * 0.425,
    deckBot - 0.018,
    0,
    0.15,
    0.036,
    deckW + 0.04,
    STEEL_GIRDER,
  );
  if (lod === 0) {
    for (const side of [-1, 1]) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        dir * 0.44,
        baseY + h * 0.42,
        side * (deckW * 0.5 + 0.022),
        0.11,
        h * 0.84,
        0.04,
        CONCRETE_RIB,
      );
    }
  }
}

export function overpass(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  lod: number,
): boolean {
  const t = city.type[i];
  if (!isStreet(t)) return false;

  const c = city.crossing?.[i] || 0;
  let along = false;
  let y0 = 0;
  let y1 = 0;

  if (c) {
    along = c === 2;
    const dx = along ? 1 : 0;
    const dz = along ? 0 : 1;
    y0 = seamHeight(city, x - dx, z - dz, along);
    y1 = seamHeight(city, x, z, along);
  } else {
    let found = false;
    for (const candidate of [true, false]) {
      if (cellKind(city, x, z, candidate) !== 1) continue;
      const dx = candidate ? 1 : 0;
      const dz = candidate ? 0 : 1;
      const s0 = seamHeight(city, x - dx, z - dz, candidate);
      const s1 = seamHeight(city, x, z, candidate);
      if (s0 > 0 || s1 > 0) {
        along = candidate;
        y0 = s0;
        y1 = s1;
        found = true;
        break;
      }
    }
    if (!found) return false;
  }

  const flatTop = t === 1 ? 0.054 : 0.07;
  const deckW = t === 1 ? 0.82 : 0.98;
  const pierO = t === 1 ? 0.33 : 0.42;
  const curbO = t === 1 ? 0.34 : 0.454;
  const baseY = terrainOf(city).water(x, z) ? -0.28 : -0.01;
  const deckBot = flatTop + OVERPASS_HEIGHT - (t === 1 ? 0.086 : 0.106);

  if (!c) {
    const isViaduct = y0 === OVERPASS_HEIGHT && y1 === OVERPASS_HEIGHT;
    emitDeckSegment(b, city, x, z, i, t, along, -0.5, 0.5, y0, y1, isViaduct, lod);
    if (isViaduct) {
      emitPiers(b, x, z, along, 0, deckBot, baseY, deckW, pierO, lod);
    } else {
      emitEmbankment(b, x, z, along, t, -0.5, 0.5, y0, y1, lod);
    }
    return true;
  }

  const flatStart = y0 === OVERPASS_HEIGHT ? -0.5 : -CENTER_HALF;
  const flatEnd = y1 === OVERPASS_HEIGHT ? 0.5 : CENTER_HALF;

  if (y0 < OVERPASS_HEIGHT) {
    emitDeckSegment(
      b,
      city,
      x,
      z,
      i,
      t,
      along,
      -0.5,
      -CENTER_HALF,
      y0,
      OVERPASS_HEIGHT,
      false,
      lod,
    );
    emitEmbankment(b, x, z, along, t, -0.5, -0.34, y0, OVERPASS_HEIGHT * 0.57, lod);
  }
  emitDeckSegment(
    b,
    city,
    x,
    z,
    i,
    t,
    along,
    flatStart,
    flatEnd,
    OVERPASS_HEIGHT,
    OVERPASS_HEIGHT,
    true,
    lod,
  );
  if (y1 < OVERPASS_HEIGHT) {
    emitDeckSegment(b, city, x, z, i, t, along, CENTER_HALF, 0.5, OVERPASS_HEIGHT, y1, false, lod);
    emitEmbankment(b, x, z, along, t, 0.34, 0.5, OVERPASS_HEIGHT * 0.57, y1, lod);
  }

  const dx = along ? 1 : 0;
  const dz = along ? 0 : 1;
  for (const dir of [-1, 1]) {
    const edgeY = dir === -1 ? y0 : y1;
    const nx = x + dir * dx;
    const nz = z + dir * dz;
    const nk = cellKind(city, nx, nz, along);
    if (edgeY < OVERPASS_HEIGHT) {
      const colTop = flatTop + OVERPASS_HEIGHT * 0.5 - 0.05;
      for (const side of [-1, 1]) {
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          dir * 0.36,
          (baseY + colTop) * 0.5,
          side * pierO,
          0.07,
          colTop - baseY,
          0.07,
          CONCRETE_DECK,
        );
      }
      continue;
    }
    const farSeam =
      nk === 1
        ? seamHeight(city, nx + (dir === 1 ? 0 : -dx), nz + (dir === 1 ? 0 : -dz), along)
        : 0;
    if (nk === 2 || farSeam === OVERPASS_HEIGHT) {
      emitPiers(b, x, z, along, dir * 0.44, deckBot, baseY, deckW, pierO, lod);
    } else {
      emitAbutment(b, x, z, along, dir, deckBot, baseY, deckW, lod);
    }
  }

  if (lod === 0) {
    const lampY = flatTop + OVERPASS_HEIGHT;
    for (const side of [-1, 1]) {
      addLocal(b, x, z, along, 'box', 0, lampY + 0.19, side * curbO, 0.024, 0.32, 0.024, 0x465264);
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        0,
        lampY + 0.355,
        side * (curbO - 0.022),
        0.024,
        0.02,
        0.064,
        0x465264,
      );
      addLocal(
        b,
        x,
        z,
        along,
        'lamp',
        0,
        lampY + 0.348,
        side * (curbO - 0.052),
        0.05,
        0.042,
        0.05,
        0xfff2b8,
      );
    }
  }

  return true;
}
