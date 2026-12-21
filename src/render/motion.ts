import { isAzure } from '../shared/util.ts';
import * as T from 'three';
import type { City } from '../shared/sim.ts';
import type { Terrain } from '../shared/world.ts';
import { freewayHeight } from './transport/freeway.ts';
import { isHillTunnel } from './transport/gradedRoad.ts';
import { viaductHeight } from './transport/viaduct.ts';
import { laneOffset } from './transport/transitions.ts';
import { rotateWheel } from './waterfront.ts';
import { SkyLife } from './skyLife.ts';
import { OrcaPods } from './orcas.ts';
import { ContainerShips } from './ships.ts';
import { hash, MID, N, river, terrainOf } from '../shared/world.ts';

import { Batches, Recipe } from './models.ts';
import { trainLines, streetPath, pointOnPath } from './transport/routes.ts';
import type { PathPoint, TrainLine, TransportPath } from './transport/routes.ts';
import { axis, isRail, isStreet, roadHeight } from './transport/transport.ts';

export interface CarRoute {
  path: TransportPath;
  low: number;
  high: number;
  r: number;
  t: number;
  bus: boolean;
  variantHash: number;
  paint: number;
  rail?: undefined;
  metro?: undefined;
}

export type MotionRoute = CarRoute | TrainLine;

export interface MotionTrain extends PathPoint {
  fast: boolean;
}

interface BirdFlock {
  cx: number;
  cz: number;
  rx: number;
  rz: number;
  y: number;
  count: number;
  speed: number;
}

interface BoatPath {
  cx: number;
  cz: number;
  rx: number;
  rz: number;
  cosT: number;
  sinT: number;
  omega: number;
  phase: number;
  scale: number;
  idx: number;
}

interface WaterFeatures {
  boats: BoatPath[];
  flocks: BirdFlock[];
}

const paints = [0xeff4f8, 0xffb618, 0x23a6e0, 0x283b51, 0xee453f, 0x65c6ac, 0xfff3db, 0xc77d48];
const hullColors = [0xfafcf8, 0x25496d, 0xe45740, 0x269492, 0xf2e7cd, 0x3b6078];
const sailAccents = [0xf9a42b, 0x3fb2e5, 0xee5544, 0xfffcf4, 0x57c4a1];
const white = 0xfffbee;
const darkTrim = 0x222c38;
const glassDark = 0x21374a;

// Reusable scratch objects to keep per-frame heap allocations near zero.
const _q = new T.Quaternion();
const _q2 = new T.Quaternion();
const _e = new T.Euler();
const _m = new T.Matrix4();
const _v = new T.Vector3();
const _s = new T.Vector3();
const _c = new T.Color();
const _cDayHead = new T.Color(0xcdd6c2);
const _cNightHead = new T.Color(0xfff6cf);
const _cDayTail = new T.Color(0x9a1e1d);
const _cNightTail = new T.Color(0xff2c22);
const _cHead = new T.Color();
const _cTail = new T.Color();

const MAX_HULLS = 24;
const MAX_SAILS = 48;

// Marina + moored boat exclusion zone: centered at x=80..87, z=84..86, plus red bridge at x=78.
function inMarinaOrBridge(x: number, z: number): boolean {
  if (x > 77.1 && x < 78.9 && z > 82.5 && z < 91.5) return true;
  if (x > 78.4 && x < 88.8 && z > 82.5 && z < 87.35) return true;
  return false;
}

// Build a tapered boat hull geometry (bow at +X, stern at -X, waterline at Y=0).
function createHullGeometry(): T.BufferGeometry {
  const stations = [
    [-0.5, 0.34, 0.075, 0.015, -0.055],
    [-0.22, 0.48, 0.07, 0.005, -0.075],
    [0.06, 0.5, 0.072, 0.005, -0.08],
    [0.32, 0.3, 0.086, 0.02, -0.055],
    [0.56, 0.0, 0.105, 0.055, 0.015],
  ];
  const pos: number[] = [];
  const idx: number[] = [];
  const ringPts = 5;
  for (const [x, w, yDeck, yChine, yKeel] of stations) {
    pos.push(x, yDeck, w, x, yChine, w * 0.65, x, yKeel, 0, x, yChine, -w * 0.65, x, yDeck, -w);
  }
  for (let s = 0; s < stations.length - 1; s++) {
    const a = s * ringPts;
    const b = (s + 1) * ringPts;
    for (let k = 0; k < ringPts - 1; k++) {
      idx.push(a + k, b + k, b + k + 1, a + k, b + k + 1, a + k + 1);
    }
    // Deck surface across top edge (indices 0 and 4).
    idx.push(a + 4, b + 4, b + 0, a + 4, b + 0, a + 0);
  }
  // Transom stern cap (station 0).
  idx.push(0, 4, 3, 0, 3, 2, 0, 2, 1);
  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.Float32BufferAttribute(pos, 3));
  geo.setIndex(idx);
  geo.computeVertexNormals();
  return geo;
}

// Build a cambered right-triangular sail (luff along x=0, foot toward -x).
function createSailGeometry(): T.BufferGeometry {
  const cols = 4;
  const rows = 4;
  const pos: number[] = [];
  const idx: number[] = [];
  for (let r = 0; r <= rows; r++) {
    const v = r / rows;
    const chord = 1 - v + 0.08 * Math.sin(v * Math.PI);
    for (let c = 0; c <= cols; c++) {
      const u = c / cols;
      const x = -u * chord;
      const y = v;
      const z = 0.14 * Math.sin(u * Math.PI) * Math.sin(v * Math.PI) * (1 - 0.25 * v);
      pos.push(x, y, z);
    }
  }
  const stride = cols + 1;
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const a = r * stride + c;
      const b = a + 1;
      const d = a + stride;
      const e = d + 1;
      idx.push(a, b, e, a, e, d);
    }
  }
  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.Float32BufferAttribute(pos, 3));
  geo.setIndex(idx);
  geo.computeVertexNormals();
  return geo;
}

// Transform local (lx, ly, lz) into world space around (ox, oy, oz) rotated by Y=rotY (cos=c, sin=s).
function localAdd(
  b: Recipe,
  shape: string,
  ox: number,
  oy: number,
  oz: number,
  c: number,
  s: number,
  rotY: number,
  lx: number,
  ly: number,
  lz: number,
  w: number,
  h: number,
  d: number,
  color: T.ColorRepresentation,
): void {
  b.add(shape, ox + lx * c + lz * s, oy + ly, oz - lx * s + lz * c, w, h, d, color, rotY);
}

function localAxle(
  b: Recipe,
  ox: number,
  oy: number,
  oz: number,
  c: number,
  s: number,
  rotY: number,
  lx: number,
  ly: number,
  width: number,
  diameter: number,
): void {
  _q.setFromEuler(_e.set(Math.PI / 2, rotY, 0, 'YXZ'));
  b.add('cylinder', ox + lx * c, oy + ly, oz - lx * s, diameter, width, diameter, 0x1d232b, 0, _q);
}

// A finite sample of commuters follows continuous streets, including curves.
function route(
  city: City,
  [x, z, r, t]: readonly [number, number, number, number, ...number[]],
): CarRoute {
  const i = z * N + x;
  const path = streetPath(city, i, axis(city, x, z, i, t), t);
  // Replace distance with travel time on road paths. Advancing the same clock
  // now leaves cars longer on crowded segments, including on elevated decks.
  let previous = 0,
    time = 0;
  for (let k = 0; k < path.ids.length; k++) {
    const j = path.ids[k],
      volume = (path.elevated?.[k] ? city.elevatedTraffic[j] : city.traffic[j]) / 100;
    const distance = path.ends[k] - previous;
    previous = path.ends[k];
    time += distance * (1 + 3.5 * volume * volume);
    path.ends[k] = time;
  }
  path.length = time;
  return {
    path,
    low: 0,
    high: path.length,
    r,
    t,
    bus: city.bus[i] > 0,
    variantHash: hash(x, z, 17),
    paint: paints[Math.floor(hash(z, x, 5) * paints.length)],
  };
}

