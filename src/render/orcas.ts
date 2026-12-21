import * as T from 'three';
import type { City } from '../shared/sim.ts';
import { MID, N, terrainOf } from '../shared/world.ts';

interface OrcaRig {
  group: T.Group;
  tail: T.Group;
  ripple: T.Mesh;
  rippleMat: T.MeshBasicMaterial;
  spout: T.Mesh;
  spoutMat: T.MeshBasicMaterial;
  scale: number;
  latOffset: number;
  phaseLag: number;
  divePhase: number;
  canBreach: boolean;
}

interface OrcaPod {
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
const MAX_PODS = 3;
const POD_MEMBERS: readonly {
  scale: number;
  bull: boolean;
  lat: number;
  lag: number;
  dive: number;
  breach: boolean;
}[] = [
  { scale: 1.08, bull: true, lat: 0, lag: 0, dive: 0, breach: false },
  { scale: 0.86, bull: false, lat: 0.62, lag: 0.22, dive: 1.35, breach: true },
  { scale: 0.58, bull: false, lat: -0.48, lag: 0.34, dive: 2.2, breach: true },
];

function makeOrca(
  scale: number,
  bull: boolean,
  latOffset: number,
  phaseLag: number,
  divePhase: number,
  canBreach: boolean,
): OrcaRig {
  const group = new T.Group();
  // Forward is +X.
  const blackMat = new T.MeshPhongMaterial({ color: 0x10151d, shininess: 68, specular: 0x4b6278 });
  const whiteMat = new T.MeshPhongMaterial({ color: 0xf4f7fa, shininess: 38 });
  const saddleMat = new T.MeshPhongMaterial({ color: 0x8e9ba8, shininess: 32 });

  // Streamlined torso.
  const body = new T.Mesh(new T.SphereGeometry(0.18, 16, 12), blackMat);
  body.scale.set(2.55, 0.92, 0.84);
  body.castShadow = true;
  group.add(body);

  // Crisp white belly & lower jaw.
  const belly = new T.Mesh(new T.SphereGeometry(0.165, 14, 10), whiteMat);
  belly.scale.set(2.15, 0.58, 0.72);
  belly.position.set(0.05, -0.068, 0);
  group.add(belly);

  // Iconic white oval eye patches + white flank patches + paddle pectoral flippers.
  for (const s of [-1, 1]) {
    const eyePatch = new T.Mesh(new T.SphereGeometry(0.052, 10, 8), whiteMat);
    eyePatch.scale.set(1.75, 0.62, 0.32);
    eyePatch.position.set(0.24, 0.055, s * 0.118);
    eyePatch.rotation.y = s * -0.24;
    eyePatch.rotation.z = -0.18;
    group.add(eyePatch);

    const flank = new T.Mesh(new T.SphereGeometry(0.068, 10, 8), whiteMat);
    flank.scale.set(1.5, 0.68, 0.3);
    flank.position.set(-0.14, -0.02, s * 0.125);
    flank.rotation.z = 0.25;
    group.add(flank);

    const flipper = new T.Mesh(new T.SphereGeometry(0.085, 10, 8), blackMat);
    flipper.scale.set(1.15, 0.22, 2.0);
    flipper.position.set(0.08, -0.08, s * 0.2);
    flipper.rotation.set(s * 0.42, -s * 0.38, -0.12);
    group.add(flipper);
  }

  // Tall iconic dorsal fin (taller and straighter on adult bulls).
  const finH = bull ? 0.38 : 0.24;
  const dorsal = new T.Mesh(new T.ConeGeometry(0.11, finH, 6), blackMat);
  dorsal.scale.set(1.35, 1, 0.28);
  dorsal.position.set(-0.02, 0.12 + finH * 0.44, 0);
  dorsal.rotation.z = bull ? 0.14 : 0.34;
  dorsal.castShadow = true;
  group.add(dorsal);

  // Grey-white saddle patch right behind the dorsal fin.
  const saddle = new T.Mesh(new T.SphereGeometry(0.095, 10, 8), saddleMat);
  saddle.scale.set(1.25, 0.42, 0.92);
  saddle.position.set(-0.17, 0.105, 0);
  group.add(saddle);

  // Articulated tail stock and horizontal flukes.
  const tail = new T.Group();
  tail.position.set(-0.34, 0, 0);
  const peduncle = new T.Mesh(
    new T.ConeGeometry(0.105, 0.36, 10).rotateZ(Math.PI / 2),
    blackMat,
  );
  peduncle.scale.set(1, 0.85, 0.65);
  peduncle.position.x = -0.16;
  tail.add(peduncle);

  for (const s of [-1, 1]) {
    const fluke = new T.Mesh(new T.BoxGeometry(0.12, 0.022, 0.22), blackMat);
    fluke.position.set(-0.34, 0.01, s * 0.1);
    fluke.rotation.y = -s * 0.45;
    tail.add(fluke);
  }
  group.add(tail);

  group.scale.setScalar(scale);
  group.visible = false;

  // Water-surface foam ripple ring.
  const rippleMat = new T.MeshBasicMaterial({
    color: 0xeef9ff,
    transparent: true,
    opacity: 0,
    depthWrite: false,
    side: T.DoubleSide,
  });
  const ripple = new T.Mesh(
    new T.RingGeometry(0.16, 0.25, 18).rotateX(-Math.PI / 2),
    rippleMat,
  );
  ripple.visible = false;

  // Brief misty blowhole spout puff on surfacing.
  const spoutMat = new T.MeshBasicMaterial({
    color: 0xf4fbff,
    transparent: true,
    opacity: 0,
    depthWrite: false,
  });
  const spout = new T.Mesh(new T.ConeGeometry(0.09, 0.28, 8).rotateX(Math.PI), spoutMat);
  spout.visible = false;

  return {
    group,
    tail,
    ripple,
    rippleMat,
    spout,
    spoutMat,
    scale,
    latOffset,
    phaseLag,
    divePhase,
    canBreach,
  };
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
  if (tx < 1 || tx >= N - 1 || tz < 1 || tz >= N - 1) return false;
  const i = tz * N + tx;
  if (!sea[i] || !terrainOf(city).water(tx, tz)) return false;
  return city.type[i] === 0 && city.over[i] === 0 && city.viaduct[i] === 0;
}

function loopFits(
  city: City,
  sea: Uint8Array,
  cx: number,
  cz: number,
  rx: number,
  rz: number,
  cosT: number,
  sinT: number,
): boolean {
  const bankFn = terrainOf(city).bank;
  const samples = 16;
  for (let k = 0; k < samples; k++) {
    const a = (k / samples) * Math.PI * 2;
    const lx = Math.cos(a) * rx;
    const lz = Math.sin(a) * rz;
    const wx = cx + lx * cosT - lz * sinT;
    const wz = cz + lx * sinT + lz * cosT;
    // Stay strictly in deep, open sea (never small lakes or narrow rivers).
    if (bankFn(wx, wz) > -2.3 || !isClearSea(city, sea, wx, wz)) return false;
  }
  return true;
}

function findOrcaPods(city: City, sea: Uint8Array): OrcaPod[] {
  const bankFn = terrainOf(city).bank;
  const cx0 = Array.isArray(city.center) && Number.isFinite(city.center[0]) ? city.center[0] : MID;
  const cz0 = Array.isArray(city.center) && Number.isFinite(city.center[1]) ? city.center[1] : MID;

  const candidates: { x: number; z: number; score: number }[] = [];
  for (let z = 8; z <= N - 9; z += 4) {
    for (let x = 8; x <= N - 9; x += 4) {
      if (!sea[z * N + x]) continue;
      const b = bankFn(x, z);
      if (b < -2.6) {
        const dist = Math.hypot(x - cx0, z - cz0);
        // Prefer wide open sea reasonably close to the coast.
        candidates.push({ x, z, score: Math.min(6.0, -b) * 1.4 - dist * 0.045 });
      }
    }
  }
  candidates.sort((a, b) => b.score - a.score);

  const pods: OrcaPod[] = [];
  const sizes: readonly [number, number][] = [
    [6.2, 3.4],
    [4.8, 2.2],
    [3.8, 1.5],
  ];
  for (const cand of candidates) {
    if (pods.length >= MAX_PODS) break;
    if (pods.some((p) => Math.hypot(p.cx - cand.x, p.cz - cand.z) < 26)) continue;

    let placed = false;
    for (const [rx, rz] of sizes) {
      for (let a = 0; a < 4; a++) {
        const theta = (a * Math.PI) / 4;
        const cosT = Math.cos(theta);
        const sinT = Math.sin(theta);
        if (loopFits(city, sea, cand.x, cand.z, rx, rz, cosT, sinT)) {
          const idx = pods.length;
          pods.push({
            cx: cand.x,
            cz: cand.z,
            rx,
            rz,
            cosT,
            sinT,
            speed: 0.14 + (idx % 2) * 0.025,
            dir: idx % 2 === 0 ? 1 : -1,
            phase: idx * 2.1,
          });
          placed = true;
          break;
        }
      }
      if (placed) break;
    }
  }
  return pods;
}

export class OrcaPods {
  rigs: OrcaRig[] = [];
  pods: OrcaPod[] = [];
  private seaMask: Uint8Array | null = null;
  private lastCity: City | null = null;
  private lastTerrain: unknown = null;
  private lastRev = -1;

