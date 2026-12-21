// Routes player mutations across solo play, shared multiplayer rooms, and
// server-owned Autopilot sessions so UI handlers do not repeat 3-way branching.
export class GameSession {
  constructor({ getCity, room, away }) {
    this.getCity = getCity;
    this.room = room;
    this.away = away;
  }

  get mode() {
    if (this.room.state) return 'room';
    if (this.away.active) return 'away';
    return 'solo';
  }

  build(tool, indices, size, bridgeStyle = 0) {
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

  undo() {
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

  setTax(value) {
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

  setSpeed(value) {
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

  setPolicy(key, value) {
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
