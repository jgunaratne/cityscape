import { clamp, terrainOf } from '../shared/world.js';

// Short Omni recordings, decoded once on demand. Volume follows only local
// preferences. Use the confirmed tool ID rather than playing on hover/drag.
export const soundFor = (t) =>
  t === 0
    ? 'clear'
    : t === 1 || (t >= 12 && t <= 15)
      ? 'road'
      : (t >= 16 && t <= 20) || t === 36 || t === 37 || t === 46
        ? 'rail'
        : 'build';
export class Effects {
  constructor(prefs) {
    this.volume = Number.isFinite(prefs.effectsVolume) ? clamp(prefs.effectsVolume, 0, 1) : 0.45;
    this.ambient = prefs.harbor !== false;
    this.clips = new Map();
    this.playing = new Set();
    this.lastTime = -Infinity;
  }
  enable() {
    if (!this.volume || !window.AudioContext) return;
    if (!this.ctx) {
      this.ctx = new AudioContext();
      this.output = this.ctx.createGain();
      this.output.gain.value = this.volume;
      this.output.connect(this.ctx.destination);
    }
    if (this.ctx.state === 'suspended') this.ctx.resume().catch(() => {});
  }
  setVolume(volume) {
    this.volume = volume;
    this.enable();
    this.output?.gain.setTargetAtTime(volume, this.ctx.currentTime, 0.03);
  }
  clip(name) {
    if (!this.clips.has(name)) {
      const audio = fetch(`/sfx/${name}.mp3`)
        .then((res) => {
          if (!res.ok) throw new Error('Effect unavailable');
          return res.arrayBuffer();
        })
        .then((data) => this.ctx.decodeAudioData(data))
        .catch(() => null);
      this.clips.set(name, audio);
    }
    return this.clips.get(name);
  }
  async play(tool) {
    if (!this.ctx || !this.volume || document.hidden || this.ctx.currentTime - this.lastTime < 0.08)
      return;
    this.lastTime = this.ctx.currentTime;
    const buffer = await this.clip(soundFor(tool));
    if (!buffer || document.hidden || !this.volume) return;
    if (this.playing.size >= 4) {
      const oldest = this.playing.values().next().value;
      oldest.stop();
      this.playing.delete(oldest);
    }
    const source = this.ctx.createBufferSource();
    source.buffer = buffer;
    source.connect(this.output);
    source.onended = () => this.playing.delete(source);
    this.playing.add(source);
    source.start();
  }
  async update(view) {
    if (!this.ctx || document.hidden) return;
    const level =
      this.ambient && this.volume
        ? clamp(
            1 - Math.max(0, terrainOf(view.city).bank(view.x, view.z)) / (view.span * 0.58),
            0,
            1,
          ) * 0.35
        : 0;
    if (!this.water && level > 0 && !this.loading) {
      this.loading = true;
      const buffer = await this.clip('harbor');
      if (!buffer) return;
      const src = this.ctx.createBufferSource();
      src.buffer = buffer;
      src.loop = true;
      this.water = this.ctx.createGain();
      this.water.gain.value = 0;
      src.connect(this.water).connect(this.output);
      src.start();
      this.update(view);
      return;
    }
    if (this.water && Math.abs((this.level ?? -1) - level) > 0.001) {
      this.level = level;
      this.water.gain.setTargetAtTime(level, this.ctx.currentTime, 0.5);
    }
  }
  visibility() {
    if (!this.ctx) return;
    if (document.hidden) this.ctx.suspend();
    else this.enable();
  }
}
