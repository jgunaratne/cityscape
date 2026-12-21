import * as T from 'three';

// Shader uniforms shared by the facade, water, and landscape materials. The
// lighting preset is independent of the simulation clock and shared saves.
export type LightMode = 'day' | 'sunset' | 'night';

export interface LightPreset {
  sun: number;
  power: number;
  alt: number;
  az: number;
  sky: number;
  ground: number;
  ambient: number;
  haze: number;
  fill: number;
}

export interface LitView {
  lighting: LightMode;
  sun: T.DirectionalLight;
  ambient: T.HemisphereLight;
  fill: T.DirectionalLight;
  scene: T.Scene;
  shadowKey: string;
  dirty: boolean;
  needsFrame: boolean;
}

export interface MirrorView {
  camera: T.Camera;
  scene: T.Scene;
  renderer: T.WebGLRenderer;
  detail: string;
  mode: string;
  span: number;
  pitch: number;
}

export const sky: {
  night: { value: number };
  dusk: { value: number };
  mirror: { value: T.Texture | null };
  reflection: { value: number };
  resolution: { value: T.Vector2 };
} = {
  night: { value: 0 },
  dusk: { value: 0 },
  mirror: { value: null },
  reflection: { value: 0 },
  resolution: { value: new T.Vector2(1, 1) },
};
export const lightPresets: Record<LightMode, LightPreset> = {
  day: {
    sun: 0xffeed4,
    power: 2.74,
    alt: 51,
    az: -30,
    sky: 0xe3f3ff,
    ground: 0xd1daef,
    ambient: 1.72,
    haze: 0xc3e2f4,
    fill: 0.47,
  },
  sunset: {
    sun: 0xffb26b,
    power: 4.55,
    alt: 22,
    az: -52,
    sky: 0xf4cee7,
    ground: 0xb7b3da,
    ambient: 1.3,
    haze: 0xf2b19b,
    fill: 0.5,
  },
  night: {
    sun: 0x709fff,
    power: 0.94,
    alt: 46,
    az: -29,
    sky: 0x617ed1,
    ground: 0xa297bb,
    ambient: 0.73,
    haze: 0x263b71,
    fill: 0.15,
  },
};
export function setLight(view: LitView, mode: LightMode): void {
  const s = lightPresets[mode];
  view.lighting = mode;
  sky.night.value = Number(mode === 'night');
  sky.dusk.value = Number(mode === 'sunset');
  view.sun.color.set(s.sun);
  view.sun.intensity = s.power;
  view.sun.shadow.intensity = mode === 'night' ? 0.64 : 0.88;
  view.ambient.color.set(s.sky);
  view.ambient.groundColor.set(s.ground);
  view.ambient.intensity = s.ambient;
  view.fill.intensity = s.fill;
  (view.scene.background as T.Color).set(s.haze);
  (view.scene.fog as T.Fog).color.set(s.haze);
  view.shadowKey = '';
  view.dirty = true;
  view.needsFrame = true;
}

// Render only static scenery into a smaller mirrored camera. The reflected
// skyline changes with the view; the live water shader moves its ripples.
export class RiverMirror {
  target: T.WebGLRenderTarget;
  constructor() {
    this.target = new T.WebGLRenderTarget(1, 1, {
      minFilter: T.LinearMipmapLinearFilter,
      generateMipmaps: true,
    });
    sky.mirror.value = this.target.texture;
  }
  render(view: MirrorView): void {
    const { camera, scene, renderer } = view;
    const water = scene.getObjectByName('water');
    const show = view.detail !== 'low' && view.mode !== '2D' && view.span < 48 && view.pitch < 1.33;
    sky.reflection.value = Number(show);
    if (!show) return;
    const factor = view.detail === 'high' ? 0.56 : 0.36;
    this.target.setSize(
      Math.ceil(sky.resolution.value.x * factor),
      Math.ceil(sky.resolution.value.y * factor),
    );
    const mirror = camera.clone();
    const aim = camera.getWorldDirection(new T.Vector3());
    aim.y *= -1;
    mirror.position.y = -0.44 - camera.position.y;
    mirror.up.set(0, -1, 0);
    mirror.lookAt(aim.add(mirror.position));
    mirror.layers.set(0);
    const land = scene.getObjectByName('land');
    if (!water || !land) return;
    const bg = scene.background;
    const previous = renderer.getClearAlpha();
    scene.background = null;
    renderer.setClearAlpha(0);
    land.visible = false;
    water.visible = false;
    renderer.setRenderTarget(this.target);
    renderer.render(scene, mirror);
    land.visible = true;
    water.visible = true;
    scene.background = bg;
    renderer.setClearAlpha(previous);
  }
  dispose(): void {
    this.target.dispose();
    if (sky.mirror.value === this.target.texture) sky.mirror.value = null;
  }
}
