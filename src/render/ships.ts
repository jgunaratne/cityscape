import * as T from 'three';
import type { City } from '../shared/sim.ts';
import { MID, N, terrainOf } from '../shared/world.ts';

interface ShipRig {
  group: T.Group;
  bridgeWinMat: T.MeshBasicMaterial;
  wake: T.Mesh;
  masthead: T.Mesh;
}

interface ShippingLane {
  cx: number;
  cz: number;
  rx: number;
  rz: number;
  cosT: number;
  sinT: number;
  speed: number;
  dir: number;
  phase: number;
}

const WATER_Y = -0.22;
const MAX_SHIPS = 4;
const HULL_COLORS = [0x1c2f4a, 0x263440, 0x1b4d4f, 0x3b2838];
const FUNNEL_COLORS = [0xe05232, 0x2386c8, 0xf0a824, 0x20947a];
const CONTAINER_COLORS = [
  0xd94336, 0x2478bd, 0xeb8f24, 0x26947c, 0xf0ede4, 0x3d6385, 0xc9a227, 0x5c7d47,
];

function makeContainerShip(seed: number): ShipRig {
  const group = new T.Group();
  // Forward is +X.
  const hullMat = new T.MeshPhongMaterial({
    color: HULL_COLORS[seed % HULL_COLORS.length],
    shininess: 32,
  });
  const bootMat = new T.MeshLambertMaterial({ color: 0xa62c24 });
  const deckMat = new T.MeshLambertMaterial({ color: 0x54606c });
  const whiteMat = new T.MeshPhongMaterial({ color: 0xf4f6f8, shininess: 28 });
  const funnelMat = new T.MeshLambertMaterial({ color: FUNNEL_COLORS[seed % FUNNEL_COLORS.length] });

  // Red anti-fouling waterline boot-top & main steel hull.
  const boot = new T.Mesh(new T.BoxGeometry(2.35, 0.08, 0.62), bootMat);
  boot.position.set(-0.08, -0.01, 0);
  group.add(boot);

  const hull = new T.Mesh(new T.BoxGeometry(2.35, 0.22, 0.64), hullMat);
  hull.position.set(-0.08, 0.12, 0);
  hull.castShadow = true;
  group.add(hull);

  // Tapered flared bow + bulbous bow.
  const bow = new T.Mesh(new T.ConeGeometry(0.45, 0.62, 4).rotateY(Math.PI / 4).rotateZ(-Math.PI / 2), hullMat);
  bow.scale.set(1, 0.52, 1.0);
  bow.position.set(1.38, 0.13, 0);
  bow.castShadow = true;
  group.add(bow);

  const deck = new T.Mesh(new T.BoxGeometry(2.26, 0.02, 0.58), deckMat);
  deck.position.set(-0.08, 0.235, 0);
  group.add(deck);

  // Dense, colorful multi-tier stacks of shipping containers.
  const cGeo = new T.BoxGeometry(0.38, 0.115, 0.125);
  let k = seed * 7 + 3;
  for (let bay = 0; bay < 4; bay++) {
    const bx = -0.32 + bay * 0.42;
    for (let col = 0; col < 4; col++) {
      const bz = -0.2 + col * 0.133;
      const tiers = 2 + ((k + bay + col) % 2);
      for (let tier = 0; tier < tiers; tier++) {
        k = (k * 17 + 5) % 97;
        const box = new T.Mesh(
          cGeo,
          new T.MeshLambertMaterial({ color: CONTAINER_COLORS[k % CONTAINER_COLORS.length] }),
        );
        box.position.set(bx, 0.3 + tier * 0.118, bz);
        box.castShadow = true;
        group.add(box);
      }
    }
  }

  // White stern superstructure / accommodation block & wide navigation bridge.
  const house = new T.Mesh(new T.BoxGeometry(0.46, 0.46, 0.52), whiteMat);
  house.position.set(-0.88, 0.46, 0);
  house.castShadow = true;
  group.add(house);

  const bridge = new T.Mesh(new T.BoxGeometry(0.3, 0.13, 0.68), whiteMat);
  bridge.position.set(-0.84, 0.74, 0);
  group.add(bridge);

  const bridgeWinMat = new T.MeshBasicMaterial({ color: 0x26435c });
  const win = new T.Mesh(new T.BoxGeometry(0.315, 0.055, 0.64), bridgeWinMat);
  win.position.set(-0.84, 0.75, 0);
  group.add(win);

  // Funnel / smokestack behind the bridge.
  const funnel = new T.Mesh(new T.BoxGeometry(0.22, 0.28, 0.2), funnelMat);
  funnel.position.set(-1.04, 0.82, 0);
  group.add(funnel);

  // Radar mast & navigation lights.
  const mast = new T.Mesh(new T.CylinderGeometry(0.015, 0.02, 0.32, 6), whiteMat);
  mast.position.set(-0.82, 0.96, 0);
  group.add(mast);

  const masthead = new T.Mesh(
    new T.SphereGeometry(0.036, 6, 6),
    new T.MeshBasicMaterial({ color: 0xfff6d6 }),
  );
  masthead.position.set(-0.82, 1.13, 0);
  group.add(masthead);

  for (const s of [-1, 1]) {
    const nav = new T.Mesh(
      new T.SphereGeometry(0.028, 6, 6),
      new T.MeshBasicMaterial({ color: s < 0 ? 0xff3b30 : 0x30e87a }),
    );
    nav.position.set(-0.84, 0.78, s * 0.35);
    group.add(nav);
  }

  // Soft translucent white stern foam wake.
  const wake = new T.Mesh(
    new T.PlaneGeometry(1.9, 0.66).rotateX(-Math.PI / 2),
    new T.MeshBasicMaterial({
      color: 0xeaf8ff,
      transparent: true,
      opacity: 0.38,
      depthWrite: false,
    }),
  );
  wake.position.set(-2.05, 0.012, 0);
  group.add(wake);

  group.visible = false;
  return { group, bridgeWinMat, wake, masthead };
}

