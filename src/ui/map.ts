import { zoneGroup } from '../shared/zoning.ts';
import { N, hash, clamp, terrainOf } from '../shared/world.ts';
import type { Terrain } from '../shared/world.ts';

export interface MiniMapCity {
  readonly viaduct: ArrayLike<number>;
  readonly over: ArrayLike<number>;
  readonly type: ArrayLike<number>;
  readonly terrain?: Terrain;
  readonly terrainId?: string;
}

export interface MiniMapView {
  readonly city: MiniMapCity;
  readonly zoom: number;
  readonly x: number;
  readonly z: number;
  readonly w: number;
  readonly h: number;
  point(x: number, y: number): { x: number; z: number } | null;
  move(x: number, z: number): void;
}

export type MiniMapClick = (x: number, y: number) => void;

const miniZoneColors: Record<number, string> = {
  2: '#e8d2a1',
  3: '#8ac0e8',
  4: '#f8bc51',
  33: '#b8a3c7',
};

export function drawMini(
  canvas: HTMLCanvasElement,
  view: MiniMapView,
  large: boolean,
): MiniMapClick | undefined {
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  const city = view.city;
  const { bank, elevation } = terrainOf(city);
  const scale = 2;
  const w = canvas.clientWidth * scale,
    h = canvas.clientHeight * scale;
  if (!w || !h) return;
  if (canvas.width !== w || canvas.height !== h) {
    canvas.width = w;
    canvas.height = h;
  }
  const step = w / (large ? N : clamp(46 / view.zoom, 34, 120));
  const left = large ? -0.5 : view.x - w / (step * 2),
    top = large ? -0.5 : view.z - h / (step * 2);
  const px = (x: number): number => (x - left) * step,
    pz = (z: number): number => (z - top) * step;
  ctx.fillStyle = '#405b56';
  ctx.fillRect(0, 0, w, h);
  for (let z = Math.max(0, Math.floor(top)); z < Math.min(N, top + h / step + 1); z++)
    for (let x = Math.max(0, Math.floor(left)); x < Math.min(N, left + w / step + 1); x++) {
      const d = bank(x, z),
        k = city.viaduct[z * N + x] ? 17 : city.over[z * N + x] || city.type[z * N + x],
        h = elevation(x, z);
      ctx.fillStyle =
        d < 0
          ? '#329cc9'
          : d < 0.7
            ? '#d9d584'
            : h > 4
              ? '#ece9e1'
              : h > 2
                ? '#938b79'
                : h > 0.11
                  ? '#478058'
                  : hash(x, z) > 0.48
                    ? '#77ac58'
                    : '#84b964';
      const a = px(x - 0.5),
        b = pz(z - 0.5);
      ctx.fillRect(a, b, step + 0.8, step + 0.8);
      if (k === 1 || (k >= 12 && k <= 18)) {
        ctx.fillStyle = '#f4eed4';
        ctx.fillRect(a, b, step + 0.6, step + 0.6);
        ctx.fillStyle = '#626e76';
        ctx.fillRect(a, b, step * 0.86, step * 0.86);
      } else if (k) {
        ctx.fillStyle = miniZoneColors[zoneGroup(k)] ?? (k === 5 ? '#3a9247' : 'white');
        ctx.fillRect(a + 0.05 * step, b + 0.05 * step, step * 0.9, step * 0.9);
      }
    }
  ctx.beginPath();
  for (const [x, y] of [
    [0, 0],
    [view.w, 0],
    [view.w, view.h],
    [0, view.h],
  ] as const) {
    const p = view.point(x, y);
    if (p) ctx.lineTo(px(p.x), pz(p.z));
  }
  ctx.closePath();
  ctx.strokeStyle = 'white';
  ctx.lineWidth = 3;
  ctx.shadowColor = '#16233d';
  ctx.shadowBlur = 4;
  ctx.stroke();
  ctx.shadowBlur = 0;
  ctx.fillStyle = '#ffffff14';
  ctx.fill();
  return (x: number, y: number) => view.move(left + (x * scale) / step, top + (y * scale) / step);
}

// Roads are two orthogonal runs. Area tools can paint entire blocks at once.
export function footprint(tool: number, start: number, end: number): number[] {
  if (start < 0 || end < 0) return [];
  const a = start % N,
    b = Math.floor(start / N),
    c = end % N,
    d = Math.floor(end / N);
  const ids: number[] = [];
  if ([1, 12, 13, 14, 15, 17, 19, 36, 46, 47, 48, 51, 62].includes(tool)) {
    const dx = Math.sign(c - a),
      dz = Math.sign(d - b);
    if (Math.abs(c - a) >= Math.abs(d - b)) {
      for (let x = a; x !== c; x += dx) ids.push(b * N + x);
      for (let z = b; z !== d; z += dz) ids.push(z * N + c);
    } else {
      for (let z = b; z !== d; z += dz) ids.push(z * N + a);
      for (let x = a; x !== c; x += dx) ids.push(d * N + x);
    }
    ids.push(end);
  } else {
    for (let z = Math.min(b, d); z <= Math.max(b, d); z++)
      for (let x = Math.min(a, c); x <= Math.max(a, c); x++) ids.push(z * N + x);
  }
  return ids;
}
