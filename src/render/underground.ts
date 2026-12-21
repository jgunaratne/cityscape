import { clamp } from '../shared/util.ts';
import { N, terrainOf } from '../shared/world.ts';
import type { Terrain } from '../shared/world.ts';

export type PortalCollection =
  | { get: (i: number) => unknown }
  | { has: (i: number) => boolean }
  | ArrayLike<unknown>
  | Record<number, unknown>;

export interface UndergroundCity {
  type: ArrayLike<number>;
  under?: ArrayLike<number> | null;
  over?: ArrayLike<number> | null;
  level?: ArrayLike<number> | null;
  bus?: ArrayLike<number> | null;
  crossing?: ArrayLike<number> | null;
  fast?: ArrayLike<number | boolean> | null;
  portals?: PortalCollection | null;
  viaduct?: ArrayLike<number> | null;
  railGraph?: { get(key: number): readonly number[] | undefined } | null;
  terrain?: Terrain;
  terrainId?: string;
  revision?: number;
  paused?: boolean;
}

export interface UndergroundTrain {
  x: number;
  z: number;
  heading?: number;
  fast?: boolean | number;
  underground?: boolean;
  metro?: boolean;
}

export interface UndergroundRoute {
  metro?: boolean;
  path?: { ids?: ArrayLike<number> | null } | null;
}

export interface UndergroundView {
  w?: number;
  h?: number;
  span?: number;
  camera?: { top?: number; bottom?: number; isCamera?: boolean } | null;
  x?: number;
  z?: number;
  yaw?: number;
  motion?: {
    undergroundTrains?: readonly (UndergroundTrain | null | undefined)[] | null;
    routes?: readonly (UndergroundRoute | null | undefined)[] | null;
  } | null;
  reduced?: boolean;
  paused?: boolean;
  speed?: number;
}

interface SurfaceStation {
  cx: number;
  cz: number;
  ew: boolean;
  fast?: boolean;
  elevated?: boolean;
}

interface SelectionPalette {
  fill: string;
  stroke: string;
  line: string;
}

const GRID_LEN = N * N;

const TILE_RAIL = 17;
const TILE_TRAIN_STATION = 18;
const TILE_SUBWAY_TUNNEL = 19;
const TILE_SUBWAY_STATION = 20;
const TILE_HIGH_SPEED = 36;
const TILE_PORTAL = 37;
const TILE_ELEVATED_FREEWAY = 15;

const BG_OUTSIDE = '#050a16';
const BG_DEEP = '#091124';
const BG_MID = '#0e1b38';

function isRoad(t: number): boolean {
  return t === 1 || (t >= 12 && t <= 14) || t === 47;
}

function isPark(t: number): boolean {
  return t === 5 || t === 26;
}

function isDenseLot(t: number, level: number): boolean {
  return level >= 2 || t === 10 || t === 11 || t === 32 || t === 35;
}

function portalAt(portals: PortalCollection | null | undefined, i: number): boolean {
  if (!portals) return false;
  if ('get' in portals && typeof portals.get === 'function') return Boolean(portals.get(i));
  if ('has' in portals && typeof portals.has === 'function') return portals.has(i);
  return Boolean((portals as Record<number, unknown>)[i]);
}

function isPortalTile(city: UndergroundCity, i: number): boolean {
  return (
    city.under?.[i] === TILE_PORTAL || city.type[i] === TILE_PORTAL || portalAt(city.portals, i)
  );
}

function isActivePortal(city: UndergroundCity, i: number): boolean {
  if (city.portals) return portalAt(city.portals, i);
  return city.under?.[i] === TILE_PORTAL || city.type[i] === TILE_PORTAL;
}

function hasSurfaceRail(city: UndergroundCity, i: number): boolean {
  const t = city.type[i];
  return t === TILE_RAIL || t === TILE_TRAIN_STATION || Boolean(city.crossing?.[i]);
}

function isMetroTile(city: UndergroundCity, i: number): boolean {
  const u = city.under?.[i] || 0;
  return (
    u === TILE_SUBWAY_TUNNEL ||
    u === TILE_SUBWAY_STATION ||
    u === TILE_PORTAL ||
    city.type[i] === TILE_PORTAL ||
    portalAt(city.portals, i)
  );
}

function railConnects(city: UndergroundCity, i: number, j: number, axis: number): boolean {
  const ci = city.crossing?.[i] || 0;
  if (ci && ci !== axis) return false;
  const cj = city.crossing?.[j] || 0;
  if (cj && cj !== axis) return false;
  return hasSurfaceRail(city, j) || isPortalTile(city, j);
}

function roundRectPath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number,
): void {
  if (typeof ctx.roundRect === 'function') {
    ctx.roundRect(x, y, w, h, r);
    return;
  }
  const rad = Math.min(r, w * 0.5, h * 0.5);
  ctx.moveTo(x + rad, y);
  ctx.lineTo(x + w - rad, y);
  ctx.arcTo(x + w, y, x + w, y + rad, rad);
  ctx.lineTo(x + w, y + h - rad);
  ctx.arcTo(x + w, y + h, x + w - rad, y + h, rad);
  ctx.lineTo(x + rad, y + h);
  ctx.arcTo(x, y + h, x, y + h - rad, rad);
  ctx.lineTo(x, y + rad);
  ctx.arcTo(x, y, x + rad, y, rad);
}

function appendQuarterArc(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cz: number,
  scale: number,
  sx: number,
  sz: number,
): void {
  const arcX = cx + 0.5 * sx * scale;
  const arcZ = cz + 0.5 * sz * scale;
  const r = 0.5 * scale;
  const ewX = cx + 0.5 * sx * scale;
  const ewZ = cz;
  const aEW = sz > 0 ? -Math.PI * 0.5 : Math.PI * 0.5;
  const aNS = sx > 0 ? Math.PI : 0;
  ctx.moveTo(ewX, ewZ);
  ctx.arc(arcX, arcZ, r, aEW, aNS, sx * sz > 0);
}

function selectionPalette(tool: number | null): SelectionPalette {
  switch (tool) {
    case 0:
      return {
        fill: 'rgba(255, 92, 98, 0.24)',
        stroke: '#ff646a',
        line: 'rgba(255, 118, 122, 0.85)',
      };
    case TILE_SUBWAY_TUNNEL:
      return {
        fill: 'rgba(186, 104, 255, 0.24)',
        stroke: '#df9eff',
        line: '#e8b8ff',
      };
    case TILE_SUBWAY_STATION:
      return {
        fill: 'rgba(218, 168, 255, 0.26)',
        stroke: '#f5e8ff',
        line: '#d699ff',
      };
    case TILE_PORTAL:
      return {
        fill: 'rgba(255, 192, 56, 0.26)',
        stroke: '#ffd15c',
        line: '#ffbe38',
      };
    case TILE_RAIL:
    case TILE_TRAIN_STATION:
      return {
        fill: 'rgba(56, 214, 255, 0.22)',
        stroke: '#5be6ff',
        line: '#7ff0ff',
      };
    case TILE_HIGH_SPEED:
      return {
        fill: 'rgba(34, 235, 212, 0.24)',
        stroke: '#2ff5df',
        line: '#a6fff4',
      };
    default:
      return {
        fill: 'rgba(110, 200, 255, 0.20)',
        stroke: '#8ad8ff',
        line: '#a8e3ff',
      };
  }
}