function drawVehicle(
  b: Recipe,
  x: number,
  y: number,
  z: number,
  heading: number,
  c: number,
  s: number,
  kind: number,
  paint: number,
  variantHash: number,
  lod: number,
  lightsOn: boolean,
): void {
  let len = 0.27;
  let width = 0.118;
  let headY = 0.056;
  let tailY = 0.058;
  let lightZ = 0.04;

  // Choose archetype deterministically: 0=sedan, 1=hatchback, 2=SUV, 3=taxi, 4=pickup, 5=van/truck
  const vRoll = variantHash;
  const archetype =
    kind >= 14
      ? vRoll < 0.24
        ? 5
        : vRoll < 0.45
          ? 2
          : vRoll < 0.62
            ? 4
            : vRoll < 0.74
              ? 3
              : 0
      : vRoll < 0.28
        ? 0
        : vRoll < 0.48
          ? 1
          : vRoll < 0.65
            ? 2
            : vRoll < 0.78
              ? 3
              : vRoll < 0.9
                ? 4
                : 5;

  if (lod === 2) {
    const bodyCol = archetype === 3 ? 0xf6be18 : paint;
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.055, 0, 0.26, 0.075, 0.12, bodyCol);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.01, 0.1, 0, 0.13, 0.04, 0.1, glassDark);
    return;
  }

  if (archetype === 0) {
    // Sedan
    len = 0.27;
    width = 0.118;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.082, 0.022, width + 0.008, 0.044);
      localAxle(b, x, y, z, c, s, heading, -0.082, 0.022, width + 0.008, 0.044);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.03, 0, 0.274, 0.022, 0.114, darkTrim);
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.056, 0, 0.268, 0.044, width, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.012, 0.092, 0, 0.142, 0.04, 0.102, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.016, 0.116, 0, 0.106, 0.012, 0.098, paint);
  } else if (archetype === 1) {
    // Compact hatchback
    len = 0.215;
    width = 0.114;
    lightZ = 0.038;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.065, 0.022, width + 0.008, 0.044);
      localAxle(b, x, y, z, c, s, heading, -0.065, 0.022, width + 0.008, 0.044);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.03, 0, 0.218, 0.02, 0.112, darkTrim);
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.054, 0, 0.212, 0.042, width, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.02, 0.09, 0, 0.13, 0.042, 0.1, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.024, 0.115, 0, 0.104, 0.012, 0.096, paint);
  } else if (archetype === 2) {
    // SUV / Wagon with roof rails
    len = 0.275;
    width = 0.126;
    headY = 0.062;
    tailY = 0.064;
    lightZ = 0.044;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.084, 0.024, width + 0.008, 0.048);
      localAxle(b, x, y, z, c, s, heading, -0.084, 0.024, width + 0.008, 0.048);
      localAdd(
        b,
        'box',
        x,
        y,
        z,
        c,
        s,
        heading,
        0,
        0.034,
        0,
        0.278,
        0.026,
        width + 0.002,
        darkTrim,
      );
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.065, 0, 0.272, 0.048, width, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.022, 0.106, 0, 0.174, 0.044, 0.11, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.026, 0.132, 0, 0.156, 0.012, 0.106, paint);
    if (lod === 0) {
      for (const rz of [-0.038, 0.038]) {
        localAdd(b, 'box', x, y, z, c, s, heading, -0.026, 0.141, rz, 0.13, 0.008, 0.01, 0xcfd9e2);
      }
    }
  } else if (archetype === 3) {
    // City Taxi
    len = 0.265;
    width = 0.118;
    const cabYellow = 0xf6be18;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.08, 0.022, width + 0.008, 0.044);
      localAxle(b, x, y, z, c, s, heading, -0.08, 0.022, width + 0.008, 0.044);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.03, 0, 0.268, 0.022, 0.114, darkTrim);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.066, 0, 0.205, 0.012, 0.121, 0x1d2b3b);
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.056, 0, 0.262, 0.044, width, cabYellow);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.01, 0.092, 0, 0.14, 0.04, 0.102, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.014, 0.116, 0, 0.104, 0.012, 0.098, cabYellow);
    localAdd(
      b,
      lightsOn ? 'light' : 'box',
      x,
      y,
      z,
      c,
      s,
      heading,
      0.005,
      0.128,
      0,
      0.03,
      0.018,
      0.05,
      lightsOn ? 0xffe178 : 0xfff2b2,
    );
  } else if (archetype === 4) {
    // Pickup Truck
    len = 0.295;
    width = 0.126;
    headY = 0.062;
    tailY = 0.062;
    lightZ = 0.044;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.09, 0.024, width + 0.008, 0.048);
      localAxle(b, x, y, z, c, s, heading, -0.09, 0.024, width + 0.008, 0.048);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.034, 0, 0.298, 0.024, width, darkTrim);
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.064, 0, 0.292, 0.046, width, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.022, 0.104, 0, 0.088, 0.042, 0.11, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.02, 0.129, 0, 0.072, 0.012, 0.106, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.076, 0.088, 0, 0.116, 0.008, 0.098, 0x353c46);
    if (lod === 0 && variantHash > 0.84) {
      localAdd(b, 'box', x, y, z, c, s, heading, -0.076, 0.106, 0, 0.064, 0.032, 0.072, 0xc79259);
    }
  } else if (kind >= 14) {
    // Highway Box Truck
    len = 0.395;
    width = 0.136;
    headY = 0.058;
    tailY = 0.064;
    lightZ = 0.046;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.13, 0.025, width + 0.008, 0.05);
      localAxle(b, x, y, z, c, s, heading, -0.11, 0.025, width + 0.008, 0.05);
      localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.036, 0, 0.395, 0.024, 0.126, darkTrim);
    }
    localAdd(b, 'box', x, y, z, c, s, heading, 0.132, 0.084, 0, 0.106, 0.088, 0.128, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.158, 0.104, 0, 0.06, 0.038, 0.13, glassDark);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.116, 0.142, 0, 0.054, 0.028, 0.116, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.055, 0.108, 0, 0.264, 0.122, width, 0xf4f7fa);
    localAdd(
      b,
      'box',
      x,
      y,
      z,
      c,
      s,
      heading,
      -0.055,
      0.082,
      0,
      0.266,
      0.024,
      width + 0.003,
      paint,
    );
  } else {
    // Delivery Van
    len = 0.285;
    width = 0.126;
    headY = 0.056;
    tailY = 0.06;
    lightZ = 0.044;
    if (lod === 0) {
      localAxle(b, x, y, z, c, s, heading, 0.088, 0.023, width + 0.008, 0.046);
      localAxle(b, x, y, z, c, s, heading, -0.088, 0.023, width + 0.008, 0.046);
      localAdd(
        b,
        'box',
        x,
        y,
        z,
        c,
        s,
        heading,
        0,
        0.032,
        0,
        0.288,
        0.022,
        width - 0.004,
        darkTrim,
      );
    }
    localAdd(b, 'box', x, y, z, c, s, heading, -0.03, 0.094, 0, 0.194, 0.086, width, 0xf4f8fc);
    localAdd(b, 'box', x, y, z, c, s, heading, -0.03, 0.076, 0, 0.196, 0.02, width + 0.003, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.094, 0.072, 0, 0.068, 0.056, width - 0.004, paint);
    localAdd(b, 'box', x, y, z, c, s, heading, 0.086, 0.102, 0, 0.056, 0.038, 0.114, glassDark);
  }

  // Separated directional headlights (+X) and taillights (-X).
  const frontX = len * 0.505;
  const rearX = -len * 0.505;
  if (lightsOn) {
    for (const lz of [-lightZ, lightZ]) {
      localAdd(b, 'light', x, y, z, c, s, heading, frontX, headY, lz, 0.015, 0.018, 0.024, _cHead);
      localAdd(b, 'light', x, y, z, c, s, heading, rearX, tailY, lz, 0.014, 0.016, 0.024, _cTail);
    }
  } else if (lod === 0) {
    for (const lz of [-lightZ, lightZ]) {
      localAdd(b, 'box', x, y, z, c, s, heading, frontX, headY, lz, 0.012, 0.015, 0.022, 0xddeaf4);
      localAdd(b, 'box', x, y, z, c, s, heading, rearX, tailY, lz, 0.012, 0.014, 0.022, 0x9e2422);
    }
  }
}