function buildSeaMask(city: City): Uint8Array {
  const mask = new Uint8Array(N * N);
  const terrain = terrainOf(city);
  const q = new Int32Array(N * N);
  let head = 0;
  let tail = 0;
  const push = (x: number, z: number): void => {
    const i = z * N + x;
    if (mask[i] || !terrain.water(x, z)) return;
    mask[i] = 1;
    q[tail++] = i;
  };
  for (let k = 0; k < N; k++) {
    push(k, 0);
    push(k, N - 1);
    push(0, k);
    push(N - 1, k);
  }
  while (head < tail) {
    const cur = q[head++];
    const x = cur % N;
    const z = (cur / N) | 0;
    if (x > 0) push(x - 1, z);
    if (x + 1 < N) push(x + 1, z);
    if (z > 0) push(x, z - 1);
    if (z + 1 < N) push(x, z + 1);
  }
  return mask;
}

function isClearSea(city: City, sea: Uint8Array, x: number, z: number): boolean {
  const tx = Math.round(x);
  const tz = Math.round(z);
  if (tx < 2 || tx >= N - 2 || tz < 2 || tz >= N - 2) return false;
  const i = tz * N + tx;
  const terrain = terrainOf(city);
  // Strictly open sea connected to the map boundary (never small lakes or narrow rivers).
  if (!sea[i] || !terrain.water(tx, tz) || terrain.bank(x, z) > -2.5) return false;
  return city.type[i] === 0 && city.over[i] === 0 && city.viaduct[i] === 0;
}

function laneFits(
  city: City,
  sea: Uint8Array,
  cx: number,
  cz: number,
  rx: number,
  rz: number,
  cosT: number,
  sinT: number,
): boolean {
  for (let k = 0; k < 20; k++) {
    const a = (k / 20) * Math.PI * 2;
    const lx = Math.cos(a) * rx;
    const lz = Math.sin(a) * rz;
    if (!isClearSea(city, sea, cx + lx * cosT - lz * sinT, cz + lx * sinT + lz * cosT)) return false;
  }
  return true;
}

