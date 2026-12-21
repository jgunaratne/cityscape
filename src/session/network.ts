import type { DistrictPlan, RoomPlayer, RoomState } from '../shared/protocol.ts';
import type { City } from '../shared/sim.ts';
import type { GrowthMessage } from '../ui/growth.ts';
import { $, button, fmt, icon } from '../ui/hud.ts';
import { approvalNotice, browserProof } from './device.ts';

export interface MultiplayerOptions {
  receive: (state: RoomState, first: boolean) => void;
  notify: (message: string) => void;
  leave: () => void;
  redraw: () => void;
}

export interface DistrictMessage {
  op: 'district';
  plan?: DistrictPlan;
  built?: boolean;
  error?: string;
  deviceId?: unknown;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isRoomPlayer(value: unknown): value is RoomPlayer {
  return isRecord(value) && typeof value.id === 'string' && typeof value.name === 'string';
}

function isRoomState(value: Record<string, unknown>): value is Record<string, unknown> & RoomState {
  return (
    value.op === 'state' &&
    typeof value.save === 'string' &&
    typeof value.code === 'string' &&
    typeof value.you === 'string' &&
    typeof value.leader === 'string' &&
    Array.isArray(value.players) &&
    value.players.every(isRoomPlayer) &&
    typeof value.speed === 'number' &&
    typeof value.progress === 'number' &&
    typeof value.bot === 'boolean' &&
    typeof value.gemini === 'boolean' &&
    typeof value.activity === 'string'
  );
}

function isDistrictMessage(
  value: Record<string, unknown>,
): value is Record<string, unknown> & DistrictMessage {
  return (
    value.op === 'district' &&
    (value.built === undefined || typeof value.built === 'boolean') &&
    (value.error === undefined || typeof value.error === 'string') &&
    (value.plan === undefined || isRecord(value.plan))
  );
}

// No player-supplied string is inserted as HTML. Invite IDs stay in the URL
// fragment so sharing a room does not add it to HTTP access logs.
export class Multiplayer {
  private receive: (state: RoomState, first: boolean) => void;
  private notify: (message: string) => void;
  private leave: () => void;
  private redraw: () => void;
  code: string;
  name: string;
  state: RoomState | null;
  socket: WebSocket | null;
  onDistrict?: (message: GrowthMessage) => void;