function drawBus(
  b: Recipe,
  x: number,
  y: number,
  z: number,
  heading: number,
  c: number,
  s: number,
  lod: number,
  lightsOn: boolean,
): void {
  const len = 0.56;
  const width = 0.174;
  if (lod === 0) {
    localAxle(b, x, y, z, c, s, heading, 0.18, 0.029, width + 0.008, 0.058);
    localAxle(b, x, y, z, c, s, heading, -0.18, 0.029, width + 0.008, 0.058);
    localAdd(
      b,
      'box',
      x,
      y,
      z,
      c,
      s,
      heading,
      0,
      0.044,
      0,
      len + 0.004,
      0.032,
      width - 0.002,
      darkTrim,
    );
  }
  localAdd(b, 'box', x, y, z, c, s, heading, 0, 0.094, 0, len, 0.07, width, 0x1b88d6);
  localAdd(
    b,
    'box',
    x,
    y,
    z,
    c,
    s,
    heading,
    0,
    0.155,
    0,
    len - 0.01,
    0.056,
    width + 0.002,
    0x1b3042,
  );
  localAdd(
    b,
    'box',
    x,
    y,
    z,
    c,
    s,
    heading,
    0,
    0.196,
    0,
    len - 0.014,
    0.028,
    width - 0.006,
    0xf3f7fb,
  );

  if (lod === 0) {
    for (const ax of [-0.11, 0.11]) {
      localAdd(b, 'box', x, y, z, c, s, heading, ax, 0.218, 0, 0.11, 0.018, 0.1, 0xd6e0e8);
    }
  }
  if (lightsOn || lod === 0) {
    for (const wx of [-0.18, -0.06, 0.06, 0.18]) {
      localAdd(
        b,
        lightsOn ? 'light' : 'box',
        x,
        y,
        z,
        c,
        s,
        heading,
        wx,
        0.156,
        0,
        0.086,
        0.036,
        width + 0.005,
        lightsOn ? 0xffe49c : 0x4b87a8,
      );
    }
  }
  // Front destination sign.
  if (lightsOn || lod === 0) {
    localAdd(
      b,
      lightsOn ? 'light' : 'box',
      x,
      y,
      z,
      c,
      s,
      heading,
      0.278,
      0.181,
      0,
      0.012,
      0.018,
      0.112,
      lightsOn ? 0x7ef2ff : 0x4ec8e6,
    );
  }
  // Separated headlights & taillights.
  if (lightsOn || lod === 0) {
    for (const lz of [-0.058, 0.058]) {
      localAdd(
        b,
        lightsOn ? 'light' : 'box',
        x,
        y,
        z,
        c,
        s,
        heading,
        0.283,
        0.068,
        lz,
        0.015,
        0.02,
        0.026,
        lightsOn ? _cHead : 0xddeaf4,
      );
      localAdd(
        b,
        lightsOn ? 'light' : 'box',
        x,
        y,
        z,
        c,
        s,
        heading,
        -0.283,
        0.072,
        lz,
        0.015,
        0.018,
        0.026,
        lightsOn ? _cTail : 0xa62624,
      );
    }
  }
}

const STATION_DWELL = 1.6;

// Piecewise station-to-station train schedule with smooth braking, station
// dwell pauses, and through-running across intermediate stations.
export function trainMotion(
  path: TransportPath,
  t: number,
  rate: number,
  r: number,
  halfLength: number,
): { pos: number; forward: boolean; stopped: boolean } {
  const d = path.length;
  const minPos = path.loop ? 0 : Math.min(halfLength, d * 0.5);
  const maxPos = path.loop ? d : Math.max(minPos, d - halfLength);
  const span = Math.max(0.2, maxPos - minPos);
  const rawStops = path.stops;
  if (!rawStops || rawStops.length === 0) {
    const p = (r * 172 + t * rate) % (path.loop ? span : 2 * span);
    const forward = path.loop || p < span;
    const pos = (forward ? p : 2 * span - p) + minPos;
    return { pos, forward, stopped: false };
  }

  const stops: number[] = [];
  for (const s of rawStops) {
    const clamped = path.loop ? ((s % d) + d) % d : Math.max(minPos, Math.min(maxPos, s));
    if (!stops.some((u) => Math.abs(u - clamped) < 0.15)) stops.push(clamped);
  }
  stops.sort((a, b) => a - b);

  type Segment = {
    from: number;
    to: number;
    forward: boolean;
    duration: number;
    dwell: boolean;
  };
  const segs: Segment[] = [];
  const pushMove = (from: number, to: number, forward: boolean): void => {
    const dist = Math.abs(to - from);
    if (dist < 1e-4) return;
    // Slight extra time for smooth deceleration/acceleration around stops.
    segs.push({ from, to, forward, duration: dist / rate + 0.35, dwell: false });
  };
  const pushDwell = (at: number, forward: boolean): void => {
    segs.push({ from: at, to: at, forward, duration: STATION_DWELL, dwell: true });
  };

  if (path.loop) {
    for (let k = 0; k < stops.length; k++) {
      const a = stops[k];
      const next = stops[(k + 1) % stops.length];
      const target = next > a ? next : next + d;
      pushDwell(a, true);
      pushMove(a, target, true);
    }
  } else {
    const forwardPoints = [
      minPos,
      ...stops.filter((s) => s > minPos + 0.05 && s < maxPos - 0.05),
      maxPos,
    ];
    const startHasStop = stops.some((s) => Math.abs(s - minPos) <= 0.15);
    const endHasStop = stops.some((s) => Math.abs(s - maxPos) <= 0.15);
    if (startHasStop) pushDwell(minPos, true);
    for (let k = 0; k < forwardPoints.length - 1; k++) {
      pushMove(forwardPoints[k], forwardPoints[k + 1], true);
      if (k + 1 < forwardPoints.length - 1) pushDwell(forwardPoints[k + 1], true);
    }
    if (endHasStop) pushDwell(maxPos, false);
    for (let k = forwardPoints.length - 1; k > 0; k--) {
      pushMove(forwardPoints[k], forwardPoints[k - 1], false);
      if (k - 1 > 0) pushDwell(forwardPoints[k - 1], false);
    }
  }

  const total = segs.reduce((acc, seg) => acc + seg.duration, 0);
  if (total <= 0) return { pos: minPos, forward: true, stopped: true };
  let rem = (((t + r * 37) % total) + total) % total;
  for (const seg of segs) {
    if (rem <= seg.duration) {
      if (seg.dwell) return { pos: seg.from, forward: seg.forward, stopped: true };
      const u = Math.max(0, Math.min(1, rem / seg.duration));
      // Smooth ease-in / ease-out so the train brakes cleanly into stations.
      const eased = u * u * (3 - 2 * u);
      const raw = seg.from + (seg.to - seg.from) * eased;
      return {
        pos: path.loop ? ((raw % d) + d) % d : raw,
        forward: seg.forward,
        stopped: false,
      };
    }
    rem -= seg.duration;
  }
  return { pos: minPos, forward: true, stopped: false };
}

