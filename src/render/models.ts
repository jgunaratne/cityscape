import { pick, isAzure } from '../shared/util.ts';
import { straitBridge, skylineFeature } from './buildings/regionalLandmarks.ts';
import { drawBridgeArt } from './transport/bridgeArt.ts';
import { AZURE_SPAN, STRAIT_SPAN, bridgeRuns, spanInfo } from './transport/bridgeRuns.ts';
import { drawLargeTower, towerParcels, towerSite } from './buildings/towerParcels.ts';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { drawViaduct } from './transport/viaduct.ts';
import { windowDetails } from './buildings/windowDetails.ts';
import { civic } from './buildings/civic.ts';
import { drawJunction } from './transport/junctions.ts';
import { alternateLot } from './buildings/districtStyles.ts';
import { skyscraper, skyscraperStyle } from './buildings/skyscrapers.ts';
import { roundFacade, towerShapes } from './buildings/towerShapes.ts';
import { railDetail } from './transport/express.ts';
import { freewayRamp, freewayLink } from './transport/freeway.ts';
import { campus } from './buildings/campus.ts';
import { landmark } from './buildings/landmarks.ts';
import { developedLot } from './buildings/density.ts';
import { isAnchor, siteSize, shoreDirection } from '../shared/sites.ts';
import { zoneGroup } from '../shared/zoning.ts';
import * as T from 'three';
import type { City } from '../shared/sim.ts';
import type { RecipeBuilder, RecipePitch } from './types.ts';
import { drawTaper } from './transport/transitions.ts';
import { powerPlant } from './buildings/plants.ts';
import { surface } from './surfaces.ts';
import { facade } from './materials.ts';
import { N, MID, hash, terrainOf } from '../shared/world.ts';
import { drawBend, sampleBend } from './transport/curves.ts';
import { railNeighbors } from './transport/routes.ts';
import { infrastructure, isStreet, isRail, stop, subway, overpass } from './transport/transport.ts';
import { cottage, factory, park, sidewalkAccent, tower } from './buildings/architecture.ts';
import { reservesShore, waterfront } from './waterfront.ts';

export interface RecipeData {
  m: number[] | Float32Array;
  c: number[] | Float32Array;
}

export interface ChunkLayout {
  bridges: Uint16Array;
  towers: Uint8Array;
}

type PrismTriangle = readonly [
  number,
  number,
  number,
  number,
  number,
  number,
  number,
  number,
  number,
];

function makePrism(tris: readonly PrismTriangle[]): T.BufferGeometry {
  const pos: number[] = [];
  for (const [ax, ay, az, bx, by, bz, cx, cy, cz] of tris) {
    pos.push(ax, ay, az, bx, by, bz, cx, cy, cz);
  }
  const geo = new T.BufferGeometry();
  geo.setAttribute('position', new T.Float32BufferAttribute(pos, 3));
  geo.computeVertexNormals();
  return geo;
}

const box = new T.BoxGeometry(),
  solid = new T.MeshLambertMaterial();
