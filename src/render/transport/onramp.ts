import { N } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';
import { isStreet } from './transport.ts';
import type { TransportGrid } from './transport.ts';

const TAR = 0x425270;
const WHITE = 0xfefef2;
const CONCRETE = 0xb8c2ca;
const GANTRY_STEEL = 0x5c6b7a;
const SIGN_GREEN = 0x1d8a52;

const isHighway = (t: number): boolean => t === 14 || t === 47;
const isLocalRoad = (t: number): boolean => t === 1 || t === 12 || t === 13;

/**
 * Adds swept acceleration/deceleration slip onramps, white chevron gore
 * islands, and an overhead green highway directional gantry wherever a local
 * street, one-way, or avenue connects to a Freeway (14) or Mega highway (47).
 */
export function drawFreewayOnramps(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  t: number,
  lod: number,
): void {
  if (!isHighway(t) || city.crossing?.[i]) return;
  const e = x < N - 1 ? city.type[i + 1] : 0;
  const w = x > 0 ? city.type[i - 1] : 0;
  const s = z < N - 1 ? city.type[i + N] : 0;
  const n = z > 0 ? city.type[i - N] : 0;

  const hwyEW = isHighway(e) || isHighway(w);
  const hwyNS = isHighway(n) || isHighway(s);
  if (hwyEW && hwyNS) return;
  const along = hwyEW || !hwyNS;

  // Check which perpendicular sides have a local road connecting to this highway.
  const sides: number[] = [];
  if (along) {
    if (isLocalRoad(n)) sides.push(-1);
    if (isLocalRoad(s)) sides.push(1);
  } else {
    if (isLocalRoad(w)) sides.push(-1);
    if (isLocalRoad(e)) sides.push(1);
  }
  if (!sides.length) return;

  const place = (a: number, y: number, o: number, len: number, h: number, wid: number, col: number, angle = 0, shape = 'box'): void => {
    if (along) b.add(shape, x + a, y, z + o, len, h, wid, col, angle);
    else b.add(shape, x + o, y, z + a, wid, h, len, col, angle);
  };

  for (const side of sides) {
    // Swept onramp / offramp deceleration & acceleration taper flares on both sides of the branch.
    for (const dir of [-1, 1]) {
      const flareAngle = (along ? -1 : 1) * side * dir * 0.42;
      // Asphalt slip-ramp apron flaring smoothly between the branch road and highway shoulder.
      place(dir * 0.34, 0.045, side * 0.44, 0.44, 0.048, 0.24, TAR, flareAngle, 'asphalt');
      if (lod < 2) {
        // Tapered concrete ramp curb & white gore chevron divider marking.
        place(dir * 0.4, 0.095, side * 0.49, 0.32, 0.068, 0.034, CONCRETE, flareAngle);
        place(dir * 0.28, 0.075, side * 0.41, 0.22, 0.008, 0.016, WHITE, flareAngle);
        // Merge arrow on the acceleration lane.
        place(dir * 0.36, 0.076, side * 0.35, 0.12, 0.008, 0.036, WHITE);
      }
    }
  }

  // Overhead green highway exit/onramp gantry spanning the highway at lod 0.
  if (lod === 0 && (isStreet(along ? e : s) || isStreet(along ? w : n))) {
    const gx = along ? -0.34 : 0;
    for (const side of [-1, 1]) {
      place(gx, 0.34, side * 0.47, 0.042, 0.56, 0.042, GANTRY_STEEL);
    }
    place(gx, 0.62, 0, 0.04, 0.042, 0.98, GANTRY_STEEL);
    place(gx + 0.022, 0.62, sides[0] * 0.2, 0.018, 0.14, 0.34, SIGN_GREEN);
    place(gx + 0.034, 0.62, sides[0] * 0.2, 0.008, 0.026, 0.22, WHITE);
  }
}