function drawTrain(
  b: Recipe,
  city: City,
  path: TransportPath,
  pos: number,
  forward: boolean,
  baseY: number,
  cars: number,
  metro: boolean,
  lod: number,
  lightsOn: boolean,
): void {
  const carLen = 0.64;
  const pitch = 0.71;
  const width = 0.232;
  const isMaglev = (path.maglev ?? 0) > 0;
  const bodyCol = isMaglev
    ? 0xf4f9ff
    : (path.express ?? 0) > 0
      ? 0xedf6fd
      : metro
        ? 0x9b6ae8
        : 0x15b8a8;
  const stripeCol = isMaglev
    ? 0x00c8ff
    : (path.express ?? 0) > 0
      ? 0xe33232
      : metro
        ? 0xf2ebff
        : 0xf4f8fb;
  const winCol = lightsOn ? (metro ? 0xf2dcff : 0xffe49c) : 0x569bb8;

  for (let idx = 0; idx < cars; idx++) {
    const off = ((cars - 1) * 0.5 - idx) * pitch;
    const {
      x: cx,
      z: cz,
      heading,
      underground,
      skyRail,
      index,
    } = pointOnPath(path, pos + (forward ? off : -off), forward, city);
    if (underground) continue;
    const c = Math.cos(heading),
      s = Math.sin(heading);
    const tileIndex = index ?? 0;
    const groundY = Math.max(0, terrainOf(city).elevation(cx, cz));
    const y =
      groundY +
      baseY +
      (isMaglev ? 0.045 : 0) +
      (skyRail ? viaductHeight(city, cx, cz, tileIndex) : 0);
    if (skyRail && city.railRamps[tileIndex]) {
      const before = viaductHeight(city, cx - 0.02 * c, cz + 0.02 * s, tileIndex);
      const after = viaductHeight(city, cx + 0.02 * c, cz - 0.02 * s, tileIndex);
      b.pitch = {
        x: cx,
        y,
        z: cz,
        axis: new T.Vector3(s, 0, c),
        angle: Math.atan((after - before) / 0.04),
      };
    }

    localAdd(b, 'box', cx, y, cz, c, s, heading, 0, 0.028, 0, 0.6, 0.036, 0.185, darkTrim);
    if (lod === 0) {
      for (const bx of [-0.21, -0.14, 0.14, 0.21]) {
        localAxle(b, cx, y, cz, c, s, heading, bx, 0.022, 0.2, 0.044);
      }
    }
    localAdd(b, 'box', cx, y, cz, c, s, heading, 0, 0.088, 0, carLen, 0.09, width, bodyCol);
    localAdd(
      b,
      'box',
      cx,
      y,
      cz,
      c,
      s,
      heading,
      0,
      0.14,
      0,
      carLen + 0.004,
      0.02,
      width + 0.004,
      stripeCol,
    );
    localAdd(
      b,
      'box',
      cx,
      y,
      cz,
      c,
      s,
      heading,
      0,
      0.178,
      0,
      carLen - 0.012,
      0.062,
      width - 0.004,
      glassDark,
    );
    localAdd(
      b,
      'box',
      cx,
      y,
      cz,
      c,
      s,
      heading,
      0,
      0.222,
      0,
      carLen - 0.028,
      0.024,
      width - 0.028,
      0xe8eff5,
    );

    if (lod < 2 && (lightsOn || lod === 0)) {
      for (const wx of [-0.21, -0.07, 0.07, 0.21]) {
        localAdd(
          b,
          lightsOn ? 'light' : 'box',
          cx,
          y,
          cz,
          c,
          s,
          heading,
          wx,
          0.178,
          0,
          0.086,
          0.04,
          width + 0.002,
          winCol,
        );
      }
    }
    if (lod === 0) {
      for (const ax of [-0.16, 0.16]) {
        localAdd(b, 'box', cx, y, cz, c, s, heading, ax, 0.242, 0, 0.12, 0.016, 0.11, 0x9aa7b6);
      }
      if (idx === 0) {
        // Compact pantograph frame on lead carriage roof.
        localAdd(b, 'box', cx, y, cz, c, s, heading, -0.03, 0.264, 0, 0.08, 0.028, 0.09, 0x4c5868);
        localAdd(b, 'box', cx, y, cz, c, s, heading, -0.03, 0.28, 0, 0.022, 0.01, 0.14, 0x738192);
      }
    }
    if (idx < cars - 1) {
      localAdd(b, 'box', cx, y, cz, c, s, heading, -0.355, 0.122, 0, 0.08, 0.142, 0.162, 0x29323e);
    }
    if (idx === 0) {
      // Streamlined front nose & directional twin headlights.
      localAdd(
        b,
        'box',
        cx,
        y,
        cz,
        c,
        s,
        heading,
        0.34,
        0.095,
        0,
        0.058,
        0.098,
        width - 0.018,
        bodyCol,
      );
      localAdd(
        b,
        'box',
        cx,
        y,
        cz,
        c,
        s,
        heading,
        0.33,
        0.174,
        0,
        0.052,
        0.062,
        width - 0.028,
        glassDark,
      );
      for (const lz of [-0.064, 0.064]) {
        localAdd(
          b,
          'light',
          cx,
          y,
          cz,
          c,
          s,
          heading,
          0.372,
          0.072,
          lz,
          0.018,
          0.024,
          0.028,
          lightsOn ? _cHead : 0xfff8dc,
        );
      }
    }
    if (idx === cars - 1) {
      // Rear tail endcap & directional twin red taillights.
      localAdd(
        b,
        'box',
        cx,
        y,
        cz,
        c,
        s,
        heading,
        -0.335,
        0.095,
        0,
        0.045,
        0.096,
        width - 0.018,
        bodyCol,
      );
      for (const lz of [-0.064, 0.064]) {
        localAdd(
          b,
          lightsOn ? 'light' : 'box',
          cx,
          y,
          cz,
          c,
          s,
          heading,
          -0.36,
          0.072,
          lz,
          0.018,
          0.022,
          0.028,
          lightsOn ? _cTail : 0xb52422,
        );
      }
    }
    b.pitch = null;
  }
}

function drawBird(
  b: Recipe,
  x: number,
  y: number,
  z: number,
  heading: number,
  bankAngle: number,
  flap: number,
  lod: number,
): void {
  const c = Math.cos(heading);
  const s = Math.sin(heading);
  if (lod === 0) {
    localAdd(b, 'box', x, y, z, c, s, heading, 0, 0, 0, 0.075, 0.018, 0.022, 0xfbfdff);
  }
  for (const side of [-1, 1]) {
    const roll = bankAngle + side * flap;
    _q.setFromEuler(_e.set(roll, heading, 0, 'YXZ'));
    const lz = side * 0.055;
    b.add(
      'box',
      x + lz * s,
      y + Math.sin(side * flap) * 0.042,
      z + lz * c,
      0.036,
      0.01,
      0.112,
      side > 0 ? 0xfbfdff : 0xeef5fa,
      0,
      _q,
    );
  }
}

const FLOCKS: readonly BirdFlock[] = [
  { cx: 56, cz: river(56), rx: 4.5, rz: 2.2, y: 2.85, count: 5, speed: 0.38 },
  { cx: 105, cz: river(105), rx: 5.0, rz: 2.3, y: 3.15, count: 6, speed: 0.34 },
  { cx: 132, cz: 133, rx: 5.8, rz: 3.2, y: 3.4, count: 5, speed: 0.31 },
];