const round = new T.CylinderGeometry(0.5, 0.5, 1, 24);
const rounded = new RoundedBoxGeometry(1, 1, 1, 2, 0.014);
const curvedWall = roundFacade(44);
const roof = new T.CylinderGeometry(0.001, 0.71, 1, 4, 1, false, Math.PI / 4);
const gable = makePrism([
  // Front slope (+Z, +Y)
  [-0.5, -0.5, 0.5, 0.5, -0.5, 0.5, 0.5, 0.5, 0],
  [-0.5, -0.5, 0.5, 0.5, 0.5, 0, -0.5, 0.5, 0],
  // Back slope (-Z, +Y)
  [0.5, -0.5, -0.5, -0.5, -0.5, -0.5, -0.5, 0.5, 0],
  [0.5, -0.5, -0.5, -0.5, 0.5, 0, 0.5, 0.5, 0],
  // Bottom (-Y)
  [-0.5, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, -0.5, 0.5],
  [-0.5, -0.5, -0.5, 0.5, -0.5, 0.5, -0.5, -0.5, 0.5],
  // Gable ends (+X and -X)
  [0.5, -0.5, 0.5, 0.5, -0.5, -0.5, 0.5, 0.5, 0],
  [-0.5, -0.5, -0.5, -0.5, -0.5, 0.5, -0.5, 0.5, 0],
]);
const wedge = makePrism([
  // Sloped face (+Y, +Z)
  [-0.5, -0.5, 0.5, 0.5, -0.5, 0.5, 0.5, 0.5, -0.5],
  [-0.5, -0.5, 0.5, 0.5, 0.5, -0.5, -0.5, 0.5, -0.5],
  // Back vertical face (-Z)
  [0.5, -0.5, -0.5, -0.5, -0.5, -0.5, -0.5, 0.5, -0.5],
  [0.5, -0.5, -0.5, -0.5, 0.5, -0.5, 0.5, 0.5, -0.5],
  // Bottom (-Y)
  [-0.5, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, -0.5, 0.5],
  [-0.5, -0.5, -0.5, 0.5, -0.5, 0.5, -0.5, -0.5, 0.5],
  // Side ends (+X and -X)
  [0.5, -0.5, 0.5, 0.5, -0.5, -0.5, 0.5, 0.5, -0.5],
  [-0.5, -0.5, -0.5, -0.5, -0.5, 0.5, -0.5, 0.5, -0.5],
]);
const dome = new T.SphereGeometry(0.5, 20, 10, 0, Math.PI * 2, 0, Math.PI / 2);
dome.scale(1, 2, 1);
dome.translate(0, -0.5, 0);
const ico1 = new T.IcosahedronGeometry(0.5, 1);
const lightMat = new T.MeshBasicMaterial();
const lampMat = new T.MeshBasicMaterial();

const shingles = surface('shingles'),
  leaves = surface('leaves'),
  metal = surface('metal');
const houseMat = facade(false);
const glassMat = facade(true);
const shapes: Record<string, [T.BufferGeometry, T.Material]> = {
  sand: [box, surface('sand')],
  asphalt: [box, surface('asphalt')],
  paving: [box, surface('pavers')],
  wood: [box, surface('cedar')],
  lawn: [box, surface('meadow')],
  siding: [box, metal],
  sawtooth: [wedge, metal],
  ironGable: [gable, metal],
  crown: [ico1, leaves],
  bush: [new T.IcosahedronGeometry(0.5, 0), leaves],
  pine: [new T.ConeGeometry(0.5, 1, 9), leaves],
  box: [box, solid],
  cylinder: [round, solid],
  cylinderFar: [new T.CylinderGeometry(0.5, 0.5, 1, 10), solid],
  cone: [new T.ConeGeometry(0.5, 1, 9), solid],
  house: [box, houseMat],
  glass: [box, glassMat],
  ...Object.fromEntries(Object.entries(towerShapes).map(([key, mesh]) => [key, [mesh, glassMat]])),
  houseFine: [rounded, houseMat],
  glassFine: [rounded, glassMat],
  roundHouse: [curvedWall, houseMat],
  roundGlass: [curvedWall, glassMat],
  roof: [roof, shingles],
  gable: [gable, shingles],
  wedge: [wedge, solid],
  dome: [dome, solid],
  leaf: [ico1, solid],
  shrub: [new T.IcosahedronGeometry(0.5, 0), solid],
  light: [box, lightMat],
  lamp: [ico1, lampMat],
};
const temp = new T.Object3D(),
  ink = new T.Color(),
  up = new T.Vector3(0, 1, 0);
const grass = [0x58a845, 0x439447, 0x86bc3e, 0x419e5a, 0x329356, 0x77b13f, 0x89c739];
const white = 0xfbf9e6,
  red = 0xe84b27,
  tar = 0x536077;

// CPU recipes are cached by chunk. All visible recipes of the same shape
// stream into one instanced draw, including their per-instance colors.
export class Recipe implements RecipeBuilder {
  data: Record<string, RecipeData> = {};
  lift = 0;
  pitch: RecipePitch | null = null;
  roads: [number, number, number, number][] = [];
  rotors: [number, number][] = [];
  trains: [number, number, number][] = [];
  metro: [number, number, number][] = [];
  azureBridge?: boolean;
  wheel?: number;
  lod = 0;
  high = false;
  x = 0;
  z = 0;