export class Underground {
  canvas: HTMLCanvasElement;
  ctx: CanvasRenderingContext2D | null;
  _cache: HTMLCanvasElement;
  _cacheCtx: CanvasRenderingContext2D | null;
  visible: boolean;
  _cityIds: WeakMap<object, number>;
  _nextCityId: number;
  _cacheKey: string;
  _lastPW: number;
  _lastPH: number;
  _forceRedraw: boolean;
  _lastHadTrains: boolean;
  _lastTrainKey: string;
  _waterMask: Uint8Array;
  _waterMaskTerrain: Terrain | string | null;
  _mq: MediaQueryList | null;
  _reducedMotion: boolean;
  _onMotionChange?: (e: MediaQueryListEvent) => void;

  constructor(existingCanvas: HTMLCanvasElement | null = null) {
    this.canvas = existingCanvas || document.createElement('canvas');
    this.canvas.id = 'underground';
    this.canvas.setAttribute('aria-hidden', 'true');
    if (!existingCanvas) {
      this.canvas.hidden = true;
      Object.assign(this.canvas.style, {
        position: 'fixed',
        inset: '0',
        width: '100vw',
        height: '100dvh',
        pointerEvents: 'none',
        zIndex: '0',
        display: 'none',
      });
    }

    if (!this.canvas.parentNode) {
      const hudEl = typeof document !== 'undefined' ? document.getElementById('hud') : null;
      const cityEl = typeof document !== 'undefined' ? document.getElementById('city') : null;
      if (hudEl && hudEl.parentNode) {
        hudEl.parentNode.insertBefore(this.canvas, hudEl);
      } else if (cityEl && cityEl.parentNode) {
        cityEl.parentNode.insertBefore(this.canvas, cityEl.nextSibling);
      } else if (typeof document !== 'undefined' && document.body) {
        const main = document.querySelector('main') || document.body;
        main.appendChild(this.canvas);
      }
    }

    this.ctx = this.canvas.getContext('2d');
    this._cache = document.createElement('canvas');
    this._cacheCtx = this._cache.getContext('2d');

    this.visible = false;
    this._cityIds = new WeakMap();
    this._nextCityId = 1;
    this._cacheKey = '';
    this._lastPW = 0;
    this._lastPH = 0;
    this._forceRedraw = false;
    this._lastHadTrains = false;
    this._lastTrainKey = '';
    this._waterMask = new Uint8Array(GRID_LEN);
    this._waterMaskTerrain = null;

    const mq =
      typeof window !== 'undefined' && typeof window.matchMedia === 'function'
        ? window.matchMedia('(prefers-reduced-motion: reduce)')
        : null;
    this._mq = mq;
    this._reducedMotion = Boolean(mq?.matches);
    if (mq && typeof mq.addEventListener === 'function') {
      this._onMotionChange = (e: MediaQueryListEvent) => {
        this._reducedMotion = Boolean(e.matches);
        this._forceRedraw = true;
      };
      mq.addEventListener('change', this._onMotionChange);
    }
  }

  refreshWaterMask(city: UndergroundCity | null = null): void {
    const waterFn = terrainOf(city).water;
    for (let z = 0; z < N; z++) {
      const row = z * N;
      for (let x = 0; x < N; x++) {
        this._waterMask[row + x] = waterFn(x, z) ? 1 : 0;
      }
    }
    this._waterMaskTerrain = city?.terrain ?? (city?.terrainId || 'azure');
    this._cacheKey = '';
    this._forceRedraw = true;
  }

  show(visible: boolean): void {
    const next = Boolean(visible);
    if (this.visible === next) return;
    this.visible = next;
    this.canvas.hidden = !next;
    this.canvas.style.display = next ? 'block' : 'none';
    if (next) {
      this._forceRedraw = true;
    } else {
      this._cacheKey = '';
      this._lastTrainKey = '';
      this._lastHadTrains = false;
    }
  }

  destroy(): void {
    if (this._mq && this._onMotionChange && typeof this._mq.removeEventListener === 'function') {
      this._mq.removeEventListener('change', this._onMotionChange);
    }
    if (this.canvas.parentNode) {
      this.canvas.parentNode.removeChild(this.canvas);
    }
    this._cache.width = this._cache.height = 0;
    this._cacheKey = '';
  }

  _getCityId(city: UndergroundCity): number {
    let id = this._cityIds.get(city);
    if (id === undefined) {
      id = this._nextCityId++;
      this._cityIds.set(city, id);
    }
    return id;
  }

  draw(
    view: UndergroundView | null | undefined,
    city: UndergroundCity | null | undefined,
    time = 0,
    selection: Iterable<number> | null = null,
    tool: number | null = null,
  ): void {
    if (!this.visible || !this.ctx || !this._cacheCtx || !view || !city || !city.type) return;

    const w =
      view.w || this.canvas.clientWidth || (typeof window !== 'undefined' ? window.innerWidth : 0);
    const h =
      view.h ||
      this.canvas.clientHeight ||
      (typeof window !== 'undefined' ? window.innerHeight : 0);
    if (!(w > 0 && h > 0)) return;

    const rawDpr = (typeof window !== 'undefined' && window.devicePixelRatio) || 1;
    const dpr = Math.max(1, Math.min(rawDpr, 2, Math.sqrt(2.4e6 / Math.max(1, w * h))));
    const pw = Math.round(w * dpr);
    const ph = Math.round(h * dpr);

    if (pw !== this._lastPW || ph !== this._lastPH) {
      this.canvas.width = pw;
      this.canvas.height = ph;
      this._cache.width = pw;
      this._cache.height = ph;
      this._lastPW = pw;
      this._lastPH = ph;
      this._cacheKey = '';
      this._forceRedraw = true;
    }

    const camTop = view.camera?.top;
    const camBottom = view.camera?.bottom;
    const span =
      typeof view.span === 'number' && Number.isFinite(view.span) && view.span > 0
        ? view.span
        : typeof camTop === 'number' &&
            Number.isFinite(camTop) &&
            typeof camBottom === 'number' &&
            Number.isFinite(camBottom)
          ? camTop - camBottom
          : 20;
    if (!(span > 0)) return;

    const scale = h / span;
    const camX = typeof view.x === 'number' && Number.isFinite(view.x) ? view.x : N * 0.5;
    const camZ = typeof view.z === 'number' && Number.isFinite(view.z) ? view.z : N * 0.5;
    const yaw = typeof view.yaw === 'number' && Number.isFinite(view.yaw) ? view.yaw : 0;

    const halfW = (w * 0.5) / scale;
    const halfH = (h * 0.5) / scale;
    const x0 = Math.max(0, Math.floor(camX - halfW - 1.5));
    const x1 = Math.min(N - 1, Math.ceil(camX + halfW + 1.5));
    const z0 = Math.max(0, Math.floor(camZ - halfH - 1.5));
    const z1 = Math.min(N - 1, Math.ceil(camZ + halfH + 1.5));

    const sel: number[] = Array.isArray(selection)
      ? selection
      : selection && typeof selection[Symbol.iterator] === 'function'
        ? Array.from(selection)
        : [];
    const activeTool = Number.isInteger(tool) ? tool : null;
    const selKey = sel.length ? `${activeTool}:${sel.join(',')}` : `${activeTool}:`;

    const terrainKey = city.terrain ?? (city.terrainId || 'azure');
    if (this._waterMaskTerrain !== terrainKey) {
      this.refreshWaterMask(city);
    }

    const cityId = this._getCityId(city);
    const terrainId = city.terrainId || 'azure';
    const rev = city.revision ?? 0;
    const cacheKey = `${pw}x${ph}@${dpr.toFixed(3)}|${camX}|${camZ}|${span}|${yaw}|${cityId}:${terrainId}:${rev}|${selKey}`;

    const originX = w * 0.5 - camX * scale;
    const originY = h * 0.5 - camZ * scale;

    if (cacheKey !== this._cacheKey) {
      this._renderBlueprint(
        this._cacheCtx,
        w,
        h,
        dpr,
        scale,
        originX,
        originY,
        x0,
        x1,
        z0,
        z1,
        city,
        sel,
        activeTool,
      );
      this._cacheKey = cacheKey;
      this._forceRedraw = true;
    }

    const trains = Array.isArray(view.motion?.undergroundTrains)
      ? view.motion.undergroundTrains
      : null;
    const routes = Array.isArray(view.motion?.routes) ? view.motion.routes : null;
    const reduced = Boolean(view.reduced || this._reducedMotion);
    const paused = Boolean(view.paused || view.speed === 0 || city.paused);

    if (!trains || trains.length === 0) {
      if (!this._forceRedraw && !this._lastHadTrains) return;
      this.ctx.setTransform(1, 0, 0, 1, 0, 0);
      this.ctx.drawImage(this._cache, 0, 0);
      this._lastHadTrains = false;
      this._lastTrainKey = '';
      this._forceRedraw = false;
      return;
    }

    // Skip redundant blits when animation is paused or reduced and train positions are static.
    let trainKey = '';
    if (paused || reduced) {
      const parts: string[] = [];
      for (let k = 0; k < trains.length; k++) {
        const tr = trains[k];
        if (!tr || !Number.isFinite(tr.x) || !Number.isFinite(tr.z)) continue;
        const hdg = typeof tr.heading === 'number' && Number.isFinite(tr.heading) ? tr.heading : 0;
        parts.push(`${tr.x.toFixed(3)},${tr.z.toFixed(3)},${hdg.toFixed(3)},${tr.fast ? 1 : 0}`);
      }
      trainKey = parts.join(';');
      if (!this._forceRedraw && this._lastHadTrains && trainKey === this._lastTrainKey) return;
    }

    this.ctx.setTransform(1, 0, 0, 1, 0, 0);
    this.ctx.drawImage(this._cache, 0, 0);
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    this._drawTrains(
      this.ctx,
      trains,
      routes,
      city,
      scale,
      originX,
      originY,
      x0 - 1,
      x1 + 1,
      z0 - 1,
      z1 + 1,
      time,
      reduced,
      paused,
    );

    this._lastHadTrains = true;
    this._lastTrainKey = trainKey;
    this._forceRedraw = false;
  }