function buildWaterFeatures(city: City | null): WaterFeatures {
  const bankFn = terrainOf(city).bank;
  const elevFn = terrainOf(city).elevation;
  const cx0 = Array.isArray(city?.center) && Number.isFinite(city.center[0]) ? city.center[0] : MID;
  const cz0 = Array.isArray(city?.center) && Number.isFinite(city.center[1]) ? city.center[1] : MID;

  const candidates: { x: number; z: number; b: number; score: number }[] = [];
  for (let z = 6; z <= N - 7; z += 4) {
    for (let x = 6; x <= N - 7; x += 4) {
      const b = bankFn(x, z);
      if (b < -0.9) {
        const distCenter = Math.hypot(x - cx0, z - cz0);
        candidates.push({ x, z, b, score: Math.min(3.5, -b) - distCenter * 0.06 });
      }
    }
  }
  candidates.sort((a, b) => b.score - a.score);

  const boats: BoatPath[] = [];
  const minSpacing = 14;
  for (const cand of candidates) {
    if (boats.length >= 16) break;
    if (boats.some((p) => Math.hypot(p.cx - cand.x, p.cz - cand.z) < minSpacing)) continue;

    let bestTheta = 0;
    let bestSpan = 0;
    for (let a = 0; a < 8; a++) {
      const theta = (a * Math.PI) / 8;
      const dx = Math.cos(theta),
        dz = Math.sin(theta);
      let span = 0;
      for (const dir of [-1, 1]) {
        for (let r = 1; r <= 6; r++) {
          const sx = cand.x + dx * dir * r;
          const sz = cand.z + dz * dir * r;
          if (sx < 2 || sx >= N - 2 || sz < 2 || sz >= N - 2 || bankFn(sx, sz) > -0.45) break;
          span += 1;
        }
      }
      if (span > bestSpan) {
        bestSpan = span;
        bestTheta = theta;
      }
    }

    const cosT = Math.cos(bestTheta),
      sinT = Math.sin(bestTheta);
    let fit: { rx: number; rz: number } | null = null;
    for (const [rx, rz] of [
      [4.2, 2.2],
      [3.2, 1.7],
      [2.4, 1.3],
      [1.6, 0.9],
    ]) {
      let ok = true;
      for (let s = 0; s < 16; s++) {
        const ang = (s / 16) * Math.PI * 2;
        const lx = Math.cos(ang) * rx;
        const lz = Math.sin(ang) * rz;
        const wx = cand.x + lx * cosT - lz * sinT;
        const wz = cand.z + lx * sinT + lz * cosT;
        if (wx < 2 || wx >= N - 2 || wz < 2 || wz >= N - 2 || bankFn(wx, wz) > -0.45) {
          ok = false;
          break;
        }
      }
      if (ok) {
        fit = { rx, rz };
        break;
      }
    }
    if (!fit) continue;
    const idx = boats.length;
    boats.push({
      cx: cand.x,
      cz: cand.z,
      rx: fit.rx,
      rz: fit.rz,
      cosT,
      sinT,
      omega: (0.052 + (idx % 3) * 0.01) * (idx % 2 ? 1 : -1),
      phase: idx * 1.7,
      scale: 0.78 + hash(cand.x, cand.z, 26) * 0.34,
      idx,
    });
  }

  const flocks: BirdFlock[] = [];
  for (const b of boats) {
    if (flocks.length >= 3) break;
    if (flocks.some((f) => Math.hypot(f.cx - b.cx, f.cz - b.cz) < 28)) continue;
    flocks.push({
      cx: b.cx,
      cz: b.cz,
      rx: Math.min(5.2, b.rx + 1.5),
      rz: Math.min(3.2, b.rz + 1.0),
      y: 2.9 + (flocks.length % 3) * 0.25,
      count: 5 + (flocks.length % 2),
      speed: 0.32 + flocks.length * 0.03,
    });
  }
  if (flocks.length === 0) {
    const fy = Math.max(0, elevFn(cx0, cz0)) + 3.2;
    flocks.push({ cx: cx0, cz: cz0, rx: 5.0, rz: 3.0, y: fy, count: 5, speed: 0.34 });
  }
  return { boats, flocks };
}

export class Motion {
  batches: Batches;
  routes: MotionRoute[];
  rotors: [number, number][];
  _activeRotors: [number, number][];
  focusX: number;
  focusZ: number;
  hasDetail: boolean;
  hulls: T.InstancedMesh;
  sails: T.InstancedMesh;
  balloon: T.Group;
  balloonMat: T.MeshPhongMaterial;
  flame: T.Mesh;
  skyLife: SkyLife;
  orcas: OrcaPods;
  ships: ContainerShips;
  city: City | null = null;
  _waterTerrainKey?: Terrain | string;
  _waterFeatures: WaterFeatures | null = null;
  wheel?: number;
  undergroundTrains: MotionTrain[] = [];

  constructor(scene: T.Object3D) {
    this.batches = new Batches(scene);
    this.routes = [];
    this.rotors = [];
    this._activeRotors = [];
    this.focusX = MID;
    this.focusZ = MID;
    this.hasDetail = true;

    // Instanced sailboat hulls and cambered triangular sails.
    this.hulls = new T.InstancedMesh(createHullGeometry(), new T.MeshLambertMaterial(), MAX_HULLS);
    this.hulls.setColorAt(0, _c);
    this.hulls.castShadow = this.hulls.receiveShadow = true;
    this.hulls.frustumCulled = false;
    this.hulls.count = 0;
    scene.add(this.hulls);

    this.sails = new T.InstancedMesh(
      createSailGeometry(),
      new T.MeshLambertMaterial({ side: T.DoubleSide }),
      MAX_SAILS,
    );
    this.sails.setColorAt(0, _c);
    this.sails.castShadow = this.sails.receiveShadow = true;
    this.sails.frustumCulled = false;
    this.sails.count = 0;
    scene.add(this.sails);

    // Lathed gores follow the curved envelope of a sightseeing balloon.
    this.balloon = new T.Group();
    const profile: T.Vector2[] = [];
    for (let i = 0; i <= 48; i++) {
      const a = (i / 48) * Math.PI;
      profile.push(
        new T.Vector2(Math.sin(a) * (0.62 - 0.14 * Math.cos(a)), 0.09 - 0.82 * Math.cos(a)),
      );
    }
    this.balloonMat = new T.MeshPhongMaterial({ vertexColors: true, shininess: 14 });
    const envelope = new T.LatheGeometry(profile, 96);
    const rgb: number[] = [];
    const gorePalette = [0xff5536, 0xffe28a, 0x269cd8, 0xffe28a];
    for (let i = 0; i <= 96; i++) {
      const gore = Math.floor((i + 0.5) / 6);
      const scale = 1 - 0.028 * Math.cos((i / 6) * Math.PI * 2);
      for (let j = 0; j <= 48; j++) {
        const k = i * 49 + j;
        envelope.attributes.position.setX(k, envelope.attributes.position.getX(k) * scale);
        envelope.attributes.position.setZ(k, envelope.attributes.position.getZ(k) * scale);
        let hex;
        if (j < 5) hex = 0x3b333d;
        else if (j >= 26 && j <= 31 && (gore + j) % 2 === 0) hex = 0xfff8e6;
        else if (j > 43) hex = 0xff5536;
        else hex = gorePalette[gore % gorePalette.length];
        _c.set(hex);
        rgb.push(_c.r, _c.g, _c.b);
      }
    }
    envelope.setAttribute('color', new T.Float32BufferAttribute(rgb, 3));
    envelope.computeVertexNormals();
    this.balloon.add(new T.Mesh(envelope, this.balloonMat));

    // Throat skirt collar & burner assembly.
    const skirt = new T.Mesh(
      new T.CylinderGeometry(0.19, 0.21, 0.07, 16, 1, true),
      new T.MeshLambertMaterial({ color: 0x3f3742, side: T.DoubleSide }),
    );
    skirt.position.y = -0.71;
    this.balloon.add(skirt);

    const burnerMat = new T.MeshLambertMaterial({ color: 0x454f5e });
    const burnerFrame = new T.Mesh(new T.BoxGeometry(0.12, 0.04, 0.12), burnerMat);
    burnerFrame.position.y = -0.81;
    this.balloon.add(burnerFrame);

    this.flame = new T.Mesh(
      new T.ConeGeometry(0.055, 0.16, 8),
      new T.MeshBasicMaterial({ color: 0xffb84d }),
    );
    this.flame.position.y = -0.72;
    this.balloon.add(this.flame);

    // Wicker gondola basket with padded leather rim and ballast sandbags.
    const basket = new T.Mesh(
      new T.BoxGeometry(0.25, 0.18, 0.25),
      new T.MeshLambertMaterial({ color: 0x9b5a2d }),
    );
    basket.position.y = -0.99;
    this.balloon.add(basket);

    const rim = new T.Mesh(
      new T.BoxGeometry(0.275, 0.035, 0.275),
      new T.MeshLambertMaterial({ color: 0x56311d }),
    );
    rim.position.y = -0.895;
    this.balloon.add(rim);

    const bagGeo = new T.BoxGeometry(0.04, 0.06, 0.03);
    const bagMat = new T.MeshLambertMaterial({ color: 0xd8be8c });
    for (const [bx, bz] of [
      [-0.135, -0.06],
      [0.135, 0.06],
      [-0.06, 0.135],
      [0.06, -0.135],
    ]) {
      const bag = new T.Mesh(bagGeo, bagMat);
      bag.position.set(bx, -0.97, bz);
      this.balloon.add(bag);
    }

    // 4 angled suspension cables from basket corners to envelope throat.
    const ropeMat = new T.MeshLambertMaterial({ color: 0x51372c });
    const up = new T.Vector3(0, 1, 0);
    for (const dx of [-1, 1]) {
      for (const dz of [-1, 1]) {
        const a = new T.Vector3(dx * 0.11, -0.89, dz * 0.11);
        const b = new T.Vector3(dx * 0.18, -0.71, dz * 0.18);
        const dir = new T.Vector3().subVectors(b, a);
        const rope = new T.Mesh(new T.CylinderGeometry(0.008, 0.007, dir.length(), 6), ropeMat);
        rope.position.copy(a).lerp(b, 0.5);
        rope.quaternion.setFromUnitVectors(up, dir.normalize());
        this.balloon.add(rope);
      }
    }
    scene.add(this.balloon);
    this.skyLife = new SkyLife(scene);
    this.orcas = new OrcaPods(scene);
    this.ships = new ContainerShips(scene);
  }