  add(
    shape: string,
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: T.ColorRepresentation,
    angle = 0,
    rotation: T.Quaternion | null = null,
  ): void {
    temp.position.set(x, y + (this.lift || 0), z);
    temp.scale.set(w, h, d);
    if (rotation) temp.quaternion.copy(rotation);
    else temp.rotation.set(0, angle, 0);
    if (this.pitch) {
      const { axis, angle: pitchAngle, x: cx, y: cy, z: cz } = this.pitch;
      const turn = new T.Quaternion().setFromAxisAngle(axis, pitchAngle);
      const pivot = new T.Vector3(cx, cy, cz);
      temp.position.sub(pivot).applyQuaternion(turn).add(pivot);
      temp.quaternion.premultiply(turn);
    }
    temp.updateMatrix();
    const set = (this.data[shape] ??= { m: [] as number[], c: [] as number[] });
    if (Array.isArray(set.m)) set.m.push(...temp.matrix.elements);
    if (Array.isArray(set.c)) ink.set(color).toArray(set.c, set.c.length);
  }
  box(
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    color: T.ColorRepresentation,
    angle = 0,
    rotation: T.Quaternion | null = null,
  ): void {
    this.add('box', x, y, z, w, h, d, color, angle, rotation);
  }
  rod(a: T.Vector3, b: T.Vector3, diameter: number, color: T.ColorRepresentation): void {
    const v = new T.Vector3().subVectors(b, a),
      mid = a.clone().lerp(b, 0.5);
    this.add(
      'cylinder',
      mid.x,
      mid.y,
      mid.z,
      diameter,
      v.length(),
      diameter,
      color,
      0,
      new T.Quaternion().setFromUnitVectors(up, v.normalize()),
    );
  }
  pack(): this {
    for (const a of Object.values(this.data)) {
      a.m = new Float32Array(a.m);
      a.c = new Float32Array(a.c);
    }
    return this;
  }
}
export class Batches {
  scene: T.Object3D;
  meshes: Record<string, T.InstancedMesh>;
  constructor(scene: T.Object3D) {
    this.scene = scene;
    this.meshes = {};
  }
  upload(list: readonly Recipe[]): void {
    for (const [key, [geo, material]] of Object.entries(shapes)) {
      const items = list.map((r) => r.data[key]).filter((d): d is RecipeData => d !== undefined);
      const count = items.reduce((n, d) => n + d.c.length / 3, 0);
      let mesh = this.meshes[key];
      if (!count && !mesh) continue;
      if (!mesh || mesh.instanceMatrix.count < count) {
        if (mesh) {
          this.scene.remove(mesh);
          mesh.dispose();
        }
        mesh = new T.InstancedMesh(geo, material, Math.ceil(count * 1.2));
        mesh.setColorAt(0, ink);
        const lit = key === 'light' || key === 'lamp';
        mesh.castShadow = mesh.receiveShadow = !lit;
        mesh.frustumCulled = false;
        this.meshes[key] = mesh;
        this.scene.add(mesh);
      }
      let start = 0;
      for (const d of items) {
        (mesh.instanceMatrix.array as Float32Array).set(d.m, start * 16);
        if (mesh.instanceColor) (mesh.instanceColor.array as Float32Array).set(d.c, start * 3);
        start += d.c.length / 3;
      }
      mesh.count = count;
      if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true;
      mesh.instanceMatrix.needsUpdate = true;
    }
  }
  dispose(): void {
    for (const mesh of Object.values(this.meshes)) {
      this.scene.remove(mesh);
      mesh.dispose();
    }
    this.meshes = {};
  }
}

function tree(b: RecipeBuilder, x: number, z: number, s: number, r: number, lod: number): void {
  if (lod === 0) b.box(x, s * 0.24, z, 0.087 * s, 0.46 * s, 0.087 * s, 0x75533a);
  if (r < 0.37) {
    const c = r < 0.19 ? 0x227350 : 0x268860;
    b.add('pine', x, s * 0.58, z, s * 0.64, s * 1.08, s * 0.64, c);
    if (!lod) b.add('pine', x, s * 0.88, z, s * 0.53, s * 0.8, s * 0.53, 0x399955);
  } else {
    const color = pick(grass, (r * 13) % 1);
    b.add(lod ? 'bush' : 'crown', x, s * 0.6, z, s * 0.88, s * 1.02, s * 0.83, color, r * 6);
    if (!lod && r > 0.65)
      b.add('bush', x - s * 0.19, s * 0.73, z + s * 0.12, s * 0.67, s * 0.73, s * 0.69, 0x85be3e);
  }
}

