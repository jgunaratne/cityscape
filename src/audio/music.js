// Original Lyria score. Long tracks stream on demand; keeping several decoded
// stereo AudioBuffers would consume more memory than the visible city.
export const score = [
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
const cue = { day: 0, sunset: 1, night: 2 };
export class Soundtrack {
  constructor(volume, onChange, onError, random = Math.random) {
    this.volume = Number.isFinite(volume) ? Math.min(1, Math.max(0, volume)) : 0.48;
    this.muted = false;
    this.enabled = false;
    this.random = random;
    this.index = Math.floor(random() * score.length);
    this.sequence = 0;
    this.onChange = onChange;
    this.onError = onError;
  }
  followLight(lighting) {
    // Initial lighting and changes while paused must not replace the opening
    // draw or reset a partially played song. Each trio is day/sunset/night.
    if (!this.enabled || this.index % 3 === cue[lighting]) return;
    this.select(3 * Math.floor(this.random() * (score.length / 3)) + cue[lighting]);
  }
  mix(volume, muted = false) {
    this.volume = volume;
    this.muted = muted;
    if (this.audio) {
      this.audio.volume = volume;
      this.audio.muted = muted;
    }
    this.onChange();
  }
  toggle() {
    this.enabled = !this.enabled;
    return this.visibility();
  }
  select(index) {
    this.index = index;
    return this.visibility();
  }
  async visibility() {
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
        if (error.name === 'NotAllowedError') break;
        this.index = (index + 1) % score.length;
      }
    }
    this.failed();
  }
  failed() {
    this.enabled = false;
    this.audio?.pause();
    this.onChange();
    this.onError('Music could not play. Try the music button again.');
  }
}