  refresh(city: City, list: readonly Recipe[]): void {
    this.city = city;
    this.skyLife.refresh(city);
    this.orcas.refresh(city);
    this.ships.refresh(city);
    const terrainKey = city?.terrain ?? (city?.terrainId || 'azure');
    if (this._waterTerrainKey !== terrainKey) {
      this._waterTerrainKey = terrainKey;
      this._waterFeatures = isAzure(city) ? null : buildWaterFeatures(city);
    }
    this.wheel = list.find((chunk) => chunk.wheel != null)?.wheel;
    const samples: [number, number, number, number, number][] = [];
    for (const chunk of list)
      for (const [x, z, r, kind] of chunk.roads) {
        const i = z * N + x,
          level = kind === 15 ? city.elevatedTraffic[i] : city.traffic[i];
        // Empty infrastructure generates no commuters. Never create an agent
        // per person: at most 175 representative cars, biased to busy streets.
        const amount = (city.bus[i] ? 1 : 0) + (level > 0 ? 0.06 + level * 0.022 : 0);
        for (let k = 0; k < amount; k++)
          if (k + r < amount)
            samples.push([x, z, (r + k * 0.43) % 1, kind, level * (0.35 + hash(x, z, k))]);
      }
    this.routes = samples
      .sort((a, b) => b[4] - a[4])
      .slice(0, 175)
      .map((p) => route(city, p))
      .filter((r) => r.high > r.low);
    const seeds = (key: 'trains' | 'metro'): number[] =>
      list.flatMap((chunk) =>
        chunk[key].map(([x, z, kind]) => z * N + x + (kind === 46 || kind === 62 ? 2 * N * N : 0)),
      );
    const origins = seeds('trains');
    for (const j of seeds('metro')) origins.push(city.portals[j] ? j : j + N * N);
    this.routes.push(...trainLines(city, origins));
    this.rotors = list.flatMap((d) => d.rotors);

    // Estimate view focus from visible detailed chunks for distance LOD.
    let sx = 0,
      sz = 0,
      sw = 0,
      nearCount = 0;
    for (const chunk of list) {
      if (chunk.lod === 0) nearCount++;
      const weight = chunk.lod === 0 ? 4 : chunk.lod === 1 ? 2 : 1;
      for (const [x, z] of chunk.roads) {
        sx += x * weight;
        sz += z * weight;
        sw += weight;
        break;
      }
      if (chunk.roads.length === 0) {
        for (const [x, z] of chunk.rotors) {
          sx += x * weight;
          sz += z * weight;
          sw += weight;
          break;
        }
      }
      if (chunk.roads.length === 0 && chunk.rotors.length === 0) {
        for (const [x, z] of chunk.metro.length ? chunk.metro : chunk.trains) {
          sx += x * weight;
          sz += z * weight;
          sw += weight;
          break;
        }
      }
    }
    this.focusX = sw > 0 ? sx / sw : (city?.center?.[0] ?? MID);
    this.focusZ = sw > 0 ? sz / sw : (city?.center?.[1] ?? MID);
    this.hasDetail = list.length === 0 || nearCount > 0;

    if (list.length === 0) {
      this.hulls.count = 0;
      this.sails.count = 0;
      this.undergroundTrains = [];
      this.batches.upload([]);
    }

    if (this.rotors.length > 120) {
      const fx = this.focusX,
        fz = this.focusZ;
      this._activeRotors = [...this.rotors]
        .sort((a, b) => (a[0] - fx) ** 2 + (a[1] - fz) ** 2 - ((b[0] - fx) ** 2 + (b[1] - fz) ** 2))
        .slice(0, 120);
    } else {
      this._activeRotors = this.rotors;
    }
  }