function utility(b: RecipeBuilder, x: number, z: number, k: number, lod: number): void {
  if (k === 6) {
    b.add('cylinder', x, 1, z, 0.091, 2, 0.091, white);
    b.box(x, 2, z, 0.18, 0.147, 0.36, white);
    b.add('cylinder', x, 0.05, z, 0.4, 0.1, 0.4, 0xacc3cd);
    if (!lod) b.add('lamp', x, 2.09, z - 0.12, 0.045, 0.045, 0.045, red);
  } else if (k === 7) {
    for (const u of [-0.2, 0.2])
      for (const v of [-0.2, 0.2]) b.box(x + u, 0.52, z + v, 0.05, 1, 0.05, 0x586077);
    b.add('cylinder', x, 1.1, z, 0.74, 0.54, 0.74, 0x8cd8e8);
    b.add('cylinder', x, 1, z, 0.75, 0.108, 0.75, white);
    b.add('cone', x, 1.48, z, 0.84, 0.24, 0.84, 0xda523d);
    if (!lod) {
      b.box(x, 0.46, z, 0.42, 0.028, 0.42, 0x6f7c8f);
      b.add('lamp', x, 1.61, z, 0.05, 0.05, 0.05, red);
    }
  } else if (k === 8) {
    b.add('house', x, 0.31, z, 0.9, 0.62, 0.62, 0xf0ac75);
    b.add('roof', x, 0.72, z, 0.97, 0.21, 0.7, red);
    b.box(x, 0.44, z + 0.17, 0.27, 0.88, 0.36, white);
    b.add('roof', x, 0.98, z + 0.17, 0.31, 0.24, 0.42, 0x405997);
    if (!lod) {
      b.add('light', x, 0.74, z + 0.355, 0.09, 0.09, 0.02, 0xfff3c4);
      b.box(x - 0.3, 0.045, z + 0.38, 0.22, 0.07, 0.08, 0x4ca350);
      b.box(x + 0.3, 0.045, z + 0.38, 0.22, 0.07, 0.08, 0x4ca350);
    }
  } else {
    b.box(x, 0.045, z, 0.96, 0.09, 0.95, 0x929bab);
    b.add('glass', x, 0.22, z, 0.82, 0.38, 0.43, 0x1751a0);
    b.box(x, 0.44, z, 0.92, 0.083, 0.62, 0x40c9d2);
    if (!lod) {
      b.add('dome', x, 0.56, z, 0.58, 0.16, 0.42, 0x8ce3ed);
      b.add('light', x, 0.44, z + 0.32, 0.42, 0.04, 0.02, 0xd9f7ff);
      for (let dx = -0.35; dx <= 0.35; dx += 0.22)
        b.box(x + dx, 0.12, z + 0.32, 0.12, 0.19, 0.21, white);
    }
  }
}