  constructor({ receive, notify, leave, redraw }: MultiplayerOptions) {
    this.receive = receive;
    this.notify = notify;
    this.leave = leave;
    this.redraw = redraw;
    this.code = new URLSearchParams(location.hash.slice(1)).get('room') || '';
    this.name = 'Mayor';
    this.state = null;
    this.socket = null;
  }
  get leader(): boolean {
    return !this.state || this.state.leader === this.state.you;
  }
  send(op: string, params: Record<string, unknown> = {}): void {
    if (this.socket?.readyState !== WebSocket.OPEN) {
      this.notify('Connection lost. Join the room again.');
      return;
    }
    this.socket.send(JSON.stringify({ op, ...params }));
  }
  connect(start: boolean, city: City, speed: number): void {
    if (this.socket) return;
    const name = ($('playerName') as HTMLInputElement).value.trim();
    if (!name) return this.notify('Choose a display name first.');
    this.name = name;
    const code = ($('joinCode') as HTMLInputElement).value.trim();
    if (!start && !code) return this.notify('Paste a room code or use an invite link.');
    const gemini = !!($('roomGemini') as HTMLInputElement | null)?.checked;
    const url = new URL('/city-room', location.href);
    url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = (this.socket = new WebSocket(url));
    this.redraw();
    ws.onopen = () =>
      this.send(
        start ? 'create' : 'join',
        start
          ? { name, save: city.save(), speed, gemini, device: gemini ? browserProof() : undefined }
          : { name, code },
      );
    ws.onmessage = (e: MessageEvent) => {
      if (this.socket !== ws) return;
      const message: unknown = JSON.parse(String(e.data));
      if (!isRecord(message) || typeof message.op !== 'string') return;
      if (message.op === 'deviceRequired') {
        this.disconnect(false);
        const approval = $('roomApproval');
        if (approval) {
          approvalNotice(approval, message.deviceId);
          ($('roomGemini') as HTMLInputElement).checked = true;
        }
        return;
      }
      if (isDistrictMessage(message)) {
        this.onDistrict?.(message);
        return;
      }
      if (message.op === 'error') {
        this.notify(typeof message.message === 'string' ? message.message : '');
        if (!this.state) this.disconnect(false);
      } else if (isRoomState(message)) {
        const first = !this.state;
        if (!first && this.state && this.state.activity !== message.activity && message.activity)
          this.notify(message.activity);
        this.state = message;
        this.code = message.code;
        this.receive(message, first);
        this.refresh();
      }
    };
    ws.onclose = () => {
      if (ws !== this.socket) return;
      this.notify(
        this.state
          ? 'Room disconnected. Your solo city is restored.'
          : 'Could not join. Check the game server and room code.',
      );
      this.disconnect(false);
    };
  }
  disconnect(clear = true): void {
    const socket = this.socket;
    this.socket = null;
    socket?.close();
    const joined = !!this.state;
    this.state = null;
    if (clear) {
      this.code = '';
      history.replaceState(null, '', location.pathname + location.search);
    }
    if (joined) this.leave();
    this.redraw();
  }
  async copy(): Promise<void> {
    const el = $('invite') as HTMLInputElement;
    el.select();
    try {
      await navigator.clipboard.writeText(el.value);
      this.notify('Invite link copied');
    } catch {
      this.notify('Link selected. Use Copy to share it.');
    }
  }
  markup(): [string, string] {
    if (!this.state) {
      if (this.socket) return ['Connecting…', '<button class="row" id="leave">Cancel</button>'];
      return [
        'Play together',
        `
        <label for="playerName">Display name</label><input id="playerName" maxlength="20" autocomplete="off">
        <p>Share a copy of your city. Anyone with the invite can build and spend the city budget.</p>
        <label class="gemini-opt" for="roomGemini"><input type="checkbox" id="roomGemini"> Enable paid Gemini planning</label><div id="roomApproval" hidden></div>
        <button class="primary" id="host">${icon('UserPlus', 18)} Create room</button>
        <div class="divider">or join a city</div>
        <label for="joinCode">Room code</label><input id="joinCode" autocomplete="off" autocapitalize="off" spellcheck="false" maxlength="100">
        <button class="row" id="join">Join room ${icon('ChevronRight', 17)}</button>
        <p>You can also create a room just for you and an AI builder.</p>`,
      ];
    }
    return [
      'Shared city',
      `
      <label for="invite">Invite link</label><div class="inline"><input readonly id="invite">${button('copy', 'Copy', 'Copy invite link')}</div>
      <p>Room code: <b id="code"></b></p><h3>Players</h3><div id="players"></div>
      <div class="bot-card"><b id="planner"></b><p id="botInfo"></p><button class="row" id="bot"></button></div>
      <p aria-live="polite" id="activity"></p>
      <button class="row" id="keep">${icon('Save', 17)} Keep as solo city</button>
      <button class="row" id="leave">${icon('LogOut', 17)} Leave and restore solo city</button>`,
    ];
  }
  refresh(): void {
    const online = $('online')!;
    online.hidden = !this.state;
    if (this.state) online.textContent = fmt(this.state.players.length + (this.state.bot ? 1 : 0));
    const playerName = $('playerName') as HTMLInputElement | null;
    if (playerName) {
      playerName.value = this.name;
      ($('joinCode') as HTMLInputElement).value = this.code;
    }
    const inviteInput = $('invite') as HTMLInputElement | null;
    if (!inviteInput || !this.state) return;
    const s = this.state;
    const invite = new URL(location.pathname, location.origin);
    invite.hash = new URLSearchParams({ room: s.code }).toString();
    inviteInput.value = invite.href;
    $('code')!.textContent = s.code;
    const players = $('players')!;
    players.replaceChildren();
    for (const p of s.players) {
      const row = document.createElement('div');
      row.className = 'player';
      row.textContent = `${p.name}${p.id === s.you ? ' (you)' : ''}${p.id === s.leader ? ' · Host' : ''}`;
      players.append(row);
    }
    if (s.bot) {
      const row = document.createElement('div');
      row.className = 'player';
      row.textContent = 'Nova · AI builder';
      players.append(row);
    }
    $('planner')!.textContent = s.gemini ? 'Gemini planner enabled' : 'Local AI planner';
    $('botInfo')!.textContent = s.gemini
      ? 'Nova sends city statistics and build options to Gemini. Each turn can cost money. There is no default turn cap.'
      : 'Nova uses local rules. Gemini planning requires an approved host browser.';
    const botBtn = $('bot') as HTMLButtonElement;
    botBtn.disabled = !this.leader;
    botBtn.textContent = this.leader
      ? s.bot
        ? 'Remove AI builder'
        : 'Add AI builder'
      : 'Only the host can manage Nova';
    $('activity')!.textContent = s.activity || 'Waiting for the next build.';
  }
}