function findShippingLanes(city: City, sea: Uint8Array, wanted: number): ShippingLane[] {
  const bankFn = terrainOf(city).bank;
  const cx0 = Array.isArray(city.center) && Number.isFinite(city.center[0]) ? city.center[0] : MID;
  const cz0 = Array.isArray(city.center) && Number.isFinite(city.center[1]) ? city.center[1] : MID;
  const cands: { x: number; z: number; score: number }[] = [];
  for (let z = 10; z <= N - 11; z += 6) {
    for (let x = 10; x <= N - 11; x += 6) {
      if (!sea[z * N + x]) continue;
      const b = bankFn(x, z);
      if (b < -2.8) {
        const dist = Math.hypot(x - cx0, z - cz0);
        cands.push({ x, z, score: Math.min(8, -b) * 2.0 - dist * 0.03 });
      }
    }
  }
  cands.sort((a, b) => b.score - a.score);

  const lanes: ShippingLane[] = [];
  const sizes: readonly [number, number][] = [
    [11, 5.5],
    [8, 4.0],
    [5.5, 2.4],
  ];
  for (const c of cands) {
    if (lanes.length >= wanted) break;
    if (lanes.some((l) => Math.hypot(l.cx - c.x, l.cz - c.z) < 20)) continue;
    let placed = false;
    for (const [rx, rz] of sizes) {
      for (let a = 0; a < 4; a++) {
        const theta = (a * Math.PI) / 4;
        const cosT = Math.cos(theta);
        const sinT = Math.sin(theta);
        if (laneFits(city, sea, c.x, c.z, rx, rz, cosT, sinT)) {
          const idx = lanes.length;
          lanes.push({
            cx: c.x,
            cz: c.z,
            rx,
            rz,
            cosT,
            sinT,
            speed: 0.045 + (idx % 2) * 0.01,
            dir: idx % 2 === 0 ? 1 : -1,
            phase: idx * 1.85,
          });
          placed = true;
          break;
        }
      }
      if (placed) break;
    }
  }
  return lanes;
}

export class ContainerShips {
  rigs: ShipRig[] = [];
  lanes: ShippingLane[] = [];
  private seaMask: Uint8Array | null = null;
  private lastCity: City | null = null;
  private lastTerrain: unknown = null;
  private lastRev = -1;

  constructor(scene: T.Object3D) {
    for (let i = 0; i < MAX_SHIPS; i++) {
      const rig = makeContainerShip(i);
      scene.add(rig.group);
      this.rigs.push(rig);
    }
  }

  refresh(city: City | null): void {
    if (!city) {
      this.lanes = [];
      this.lastCity = null;
      this.lastRev = -1;
      return;
    }
    const terrainKey = city.terrain ?? city.terrainId;
    if (city === this.lastCity && terrainKey === this.lastTerrain && city.revision === this.lastRev)
      return;
    if (terrainKey !== this.lastTerrain || !this.seaMask) {
      this.seaMask = buildSeaMask(city);
    }
    this.lastCity = city;
    this.lastTerrain = terrainKey;
    this.lastRev = city.revision;
    const ports = city.stats?.seaports ?? 0;
    if (ports <= 0) {
      this.lanes = [];
      return;
    }
    this.lanes = findShippingLanes(city, this.seaMask, Math.min(MAX_SHIPS, ports * 2));
  }

  update(t: number, nightAmt: number, city: City | null): void {
    for (let i = 0; i < MAX_SHIPS; i++) {
      const rig = this.rigs[i];
      const lane = this.lanes[i];
      if (!lane || !city) {
        rig.group.visible = false;
        continue;
      }
      const a = t * lane.speed * lane.dir + lane.phase;
      const lx = Math.cos(a) * lane.rx;
      const lz = Math.sin(a) * lane.rz;
      const wx = lane.cx + lx * lane.cosT - lz * lane.sinT;
      const wz = lane.cz + lx * lane.sinT + lz * lane.cosT;
      if (!this.seaMask || !isClearSea(city, this.seaMask, wx, wz)) {
        rig.group.visible = false;
        continue;
      }
      const dlx = -Math.sin(a) * lane.rx * lane.dir;
      const dlz = Math.cos(a) * lane.rz * lane.dir;
      const vx = dlx * lane.cosT - dlz * lane.sinT;
      const vz = dlx * lane.sinT + dlz * lane.cosT;
      rig.group.visible = true;
      rig.group.position.set(wx, WATER_Y + Math.sin(t * 0.9 + i * 1.4) * 0.014, wz);
      rig.group.rotation.order = 'YXZ';
      rig.group.rotation.set(
        Math.sin(t * 0.7 + i) * 0.022,
        Math.atan2(-vz, vx),
        Math.cos(t * 0.55 + i) * 0.012,
      );
      rig.bridgeWinMat.color.setHex(nightAmt > 0.25 ? 0xffe49e : 0x26435c);
      rig.masthead.visible = nightAmt > 0.2 || Math.sin(t * 2.4 + i) > 0.3;
      const ws = 0.92 + Math.sin(t * 2.2 + i) * 0.08;
      rig.wake.scale.set(ws, 1, 1);
    }
  }
}
