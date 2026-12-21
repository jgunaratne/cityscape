import * as T from 'three';
import { N, terrainOf } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';
import { isStreet } from './transport.ts';
import type { TransportGrid } from './transport.ts';

export const HILL_TUNNEL_ELEV = 1.6;

const TAR_ROAD = 0x536077;
const TAR_ARTERIAL = 0x425270;
const TAR_MEGA = 0x384660;
const WHITE = 0xfefef2;
const YELLOW = 0xffc140;
const CONCRETE = 0xa9b3bc;
const PORTAL_DARK = 0x141922;
const EMBANKMENT = 0x8e99a3;

export function isHillTunnel(city: TransportGrid, x: number, z: number, t: number): boolean {
  if (!isStreet(t)) return false;
  const terrain = terrainOf(city);
  return !terrain.water(x, z) && terrain.elevation(x, z) >= HILL_TUNNEL_ELEV;
}

/**
 * Shared deck-base elevation for graded hillside roads and curved hillside
 * roads so straight, curved, and flat tiles meet with zero vertical seam and
 * uphill cross-slopes never poke through wide highways.
 * Returns the base Y where a standard road deck (top at `base + 0.070`) sits.
 */
export function roadDeckHeight(
  elevFn: (x: number, z: number) => number,
  wx: number,
  wz: number,
  nx: number,
  nz: number,
  width: number,
): number {
  const hw = width * 0.48;
  const hCenter = Math.max(0, elevFn(wx, wz));
  const hLeft = Math.max(0, elevFn(wx - nx * hw, wz - nz * hw));
  const hRight = Math.max(0, elevFn(wx + nx * hw, wz + nz * hw));
  return Math.max(hCenter, hLeft, hRight);
}

/**
 * Draws a continuous multi-segment graded road following hillside elevation
 * smoothly across the tile without stair-step seams or terrain poke-through.
 */
export function drawGradedRoad(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  t: number,
  along: boolean,
  elevFn: (x: number, z: number) => number,
  lod: number,
): void {
  const segs = lod === 2 ? 2 : 4;
  const du = 1 / segs;
  const isLocal = t === 1;
  const isMega = t === 47;
  const isFreeway = t === 14;
  const isAvenue = t === 13;
  const width = isLocal ? 0.58 : isMega ? 1.0 : 0.94;
  const asphalt = isLocal ? TAR_ROAD : isMega ? TAR_MEGA : TAR_ARTERIAL;
  const pitchAxis = along ? new T.Vector3(0, 0, 1) : new T.Vector3(-1, 0, 0);
  const prevLift = b.lift || 0;
  const prevPitch = b.pitch || null;

  const sampleH = (u: number): number => {
    const wx = along ? x + u : x;
    const wz = along ? z : z + u;
    // Match curved and flat road deck tops (base + 0.070; here asphalt top is hm + 0.050).
    return roadDeckHeight(elevFn, wx, wz, along ? 0 : 1, along ? 1 : 0, width) + 0.02;
  };

  for (let s = 0; s < segs; s++) {
    const u0 = -0.5 + s * du;
    const u1 = u0 + du;
    const um = (u0 + u1) * 0.5;
    const h0 = sampleH(u0);
    const h1 = sampleH(u1);
    const hm = (h0 + h1) * 0.5;
    const dh = h1 - h0;
    const segLen = Math.hypot(du, dh) + 0.032;
    const angle = Math.atan2(dh, du);
    const cx = along ? x + um : x;
    const cz = along ? z : z + um;

    // Continuous pitched embankment skirt beneath the deck (never pokes through
    // the downhill half of the sloped asphalt or forms flat stair-steps).
    const hw = width * 0.5;
    const minSide = Math.min(
      Math.max(0, elevFn(along ? cx : cx - hw, along ? cz - hw : cz)),
      Math.max(0, elevFn(along ? cx : cx + hw, along ? cz + hw : cz)),
      h0,
      h1,
    );
    const baseBot = Math.max(-0.2, minSide - 0.55);
    const embH = Math.max(0.08, hm - baseBot);

    // Tilted asphalt deck, pitched embankment, and lane markings.
    b.lift = hm;
    b.pitch = { axis: pitchAxis, angle, x: cx, y: hm, z: cz };
    const place = (o: number, dy: number, w: number, h: number, d: number, col: number, shape = 'box'): void => {
      if (along) b.add(shape, cx, dy, cz + o, w, h, d, col);
      else b.add(shape, cx + o, dy, cz, d, h, w, col);
    };
    place(0, 0.002 - embH * 0.5, segLen + 0.01, embH, width + 0.02, EMBANKMENT, 'box');
    place(0, 0.026, segLen, 0.048, width, asphalt, 'asphalt');

    if (lod < 2) {
      if (isLocal) {
        if (s % 2 === 0) place(0, 0.054, segLen * 0.55, 0.008, 0.032, 0xffe091);
        for (const side of [-1, 1]) place(side * 0.305, 0.04, segLen, 0.03, 0.06, 0xc7c9bb);
      } else if (isMega) {
        for (const side of [-1, 1]) {
          place(side * 0.482, 0.092, segLen, 0.088, 0.036, 0xced4d5);
          place(side * 0.452, 0.053, segLen, 0.007, 0.011, WHITE);
          if (s % 2 === 0) {
            for (const lane of [0.145, 0.252, 0.359]) {
              place(side * lane, 0.053, segLen * 0.55, 0.008, 0.012, WHITE);
            }
          }
          place(side * 0.034, 0.054, segLen, 0.009, 0.012, YELLOW);
        }
        place(0, 0.084, segLen, 0.068, 0.04, 0xb8c2ca);
      } else {
        for (const side of [-1, 1]) {
          if (isFreeway) place(side * 0.454, 0.09, segLen, 0.084, 0.042, 0xced4d5);
          place(side * 0.407, 0.053, segLen, 0.007, 0.014, WHITE);
          if (t !== 12 && s % 2 === 0) {
            place(side * 0.213, 0.053, segLen * 0.55, 0.008, 0.018, WHITE);
          }
        }
        if (t !== 12) {
          place(0, 0.06, segLen, 0.026, isAvenue ? 0.076 : 0.045, isAvenue ? 0x8bb83e : YELLOW);
        }
      }
    }
  }

  b.lift = prevLift;
  b.pitch = prevPitch;
}

