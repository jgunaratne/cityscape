import { isAzure } from '../shared/util.ts';
import type { DistrictPlan, PlanStroke } from '../shared/protocol.ts';
import type { City } from '../shared/sim.ts';
import { civicLayers, civicTint } from '../ui/reports.ts';
import { isZone } from '../shared/zoning.ts';
import { sunlight, updateShore, updateSkyline, updateTerrain } from './environment.ts';
import * as T from 'three';
import { isStreet } from './transport/transport.ts';
import { roadHeight } from './transport/overpass.ts';
import { freewayHeight } from './transport/freeway.ts';
import { VIADUCT_HEIGHT, viaductHeight } from './transport/viaduct.ts';
import { MID, N, clamp, terrainOf } from '../shared/world.ts';
import { loadSurfaces, detailStrength } from './surfaces.ts';
import { landscape, lens } from './materials.ts';
import { CHUNK, Batches, makeChunk } from './models.ts';
import type { ChunkLayout, Recipe } from './models.ts';
import { towerShapes } from './buildings/towerShapes.ts';
import { towerParcels } from './buildings/towerParcels.ts';
import { bridgeRuns } from './transport/bridgeRuns.ts';
import { RiverMirror, setLight, sky, lightPresets } from './sky.ts';
import type { LightMode } from './sky.ts';
import { Scenery } from './cache.ts';
import { StreetLights } from './illumination.ts';
import { Motion } from './motion.ts';

export type ViewMode = '3D' | 'ISO' | '2D';
export type DetailLevel = 'low' | 'auto' | 'high';

export interface OrbitState {
  yaw: number;
  pitch: number;
  vYaw: number;
  vPitch: number;
}

function isLightMode(mode: string): mode is LightMode {
  return Object.hasOwn(lightPresets, mode);
}

const flat = new T.Plane(new T.Vector3(0, 1, 0), 0);
const deg = Math.PI / 180;
export const zoneColors = [
  0xf25548, 0xf4f4ee, 0x44e788, 0x39aaff, 0xffc443, 0x9aeb3c, 0xffe155, 0x46ebff, 0xe98af7,
  0x896ffa, 0x30ce71, 0x3483ff, 0x62e6fc, 0xffdf62, 0x9cbbff, 0xaff2fe, 0x23dcff, 0xffb230,
  0xffffff, 0xba70ff, 0xff96fb, 0xcc7959, 0x55dbcd, 0x47cbfa, 0xa1acff, 0xe88731, 0xffe990,
  0xed91fa, 0xd27cff, 0x50ce79, 0x3c93ff, 0xf8ae34, 0xf18b32, 0xc9b4d6, 0xb39bc2, 0x9d83ad,
];

zoneColors.push(
  0x34ecdc,
  0xffbc39,
  0xf3d28c,
  0xff6e6a,
  0xff524b,
  0x5b91e8,
  0x55b4da,
  0xa5a4f0,
  0xfebc55,
  0x6fe690,
  0xff9575,
  0x7aa4ff,
  0xc99c68,
  0x4ea84b,
  0x1eb8f0,
  0x0088ff,
  0xf5e6c8,
  0xff7a45,
  0x52e0a8,
  0x66b8e8,
  0xffd43b,
  0x4eb8a6,
  0xe8d5b0,
  0xf2efe6,
  0xd49a6a,
  0x7ad4f5,
  0x00e5ff,
);
export class View {
  city: City;
  scene: T.Scene;
  canvas: HTMLCanvasElement;
  renderer: T.WebGLRenderer;
  sun: T.DirectionalLight;
  ambient: T.HemisphereLight;
  fill: T.DirectionalLight;
  lighting!: LightMode;
  riverMirror: RiverMirror;
  time: { value: number };
  fx: ReturnType<typeof lens>;
  batches: Batches;
  scenery: Scenery;
  lamps: StreetLights;
  moving: T.Group;
  motion: Motion;
  cache: Map<string, Recipe>;
  lastTiles: Float64Array;
  ray: T.Raycaster;
  detail: DetailLevel;
  doBlur: boolean;
  reduced: boolean;
  shortcuts = true;
  mode: ViewMode;
  grid: T.GridHelper;
  cursor: T.InstancedMesh;
  proposal: T.InstancedMesh;
  builder: T.InstancedMesh;
  zoning: T.InstancedMesh;
  surfacesReady: boolean;
  needsFrame = false;
  sceneryDirty = false;
  dirty = false;
  cameraDirty = false;
  contextLost: boolean;
  onContextLost: (e: Event) => void;
  onContextRestored: () => void;
  shadowKey = '';
  rev = -1;
  key = '';
  lastT: number | undefined = undefined;
  stroke: PlanStroke | null = null;
  strokeStart = 0;
  selection: number[] = [];
  x = MID;
  z = MID;
  zoom = 1;
  yaw = 0;
  pitch = 0;
  w = 0;
  h = 0;
  span = 0;
  camera!: T.PerspectiveCamera | T.OrthographicCamera;
  orbit: OrbitState | null = null;
  cutaway = false;
  layer = '';
  densityTypes: Uint8Array | ArrayLike<number> | null = null;
  lightMode: LightMode | undefined = undefined;
  layout: ChunkLayout | undefined = undefined;
  paused = false;
  speed?: number;