function road(
  b: Recipe,
  city: City,
  x: number,
  z: number,
  i: number,
  lod: number,
  customSpan?: boolean,
): void {
  const ew = (x < N - 1 && isStreet(city.type[i + 1])) || (x > 0 && isStreet(city.type[i - 1]));
  const ns = isStreet(city.type[i + N]) || isStreet(city.type[i - N]);
  const bridge = terrainOf(city).water(x, z);
  const junction = ew && ns;
  const across = ew || !ns;
  function part(a: number, y: number, o: number, w: number, h: number, d: number, c: number): void {
    const shape = c === tar ? 'asphalt' : c === 0xc7c9bb ? 'paving' : 'box';
    if (across) b.add(shape, x + a, y, z + o, w, h, d, c);
    else b.add(shape, x + o, y, z + a, d, h, w, c);
  }
  part(
    0,
    bridge ? -0.032 : 0.018,
    0,
    1,
    bridge ? 0.154 : 0.043,
    bridge ? 0.72 : junction ? 1 : 0.83,
    bridge ? 0xd8d3b9 : 0xc7c9bb,
  );
  part(0, 0.046, 0, 1, 0.015, 0.57, tar);
  if (junction) part(0, 0.045, 0, 0.57, 0.015, 1, tar);
  if (lod === 2) return;
  if (!junction) {
    for (let j = -1; j <= 1; j++) part(j / 3, 0.056, 0, 0.171, 0.006, 0.021, 0xffe091);
    if (!lod) for (const side of [-1, 1]) part(0, 0.055, 0.257 * side, 1, 0.005, 0.014, white);
  } else if (!lod) {
    for (const side of [-1, 1])
      for (let k = -2; k <= 2; k++) {
        part(0.366 * side, 0.055, k * 0.094, 0.106, 0.005, 0.05, white);
        part(k * 0.094, 0.055, 0.366 * side, 0.05, 0.005, 0.106, white);
      }
  }
  if (bridge) {
    part(0, -0.22, 0, 0.17, 0.28, 0.51, 0x9caaac);
    if (!customSpan) for (const side of [-1, 1]) part(0, 0.103, side * 0.341, 1, 0.103, 0.042, red);
    if (b.azureBridge && x === MID - 2 && z === MID + 7 && lod < 2) {
      for (const dz of [-1.82, 1.82]) {
        for (const dx of [-0.36, 0.36]) b.box(x + dx, 0.95, z + dz, 0.123, 2.48, 0.159, red);
        for (const h of [0.77, 1.39, 1.97]) b.box(x, h, z + dz, 0.79, 0.101, 0.123, red);
      }
      for (const dx of [-0.36, 0.36]) {
        let prev: T.Vector3 | undefined;
        for (let j = -18; j <= 18; j++) {
          const p = j / 10,
            h = 0.665 + 1.44 * (p / 1.8) ** 2;
          const pt = new T.Vector3(x + dx, h, z + p);
          if (prev) b.rod(prev, pt, 0.046, red);
          if (j % 2 === 0) b.box(x + dx, h / 2, z + p, 0.023, h, 0.023, red);
          prev = pt;
        }
        for (const dir of [-1, 1])
          b.rod(
            new T.Vector3(x + dx, 2.1, z + dir * 1.8),
            new T.Vector3(x + dx, 0.125, z + dir * 3.43),
            0.048,
            red,
          );
      }
    }
  } else if (!lod && !junction) {
    if ((x + z) % 3 === 0) {
      part(0, 0.215, 0.348, 0.025, 0.36, 0.025, 0x465264);
      part(0, 0.398, 0.324, 0.026, 0.022, 0.072, 0x465264);
      const lx = across ? x : x + 0.292;
      const lz = across ? z + 0.292 : z;
      b.add('lamp', lx, 0.392, lz, 0.056, 0.046, 0.056, 0xfff2b8);
    } else if (hash(x, z, 43) > 0.72 && !(isAzure(city) && z === 83 && x >= 80 && x <= 87)) {
      sidewalkAccent(b, x, z, across, hash(x, z, 2), hash(x, z, 3));
    }
  }
}

// Paired switch rails trace the available turns at three- and four-way
// junctions. Road overpasses stay straight and don't connect the networks.
function switches(b: RecipeBuilder, city: City, i: number): void {
  const neighbors = railNeighbors(city, i);
  if (neighbors.length < 3) return;
  for (const from of neighbors)
    for (const to of neighbors) {
      if (Math.abs(from - i) !== 1 || Math.abs(to - i) !== N) continue;
      for (const side of [-0.155, 0.155]) {
        let prev: { x: number; z: number } | undefined;
        for (let k = 0; k <= 6; k++) {
          const { x, z, heading } = sampleBend(city, i, true, from, to, k / 6);
          const a = x + side * Math.sin(heading),
            d = z + side * Math.cos(heading);
          if (prev) {
            const dx = a - prev.x,
              dz = d - prev.z;
            b.box(
              (a + prev.x) / 2,
              0.108,
              (d + prev.z) / 2,
              Math.hypot(dx, dz) + 0.01,
              0.018,
              0.028,
              0xe7e0cc,
              Math.atan2(-dz, dx),
            );
          }
          prev = { x: a, z: d };
        }
      }
    }
}