  update(t: number, mode: string, transit: boolean, night = 0): void {
    const b = new Recipe();
    const nightAmt = Math.max(0, Math.min(1, night));
    const lightsOn = nightAmt > 0.05;
    if (lightsOn) {
      const k = Math.min(1, (nightAmt - 0.05) / 0.55);
      _cHead.copy(_cDayHead).lerp(_cNightHead, k);
      _cTail.copy(_cDayTail).lerp(_cNightTail, k);
    }

    const flat2D = mode === '2D';
    const fx = this.focusX;
    const fz = this.focusZ;

    this.undergroundTrains = [];
    for (const rObj of this.routes) {
      if (!this.city) continue;
      const { path, r, rail, metro } = rObj;
      if (metro && !transit) continue;
      const kind = 't' in rObj ? rObj.t : 0;
      const bus = 'bus' in rObj ? rObj.bus : false;
      const d = path.length;
      const rate =
        (0.52 + r * 0.32) *
        (rail || metro
          ? 2.85 * (1 + (path.express ?? 0) * 1.22 + (path.maglev ?? 0) * 1.25)
          : kind >= 14
            ? 1.85
            : bus
              ? 0.92
              : 1);
      const cars = d >= 8 ? 3 : d >= 4 ? 2 : 1;
      const halfLength = rail || metro ? (cars * 0.71 - 0.07) * 0.5 : 0;
      let forward: boolean;
      let pos: number;
      if (rail || metro) {
        const tm = trainMotion(path, t, rate, r, halfLength);
        forward = tm.forward;
        pos = tm.pos;
      } else {
        const span = path.loop ? d : Math.max(0.2, d - 2 * halfLength);
        const cyclic = path.loop || kind === 12;
        const p = (r * 172 + t * rate) % (cyclic ? span : 2 * span);
        forward = cyclic || p < span;
        pos = (forward ? p : 2 * span - p) + (path.loop ? 0 : halfLength);
      }
      const sample = pointOnPath(path, pos, forward, this.city);
      const { heading } = sample;
      const dist2 = (sample.x - fx) ** 2 + (sample.z - fz) ** 2;
      if (dist2 > 3600) continue;
      const lod = flat2D || !this.hasDetail || dist2 > 1400 ? 2 : dist2 > 480 ? 1 : 0;
      if (rail || metro) {
        if (transit) {
          for (let k = 0; k < cars; k++) {
            const car = pointOnPath(
              path,
              pos + ((cars - 1) / 2 - k) * 0.71 * (forward ? 1 : -1),
              forward,
              this.city,
            );
            this.undergroundTrains.push({ ...car, fast: (path.express ?? 0) > 0 });
          }
        }
        if (metro) continue;
        drawTrain(
          b,
          this.city,
          path,
          pos,
          forward,
          rail ? 0.108 : 0.04,
          cars,
          Boolean(metro),
          lod,
          lightsOn,
        );
        continue;
      }
      if (!('t' in rObj)) continue;
      const { paint, variantHash } = rObj;
      const c = Math.cos(heading),
        s = Math.sin(heading),
        along = Math.abs(c) > 0.707;
      const mx = Math.round(sample.x);
      const mz = Math.round(sample.z);
      const deck = this.city.type[mz * N + mx];
      // Vehicles vanish cleanly while driving through high-hill road tunnels.
      if (!sample.elevated && isHillTunnel(this.city, mx, mz, deck)) continue;
      const lane = bus
        ? 0.132
        : sample.elevated
          ? variantHash > 0.5
            ? 0.307
            : 0.115
          : deck === 47
            ? [0.092, 0.198, 0.305, 0.412][Math.floor(variantHash * 4) % 4]
            : laneOffset(this.city, sample.x, sample.z, along, variantHash);
      const x = sample.x + s * lane,
        z = sample.z + c * lane;
      const height = sample.elevated
        ? freewayHeight(this.city, sample.x, sample.z, along)
        : roadHeight(this.city, sample.x, sample.z, along);
      const elevFnRoad = terrainOf(this.city).elevation;
      const groundY = Math.max(0, elevFnRoad(sample.x, sample.z));
      const y = groundY + (!sample.elevated && deck === 1 ? 0.054 : 0.07) + height;
      // Tilt the full vehicle (including lights and wheels) with the deck or hillside grade.
      if (height > 0) {
        const slope = sample.elevated ? freewayHeight : roadHeight;
        const before = slope(this.city, sample.x - 0.025 * c, sample.z + 0.025 * s, along);
        const after = slope(this.city, sample.x + 0.025 * c, sample.z - 0.025 * s, along);
        if (Math.abs(after - before) > 0.001)
          b.pitch = {
            x,
            y,
            z,
            axis: new T.Vector3(s, 0, c),
            angle: Math.atan((after - before) / 0.05),
          };
      } else if (groundY > 0.02) {
        const before = Math.max(0, elevFnRoad(sample.x - 0.12 * c, sample.z + 0.12 * s));
        const after = Math.max(0, elevFnRoad(sample.x + 0.12 * c, sample.z - 0.12 * s));
        if (Math.abs(after - before) > 0.004) {
          b.pitch = {
            x,
            y,
            z,
            axis: new T.Vector3(s, 0, c),
            angle: Math.atan((after - before) / 0.24),
          };
        }
      }
      if (bus) {
        drawBus(b, x, y, z, heading, c, s, lod, lightsOn);
      } else {
        drawVehicle(b, x, y, z, heading, c, s, kind, paint, variantHash, lod, lightsOn);
      }
      b.pitch = null;
    }

    // Wind turbine rotors + subtle aviation beacon.
    const rotorElev = terrainOf(this.city).elevation;
    for (const [x, z] of this._activeRotors) {
      const dist2 = (x - fx) ** 2 + (z - fz) ** 2;
      const gy = Math.max(0, rotorElev(x, z));
      b.add('leaf', x, gy + 2, z + 0.215, 0.158, 0.158, 0.16, white);
      for (let k = 0; k < 3; k++) {
        const a = t * 1.45 + x + (2 * Math.PI * k) / 3;
        _q.setFromAxisAngle(_v.set(0, 0, 1), a);
        b.add(
          'leaf',
          x + Math.cos(a) * 0.59,
          gy + 2 + Math.sin(a) * 0.59,
          z + 0.209,
          1.18,
          0.106,
          0.057,
          white,
          0,
          _q,
        );
      }
      if (dist2 < 1800 && (lightsOn || dist2 < 700)) {
        const pulse = 0.5 + 0.5 * Math.sin(t * 2.6 + x * 0.7 + z * 0.3);
        if (pulse > 0.45) {
          b.add(
            'lamp',
            x,
            gy + 2.11,
            z + 0.12,
            0.048,
            0.048,
            0.048,
            lightsOn ? 0xff2b22 : 0xd83832,
          );
        }
      }
    }

    const azure = isAzure(this.city);
    const bankFn = terrainOf(this.city).bank;
    const elevFn = terrainOf(this.city).elevation;
    let waterFeatures = this._waterFeatures;
    if (!azure && !waterFeatures) {
      const terrainKey = this.city?.terrain ?? (this.city?.terrainId || 'azure');
      this._waterTerrainKey = terrainKey;
      waterFeatures = this._waterFeatures = buildWaterFeatures(this.city);
    }

    // Sailboats along river/bay (Azure) or open water bodies on other maps.
    let hullIdx = 0;
    let sailIdx = 0;
    const placeBoat = (
      bx: number,
      bz: number,
      vx: number,
      vz: number,
      s: number,
      idx: number,
      hullCol: number,
      sailCol: number,
    ): void => {
      if (bankFn(bx, bz) >= -0.3) return;
      // Don't draw a mast through a player-built crossing, including rail.
      for (let z = Math.round(bz - 0.55); z <= Math.round(bz + 0.55); z++)
        for (let x = Math.round(bx - 0.55); x <= Math.round(bx + 0.55); x++) {
          if (x < 0 || x >= N || z < 0 || z >= N) return;
          const i = z * N + x;
          if (
            this.city &&
            (this.city.over?.[i] ||
              this.city.viaduct?.[i] ||
              isRail(this.city.type[i]) ||
              isStreet(this.city.type[i]))
          )
            return;
        }
      if (hullIdx >= MAX_HULLS || sailIdx + 1 >= MAX_SAILS) return;
      const dist2 = (bx - fx) ** 2 + (bz - fz) ** 2;
      if (dist2 > 4200) return;
      const boatLod = flat2D || !this.hasDetail || dist2 > 1400 ? 2 : dist2 > 500 ? 1 : 0;

      const heading = Math.atan2(-vz, vx);
      const bob = flat2D ? 0 : Math.sin(t * 2.15 + idx * 1.7) * 0.015;
      const pitch = flat2D ? 0 : Math.cos(t * 1.85 + idx * 2.3) * 0.035;
      const heel = flat2D ? 0 : 0.075 + Math.sin(t * 1.35 + idx * 1.1) * 0.04;
      const y = -0.205 + bob;

      const hc = Math.cos(heading);
      const hs = Math.sin(heading);

      _q.setFromEuler(_e.set(heel, heading, pitch, 'YXZ'));
      _m.compose(_v.set(bx, y, bz), _q, _s.set(0.92 * s, s, 0.35 * s));
      this.hulls.setMatrixAt(hullIdx, _m);
      this.hulls.setColorAt(hullIdx, _c.set(hullCol));
      hullIdx++;

      // Cabin deck & mast.
      b.add('box', bx, y + 0.08 * s, bz, 0.34 * s, 0.045 * s, 0.17 * s, 0xfaf7ef, 0, _q);
      const mastTopY = 0.56 * s;
      _v.set(0, mastTopY, 0).applyQuaternion(_q);
      b.add(
        'cylinder',
        bx + _v.x,
        y + _v.y,
        bz + _v.z,
        0.02 * s,
        1.02 * s,
        0.02 * s,
        0x525e6d,
        0,
        _q,
      );

      // Boom + fluttering masthead pennant.
      const trim = Math.sin(t * 0.7 + idx * 2.1) * 0.14;
      if (boatLod === 0) {
        _q2.setFromEuler(_e.set(heel, heading + trim, pitch, 'YXZ'));
        _v.set(-0.2 * s, 0.2 * s, 0).applyQuaternion(_q2);
        b.add(
          'box',
          bx + _v.x,
          y + _v.y,
          bz + _v.z,
          0.44 * s,
          0.018 * s,
          0.018 * s,
          0x4b5563,
          0,
          _q2,
        );

        _v.set(-0.04 * s, 1.08 * s, 0).applyQuaternion(_q);
        b.add(
          'box',
          bx + _v.x,
          y + _v.y,
          bz + _v.z,
          0.08 * s,
          0.026 * s,
          0.008 * s,
          idx % 2 ? 0xee453f : 0xffb618,
          heading + Math.sin(t * 6.5 + idx) * 0.22,
        );
      }

      // Mainsail (aft of mast).
      _q2.setFromEuler(_e.set(heel, heading + trim, pitch, 'YXZ'));
      _v.set(0.02 * s, 0.2 * s, 0).applyQuaternion(_q2);
      _m.compose(_v.set(bx + _v.x, y + _v.y, bz + _v.z), _q2, _s.set(0.47 * s, 0.86 * s, s));
      this.sails.setMatrixAt(sailIdx, _m);
      this.sails.setColorAt(sailIdx, _c.set(0xfffdf6));
      sailIdx++;

      // Foresail / jib (forward of mast).
      _q2.setFromEuler(_e.set(-heel, heading + Math.PI + trim * 0.75, -pitch, 'YXZ'));
      _v.set(-0.04 * s, 0.17 * s, 0).applyQuaternion(_q2);
      _m.compose(_v.set(bx + _v.x, y + _v.y, bz + _v.z), _q2, _s.set(0.39 * s, 0.78 * s, 0.8 * s));
      this.sails.setMatrixAt(sailIdx, _m);
      this.sails.setColorAt(sailIdx, _c.set(sailCol));
      sailIdx++;

      // Foam wake trail behind stern.
      if (boatLod === 0) {
        for (let w = 0; w < 4; w++) {
          const phase = (t * 0.9 + idx * 0.37 + w * 0.25) % 1;
          const back = -(0.46 + phase * 0.82) * s;
          const spread = (0.04 + phase * 0.17) * s;
          const fadeSize = (1 - phase * 0.55) * s;
          const foamCol = w % 2 === 0 ? 0xf2fbff : 0xc6f3f8;
          for (const side of [-1, 1]) {
            const lz = side * spread;
            b.add(
              'box',
              bx + back * hc + lz * hs,
              -0.214,
              bz - back * hs + lz * hc,
              0.11 * fadeSize,
              0.008,
              0.036 * fadeSize,
              foamCol,
              heading + side * 0.24,
            );
          }
        }
      }

      // Warm masthead / cockpit lamp at dusk & night.
      if (lightsOn) {
        _v.set(0, 1.09 * s, 0).applyQuaternion(_q);
        b.add('lamp', bx + _v.x, y + _v.y, bz + _v.z, 0.04 * s, 0.04 * s, 0.04 * s, 0xffe088);
      }
    };

    if (azure) {
      for (let i = -7; i <= 7; i++) {
        // Shift i=0 boat east of the marina/bridge zone or keep well south in channel.
        const baseX = MID + i * 9.6 + (i === 0 ? 2.4 : 2.1);
        const omega = 0.052 + (i % 3) * 0.006;
        const amp = 1.6;
        const phase = t * omega + i * 2.9;
        let bx = baseX + Math.sin(phase) * amp;
        let vx = Math.cos(phase) * amp * omega;

        // Avoid bridge piers around x=78 and marina x=80..87, z=84..86.
        if (bx > 76.5 && bx < 79.4) {
          bx = bx < 78 ? 76.4 : 79.6;
        }
        const rz = river(bx);
        let bz = rz + Math.cos(i * 4 + t * 0.03) * 0.68;
        if (bx > 78.2 && bx < 89.0) {
          bz = Math.max(bz, rz + 0.52, 87.6);
        }
        // Approximate river tangent derivative for bow alignment.
        const drz = (river(bx + 0.2) - river(bx - 0.2)) / 0.4;
        const vz = drz * vx - Math.sin(i * 4 + t * 0.03) * 0.68 * 0.03;

        if (!inMarinaOrBridge(bx, bz)) {
          placeBoat(
            bx,
            bz,
            vx,
            vz,
            0.76 + hash(i, 26) * 0.36,
            i,
            hullColors[Math.abs(i) % hullColors.length],
            sailAccents[Math.abs(i + 2) % sailAccents.length],
          );
        }
      }

      // Open-bay sailboats in the SE sea.
      const bayBoats: readonly [number, number, number, number, number, number][] = [
        [11, 114, 144, 3.8, 2.2, 1.04],
        [12, 126, 139, 4.4, 2.6, 0.96],
        [13, 133, 148, 3.2, 2.0, 0.88],
      ];
      for (const [j, cx, cz, rx, rz, s] of bayBoats) {
        const ang = t * (0.065 + (j % 3) * 0.01) + j * 1.7;
        const bx = cx + Math.cos(ang) * rx;
        const bz = cz + Math.sin(ang) * rz;
        const vx = -Math.sin(ang) * rx;
        const vz = Math.cos(ang) * rz;
        placeBoat(
          bx,
          bz,
          vx,
          vz,
          s,
          j,
          hullColors[j % hullColors.length],
          sailAccents[j % sailAccents.length],
        );
      }
    } else if (waterFeatures) {
      for (const bInfo of waterFeatures.boats) {
        const ang = t * bInfo.omega + bInfo.phase;
        const lx = Math.cos(ang) * bInfo.rx;
        const lz = Math.sin(ang) * bInfo.rz;
        const bx = bInfo.cx + lx * bInfo.cosT - lz * bInfo.sinT;
        const bz = bInfo.cz + lx * bInfo.sinT + lz * bInfo.cosT;
        const dlx = -Math.sin(ang) * bInfo.rx * bInfo.omega;
        const dlz = Math.cos(ang) * bInfo.rz * bInfo.omega;
        const vx = dlx * bInfo.cosT - dlz * bInfo.sinT;
        const vz = dlx * bInfo.sinT + dlz * bInfo.cosT;
        placeBoat(
          bx,
          bz,
          vx,
          vz,
          bInfo.scale,
          bInfo.idx,
          hullColors[bInfo.idx % hullColors.length],
          sailAccents[(bInfo.idx + 2) % sailAccents.length],
        );
      }
    }

    this.hulls.count = hullIdx;
    if (hullIdx > 0) {
      this.hulls.instanceMatrix.needsUpdate = true;
      if (this.hulls.instanceColor) this.hulls.instanceColor.needsUpdate = true;
    }
    this.sails.count = sailIdx;
    if (sailIdx > 0) {
      this.sails.instanceMatrix.needsUpdate = true;
      if (this.sails.instanceColor) this.sails.instanceColor.needsUpdate = true;
    }

    // Subtle seabird flocks over river bends and bay.
    const flocks = azure ? FLOCKS : (waterFeatures?.flocks ?? FLOCKS);
    if (!flat2D && this.hasDetail) {
      for (let f = 0; f < flocks.length; f++) {
        const fl = flocks[f];
        const dist2 = (fl.cx - fx) ** 2 + (fl.cz - fz) ** 2;
        if (dist2 > 2700) continue;
        const birdLod = dist2 > 750 ? 1 : 0;
        for (let k = 0; k < fl.count; k++) {
          const phase = t * fl.speed + f * 2.1 + k * 0.42;
          const bx = fl.cx + Math.cos(phase) * fl.rx + Math.sin(phase * 2) * 0.55;
          const bz = fl.cz + Math.sin(phase) * fl.rz + Math.cos(phase * 1.7) * 0.35;
          const vx = -Math.sin(phase) * fl.rx + Math.cos(phase * 2) * 1.1;
          const vz = Math.cos(phase) * fl.rz - Math.sin(phase * 1.7) * 0.595;
          const by = fl.y + Math.sin(t * 0.9 + k * 1.3) * 0.16 + (k % 3) * 0.12;
          const heading = Math.atan2(-vz, vx);
          // Alternate between wingbeats and graceful soaring glides.
          const glideWave = Math.max(0, Math.sin(t * 0.7 + k * 1.9 + f));
          const flap = (0.28 + 0.36 * Math.sin(t * 8.2 + k * 2.4)) * (0.25 + 0.75 * glideWave);
          drawBird(b, bx, by, bz, heading, Math.sin(phase) * 0.18, flap, birdLod);
        }
      }
    }

    if (this.wheel != null) rotateWheel(b, this.wheel, t);
    this.batches.upload([b]);

    // Sightseeing hot air balloon with burner pulse & dusk/night lantern glow.
    const skyCx = azure ? MID : (this.city?.center?.[0] ?? MID);
    const skyCz = azure ? MID : (this.city?.center?.[1] ?? MID);
    this.balloon.visible = !flat2D;
    if (!flat2D) {
      const bx = skyCx + 5.64 + Math.sin(t * 0.038) * 1.15;
      const bz = skyCz - 3.48 + Math.cos(t * 0.055) * 0.65;
      const groundY = azure ? 0 : Math.max(0, elevFn(bx, bz));
      this.balloon.position.set(bx, groundY + 5.63 + Math.sin(0.31 * t) * 0.2, bz);
      this.balloon.rotation.set(Math.sin(t * 0.42) * 0.035, t * 0.06, Math.cos(t * 0.37) * 0.04);
      const burst = Math.pow(Math.max(0, Math.sin(t * 0.85)), 8);
      const glow = Math.max(nightAmt * 0.45, burst * (0.45 + 0.55 * nightAmt));
      this.flame.visible = burst > 0.12 || nightAmt > 0.15;
      const flameScale = 0.65 + burst * 0.95 + nightAmt * 0.25;
      this.flame.scale.set(flameScale, flameScale, flameScale);
      this.balloonMat.emissive.setRGB(glow * 0.75, glow * 0.34, glow * 0.08);
    }
    this.skyLife.update(t, nightAmt, flat2D, skyCx, skyCz, elevFn);
    this.orcas.update(t, this.city);
    this.ships.update(t, nightAmt, this.city);
  }
}
