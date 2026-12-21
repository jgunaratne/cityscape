// Original Lyria score. Long tracks stream on demand; keeping several decoded
// stereo AudioBuffers would consume more memory than the visible city.
export interface Track {
  title: string;
  file: string;
}

export type LightingMode = 'day' | 'sunset' | 'night';

export const score: readonly Track[] = [
  { title: 'Breakwater Boulevard', file: 'breakwater-boulevard' },
  { title: 'Promenade at Six', file: 'promenade-at-six' },
  { title: 'Lanterns on the Viaduct', file: 'lanterns' },
  { title: 'Tramway Gardens', file: 'tramway-gardens' },
  { title: 'Copper Horizon', file: 'copper-horizon' },
  { title: 'After the Rain', file: 'after-the-rain' },
  { title: 'Sunlit Crossings', file: 'sunlit-crossings' },
  { title: 'Westbound', file: 'westbound' },
  { title: 'Midnight Transfer', file: 'midnight-transfer' },
  { title: 'Market Street', file: 'market-street' },
  { title: 'Hilltop Waltz', file: 'hilltop-waltz' },
  { title: 'Lighthouse Hours', file: 'lighthouse-hours' },
];
const cue: Record<LightingMode, number> = { day: 0, sunset: 1, night: 2 };
export class Soundtrack {
  volume: number;
  muted: boolean;
  enabled: boolean;
  random: () => number;
  index: number;
  sequence: number;
  onChange: () => void;
  onError: (message: string) => void;
  audio?: HTMLAudioElement;
  loaded?: number;
  active: { index: number } | null = null;
  userToggled = false;

  constructor(
    volume: number | undefined,
    onChange: () => void,
    onError: (message: string) => void,
    random: () => number = Math.random,
  ) {
    this.volume =
      typeof volume === 'number' && Number.isFinite(volume)
        ? Math.min(1, Math.max(0, volume))
        : 0.48;
    this.muted = false;
    this.enabled = false;
    this.random = random;
    this.index = Math.floor(random() * score.length);
    this.sequence = 0;
    this.onChange = onChange;
    this.onError = onError;
  }
  followLight(lighting: LightingMode): void {
    // Initial lighting and changes while paused must not replace the opening
    // draw or reset a partially played song. Each trio is day/sunset/night.
    if (!this.enabled || this.index % 3 === cue[lighting]) return;
    this.select(3 * Math.floor(this.random() * (score.length / 3)) + cue[lighting]);
  }
  mix(volume: number, muted = false): void {
    this.volume = volume;
    this.muted = muted;
    if (this.audio) {
      this.audio.volume = volume;
      this.audio.muted = muted;
    }
    this.onChange();
  }
  toggle(): Promise<void> {
    this.userToggled = true;
    this.enabled = !this.enabled;
    return this.visibility();
  }
  async autoplay(): Promise<boolean> {
    if (this.enabled || this.userToggled) return this.enabled;
    this.enabled = true;
    await this.visibility(true);
    return this.enabled && this.active !== null;
  }
  select(index: number): Promise<void> {
    this.index = index;
    return this.visibility();
  }
  async visibility(silentBlock = false): Promise<void> {
    const token = ++this.sequence;
    if (!this.enabled || document.hidden) {
      this.audio?.pause();
      this.onChange();
      return;
    }
    if (!this.audio) {
      this.audio = new Audio();
      this.audio.onended = () => this.select((this.index + 1) % score.length);
      this.mix(this.volume, this.muted);
    }
    // Missing, corrupt or temporarily unavailable tracks must not silence
    // the entire playlist. A pause, skip or tab change cancels this attempt.
    let blocked = false;
    for (let attempt = 0; attempt < score.length; attempt++) {
      const index = this.index;
      if (this.loaded !== index || this.audio.error) {
        this.active = null;
        this.loaded = index;
        this.audio.src = `/music/${score[index].file}.mp3`;
      }
      this.onChange();
      try {
        await this.audio.play();
        if (token !== this.sequence) return;
        this.active = { index };
        this.onChange();
        return;
      } catch (error) {
        if (token !== this.sequence) return;
        if (
          (error instanceof Error && error.name === 'NotAllowedError') ||
          (typeof error === 'object' &&
            error !== null &&
            'name' in error &&
            (error as { name?: unknown }).name === 'NotAllowedError')
        ) {
          blocked = true;
          break;
        }
        this.index = (index + 1) % score.length;
      }
    }
    if (blocked && silentBlock) {
      this.enabled = false;
      this.audio?.pause();
      this.onChange();
      return;
    }
    this.failed();
  }
  failed(): void {
    this.enabled = false;
    this.audio?.pause();
    this.onChange();
    this.onError('Music could not play. Try the music button again.');
  }
}