function wild(
  b: RecipeBuilder,
  city: City,
  x: number,
  z: number,
  r: number,
  q: number,
  lod: number,
): void {
  const d = terrainOf(city).bank(x, z);
  if (d < 0.5) {
    if (!lod && r > 0.73 && d > -0.31)
      b.add('shrub', x, -0.17, z, q * 0.39 + 0.1, q * 0.41 + 0.09, q * 0.4 + 0.1, 0xaaa89a, r);
    return;
  }
  const field =
    0.46 +
    0.26 * Math.sin(x * 0.55 + z * 0.32) +
    0.18 * Math.sin(z * 0.68 - x * 0.19) +
    0.11 * Math.cos(x * 0.96 + z * 0.64);
  if (r < field + 0.04) {
    const count = lod ? 1 : field > 0.62 ? 4 : 2;
    for (let n = 0; n < count; n++) {
      const u = hash(x, z, 5 + n),
        v = hash(x, z, 11 + n);
      const scale = (0.36 + 0.58 * u) * (0.66 + 0.52 * field) * (lod === 2 ? 1.38 : 1);
      tree(b, x + v * 0.8 - 0.4, z + hash(z, x, n) * 0.8 - 0.4, scale, hash(x, z, 41 + n), lod);
    }
  } else if (!lod && q > 0.53) {
    for (let j = 0; j < 3; j++)
      b.add(
        'shrub',
        x + hash(z, x, j) * 0.6 - 0.3,
        0.04,
        z + j * 0.14 - 0.16,
        0.145,
        0.147,
        0.164,
        j === 0 ? 0xe6c059 : 0x8bbc42,
      );
  }
}

// Empty lots show a surveyed plot, never a finished building. During the
// last month, builders stake out the foundation inside the colored border.
const vacantTints: Record<number, number> = {
  2: 0x40dd80,
  3: 0x46baf5,
  4: 0xf4bb37,
  33: 0xc980ff,
};

function vacantLot(
  b: RecipeBuilder,
  x: number,
  z: number,
  type: number,
  foundation: boolean,
  lod: number,
): void {
  const tint = vacantTints[zoneGroup(type)];
  b.add('lawn', x, 0.012, z, 0.965, 0.024, 0.965, tint);
  if (lod === 2) return;
  b.add('lawn', x, 0.026, z, 0.81, 0.012, 0.81, foundation ? 0xc19566 : 0xd9d4a3);
  if (!lod)
    for (const dx of [-0.404, 0.404])
      for (const dz of [-0.404, 0.404]) {
        b.box(x + dx, 0.065, z + dz, 0.04, 0.117, 0.04, 0xfff2d4);
        b.box(x + dx, 0.124, z + dz, 0.05, 0.038, 0.05, tint);
      }
  if (!foundation) return;
  b.add('paving', x, 0.054, z, 0.62, 0.044, 0.61, 0xbec3bf);
  if (!lod) {
    for (const dx of [-0.25, 0.25])
      for (const dz of [-0.25, 0.25]) b.box(x + dx, 0.135, z + dz, 0.03, 0.16, 0.03, 0x84654c);
    for (let k = 0; k < 3; k++)
      b.box(x + 0.13, 0.104 + k * 0.043, z + 0.2, 0.38, 0.04, 0.095, 0xcb8550);
    b.add('cone', x - 0.25, 0.105, z + 0.34, 0.095, 0.18, 0.095, 0xff7224);
  }
}