  constructor(canvas: HTMLCanvasElement, city: City) {
    this.city = city;
    this.scene = new T.Scene();
    this.scene.background = new T.Color(0xb6e1ee);
    this.scene.fog = new T.Fog(0xbce2f3, 32, 65);
    this.canvas = canvas;
    this.renderer = new T.WebGLRenderer({
      canvas,
      powerPreference: 'high-performance',
      alpha: false,
    });
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = T.PCFSoftShadowMap;
    this.renderer.shadowMap.autoUpdate = false;
    this.renderer.info.autoReset = false;
    const sun = (this.sun = new T.DirectionalLight(0xfff0cf, 2.52));
    sun.castShadow = true;
    sun.shadow.mapSize.set(2048, 2048);
    sun.shadow.normalBias = 0.017;
    sun.shadow.bias = -0.00018;
    sun.shadow.intensity = 0.85;
    this.ambient = new T.HemisphereLight();
    this.scene.add(sun, sun.target, this.ambient);
    const fill = new T.DirectionalLight(0xe5f5ff, 0.51);
    fill.position.set(6, 4, -7);
    this.fill = fill;
    this.scene.add(fill);
    setLight(this, 'day');
    updateTerrain(city);
    this.riverMirror = new RiverMirror();
    this.time = landscape(this.scene, city);
    this.fx = lens();
    this.batches = new Batches(this.scene);
    this.scenery = new Scenery(this.scene);
    this.lamps = new StreetLights(this.scene);
    this.moving = new T.Group();
    this.scene.add(this.moving);
    this.motion = new Motion(this.moving);
    this.cache = new Map();
    this.lastTiles = new Float64Array(N * N);
    this.ray = new T.Raycaster();
    this.detail = 'auto';
    this.doBlur = true;
    this.reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    this.mode = '3D';
    this.grid = new T.GridHelper(N, N, 0xe8fff3, 0xe8fff3);
    if (!Array.isArray(this.grid.material)) {
      this.grid.material.transparent = true;
      this.grid.material.opacity = 0.34;
    }
    this.grid.position.set(MID - 0.5, 0.075, MID - 0.5);
    this.grid.visible = false;
    this.scene.add(this.grid);
    this.cursor = new T.InstancedMesh(
      new T.PlaneGeometry(0.97, 0.97).rotateX(-Math.PI / 2),
      new T.MeshBasicMaterial({
        transparent: true,
        opacity: 0.58,
        depthTest: false,
        depthWrite: false,
      }),
      N * N,
    );
    this.proposal = new T.InstancedMesh(
      new T.PlaneGeometry(0.94, 0.94).rotateX(-Math.PI / 2),
      new T.MeshBasicMaterial({
        transparent: true,
        opacity: 0.78,
        depthTest: false,
        depthWrite: false,
      }),
      149,
    );
    this.builder = new T.InstancedMesh(
      this.proposal.geometry,
      (this.proposal.material as T.Material).clone(),
      121,
    );
    if (!Array.isArray(this.builder.material)) this.builder.material.opacity = 0.65;
    this.builder.frustumCulled = false;
    this.builder.layers.set(1);
    this.builder.renderOrder = 5;
    this.builder.count = 0;
    this.scene.add(this.builder);
    this.proposal.renderOrder = 6;
    this.proposal.frustumCulled = false;
    this.proposal.layers.set(1);
    this.proposal.count = 0;
    this.scene.add(this.proposal);
    this.cursor.renderOrder = 5;
    this.cursor.frustumCulled = false;
    this.cursor.count = 0;
    this.scene.add(this.cursor);
    this.zoning = new T.InstancedMesh(
      new T.PlaneGeometry(0.94, 0.94).rotateX(-Math.PI / 2),
      new T.MeshBasicMaterial({
        transparent: true,
        opacity: 0.49,
        depthTest: false,
        depthWrite: false,
      }),
      N * N,
    );
    this.zoning.renderOrder = 4;
    this.zoning.frustumCulled = false;
    this.zoning.visible = false;
    this.scene.add(this.zoning);
    for (const mesh of [this.grid, this.cursor, this.zoning]) mesh.layers.set(1);
    this.surfacesReady = false;
    loadSurfaces()
      .then(() => {
        this.surfacesReady = true;
        this.needsFrame = this.sceneryDirty = true;
      })
      .catch((e) => console.warn('Using plain materials; a texture could not be loaded.', e));
    this.contextLost = false;
    this.onContextLost = (e) => {
      e.preventDefault();
      this.contextLost = true;
    };
    this.onContextRestored = () => {
      this.contextLost = false;
      this.shadowKey = '';
      this.sceneryDirty = this.dirty = this.needsFrame = true;
      this.resize();
    };
    canvas.addEventListener('webglcontextlost', this.onContextLost);
    canvas.addEventListener('webglcontextrestored', this.onContextRestored);
    this.home();
    this.resize();
  }
  setCity(city: City): void {
    this.city = city;
    updateTerrain(city);
    for (const name of ['land', 'water']) {
      const obj = this.scene.getObjectByName(name);
      if (obj) {
        this.scene.remove(obj);
        if (obj instanceof T.Mesh) {
          obj.geometry?.dispose();
          if (Array.isArray(obj.material)) {
            for (const mat of obj.material) mat.dispose();
          } else {
            obj.material?.dispose();
          }
        }
      }
    }
    this.time = landscape(this.scene, city);
    this.rev = -1;
    this.key = '';
    this.shadowKey = '';
    this.lastT = undefined;
    this.lastTiles.fill(0);
    this.cache.clear();
    this.stroke = null;
    this.selection = [];
    this.cursor.count = 0;
    this.proposal.count = 0;
    this.builder.count = 0;
    this.batches.upload([]);
    this.lamps.refresh(city, []);
    this.motion.refresh(city, []);
    this.home();
    this.renderer.shadowMap.needsUpdate = true;
    this.sceneryDirty = true;
    this.dirty = true;
    this.needsFrame = true;
  }
  elevationAt(x: number, z: number): number {
    return terrainOf(this.city).elevation(x, z);
  }
  setLighting(mode: LightMode | string): void {
    if (isLightMode(mode)) setLight(this, mode);
  }
  home(): void {
    if (isAzure(this.city)) {
      this.x = MID - 0.15;
      this.z = MID - 0.75;
      this.zoom = 1;
    } else {
      const center = this.city?.center;
      this.x = Array.isArray(center) && Number.isFinite(center[0]) ? center[0] : MID;
      this.z = Array.isArray(center) && Number.isFinite(center[1]) ? center[1] : MID;
      this.zoom = this.mode === '3D' ? 0.68 : 0.75;
    }
    this.setMode(this.mode);
  }
  setMode(mode: ViewMode): void {
    this.orbit = null;
    this.mode = mode;
    this.yaw = mode === '2D' ? 0 : mode === 'ISO' ? Math.PI / 4 : 34 * deg;
    this.pitch =
      mode === '2D' ? 89.999 * deg : mode === 'ISO' ? Math.asin(1 / Math.sqrt(3)) : 39 * deg;
    this.camera =
      mode === '3D'
        ? new T.PerspectiveCamera(32, 1, 0.2, 600)
        : new T.OrthographicCamera(-1, 1, 1, -1, 0.1, 600);
    this.dirty = true;
    this.cameraDirty = true;
  }
  resize(): void {
    this.w = this.canvas.clientWidth;
    this.h = this.canvas.clientHeight;
    const cap = this.detail === 'high' ? 2.5e6 : this.detail === 'low' ? 5e5 : 1.65e6;
    const dpr = Math.min(devicePixelRatio || 1, 2, Math.sqrt(cap / (this.w * this.h)));
    const w = Math.floor(this.w * dpr),
      h = Math.floor(this.h * dpr);
    this.renderer.setSize(w, h, false);
    this.fx.target.samples = 0;
    this.scenery.resize(w, h, this.detail === 'low' ? 0 : 4);
    this.fx.target.setSize(w, h);
    this.fx.uniforms.pixel.value.set(1 / w, 1 / h);
    this.cameraDirty = this.dirty = true;
  }
  move(x: number, z: number): void {
    this.x = clamp(x, 0, N - 1);
    this.z = clamp(z, 0, N - 1);
    this.cameraDirty = true;
  }
  pan(dx: number, dy: number): void {
    const c = Math.cos(this.yaw),
      s = Math.sin(this.yaw);
    this.move(this.x + dx * c + dy * s, this.z + dy * c - dx * s);
  }
  turn(yaw: number, pitch = 0, direct = false): void {
    if (this.mode === '2D') return;
    if (this.mode === '3D' && !direct && !this.reduced) {
      // Accumulate button presses against the target, not a mid-turn frame.
      this.orbit ??= { yaw: this.yaw, pitch: this.pitch, vYaw: 0, vPitch: 0 };
      this.orbit.yaw += yaw;
      this.orbit.pitch = clamp(this.orbit.pitch + pitch, 26 * deg, 80 * deg);
      return;
    }
    this.orbit = null;
    this.yaw += yaw;
    if (this.mode === '3D') this.pitch = clamp(this.pitch + pitch, 26 * deg, 80 * deg);
    this.cameraDirty = true;
  }
  stepTurn(seconds: number): void {
    const goal = this.orbit;
    if (!goal) return;
    // Analytic critically damped response. Preserve velocity on rapid taps,
    // even while the simulation is paused. Limit the jump after a slow frame.
    const dt = Math.min(seconds, 0.07);
    const rate = 22;
    const decay = Math.exp(-rate * dt);
    const dx = this.yaw - goal.yaw,
      dy = this.pitch - goal.pitch;
    const vx = goal.vYaw + rate * dx,
      vy = goal.vPitch + rate * dy;
    this.yaw = goal.yaw + (dx + vx * dt) * decay;
    this.pitch = clamp(goal.pitch + (dy + vy * dt) * decay, 26 * deg, 80 * deg);
    goal.vYaw = (goal.vYaw - rate * vx * dt) * decay;
    goal.vPitch = (goal.vPitch - rate * vy * dt) * decay;
    if (
      this.reduced ||
      (Math.abs(this.yaw - goal.yaw) + Math.abs(this.pitch - goal.pitch) < 0.0004 &&
        Math.abs(goal.vYaw) + Math.abs(goal.vPitch) < 0.01)
    ) {
      this.yaw = goal.yaw;
      this.pitch = goal.pitch;
      this.orbit = null;
    }
    this.cameraDirty = true;
  }
  scale(mult: number, x = this.w / 2, y = this.h / 2): void {
    const before = this.point(x, y);
    this.zoom = clamp(this.zoom * mult, 0.28, 4.8);
    this.cameraDirty = true;
    const after = this.point(x, y);
    if (before && after) this.move(this.x + before.x - after.x, this.z + before.z - after.z);
  }
  updateCamera(): void {
    if (!this.cameraDirty) return;
    const aspect = this.w / this.h;
    const span = (this.span = clamp(26 / aspect, this.mode === '3D' ? 17.2 : 14, 29) / this.zoom);
    const cam = this.camera;
    const dist = this.mode === '3D' ? span / (2 * Math.tan(16 * deg)) : 205;
    if (cam instanceof T.PerspectiveCamera) cam.aspect = aspect;
    else
      Object.assign(cam, {
        top: span / 2,
        bottom: -span / 2,
        left: (-span * aspect) / 2,
        right: (span * aspect) / 2,
      });
    const d = dist * Math.cos(this.pitch);
    const focus = Math.max(0, this.elevationAt(this.x, this.z));
    cam.position.set(
      this.x + Math.sin(this.yaw) * d,
      focus + dist * Math.sin(this.pitch),
      this.z + Math.cos(this.yaw) * d,
    );
    cam.lookAt(this.x, focus, this.z);
    cam.updateProjectionMatrix();
    cam.updateMatrixWorld();
    if (this.scene.fog instanceof T.Fog) {
      this.scene.fog.near = dist + span * 0.21;
      this.scene.fog.far = dist + span * 1.7;
    }
    this.cameraDirty = false;
    this.dirty = true;
  }
  point(x: number, y: number): T.Vector3 | null {
    this.updateCamera();
    this.ray.setFromCamera(new T.Vector2((x / this.w) * 2 - 1, 1 - (y / this.h) * 2), this.camera);
    return this.ray.ray.intersectPlane(flat, new T.Vector3());
  }
  tile(x: number, y: number, inspect = false): number {
    const p = this.point(x, y);
    if (!p) return -1;
    if (this.cutaway) {
      const a = Math.round(p.x),
        b = Math.round(p.z);
      return a < 0 || b < 0 || a >= N || b >= N ? -1 : b * N + a;
    }
    if (inspect) {
      // Snap a click on the upper floors back to the lot below them.
      const hits = this.ray.intersectObjects(
        [
          'house',
          'glass',
          'houseFine',
          'glassFine',
          'roundHouse',
          'roundGlass',
          ...Object.keys(towerShapes),
          'gable',
        ]
          .map((k) => this.batches.meshes[k])
          .filter((mesh): mesh is T.InstancedMesh => mesh !== undefined),
      );
      if (
        hits.length &&
        hits[0].instanceId !== undefined &&
        hits[0].object instanceof T.InstancedMesh
      ) {
        const m = new T.Matrix4();
        hits[0].object.getMatrixAt(hits[0].instanceId, m);
        p.setFromMatrixPosition(m);
      }
    }
    if (this.elevationAt(p.x, p.z) > 0 || (inspect && p.y === 0)) {
      const ground = this.ray.ray;
      const length = ground.origin.distanceTo(p);
      const test = new T.Vector3();
      for (let h = 20; h > 0; h -= 0.1) {
        ground.at(length + h / ground.direction.y, test);
        if (this.elevationAt(test.x, test.z) >= test.y) {
          p.copy(test);
          break;
        }
      }
    }
    const a = Math.round(p.x),
      b = Math.round(p.z);
    return a < 0 || a >= N || b < 0 || b >= N ? -1 : a + b * N;
  }
  highlight(ids: number[], color: T.ColorRepresentation, clearing: number[] = []): void {
    this.selection = ids;
    if (clearing.length) ids = [...new Set([...ids, ...clearing])];
    const removed = new Set(clearing);
    const tint = new T.Color();
    const m = new T.Matrix4();
    this.cursor.count = ids.length;
    ids.forEach((i, j) => {
      this.cursor.setMatrixAt(
        j,
        m.makeTranslation(
          i % N,
          0.08 + Math.max(0, this.elevationAt(i % N, Math.floor(i / N))),
          Math.floor(i / N),
        ),
      );
      this.cursor.setColorAt(j, tint.set(removed.has(i) ? 0xff4738 : color));
    });
    this.cursor.instanceMatrix.needsUpdate = true;
    if (this.cursor.instanceColor) this.cursor.instanceColor.needsUpdate = true;
    this.needsFrame = true;
  }
  showBuilder(stroke: PlanStroke | null | undefined): void {
    if (!stroke && !this.stroke) return;
    if (
      stroke &&
      this.stroke &&
      stroke.tool === this.stroke.tool &&
      stroke.indices.join() === this.stroke.indices.join()
    )
      return;
    this.stroke = stroke ?? null;
    this.builder.count = 0;
    this.needsFrame = true;
    if (!stroke) return;
    this.strokeStart = performance.now();
    const matrix = new T.Matrix4(),
      color = new T.Color(zoneColors[stroke.tool]);
    stroke.indices.forEach((i, k) => {
      const gx = i % N,
        gz = Math.floor(i / N);
      this.builder.setMatrixAt(
        k,
        matrix.makeTranslation(gx, 0.15 + Math.max(0, this.elevationAt(gx, gz)), gz),
      );
      this.builder.setColorAt(k, color);
    });
    this.builder.instanceMatrix.needsUpdate = true;
    if (this.builder.instanceColor) this.builder.instanceColor.needsUpdate = true;
  }
  drawBuilder(now: number, cursor: HTMLElement): void {
    if (!this.stroke || this.cutaway) {
      cursor.hidden = true;
      return;
    }
    this.updateCamera();
    const ids = this.stroke.indices;
    const n = this.reduced
      ? ids.length
      : Math.min(ids.length, 1 + Math.floor(((now - this.strokeStart) * ids.length) / 1300));
    if (n !== this.builder.count) {
      this.builder.count = n;
      this.needsFrame = true;
    }
    const i = ids[n - 1];
    const gx = i % N,
      gz = Math.floor(i / N);
    const p = new T.Vector3(gx, 0.19 + Math.max(0, this.elevationAt(gx, gz)), gz).project(
      this.camera,
    );
    cursor.hidden = Math.abs(p.x) > 1 || Math.abs(p.y) > 1 || Math.abs(p.z) > 1;
    if (!cursor.hidden)
      cursor.style.transform = `translate(${((p.x + 1) * this.w) / 2}px,${((1 - p.y) * this.h) / 2}px)`;
  }
  showDistrict(plan: DistrictPlan | null): void {
    this.proposal.count = 0;
    this.needsFrame = true;
    if (!plan) return;
    const matrix = new T.Matrix4(),
      color = new T.Color();
    for (const action of plan.actions)
      for (const i of action.indices) {
        const index = this.proposal.count++;
        const gx = i % N,
          gz = Math.floor(i / N);
        this.proposal.setMatrixAt(
          index,
          matrix.makeTranslation(gx, 0.1 + Math.max(0, this.elevationAt(gx, gz)), gz),
        );
        this.proposal.setColorAt(index, color.set(zoneColors[action.tool]));
      }
    this.proposal.instanceMatrix.needsUpdate = true;
    if (this.proposal.instanceColor) this.proposal.instanceColor.needsUpdate = true;
    this.zoom = plan.blocks === 1 ? 1.15 : 0.78;
    this.move(...plan.center);
    if (this.w >= 820) this.pan(-2.9, 0);
    else this.pan(0, 4);
  }
  layers(layer: string | null = ''): void {
    const activeLayer = layer ?? '';
    this.layer = activeLayer;
    this.zoning.visible = !!activeLayer;
    const thematic = Object.hasOwn(civicLayers, activeLayer);
    if (!Array.isArray(this.zoning.material))
      this.zoning.material.opacity = activeLayer === 'traffic' || thematic ? 0.66 : 0.49;
    if (activeLayer) {
      const m = new T.Matrix4(),
        c = new T.Color();
      let count = 0;
      this.city.type.forEach((t, i) => {
        if (thematic) {
          if (!isZone(t)) return;
          const x = i % N,
            z = Math.floor(i / N);
          this.zoning.setMatrixAt(
            count,
            m.makeTranslation(x, 0.09 + Math.max(0, this.elevationAt(x, z)), z),
          );
          this.zoning.setColorAt(
            count++,
            c.set(civicTint(this.city, activeLayer, i, this.densityTypes)),
          );
          return;
        }
        if (activeLayer === 'traffic') {
          if (!isStreet(t) && !this.city.over[i]) return;
          const x = i % N,
            z = Math.floor(i / N);
          const value = Math.max(this.city.traffic[i], this.city.elevatedTraffic[i]);
          const col =
            value >= 70 ? 0xf0333f : value >= 45 ? 0xff8e26 : value >= 25 ? 0xffde46 : 0x39ec9a;
          const height = this.city.over[i]
            ? freewayHeight(this.city, x, z)
            : Math.max(roadHeight(this.city, x, z, true), roadHeight(this.city, x, z, false));
          this.zoning.setMatrixAt(
            count,
            m.makeTranslation(x, height + 0.08 + Math.max(0, this.elevationAt(x, z)), z),
          );
          this.zoning.setColorAt(count++, c.set(col));
          return;
        }
        if (activeLayer === 'water') {
          const x = i % N,
            z = Math.floor(i / N);
          const isSource = t === 7 || t === 50;
          const hasPipe = this.city.pipe[i] !== 0;
          const wet = this.city.watered[i] !== 0;
          const zoned = t === 2 || t === 3 || t === 4 || t === 10 || t === 11 || (t >= 29 && t <= 35);
          if (!isSource && !hasPipe && !wet && !(zoned && this.city.stats.pipes > 0)) return;
          const col = isSource
            ? 0x00f5ff
            : hasPipe
              ? this.city.pipeWet[i]
                ? 0x0066ff
                : 0xffa62b
              : wet
                ? 0x4dd6ff
                : 0xff5a45;
          const ground = Math.max(0, this.elevationAt(x, z));
          m.makeTranslation(x, ground + (hasPipe || isSource ? 0.11 : 0.07), z);
          if (hasPipe && !isSource) {
            m.scale(new T.Vector3(0.56, 1, 0.56));
          }
          this.zoning.setMatrixAt(count, m);
          this.zoning.setColorAt(count++, c.set(col));
          return;
        }
        if (activeLayer === 'transit') {
          t = this.city.under[i] || this.city.bus[i] || (this.city.crossing[i] ? 17 : t);
          if (this.city.viaduct[i]) t = this.city.viaduct[i];
          else if (this.city.portals[i]) t = 37;
          else if (this.city.fast[i] === 2) t = 62;
          else if (this.city.fast[i]) t = 36;
          else if (t < 16 || t > 20) return;
        } else if (!t || isStreet(t)) return;
        const col =
          activeLayer !== 'access' ? zoneColors[t] : this.city.access[i] ? 0x5ce584 : 0xff4932;
        const x = i % N,
          z = Math.floor(i / N);
        const ground = Math.max(0, this.elevationAt(x, z));
        m.makeTranslation(x, ground + 0.07, z);
        if (activeLayer === 'transit' && this.city.viaduct[i]) {
          m.setPosition(x, ground + 0.11 + viaductHeight(this.city, x, z, i), z);
          const ramp = this.city.railRamps[i];
          // Shear the horizontal plane to follow the grade without shrinking its footprint.
          if (ramp) m.elements[Math.abs(ramp) === 1 ? 1 : 9] = -Math.sign(ramp) * VIADUCT_HEIGHT;
        }
        this.zoning.setMatrixAt(count, m);
        this.zoning.setColorAt(count++, c.set(col));
      });
      this.zoning.count = count;
      this.zoning.instanceMatrix.needsUpdate = true;
      if (count && this.zoning.instanceColor) this.zoning.instanceColor.needsUpdate = true;
    }
    this.needsFrame = true;
  }
  // Tile changes invalidate only their own chunk and neighboring road seams.
  sync(): void {
    const city = this.city;
    const changed = this.rev !== city.revision;
    if (!this.dirty && !changed) return;
    if (changed) {
      const old = this.layout;
      this.layout = { towers: towerParcels(city), bridges: bridgeRuns(city) };
      for (let i = 0; i < city.type.length; i++) {
        const v =
          (city.type[i] |
            (city.level[i] << 6) |
            (city.dir[i] << 9) |
            (city.over[i] << 11) |
            (city.bus[i] << 15) |
            (city.under[i] << 20) |
            (Number(city.buildMonths[i] === 1) << 25) |
            (city.crossing[i] << 26)) +
          city.site[i] * 2 ** 28 +
          city.fast[i] * 2 ** 37 +
          city.portals[i] * 2 ** 38 +
          city.viaduct[i] * 2 ** 39;
        if (
          v === this.lastTiles[i] &&
          this.layout.towers[i] === (old?.towers[i] ?? 0) &&
          this.layout.bridges[i] === (old?.bridges[i] ?? 0)
        )
          continue;
        this.lastTiles[i] = v;
        const x = i % N,
          z = Math.floor(i / N);
        for (const dx of [-3, 3])
          for (const dz of [-3, 3]) this.cache.delete(`${(x + dx) & ~7},${(z + dz) & ~7}`);
        if (isAzure(city)) {
          if (x >= MID - 1 && x <= MID + 8 && z >= MID + 3 && z <= MID + 8)
            this.cache.delete('80,80');
          if (x === MID - 2 && z >= MID + 4 && z <= MID + 10) this.cache.delete('72,80');
        }
      }
      updateShore(city);
      this.rev = city.revision;
      this.layers(this.layer);
    }
    const cam = this.camera;
    const frustum = new T.Frustum().setFromProjectionMatrix(
      new T.Matrix4().multiplyMatrices(cam.projectionMatrix, cam.matrixWorldInverse),
    );
    const box = new T.Box3();
    const chunks: Recipe[] = [];
    const spp = this.h / this.span;
    const active = new Set<string>();
    for (let z = 0; z < N; z += CHUNK)
      for (let x = 0; x < N; x += CHUNK) {
        box.min.set(x - 2, -0.5, z - 2);
        // A 10x10 airport may extend nine tiles beyond its origin chunk.
        box.max.set(x + CHUNK + 9, 15, z + CHUNK + 9);
        if (!frustum.intersectsBox(box)) continue;
        const distance = Math.hypot(x + CHUNK / 2 - this.x, z + CHUNK / 2 - this.z);
        const lod =
          spp < 14 || distance > 52
            ? 2
            : spp < 22 ||
                distance > Math.max(this.span, 22) ||
                (this.detail === 'low' && distance > 10)
              ? 1
              : 0;
        const id = `${x},${z}`;
        active.add(id);
        let chunk = this.cache.get(id);
        const high =
          lod === 0 &&
          distance < 20 &&
          this.detail !== 'low' &&
          (this.detail === 'high' || spp >= 34);
        if (!chunk || chunk.lod !== lod || chunk.high !== high) {
          chunk = makeChunk(city, x, z, lod, high, this.layout);
          chunk.lod = lod;
          chunk.high = high;
          chunk.x = x;
          chunk.z = z;
          this.cache.set(id, chunk);
        }
        chunks.push(chunk);
      }
    for (const id of this.cache.keys()) if (!active.has(id)) this.cache.delete(id);
    const key = chunks.map(({ x, z, lod, high }) => `${x},${z}:${lod}${high ? '+' : ''}`).join(';');
    if (key !== this.key || changed || this.lightMode !== this.lighting) {
      this.lamps.refresh(city, chunks);
      this.lightMode = this.lighting;
    }
    if (key !== this.key || changed) {
      this.key = key;
      this.batches.upload(chunks);
      updateSkyline(city, this.batches.meshes);
      this.motion.refresh(city, chunks);
      this.renderer.shadowMap.needsUpdate = true;
    }
    const s = Math.min(100, Math.max(this.span, (this.span * this.w) / this.h) * 0.72);
    const shadowKey = [
      Math.round(this.x / 3),
      Math.round(this.z / 3),
      Math.round(s * 2),
      this.detail,
    ].join();
    if (this.shadowKey !== shadowKey) {
      this.shadowKey = shadowKey;
      const { az, alt } = lightPresets[this.lighting];
      sunlight.value.set(az, alt, 24).normalize();
      this.sun.position.set(this.x + az, alt, this.z + 24);
      this.sun.target.position.set(this.x, 0, this.z);
      Object.assign(this.sun.shadow.camera, {
        left: -s,
        right: s,
        bottom: -s,
        top: s,
        near: 0.1,
        far: 180,
      });
      this.sun.shadow.camera.updateProjectionMatrix();
      this.renderer.shadowMap.needsUpdate = true;
    }
    this.sceneryDirty = true;
    this.dirty = false;
    this.needsFrame = true;
  }
  draw(t: number): void {
    if (this.contextLost) return;
    this.updateCamera();
    this.sync();
    if (t === this.lastT && !this.needsFrame) return;
    this.needsFrame = false;
    this.lastT = t;
    detailStrength.value = this.surfacesReady && this.detail !== 'low' ? 1 : 0;
    this.time.value = t;
    this.motion.update(
      t,
      this.mode,
      this.cutaway || this.layer === 'transit',
      Math.max(sky.night.value, sky.dusk.value * 0.36),
    );
    if (this.cutaway) return;
    const renderer = this.renderer;
    renderer.info.reset();
    this.fx.uniforms.blur.value =
      this.doBlur && this.mode !== '2D' && this.detail !== 'low' ? 1 : 0;
    this.moving.traverse((obj: T.Object3D) => obj.layers.set(1));
    if (this.sceneryDirty) {
      this.scenery.render(renderer, this.scene, this.camera, this.span);
      this.riverMirror.render(this);
      this.sceneryDirty = false;
    }
    this.camera.layers.set(1);
    renderer.setRenderTarget(this.fx.target);
    renderer.render(this.scene, this.camera);
    this.camera.layers.enableAll();
    renderer.setRenderTarget(null);
    renderer.render(this.fx.scene, this.fx.camera);
  }
  dispose(): void {
    this.canvas.removeEventListener('webglcontextlost', this.onContextLost);
    this.canvas.removeEventListener('webglcontextrestored', this.onContextRestored);
    this.batches.dispose();
    this.riverMirror.dispose();
    this.scenery.target?.dispose?.();
    this.fx.target?.dispose?.();
    for (const mesh of [this.cursor, this.proposal, this.builder, this.zoning, this.grid]) {
      this.scene.remove(mesh);
      mesh.geometry?.dispose?.();
      if (Array.isArray(mesh.material)) {
        for (const mat of mesh.material) mat.dispose?.();
      } else {
        mesh.material?.dispose?.();
      }
      if ('dispose' in mesh && typeof mesh.dispose === 'function') mesh.dispose();
    }
    this.renderer.dispose();
  }
}