  constructor(scene: T.Object3D) {
    for (let p = 0; p < MAX_PODS; p++) {
      for (const m of POD_MEMBERS) {
        const rig = makeOrca(m.scale, m.bull, m.lat, m.lag, m.dive + p * 1.7, m.breach);
        scene.add(rig.group);
        scene.add(rig.ripple);
        scene.add(rig.spout);
        this.rigs.push(rig);
      }
    }
  }

  refresh(city: City | null): void {
    if (!city) {
      this.pods = [];
      this.lastCity = null;
      this.lastTerrain = null;
      this.lastRev = -1;
      return;
    }
    const terrainKey = city.terrain ?? city.terrainId;
    if (city === this.lastCity && terrainKey === this.lastTerrain && city.revision === this.lastRev) {
      return;
    }
    if (terrainKey !== this.lastTerrain || !this.seaMask) {
      this.seaMask = buildSeaMask(city);
    }
    this.lastCity = city;
    this.lastTerrain = terrainKey;
    this.lastRev = city.revision;
    this.pods = findOrcaPods(city, this.seaMask);
  }

  update(t: number, city: City | null): void {
    const perPod = POD_MEMBERS.length;
    for (let p = 0; p < MAX_PODS; p++) {
      const pod = this.pods[p];
      for (let m = 0; m < perPod; m++) {
        const rig = this.rigs[p * perPod + m];
        if (!pod || !city) {
          rig.group.visible = rig.ripple.visible = rig.spout.visible = false;
          continue;
        }

        const a = (t * pod.speed - rig.phaseLag) * pod.dir + pod.phase;
        const lx = Math.cos(a) * pod.rx;
        const lz = Math.sin(a) * pod.rz;
        const dlx = -Math.sin(a) * pod.rx * pod.dir * pod.speed;
        const dlz = Math.cos(a) * pod.rz * pod.dir * pod.speed;

        const vx = dlx * pod.cosT - dlz * pod.sinT;
        const vz = dlx * pod.sinT + dlz * pod.cosT;
        const spd = Math.max(0.01, Math.hypot(vx, vz));
        const nx = -vz / spd;
        const nz = vx / spd;

        const wx = pod.cx + lx * pod.cosT - lz * pod.sinT + nx * rig.latOffset;
        const wz = pod.cz + lx * pod.sinT + lz * pod.cosT + nz * rig.latOffset;

        if (!this.seaMask || !isClearSea(city, this.seaMask, wx, wz)) {
          rig.group.visible = rig.ripple.visible = rig.spout.visible = false;
          continue;
        }

        // Graceful surfacing / porpoising cycle, with an occasional playful breach.
        const cycleRate = 0.62;
        const u = t * cycleRate + rig.divePhase;
        const cycleIdx = Math.floor(u / (Math.PI * 2));
        const breaching = rig.canBreach && ((cycleIdx % 4) + 4) % 4 === 1;
        const s = Math.sin(u);
        const c = Math.cos(u);
        const amp = breaching ? 0.34 : 0.16;
        const baseY = WATER_Y - (breaching ? 0.08 : 0.12);
        const y = baseY + s * amp;
        const vy = c * amp * cycleRate;

        const yaw = Math.atan2(-vz, vx);
        const pitch = Math.max(-0.55, Math.min(0.6, Math.atan2(vy, spd)));
        const roll = pod.dir * 0.12 + (breaching && s > 0 ? Math.sin(u * 2) * 0.18 : 0);

        rig.group.visible = true;
        rig.group.position.set(wx, y, wz);
        rig.group.rotation.order = 'YXZ';
        rig.group.rotation.set(roll, yaw, pitch);
        rig.tail.rotation.z = Math.sin(t * 4.4 + rig.divePhase) * 0.32;

        // Expanding foam ripple ring while breaking the surface.
        const above = y + 0.1 * rig.scale - WATER_Y;
        if (above > -0.04) {
          const pulse = (u / (Math.PI * 2)) % 1;
          const ringScale = (0.9 + Math.max(0, s) * (breaching ? 2.4 : 1.45) + pulse * 0.25) * rig.scale;
          rig.ripple.visible = true;
          rig.ripple.position.set(wx, WATER_Y + 0.012, wz);
          rig.ripple.scale.set(ringScale, 1, ringScale);
          rig.rippleMat.opacity = Math.min(0.68, Math.max(0, (above + 0.04) * 2.1));
        } else {
          rig.ripple.visible = false;
        }

        // Brief misty blowhole spout right as the orca crests on a normal breath.
        if (!breaching && s > 0.72 && c > -0.35) {
          const k = (s - 0.72) / 0.28;
          rig.spout.visible = true;
          rig.spout.position.set(
            wx + (vx / spd) * 0.16 * rig.scale,
            WATER_Y + (0.14 + k * 0.16) * rig.scale,
            wz + (vz / spd) * 0.16 * rig.scale,
          );
          const sp = (0.6 + k * 0.75) * rig.scale;
          rig.spout.scale.set(sp, sp * 1.15, sp);
          rig.spoutMat.opacity = 0.55 * k;
        } else {
          rig.spout.visible = false;
        }
      }
    }
  }
}