export const CHUNK = 8;
export function makeChunk(
  city: City,
  x0: number,
  z0: number,
  lod: number,
  high = false,
  layout: ChunkLayout = { bridges: bridgeRuns(city), towers: towerParcels(city) },
): Recipe {
  const elevFn = terrainOf(city).elevation;
  const b = new Recipe();
  b.roads = [];
  b.rotors = [];
  b.trains = [];
  b.metro = [];
  for (let z = z0; z < z0 + CHUNK; z++)
    for (let x = x0; x < x0 + CHUNK; x++) {
      const i = z * N + x,
        k = city.type[i],
        lv = city.level[i],
        r = hash(x, z, 2),
        q = hash(x, z, 3);
      const bridge = layout.bridges[i];
      if (bridge === AZURE_SPAN) b.azureBridge = true;
      const span = spanInfo(bridge);
      if (span)
        drawBridgeArt(
          b,
          span.style,
          x,
          z,
          span.ew,
          span.start,
          span.length,
          span.edge,
          span.deck,
          lod,
        );
      const customSurface = Boolean(span && !city.over[i] && !city.viaduct[i]);
      if (city.viaduct[i]) {
        drawViaduct(b, city, x, z, i, lod);
        if (!lod) b.trains.push([x, z, 46]);
      }
      if (city.over[i]) {
        if (!drawJunction(b, city, x, z, i, true, lod) && !freewayRamp(b, city, x, z, i, lod))
          infrastructure(b, city, x, z, i, 15, lod, !!span);
        if (!lod) b.roads.push([x, z, q, 15]);
        if (k === 14 && freewayLink(city, i)) continue;
      }
      if (city.under[i]) b.metro.push([x, z, city.under[i]]);
      if (city.under[i] === 20) subway(b, city, x, z, i);
      if (city.fast[i] || city.portals[i]) railDetail(b, city, x, z, i, lod);
      if (city.bus[i]) stop(b, city, x, z, i);
      if (city.crossing[i]) infrastructure(b, city, x, z, i, 17, lod);
      if (bridge === STRAIT_SPAN) straitBridge(b, x, z, lod);
      if (
        ((k === 11 && lv >= 3) || (city.site[i] && isAnchor(city.site[i]))) &&
        skylineFeature(b, city, x, z, k, lod)
      )
        continue;
      if (city.site[i] || (k >= 23 && k <= 28)) {
        if (!isAnchor(city.site[i])) continue;
        const size = siteSize(city.site[i]);
        if (k >= 38) civic(b, x, z, size, k, lod, tree);
        else if (k >= 23)
          landmark(
            b,
            x,
            z,
            size,
            k,
            lod,
            tree,
            shoreDirection(i, size, terrainOf(city).water),
            terrainOf(city),
          );
        else campus(b, x, z, size, k, lod, tree);
        continue;
      }
      if (!k) {
        if (
          !city.viaduct[i] &&
          !city.over[i] &&
          city.under[i] !== 20 &&
          !reservesShore(city, x, z)
        ) {
          b.lift = Math.max(0, elevFn(x, z));
          if (b.lift < 3.4) wild(b, city, x, z, r, q, lod);
          b.lift = 0;
        }
      } else if (isStreet(k)) {
        if (
          !drawJunction(b, city, x, z, i, false, lod) &&
          !overpass(b, city, x, z, i, lod) &&
          !drawTaper(b, city, x, z, i, lod) &&
          !drawBend(b, city, x, z, i, false, lod)
        ) {
          if (k === 1) road(b, city, x, z, i, lod, customSurface);
          else infrastructure(b, city, x, z, i, k, lod, customSurface);
        }
        if (!lod) b.roads.push([x, z, q, k]);
      } else if (isRail(k)) {
        if (!drawBend(b, city, x, z, i, true, lod)) {
          infrastructure(b, city, x, z, i, k, lod, customSurface);
          if (!lod && k === 17) switches(b, city, i);
        }
      } else if (k === 5) park(b, x, z, r, q, lod, tree);
      else if (k >= 6 && k <= 9) {
        utility(b, x, z, k, lod);
        if (k === 6) b.rotors.push([x, z]);
      } else if (k === 21 || k === 22) powerPlant(b, x, z, k, lod);
      else if (!lv) vacantLot(b, x, z, k, city.buildMonths[i] === 1, lod);
      else {
        const first = lod
          ? null
          : {
              house: (b.data.house?.m.length ?? 0) / 16,
              glass: (b.data.glass?.m.length ?? 0) / 16,
            };
        const site = towerSite(layout.towers, i);
        if (site && site.anchor !== i) continue;
        const towerStyle = skyscraperStyle(city.terrainId, x, z, k, lv);
        if (site) drawLargeTower(b, site, k, lod);
        else if (towerStyle) skyscraper(b, towerStyle, x, z, k, lv, lod);
        else if (!alternateLot(b, x, z, k, lv, r, q, lod, tree)) {
          if (k >= 29) developedLot(b, x, z, k, lv, r, q, lod, tree);
          else if (k === 4) factory(b, x, z, lv, r, q, lod);
          else if (k === 2) cottage(b, x, z, r, q, lod, tree, lv);
          else tower(b, x, z, k, lv, r, q, lod, tree);
        }
        if (first) windowDetails(b, first, lod, high);
      }
    }
  waterfront(b, city, x0, z0, lod);
  if (high && !lod) {
    for (const key of ['house', 'glass']) {
      if (!b.data[key]) continue;
      b.data[key + 'Fine'] = b.data[key];
      delete b.data[key];
    }
  }
  return b.pack();
}
