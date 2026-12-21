import type { CityPolicyKey } from '../shared/municipal.ts';
import type { BuildResult, City, TileIndices } from '../shared/sim.ts';
import type { AwayMode } from './away.ts';
import type { Multiplayer } from './network.ts';

export type SessionMode = 'room' | 'away' | 'solo';

export interface GameSessionOptions {
  getCity: () => City;
  room: Multiplayer;
  away: AwayMode;
}

export type SessionBuildResult =
  | { remote: true; error: string }
  | ({ remote: false } & BuildResult);

export interface SessionUndoResult {
  remote: boolean;
  ok: boolean;
}

export interface SessionTaxResult {
  remote: boolean;
  sent: boolean;
}

export interface SessionSpeedResult {
  remote: boolean;
  rememberPrior?: boolean;
  error: string;
}

export interface SessionPolicyResult {
  remote: boolean;
  ok: boolean;
}

// Routes player mutations across solo play, shared multiplayer rooms, and
// server-owned Autopilot sessions so UI handlers do not repeat 3-way branching.
export class GameSession {
  private getCity: () => City;
  private room: Multiplayer;
  private away: AwayMode;

  constructor({ getCity, room, away }: GameSessionOptions) {
    this.getCity = getCity;
    this.room = room;
    this.away = away;
  }

  get mode(): SessionMode {
    if (this.room.state) return 'room';
    if (this.away.active) return 'away';
    return 'solo';
  }

  build(tool: number, indices: TileIndices, size: number, bridgeStyle = 0): SessionBuildResult {
    const city = this.getCity();
    if (this.room.state) {
      const check = city.quote(tool, indices, size, bridgeStyle);
      if (check.error) return { remote: true, error: check.error };
      this.room.send('build', { tool, indices, size, bridgeStyle });
      return { remote: true, error: '' };
    }
    if (this.away.active) {
      const q = city.quote(tool, indices, size, bridgeStyle);
      if (q.error) return { remote: true, error: q.error };
      this.away.edit('build', {
        tool,
        indices,
        size,
        bridgeStyle,
        cost: q.cost,
        count: q.tiles.length,
        cleared: q.cleared.length,
      });
      return { remote: true, error: '' };
    }
    return { remote: false, ...city.build(tool, indices, size, bridgeStyle) };
  }

  undo(): SessionUndoResult {
    if (this.away.active) {
      this.away.edit('undo');
      return { remote: true, ok: true };
    }
    if (this.room.state) {
      this.room.send('undo');
      return { remote: true, ok: true };
    }
    return { remote: false, ok: this.getCity().undo() };
  }

  setTax(value: number): SessionTaxResult {
    if (this.room.state) {
      if (!this.room.leader) return { remote: true, sent: false };
      this.room.send('tax', { value });
      return { remote: true, sent: true };
    }
    if (this.away.active) {
      this.away.edit('tax', { value });
      return { remote: true, sent: true };
    }
    const city = this.getCity();
    city.tax = value;
    city.refresh();
    return { remote: false, sent: true };
  }

  setSpeed(value: number): SessionSpeedResult {
    if (this.room.state) {
      if (!this.room.leader) return { remote: true, error: 'Only the host can change speed.' };
      this.room.send('speed', { value });
      return { remote: true, error: '' };
    }
    if (this.away.active) {
      this.away.edit('speed', { value });
      return { remote: true, rememberPrior: true, error: '' };
    }
    return { remote: false, rememberPrior: true, error: '' };
  }

  setPolicy(key: CityPolicyKey | (string & {}), value: unknown): SessionPolicyResult {
    if (this.room.state) {
      if (this.room.leader) this.room.send('policy', { key, value });
      return { remote: true, ok: true };
    }
    if (this.away.active) {
      this.away.edit('policy', { key, value });
      return { remote: true, ok: true };
    }
    return { remote: false, ok: this.getCity().setPolicy(key, value) };
  }
}
