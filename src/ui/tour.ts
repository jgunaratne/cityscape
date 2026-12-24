import type { City } from '../shared/sim.ts';
import { isFactory, isHome, isShop } from '../shared/zoning.ts';

export interface TourGame {
  readonly city: City;
  readonly speed: number;
  /** The dock group in use, or null when no tool is chosen. */
  readonly group: number | null;
  readonly inspecting: boolean;
  readonly busy: boolean;
}
export type TourAction = 'roads' | 'homes' | 'shops' | 'utilities' | 'faster' | 'putAway';
interface Metrics {
  roads: number;
  homes: number;
  jobLots: number;
  developed: number;
  power: number;
  water: number;
  pop: number;
  jobs: number;
  month: number;
}
export const steps = [
  { title: 'Lay a street', text: 'Choose Roads, then drag across the grass.' },
  {
    title: 'Add homes',
    text: 'Choose Homes, then drag beside your street. Stay within two tiles of the road.',
  },
  {
    title: 'Add jobs',
    text: 'People need work. Drag shops or industry near a road.',
  },
  {
    title: 'Add power and water',
    text: 'Build a wind turbine or water tower so there’s enough for new residents.',
  },
  {
    title: 'Watch it grow',
    text: 'New buildings open in 2–4 months. Speed up time to see them sooner.',
  },
  {
    title: 'Check on a lot',
    text: 'Select any building to see who lives or works there.',
  },
] as const;

function measure(city: City): Metrics {
  let homes = 0,
    jobLots = 0,
    developed = 0,
    elevated = 0;
  for (let i = 0; i < city.type.length; i++) {
    if (city.over[i]) elevated++;
    const t = city.type[i];
    const home = isHome(t),
      job = isShop(t) || isFactory(t);
    if (home) homes++;
    if (job) jobLots++;
    if ((home || job) && city.level[i]) developed++;
  }
  const { roads, power, water, pop, jobs } = city.stats;
  return {
    roads: roads + elevated,
    homes,
    jobLots,
    developed,
    power,
    water,
    pop,
    jobs,
    month: city.month,
  };
}
const supplied = (m: Metrics): boolean =>
  m.power > 0 && m.water > 0 && m.power >= m.pop && m.water >= m.pop;

/** Follows what the player builds. It never changes the city itself. */
export class Tour {
  step = 0;
  active = false;
  base: Metrics | null = null;

  get done(): boolean {
    return this.step >= steps.length;
  }
  start(city: City): void {
    this.step = 0;
    this.active = true;
    this.base = measure(city);
  }
  stop(): void {
    this.active = false;
    this.base = null;
  }
  skip(city: City): void {
    if (this.done) return;
    this.step++;
    this.base = measure(city);
  }
  /** Returns true when the player just finished a step. */
  check(game: TourGame): boolean {
    if (!this.active || this.done || !this.base) return false;
    const now = measure(game.city),
      base = this.base;
    const finished = [
      now.roads > base.roads,
      now.homes > base.homes,
      now.jobLots > base.jobLots,
      supplied(base) ? now.power > base.power || now.water > base.water : supplied(now),
      now.month > base.month &&
        (now.pop > base.pop || now.jobs > base.jobs || now.developed > base.developed),
      game.inspecting,
    ][this.step];
    if (finished) this.skip(game.city);
    return finished;
  }
  /** A short note on progress, and one button that helps with the current step. */
  help(game: TourGame): {
    status: string;
    action?: readonly [TourAction, string];
  } {
    const { stats, month } = game.city;
    const short = stats.pop > Math.min(stats.power, stats.water);
    const passed = month - (this.base?.month ?? month);
    switch (this.step) {
      case 0:
        return game.group === 1
          ? { status: 'Drag on the map to build' }
          : { status: '', action: ['roads', 'Choose Roads'] };
      case 1:
        return game.group === 2 || game.group === 33
          ? { status: 'Drag beside a road' }
          : { status: '', action: ['homes', 'Choose Homes'] };
      case 2:
        return game.group === 3 || game.group === 4 || game.group === 33
          ? { status: 'Drag beside a road' }
          : { status: '', action: ['shops', 'Choose Shops'] };
      case 3: {
        const status = !short
          ? 'You have enough for now. Add more to keep growing.'
          : stats.power < stats.pop
            ? 'You need more power'
            : 'You need more water';
        return game.group === 6
          ? { status }
          : { status, action: ['utilities', 'Choose Utilities'] };
      }
      case 4:
        if (short)
          return {
            status: 'You need more power or water',
            action: ['utilities', 'Choose Utilities'],
          };
        if (!game.speed) return { status: 'Time is paused', action: ['faster', 'Speed up'] };
        if (passed >= 4) return { status: 'Nothing yet. Select a lot to see what it needs.' };
        return {
          status: `${passed} month${passed === 1 ? '' : 's'} passed`,
          ...(game.speed < 2 && { action: ['faster', 'Speed up'] as const }),
        };
      case 5:
        return game.busy
          ? {
              status: 'Put your tool away first',
              action: ['putAway', 'Put tool away'],
            }
          : { status: 'Select a building on the map' };
      default:
        return { status: '' };
    }
  }
}