/**
 * Draws concrete arched tunnel portals where a road enters/exits high hill
 * terrain (`elev >= HILL_TUNNEL_ELEV`), while hiding the interior road under
 * the hillcrest.
 */
export function drawHillTunnel(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  t: number,
  along: boolean,
  elevFn: (x: number, z: number) => number,
  lod: number,
): void {
  const prevLift = b.lift || 0;
  const prevPitch = b.pitch || null;
  b.lift = 0;
  b.pitch = null;

  const isLocal = t === 1;
  const isMega = t === 47;
  const isFreeway = t === 14;
  const isAvenue = t === 13;
  const width = isLocal ? 0.58 : isMega ? 1.0 : 0.94;
  const asphalt = isLocal ? TAR_ROAD : isMega ? TAR_MEGA : TAR_ARTERIAL;

  // Semi-transparent x-ray overlay preserving the original road's exact style
  // (asphalt color, width, curbs/barriers, lane dashes, and median) through the hill.
  const ghostY = Math.max(0.25, HILL_TUNNEL_ELEV - 0.14);
  const placeGhost = (o: number, dy: number, len: number, h: number, w: number, col: number, a = 0): void => {
    if (along) b.add('tunnelGhost', x + a, ghostY + dy, z + o, len, h, w, col);
    else b.add('tunnelGhost', x + o, ghostY + dy, z + a, w, h, len, col);
  };
  placeGhost(0, 0, 1.0, 0.045, width, asphalt);
  if (lod < 2) {
    if (isLocal) {
      for (const side of [-1, 1]) placeGhost(side * 0.305, 0.018, 1.0, 0.025, 0.06, 0xc7c9bb);
      for (const a of [-0.25, 0.25]) placeGhost(0, 0.028, 0.26, 0.01, 0.032, 0xffe091, a);
    } else if (isMega) {
      for (const side of [-1, 1]) {
        placeGhost(side * 0.482, 0.055, 1.0, 0.075, 0.036, 0xced4d5);
        placeGhost(side * 0.452, 0.028, 1.0, 0.01, 0.012, WHITE);
        for (const lane of [0.145, 0.252, 0.359]) {
          for (const a of [-0.25, 0.25]) placeGhost(side * lane, 0.028, 0.24, 0.01, 0.014, WHITE, a);
        }
        placeGhost(side * 0.034, 0.029, 1.0, 0.01, 0.014, YELLOW);
      }
      placeGhost(0, 0.048, 1.0, 0.06, 0.04, 0xb8c2ca);
    } else {
      for (const side of [-1, 1]) {
        if (isFreeway) placeGhost(side * 0.454, 0.052, 1.0, 0.072, 0.042, 0xced4d5);
        placeGhost(side * 0.407, 0.028, 1.0, 0.01, 0.016, WHITE);
        if (t !== 12) {
          for (const a of [-0.25, 0.25]) placeGhost(side * 0.213, 0.028, 0.26, 0.01, 0.018, WHITE, a);
        }
      }
      if (t === 12) {
        placeGhost(0, 0.029, 0.38, 0.01, 0.055, WHITE);
      } else {
        placeGhost(0, 0.032, 1.0, 0.024, isAvenue ? 0.076 : 0.045, isAvenue ? 0x8bb83e : YELLOW);
      }
    }
  }
  // Also show perpendicular underground branches if a tunnel turns or intersects inside the hill.
  const perpDirs: readonly [number, number, number][] = along
    ? [
        [0, -1, -N],
        [0, 1, N],
      ]
    : [
        [-1, 0, -1],
        [1, 0, 1],
      ];
  for (const [pdx, pdz, pstep] of perpDirs) {
    const pnx = x + pdx;
    const pnz = z + pdz;
    if (pnx < 0 || pnx >= N || pnz < 0 || pnz >= N) continue;
    const pt = city.type[i + pstep];
    if (!isStreet(pt)) continue;
    const pw = pt === 1 ? 0.58 : pt === 47 ? 1.0 : 0.94;
    const pCol = pt === 1 ? TAR_ROAD : pt === 47 ? TAR_MEGA : TAR_ARTERIAL;
    if (along) {
      b.add('tunnelGhost', x, ghostY, z + pdz * 0.25, pw, 0.045, 0.5, pCol);
    } else {
      b.add('tunnelGhost', x + pdx * 0.25, ghostY, z, 0.5, 0.045, pw, pCol);
    }
  }

  const dirs: readonly [number, number, number][] = along
    ? [
        [-1, 0, -1],
        [1, 0, 1],
      ]
    : [
        [0, -1, -N],
        [0, 1, N],
      ];

  for (const [dx, dz, step] of dirs) {
    const nx = x + dx;
    const nz = z + dz;
    if (nx < 0 || nx >= N || nz < 0 || nz >= N) continue;
    const ni = i + step;
    const nt = city.type[ni];
    // Portal faces any open-air connecting road (or empty lower edge).
    const openNeighbor = isStreet(nt) && !isHillTunnel(city, nx, nz, nt);
    if (!openNeighbor) continue;

    // Position the portal right at the transition edge between open road and hillside.
    const edgeX = x + dx * 0.42;
    const edgeZ = z + dz * 0.42;
    const roadY = Math.max(0, elevFn(x + dx * 0.5, z + dz * 0.5)) + 0.03;

    const place = (a: number, y: number, o: number, len: number, h: number, w: number, col: number, shape = 'box'): void => {
      const px = along ? edgeX + a * dx : edgeX + o;
      const pz = along ? edgeZ + o : edgeZ + a * dz;
      if (along) b.add(shape, px, y, pz, len, h, w, col);
      else b.add(shape, px, y, pz, w, h, len, col);
    };

    // Short flat approach apron entering the portal.
    place(0.06, roadY + 0.025, 0, 0.28, 0.048, width, asphalt, 'asphalt');
    // Dark recessed tunnel opening.
    place(-0.04, roadY + 0.24, 0, 0.16, 0.42, width * 0.84, PORTAL_DARK);
    // Concrete portal headwall & lintel arch.
    place(0.0, roadY + 0.5, 0, 0.14, 0.16, width + 0.24, CONCRETE);
    for (const side of [-1, 1]) {
      place(0.0, roadY + 0.24, side * (width * 0.48), 0.16, 0.48, 0.14, CONCRETE);
      // Angled wing retaining walls hugging the hillside.
      if (lod < 2) {
        place(0.14, roadY + 0.16, side * (width * 0.54), 0.22, 0.3, 0.08, EMBANKMENT);
      }
    }
    // Portal beacon lights above the entrance.
    if (lod < 2) {
      place(0.08, roadY + 0.48, -width * 0.2, 0.04, 0.04, 0.05, 0x39ec9a, 'lamp');
      place(0.08, roadY + 0.48, width * 0.2, 0.04, 0.04, 0.05, 0xffc140, 'lamp');
    }
  }

  b.lift = prevLift;
  b.pitch = prevPitch;
}