  _renderBlueprint(
    ctx: CanvasRenderingContext2D,
    w: number,
    h: number,
    dpr: number,
    scale: number,
    originX: number,
    originY: number,
    x0: number,
    x1: number,
    z0: number,
    z1: number,
    city: UndergroundCity,
    sel: readonly number[],
    tool: number | null,
  ): void {
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    // 1. Navy / dark indigo blueprint background.
    ctx.fillStyle = BG_OUTSIDE;
    ctx.fillRect(0, 0, w, h);

    const mapLeft = originX - 0.5 * scale;
    const mapTop = originY - 0.5 * scale;
    const mapSize = N * scale;

    ctx.save();
    ctx.beginPath();
    ctx.rect(mapLeft, mapTop, mapSize, mapSize);
    ctx.clip();

    const grad = ctx.createRadialGradient(
      w * 0.5,
      h * 0.5,
      Math.min(w, h) * 0.08,
      w * 0.5,
      h * 0.5,
      Math.hypot(w, h) * 0.62,
    );
    grad.addColorStop(0, BG_MID);
    grad.addColorStop(1, BG_DEEP);
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, w, h);

    // 2. Blue water silhouette + shoreline contour.
    const mask = this._waterMask;
    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      const row = z * N;
      const py = originY + (z - 0.5) * scale;
      for (let x = x0; x <= x1; x++) {
        if (!mask[row + x]) continue;
        ctx.rect(originX + (x - 0.5) * scale, py, scale + 0.5, scale + 0.5);
      }
    }
    ctx.fillStyle = 'rgba(20, 74, 142, 0.56)';
    ctx.fill();

    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      const row = z * N;
      const py0 = originY + (z - 0.5) * scale;
      const py1 = py0 + scale;
      for (let x = x0; x <= x1; x++) {
        if (!mask[row + x]) continue;
        const px0 = originX + (x - 0.5) * scale;
        const px1 = px0 + scale;
        if (x > 0 && !mask[row + x - 1]) {
          ctx.moveTo(px0, py0);
          ctx.lineTo(px0, py1);
        }
        if (x < N - 1 && !mask[row + x + 1]) {
          ctx.moveTo(px1, py0);
          ctx.lineTo(px1, py1);
        }
        if (z > 0 && !mask[row - N + x]) {
          ctx.moveTo(px0, py0);
          ctx.lineTo(px1, py0);
        }
        if (z < N - 1 && !mask[row + N + x]) {
          ctx.moveTo(px0, py1);
          ctx.lineTo(px1, py1);
        }
      }
    }
    ctx.strokeStyle = 'rgba(72, 174, 242, 0.34)';
    ctx.lineWidth = Math.max(1, Math.min(2, scale * 0.06));
    ctx.stroke();

    // 3. Subtle blueprint grid.
    const gx0 = originX + (x0 - 0.5) * scale;
    const gx1 = originX + (x1 + 0.5) * scale;
    const gz0 = originY + (z0 - 0.5) * scale;
    const gz1 = originY + (z1 + 0.5) * scale;

    if (scale >= 9) {
      ctx.beginPath();
      for (let x = x0; x <= x1 + 1; x++) {
        const px = originX + (x - 0.5) * scale;
        ctx.moveTo(px, gz0);
        ctx.lineTo(px, gz1);
      }
      for (let z = z0; z <= z1 + 1; z++) {
        const pz = originY + (z - 0.5) * scale;
        ctx.moveTo(gx0, pz);
        ctx.lineTo(gx1, pz);
      }
      ctx.strokeStyle = 'rgba(118, 166, 255, 0.085)';
      ctx.lineWidth = 1;
      ctx.stroke();
    }

    if (scale >= 3.2) {
      ctx.beginPath();
      const mx0 = Math.ceil(x0 / 8) * 8;
      const mz0 = Math.ceil(z0 / 8) * 8;
      for (let x = mx0; x <= x1 + 1; x += 8) {
        const px = originX + (x - 0.5) * scale;
        ctx.moveTo(px, gz0);
        ctx.lineTo(px, gz1);
      }
      for (let z = mz0; z <= z1 + 1; z += 8) {
        const pz = originY + (z - 0.5) * scale;
        ctx.moveTo(gx0, pz);
        ctx.lineTo(gx1, pz);
      }
      ctx.strokeStyle = 'rgba(136, 186, 255, 0.17)';
      ctx.lineWidth = 1;
      ctx.stroke();
    }

    // 4. Ghost surface roads & buildings.
    this._drawGhostSurface(ctx, city, scale, originX, originY, x0, x1, z0, z1);

    // 5. Surface rail tracks & high-speed route (drawn before metro overlap).
    this._drawSurfaceRail(ctx, city, scale, originX, originY, x0, x1, z0, z1);

    // 6. Underground metro network (clears tracks before overlap, glow, centerline, stations, portals).
    this._drawSubwayNetwork(ctx, city, scale, originX, originY, x0, x1, z0, z1);

    // 7. Active construction selection & tool preview.
    if (sel.length > 0) {
      this._drawSelection(ctx, scale, originX, originY, sel, tool);
    }

    ctx.restore();

    // Crisp city map perimeter frame.
    ctx.strokeStyle = 'rgba(116, 168, 255, 0.34)';
    ctx.lineWidth = 1.5;
    ctx.strokeRect(mapLeft, mapTop, mapSize, mapSize);
  }

  _drawGhostSurface(
    ctx: CanvasRenderingContext2D,
    city: UndergroundCity,
    scale: number,
    originX: number,
    originY: number,
    x0: number,
    x1: number,
    z0: number,
    z1: number,
  ): void {
    const type = city.type;
    const over = city.over;
    const level = city.level;
    const bus = city.bus;

    const roadW = Math.max(2, scale * 0.44);
    const highwayW = Math.max(2.6, scale * 0.58);

    // Ghost streets and avenues/freeways as connected center ribbons.
    const drawRoadPass = (highCap: boolean): void => {
      ctx.beginPath();
      for (let z = z0; z <= z1; z++) {
        const row = z * N;
        const cz = originY + z * scale;
        for (let x = x0; x <= x1; x++) {
          const i = row + x;
          const t = type[i];
          const ov = over?.[i] === TILE_ELEVATED_FREEWAY;
          if (!isRoad(t) && !ov) continue;
          const isHigh = ov || t === 13 || t === 14;
          if (isHigh !== highCap) continue;

          const cx = originX + x * scale;
          const hasE =
            x < N - 1 && (isRoad(type[i + 1]) || over?.[i + 1] === TILE_ELEVATED_FREEWAY);
          const hasW = x > 0 && (isRoad(type[i - 1]) || over?.[i - 1] === TILE_ELEVATED_FREEWAY);
          const hasS =
            z < N - 1 && (isRoad(type[i + N]) || over?.[i + N] === TILE_ELEVATED_FREEWAY);
          const hasN = z > 0 && (isRoad(type[i - N]) || over?.[i - N] === TILE_ELEVATED_FREEWAY);

          if (!hasE && !hasW && !hasS && !hasN) {
            ctx.moveTo(cx - 0.35 * scale, cz);
            ctx.lineTo(cx + 0.35 * scale, cz);
            continue;
          }
          if (hasE) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx + 0.5 * scale, cz);
          }
          if (hasW) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx - 0.5 * scale, cz);
          }
          if (hasS) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx, cz + 0.5 * scale);
          }
          if (hasN) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx, cz - 0.5 * scale);
          }
        }
      }
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.lineWidth = highCap ? highwayW : roadW;
      ctx.strokeStyle = highCap ? 'rgba(116, 158, 232, 0.24)' : 'rgba(92, 128, 194, 0.18)';
      ctx.stroke();
    };

    drawRoadPass(false);
    drawRoadPass(true);

    // Ghost parks, zoned lots, and buildings.
    const pad = scale * 0.11;
    const boxSize = Math.max(1, scale - pad * 2);
    const innerPad = scale * 0.25;
    const innerSize = Math.max(1, scale - innerPad * 2);

    // Parks & beaches
    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      const row = z * N;
      const py = originY + (z - 0.5) * scale + pad;
      for (let x = x0; x <= x1; x++) {
        const t = type[row + x];
        if (!isPark(t)) continue;
        ctx.rect(originX + (x - 0.5) * scale + pad, py, boxSize, boxSize);
      }
    }
    ctx.fillStyle = 'rgba(46, 134, 126, 0.13)';
    ctx.fill();

    // Built structures & landmarks
    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      const row = z * N;
      const py = originY + (z - 0.5) * scale + pad;
      for (let x = x0; x <= x1; x++) {
        const i = row + x;
        const t = type[i];
        if (
          !t ||
          isRoad(t) ||
          isPark(t) ||
          t === TILE_RAIL ||
          t === TILE_TRAIN_STATION ||
          t === TILE_PORTAL
        )
          continue;
        if (
          !(
            (level?.[i] ?? 0) > 0 ||
            t === 6 ||
            t === 7 ||
            t === 8 ||
            t === 9 ||
            (t >= 21 && t <= 28)
          )
        )
          continue;
        ctx.rect(originX + (x - 0.5) * scale + pad, py, boxSize, boxSize);
      }
    }
    ctx.fillStyle = 'rgba(116, 154, 226, 0.12)';
    ctx.fill();
    if (scale >= 7) {
      ctx.strokeStyle = 'rgba(150, 190, 255, 0.20)';
      ctx.lineWidth = 1;
      ctx.stroke();
    }

    // Empty zoned lots & tall tower inner cores
    if (scale >= 9) {
      ctx.beginPath();
      for (let z = z0; z <= z1; z++) {
        const row = z * N;
        for (let x = x0; x <= x1; x++) {
          const i = row + x;
          const t = type[i];
          if (
            !t ||
            isRoad(t) ||
            isPark(t) ||
            t === TILE_RAIL ||
            t === TILE_TRAIN_STATION ||
            t === TILE_PORTAL
          )
            continue;
          const lv = level?.[i] || 0;
          if (lv === 0 && !(t === 6 || t === 7 || t === 8 || t === 9 || (t >= 21 && t <= 28))) {
            ctx.rect(
              originX + (x - 0.5) * scale + pad,
              originY + (z - 0.5) * scale + pad,
              boxSize,
              boxSize,
            );
          } else if (isDenseLot(t, lv)) {
            ctx.rect(
              originX + (x - 0.5) * scale + innerPad,
              originY + (z - 0.5) * scale + innerPad,
              innerSize,
              innerSize,
            );
          }
        }
      }
      ctx.strokeStyle = 'rgba(164, 202, 255, 0.16)';
      ctx.lineWidth = 1;
      ctx.stroke();
    }

    // Subtle bus stop dots on ghost roads when zoomed in.
    if (bus && scale >= 12) {
      ctx.beginPath();
      const r = clamp(scale * 0.09, 1.5, 3);
      for (let z = z0; z <= z1; z++) {
        const row = z * N;
        const cz = originY + z * scale;
        for (let x = x0; x <= x1; x++) {
          if (!bus[row + x]) continue;
          const cx = originX + x * scale;
          ctx.moveTo(cx + r, cz);
          ctx.arc(cx, cz, r, 0, Math.PI * 2);
        }
      }
      ctx.fillStyle = 'rgba(92, 186, 255, 0.38)';
      ctx.fill();
    }
  }

  _drawSurfaceRail(
    ctx: CanvasRenderingContext2D,
    city: UndergroundCity,
    scale: number,
    originX: number,
    originY: number,
    x0: number,
    x1: number,
    z0: number,
    z1: number,
  ): void {
    const stations: SurfaceStation[] = [];

    const traceRailSegments = (fastOnly: boolean): void => {
      ctx.beginPath();
      for (let z = z0; z <= z1; z++) {
        const row = z * N;
        const cz = originY + z * scale;
        for (let x = x0; x <= x1; x++) {
          const i = row + x;
          const railHere = hasSurfaceRail(city, i);
          const portalHere = isPortalTile(city, i);
          if (!railHere && !portalHere) continue;

          const cx = originX + x * scale;
          // A portal with no adjacent surface rail does not emit a surface stub.
          if (!railHere && portalHere) {
            const pE = x < N - 1 && hasSurfaceRail(city, i + 1) && railConnects(city, i, i + 1, 1);
            const pW = x > 0 && hasSurfaceRail(city, i - 1) && railConnects(city, i, i - 1, 1);
            const pS = z < N - 1 && hasSurfaceRail(city, i + N) && railConnects(city, i, i + N, 2);
            const pN = z > 0 && hasSurfaceRail(city, i - N) && railConnects(city, i, i - N, 2);
            const drawStub = (ok: boolean, j: number, dx: number, dz: number): void => {
              if (!ok) return;
              const nbrFast = Boolean(city.fast?.[j] || city.fast?.[i]);
              if (nbrFast !== fastOnly) return;
              ctx.moveTo(cx, cz);
              ctx.lineTo(cx + dx * 0.5 * scale, cz + dz * 0.5 * scale);
            };
            drawStub(pE, i + 1, 1, 0);
            drawStub(pW, i - 1, -1, 0);
            drawStub(pS, i + N, 0, 1);
            drawStub(pN, i - N, 0, -1);
            continue;
          }

          const isFast = Boolean(city.fast?.[i]);
          if (isFast !== fastOnly) continue;

          const nE = x < N - 1 && railConnects(city, i, i + 1, 1);
          const nW = x > 0 && railConnects(city, i, i - 1, 1);
          const nS = z < N - 1 && railConnects(city, i, i + N, 2);
          const nN = z > 0 && railConnects(city, i, i - N, 2);

          if (!fastOnly && city.type[i] === TILE_TRAIN_STATION) {
            stations.push({ cx, cz, ew: nE || nW || !(nS || nN), fast: isFast });
          } else if (fastOnly && city.type[i] === TILE_TRAIN_STATION) {
            stations.push({ cx, cz, ew: nE || nW || !(nS || nN), fast: true });
          }

          const deg = (nE ? 1 : 0) + (nW ? 1 : 0) + (nS ? 1 : 0) + (nN ? 1 : 0);
          if (
            deg === 2 &&
            city.type[i] === TILE_RAIL &&
            !city.crossing?.[i] &&
            nE !== nW &&
            nS !== nN
          ) {
            appendQuarterArc(ctx, cx, cz, scale, nE ? 1 : -1, nS ? 1 : -1);
          } else if (deg === 2 && nE && nW) {
            ctx.moveTo(cx - 0.5 * scale, cz);
            ctx.lineTo(cx + 0.5 * scale, cz);
          } else if (deg === 2 && nS && nN) {
            ctx.moveTo(cx, cz - 0.5 * scale);
            ctx.lineTo(cx, cz + 0.5 * scale);
          } else if (deg === 0) {
            const cross = city.crossing?.[i] || 0;
            if (cross === 2) {
              ctx.moveTo(cx, cz - 0.36 * scale);
              ctx.lineTo(cx, cz + 0.36 * scale);
            } else {
              ctx.moveTo(cx - 0.36 * scale, cz);
              ctx.lineTo(cx + 0.36 * scale, cz);
            }
          } else {
            if (nE) {
              ctx.moveTo(cx, cz);
              ctx.lineTo(cx + 0.5 * scale, cz);
            }
            if (nW) {
              ctx.moveTo(cx, cz);
              ctx.lineTo(cx - 0.5 * scale, cz);
            }
            if (nS) {
              ctx.moveTo(cx, cz);
              ctx.lineTo(cx, cz + 0.5 * scale);
            }
            if (nN) {
              ctx.moveTo(cx, cz);
              ctx.lineTo(cx, cz - 0.5 * scale);
            }
          }
        }
      }
    };

    // Trace elevated track from the service graph. At a ramp, continue to
    // the center of the adjoining surface tile, never to an unrelated line below.
    ctx.save();
    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      for (let x = x0; x <= x1; x++) {
        const i = z * N + x;
        if (!city.viaduct?.[i]) continue;
        const cx = originX + x * scale,
          cz = originY + z * scale;
        const neighbors = city.railGraph?.get(2 * GRID_LEN + i) || [];
        if (city.viaduct[i] === TILE_TRAIN_STATION) {
          stations.push({ cx, cz, ew: neighbors.some((j) => j % N !== x), elevated: true });
        }
        for (const j of neighbors) {
          const k = j % GRID_LEN;
          if (j >= 2 * GRID_LEN && k < i) continue;
          ctx.moveTo(cx, cz);
          ctx.lineTo(originX + (k % N) * scale, originY + Math.floor(k / N) * scale);
        }
        if (!neighbors.length) {
          ctx.moveTo(cx - scale * 0.3, cz);
          ctx.lineTo(cx + scale * 0.3, cz);
        }
      }
    }
    ctx.lineWidth = clamp(scale * 0.16, 2, 6);
    ctx.strokeStyle = '#ff9674';
    ctx.stroke();
    ctx.setLineDash([scale * 0.21, scale * 0.21]);
    ctx.lineWidth *= 0.36;
    ctx.strokeStyle = '#fff5d3';
    ctx.stroke();
    ctx.restore();

    // Standard surface rail: dashed blue/cyan.
    traceRailSegments(false);
    ctx.save();
    ctx.lineCap = 'butt';
    ctx.lineJoin = 'round';
    ctx.strokeStyle = 'rgba(8, 18, 38, 0.72)';
    ctx.lineWidth = clamp(scale * 0.24, 3, 7);
    ctx.stroke();

    ctx.setLineDash([0.28 * scale, 0.22 * scale]);
    ctx.lineDashOffset = -0.14 * scale;
    ctx.strokeStyle = '#42c4ff';
    ctx.lineWidth = clamp(scale * 0.135, 1.8, 4.2);
    ctx.stroke();
    ctx.restore();

    // High-speed rail: vivid turquoise route with aqua highlights.
    traceRailSegments(true);
    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.strokeStyle = 'rgba(30, 236, 212, 0.24)';
    ctx.lineWidth = clamp(scale * 0.36, 4.2, 11);
    ctx.stroke();

    ctx.strokeStyle = '#1fe3cc';
    ctx.lineWidth = clamp(scale * 0.18, 2.4, 5.6);
    ctx.stroke();

    ctx.setLineDash([0.28 * scale, 0.22 * scale]);
    ctx.lineDashOffset = -0.14 * scale;
    ctx.strokeStyle = '#b8fff6';
    ctx.lineWidth = clamp(scale * 0.068, 1, 2.2);
    ctx.stroke();
    ctx.restore();

    // Surface train stations (distinct cyan/turquoise rounded platform pills).
    for (let k = 0; k < stations.length; k++) {
      const st = stations[k];
      const len = clamp(scale * 0.72, 7, 24);
      const wid = clamp(scale * 0.38, 4.5, 13);
      const w = st.ew ? len : wid;
      const h = st.ew ? wid : len;
      const r = Math.min(w, h) * 0.35;

      ctx.save();
      ctx.beginPath();
      roundRectPath(ctx, st.cx - w * 0.5, st.cz - h * 0.5, w, h, r);
      ctx.fillStyle = '#0c2342';
      ctx.fill();
      ctx.lineWidth = clamp(scale * 0.08, 1.3, 2.6);
      ctx.strokeStyle = st.elevated ? '#ff9674' : st.fast ? '#2ff5df' : '#52d6ff';
      ctx.stroke();

      const dotR = clamp(scale * 0.11, 1.5, 3.8);
      ctx.beginPath();
      ctx.arc(st.cx, st.cz, dotR, 0, Math.PI * 2);
      ctx.fillStyle = '#e6fbff';
      ctx.fill();
      ctx.restore();
    }
  }

  _drawSubwayNetwork(
    ctx: CanvasRenderingContext2D,
    city: UndergroundCity,
    scale: number,
    originX: number,
    originY: number,
    x0: number,
    x1: number,
    z0: number,
    z1: number,
  ): void {
    const stations: { cx: number; cz: number }[] = [];
    const portals: { cx: number; cz: number; active: boolean }[] = [];
    const junctions: { cx: number; cz: number }[] = [];
    const termini: { cx: number; cz: number }[] = [];

    ctx.beginPath();
    for (let z = z0; z <= z1; z++) {
      const row = z * N;
      const cz = originY + z * scale;
      for (let x = x0; x <= x1; x++) {
        const i = row + x;
        if (!isMetroTile(city, i)) continue;

        const cx = originX + x * scale;
        const u = city.under?.[i] || 0;
        const portal = isPortalTile(city, i);
        const station = u === TILE_SUBWAY_STATION;

        if (portal) {
          portals.push({ cx, cz, active: isActivePortal(city, i) });
        } else if (station) {
          stations.push({ cx, cz });
        }

        const nE = x < N - 1 && isMetroTile(city, i + 1);
        const nW = x > 0 && isMetroTile(city, i - 1);
        const nS = z < N - 1 && isMetroTile(city, i + N);
        const nN = z > 0 && isMetroTile(city, i - N);
        const deg = (nE ? 1 : 0) + (nW ? 1 : 0) + (nS ? 1 : 0) + (nN ? 1 : 0);

        if (!station && !portal) {
          if (deg >= 3) junctions.push({ cx, cz });
          else if (deg <= 1) termini.push({ cx, cz });
        }

        if (deg === 2 && u === TILE_SUBWAY_TUNNEL && !portal && nE !== nW && nS !== nN) {
          appendQuarterArc(ctx, cx, cz, scale, nE ? 1 : -1, nS ? 1 : -1);
        } else if (deg === 2 && nE && nW) {
          ctx.moveTo(cx - 0.5 * scale, cz);
          ctx.lineTo(cx + 0.5 * scale, cz);
        } else if (deg === 2 && nS && nN) {
          ctx.moveTo(cx, cz - 0.5 * scale);
          ctx.lineTo(cx, cz + 0.5 * scale);
        } else if (deg === 0 && !station && !portal) {
          ctx.moveTo(cx - 0.24 * scale, cz);
          ctx.lineTo(cx + 0.24 * scale, cz);
        } else {
          if (nE) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx + 0.5 * scale, cz);
          }
          if (nW) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx - 0.5 * scale, cz);
          }
          if (nS) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx, cz + 0.5 * scale);
          }
          if (nN) {
            ctx.moveTo(cx, cz);
            ctx.lineTo(cx, cz - 0.5 * scale);
          }
        }
      }
    }

    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    // Knockout casing clears surface tracks / ghost roads before drawing metro overlap.
    ctx.strokeStyle = BG_DEEP;
    ctx.lineWidth = clamp(scale * 0.48, 5.2, 14.5);
    ctx.stroke();

    // Multi-pass vivid purple edge glow.
    ctx.strokeStyle = 'rgba(154, 72, 255, 0.22)';
    ctx.lineWidth = clamp(scale * 0.58, 6.8, 18);
    ctx.stroke();

    ctx.strokeStyle = 'rgba(188, 114, 255, 0.40)';
    ctx.lineWidth = clamp(scale * 0.36, 4.4, 11.5);
    ctx.stroke();

    // Thick vivid purple subway centerline.
    ctx.strokeStyle = '#aa55ff';
    ctx.lineWidth = clamp(scale * 0.22, 2.7, 7.2);
    ctx.stroke();

    // Crisp luminous lavender core.
    ctx.strokeStyle = 'rgba(242, 224, 255, 0.72)';
    ctx.lineWidth = clamp(scale * 0.072, 1.0, 2.3);
    ctx.stroke();
    ctx.restore();

    // Terminus caps.
    if (termini.length) {
      const rTerm = clamp(scale * 0.14, 2, 4.6);
      ctx.beginPath();
      for (let k = 0; k < termini.length; k++) {
        const t = termini[k];
        ctx.moveTo(t.cx + rTerm, t.cz);
        ctx.arc(t.cx, t.cz, rTerm, 0, Math.PI * 2);
      }
      ctx.fillStyle = '#c084fc';
      ctx.fill();
    }

    // Branch / junction nodes.
    if (junctions.length) {
      const rOut = clamp(scale * 0.24, 3.2, 7.5);
      const rIn = clamp(scale * 0.11, 1.5, 3.6);
      ctx.beginPath();
      for (let k = 0; k < junctions.length; k++) {
        const j = junctions[k];
        ctx.moveTo(j.cx + rOut, j.cz);
        ctx.arc(j.cx, j.cz, rOut, 0, Math.PI * 2);
      }
      ctx.fillStyle = '#2d1259';
      ctx.fill();
      ctx.lineWidth = clamp(scale * 0.07, 1.2, 2.4);
      ctx.strokeStyle = '#e4c4ff';
      ctx.stroke();

      ctx.beginPath();
      for (let k = 0; k < junctions.length; k++) {
        const j = junctions[k];
        ctx.moveTo(j.cx + rIn, j.cz);
        ctx.arc(j.cx, j.cz, rIn, 0, Math.PI * 2);
      }
      ctx.fillStyle = '#ffffff';
      ctx.fill();
    }

    // Distinct bright white / violet double-ring subway stations.
    if (stations.length) {
      const rOuter = clamp(scale * 0.37, 4.8, 12.2);
      const rInner = clamp(scale * 0.21, 2.7, 6.8);
      const rCore = clamp(scale * 0.085, 1.2, 2.8);

      // Knockout + glow
      ctx.beginPath();
      for (let k = 0; k < stations.length; k++) {
        const st = stations[k];
        ctx.moveTo(st.cx + rOuter + 3.5, st.cz);
        ctx.arc(st.cx, st.cz, rOuter + 3.5, 0, Math.PI * 2);
      }
      ctx.fillStyle = 'rgba(186, 114, 255, 0.32)';
      ctx.fill();

      ctx.beginPath();
      for (let k = 0; k < stations.length; k++) {
        const st = stations[k];
        ctx.moveTo(st.cx + rOuter + 1.5, st.cz);
        ctx.arc(st.cx, st.cz, rOuter + 1.5, 0, Math.PI * 2);
      }
      ctx.fillStyle = BG_DEEP;
      ctx.fill();

      // Bright white outer ring
      ctx.beginPath();
      for (let k = 0; k < stations.length; k++) {
        const st = stations[k];
        ctx.moveTo(st.cx + rOuter, st.cz);
        ctx.arc(st.cx, st.cz, rOuter, 0, Math.PI * 2);
      }
      ctx.fillStyle = '#190c36';
      ctx.fill();
      ctx.lineWidth = clamp(scale * 0.09, 1.4, 3.1);
      ctx.strokeStyle = '#ffffff';
      ctx.stroke();

      // Vivid violet inner ring
      ctx.beginPath();
      for (let k = 0; k < stations.length; k++) {
        const st = stations[k];
        ctx.moveTo(st.cx + rInner, st.cz);
        ctx.arc(st.cx, st.cz, rInner, 0, Math.PI * 2);
      }
      ctx.lineWidth = clamp(scale * 0.08, 1.2, 2.7);
      ctx.strokeStyle = '#c47dff';
      ctx.stroke();

      // Center white dot
      ctx.beginPath();
      for (let k = 0; k < stations.length; k++) {
        const st = stations[k];
        ctx.moveTo(st.cx + rCore, st.cz);
        ctx.arc(st.cx, st.cz, rCore, 0, Math.PI * 2);
      }
      ctx.fillStyle = '#ffffff';
      ctx.fill();
    }

    // Bold amber / gold transfer portal symbols.
    for (let k = 0; k < portals.length; k++) {
      const p = portals[k];
      const rad = clamp(scale * 0.44, 5.8, 14.5);
      const innerRad = rad * 0.56;

      ctx.save();
      // Aura
      if (p.active) {
        ctx.beginPath();
        ctx.arc(p.cx, p.cz, rad + 4, 0, Math.PI * 2);
        ctx.fillStyle = 'rgba(255, 184, 38, 0.30)';
        ctx.fill();
      }

      // Knockout diamond
      ctx.beginPath();
      ctx.moveTo(p.cx, p.cz - rad - 2);
      ctx.lineTo(p.cx + rad + 2, p.cz);
      ctx.lineTo(p.cx, p.cz + rad + 2);
      ctx.lineTo(p.cx - rad - 2, p.cz);
      ctx.closePath();
      ctx.fillStyle = BG_DEEP;
      ctx.fill();

      // Outer bold amber/gold diamond
      ctx.beginPath();
      ctx.moveTo(p.cx, p.cz - rad);
      ctx.lineTo(p.cx + rad, p.cz);
      ctx.lineTo(p.cx, p.cz + rad);
      ctx.lineTo(p.cx - rad, p.cz);
      ctx.closePath();
      ctx.fillStyle = p.active ? '#2b1a04' : '#1b1307';
      ctx.fill();
      ctx.lineWidth = clamp(scale * 0.095, 1.6, 3.4);
      if (!p.active) ctx.setLineDash([Math.max(2, rad * 0.42), Math.max(1.5, rad * 0.25)]);
      ctx.strokeStyle = p.active ? '#ffbd2e' : '#c98824';
      ctx.stroke();

      // Inner bright gold diamond + transfer core
      ctx.setLineDash([]);
      ctx.beginPath();
      ctx.moveTo(p.cx, p.cz - innerRad);
      ctx.lineTo(p.cx + innerRad, p.cz);
      ctx.lineTo(p.cx, p.cz + innerRad);
      ctx.lineTo(p.cx - innerRad, p.cz);
      ctx.closePath();
      ctx.fillStyle = p.active ? '#ffe17d' : 'rgba(255, 196, 72, 0.45)';
      ctx.fill();

      if (p.active && scale >= 15) {
        ctx.beginPath();
        ctx.arc(p.cx, p.cz, Math.max(1.5, rad * 0.19), 0, Math.PI * 2);
        ctx.fillStyle = '#2b1a04';
        ctx.fill();
      }
      ctx.restore();
    }
  }

  _drawSelection(
    ctx: CanvasRenderingContext2D,
    scale: number,
    originX: number,
    originY: number,
    sel: readonly number[],
    tool: number | null,
  ): void {
    const pal = selectionPalette(tool);
    const pad = scale * 0.05;
    const size = Math.max(2, scale - pad * 2);
    const lineTool =
      tool === TILE_SUBWAY_TUNNEL ||
      tool === TILE_RAIL ||
      tool === TILE_HIGH_SPEED ||
      tool === 1 ||
      tool === 12 ||
      tool === 13 ||
      tool === 14 ||
      tool === 15;

    ctx.save();

    // Tinted selection fill
    ctx.beginPath();
    for (let k = 0; k < sel.length; k++) {
      const idx = sel[k];
      if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
      const x = idx % N;
      const z = Math.floor(idx / N);
      ctx.rect(originX + (x - 0.5) * scale + pad, originY + (z - 0.5) * scale + pad, size, size);
    }
    ctx.fillStyle = pal.fill;
    ctx.fill();

    // Corner brackets (when zoomed in) or crisp box outline
    ctx.beginPath();
    const corner = Math.min(size * 0.34, clamp(scale * 0.28, 3, 9));
    for (let k = 0; k < sel.length; k++) {
      const idx = sel[k];
      if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
      const x = idx % N;
      const z = Math.floor(idx / N);
      const px0 = originX + (x - 0.5) * scale + pad;
      const py0 = originY + (z - 0.5) * scale + pad;
      const px1 = px0 + size;
      const py1 = py0 + size;

      if (scale >= 12) {
        ctx.moveTo(px0, py0 + corner);
        ctx.lineTo(px0, py0);
        ctx.lineTo(px0 + corner, py0);

        ctx.moveTo(px1 - corner, py0);
        ctx.lineTo(px1, py0);
        ctx.lineTo(px1, py0 + corner);

        ctx.moveTo(px1, py1 - corner);
        ctx.lineTo(px1, py1);
        ctx.lineTo(px1 - corner, py1);

        ctx.moveTo(px0 + corner, py1);
        ctx.lineTo(px0, py1);
        ctx.lineTo(px0, py1 - corner);
      } else {
        ctx.rect(px0, py0, size, size);
      }
    }
    ctx.strokeStyle = pal.stroke;
    ctx.lineWidth = clamp(scale * 0.08, 1.4, 2.6);
    ctx.lineCap = 'square';
    ctx.stroke();

    // Path preview centerline for line tools
    if (lineTool && sel.length > 1) {
      ctx.beginPath();
      let started = false;
      let prevIdx = -1;
      for (let k = 0; k < sel.length; k++) {
        const idx = sel[k];
        if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
        const cx = originX + (idx % N) * scale;
        const cz = originY + Math.floor(idx / N) * scale;
        const adj =
          prevIdx >= 0 &&
          (Math.abs(idx - prevIdx) === N ||
            (Math.abs(idx - prevIdx) === 1 && Math.floor(idx / N) === Math.floor(prevIdx / N)));
        if (!started || !adj) {
          ctx.moveTo(cx, cz);
          started = true;
        } else {
          ctx.lineTo(cx, cz);
        }
        prevIdx = idx;
      }
      ctx.setLineDash([clamp(scale * 0.22, 3, 7), clamp(scale * 0.16, 2, 5)]);
      ctx.lineWidth = clamp(scale * 0.14, 1.8, 4);
      ctx.strokeStyle = pal.line;
      ctx.lineCap = 'round';
      ctx.stroke();
      ctx.setLineDash([]);
    }

    // Tool-specific preview glyphs
    if (tool === TILE_SUBWAY_STATION) {
      const rOut = clamp(scale * 0.37, 4.8, 12);
      const rIn = clamp(scale * 0.21, 2.7, 6.8);
      ctx.beginPath();
      for (let k = 0; k < sel.length; k++) {
        const idx = sel[k];
        if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
        const cx = originX + (idx % N) * scale;
        const cz = originY + Math.floor(idx / N) * scale;
        ctx.moveTo(cx + rOut, cz);
        ctx.arc(cx, cz, rOut, 0, Math.PI * 2);
        ctx.moveTo(cx + rIn, cz);
        ctx.arc(cx, cz, rIn, 0, Math.PI * 2);
      }
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = clamp(scale * 0.075, 1.2, 2.5);
      ctx.stroke();
    } else if (tool === TILE_PORTAL) {
      const rad = clamp(scale * 0.42, 5.2, 13.5);
      ctx.beginPath();
      for (let k = 0; k < sel.length; k++) {
        const idx = sel[k];
        if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
        const cx = originX + (idx % N) * scale;
        const cz = originY + Math.floor(idx / N) * scale;
        ctx.moveTo(cx, cz - rad);
        ctx.lineTo(cx + rad, cz);
        ctx.lineTo(cx, cz + rad);
        ctx.lineTo(cx - rad, cz);
        ctx.closePath();
      }
      ctx.strokeStyle = '#ffd15c';
      ctx.lineWidth = clamp(scale * 0.085, 1.4, 2.8);
      ctx.stroke();
    } else if (tool === 0) {
      const r = size * 0.28;
      ctx.beginPath();
      for (let k = 0; k < sel.length; k++) {
        const idx = sel[k];
        if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
        const cx = originX + (idx % N) * scale;
        const cz = originY + Math.floor(idx / N) * scale;
        ctx.moveTo(cx - r, cz - r);
        ctx.lineTo(cx + r, cz + r);
        ctx.moveTo(cx + r, cz - r);
        ctx.lineTo(cx - r, cz + r);
      }
      ctx.strokeStyle = 'rgba(255, 128, 132, 0.85)';
      ctx.lineWidth = clamp(scale * 0.08, 1.4, 2.6);
      ctx.lineCap = 'round';
      ctx.stroke();
    }

    ctx.restore();
  }

  _drawTrains(
    ctx: CanvasRenderingContext2D,
    trains: readonly (UndergroundTrain | null | undefined)[],
    routes: readonly (UndergroundRoute | null | undefined)[] | null,
    city: UndergroundCity,
    scale: number,
    originX: number,
    originY: number,
    minX: number,
    maxX: number,
    minZ: number,
    maxZ: number,
    time: number,
    reduced: boolean,
    paused: boolean,
  ): void {
    const len = clamp(scale * 0.78, 7.5, 26);
    const fastLen = clamp(scale * 0.92, 9, 31);
    const wid = clamp(scale * 0.26, 3.2, 8.5);
    const pulse = reduced || paused ? 1 : 0.88 + 0.12 * Math.sin(time * 5.2);

    // Optional subtle route pulse along active metro corridors when routes are provided.
    if (routes && routes.length && !reduced && !paused && scale >= 6) {
      ctx.save();
      ctx.beginPath();
      for (let k = 0; k < routes.length; k++) {
        const rt = routes[k];
        if (!rt?.metro || !rt.path?.ids || rt.path.ids.length < 2) continue;
        const ids = rt.path.ids;
        let inView = false;
        for (let m = 0; m < ids.length; m++) {
          const ix = ids[m] % N;
          const iz = Math.floor(ids[m] / N);
          if (ix >= minX && ix <= maxX && iz >= minZ && iz <= maxZ) {
            inView = true;
            break;
          }
        }
        if (!inView) continue;
        for (let m = 0; m < ids.length; m++) {
          const px = originX + (ids[m] % N) * scale;
          const pz = originY + Math.floor(ids[m] / N) * scale;
          if (m === 0) {
            ctx.moveTo(px, pz);
          } else if (m < ids.length - 1) {
            const nx = originX + (ids[m + 1] % N) * scale;
            const nz = originY + Math.floor(ids[m + 1] / N) * scale;
            ctx.quadraticCurveTo(px, pz, (px + nx) * 0.5, (pz + nz) * 0.5);
          } else {
            ctx.lineTo(px, pz);
          }
        }
      }
      ctx.strokeStyle = 'rgba(228, 186, 255, 0.22)';
      ctx.lineWidth = clamp(scale * 0.12, 1.4, 3.4);
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.setLineDash([0.35 * scale, 0.65 * scale]);
      ctx.lineDashOffset = -((time * 1.4) % 1) * scale;
      ctx.stroke();
      ctx.restore();
    }

    for (let k = 0; k < trains.length; k++) {
      const tr = trains[k];
      if (!tr || !Number.isFinite(tr.x) || !Number.isFinite(tr.z)) continue;
      if (tr.x < minX || tr.x > maxX || tr.z < minZ || tr.z > maxZ) continue;

      const tx = Math.round(tr.x);
      const tz = Math.round(tr.z);
      const tidx = tx >= 0 && tx < N && tz >= 0 && tz < N ? tz * N + tx : -1;
      const isFast = Boolean(tr.fast) || (tidx >= 0 && Boolean(city.fast?.[tidx]));
      const onMetro = tr.underground ?? tr.metro ?? (tidx >= 0 && isMetroTile(city, tidx));

      const tLen = isFast ? fastLen : len;
      const halfL = tLen * 0.5;
      const halfW = wid * 0.5;
      const px = originX + tr.x * scale;
      const pz = originY + tr.z * scale;
      const heading =
        typeof tr.heading === 'number' && Number.isFinite(tr.heading) ? tr.heading : 0;

      const glowCol = isFast
        ? `rgba(47, 245, 223, ${(0.34 * pulse).toFixed(3)})`
        : onMetro
          ? `rgba(210, 150, 255, ${(0.38 * pulse).toFixed(3)})`
          : `rgba(82, 214, 255, ${(0.3 * pulse).toFixed(3)})`;
      const bodyCol = isFast ? '#2ff5df' : onMetro ? '#f7eeff' : '#7ae6ff';
      const stripeCol = isFast ? '#ecfffd' : onMetro ? '#8b3dff' : '#0f365e';
      const beamCol = isFast
        ? 'rgba(190, 255, 248, 0.26)'
        : onMetro
          ? 'rgba(242, 220, 255, 0.26)'
          : 'rgba(195, 245, 255, 0.22)';

      ctx.save();
      ctx.translate(px, pz);
      ctx.rotate(-heading);

      // Subtle forward headlight cone when motion is active.
      if (!reduced && !paused && scale >= 8) {
        ctx.beginPath();
        ctx.moveTo(halfL * 0.85, 0);
        ctx.lineTo(halfL + tLen * 0.65, -halfW * 1.65);
        ctx.lineTo(halfL + tLen * 0.65, halfW * 1.65);
        ctx.closePath();
        ctx.fillStyle = beamCol;
        ctx.fill();
      }

      // Soft outer glow pill.
      ctx.beginPath();
      roundRectPath(ctx, -halfL - 2, -halfW - 2, tLen + 4, wid + 4, halfW + 2);
      ctx.fillStyle = glowCol;
      ctx.fill();

      // Dark separation border + train body.
      ctx.beginPath();
      roundRectPath(ctx, -halfL, -halfW, tLen, wid, halfW);
      ctx.fillStyle = bodyCol;
      ctx.fill();
      ctx.lineWidth = 1.2;
      ctx.strokeStyle = BG_DEEP;
      ctx.stroke();

      // Center roof/window stripe + bright directional nose indicator.
      if (tLen >= 9) {
        ctx.beginPath();
        roundRectPath(ctx, -halfL * 0.62, -halfW * 0.34, tLen * 0.54, wid * 0.34, halfW * 0.34);
        ctx.fillStyle = stripeCol;
        ctx.fill();
      }

      ctx.beginPath();
      ctx.arc(halfL * 0.64, 0, Math.max(1.1, halfW * 0.36), 0, Math.PI * 2);
      ctx.fillStyle = '#ffffff';
      ctx.fill();

      ctx.restore();
    }
  }
}
