import { deadlineFor, pauseLabel, turnClock } from '../shared/pilotClock.ts';
import type { PilotMode, PilotStatus, PlanStroke } from '../shared/protocol.ts';
import { $, cash, fmt } from '../ui/hud.ts';
import { approvalNotice, browserProof } from './device.ts';

export interface AwaySnapshot {
  save: string;
  speed: number;
}

export interface PilotRejectedMessage {
  op: 'pilotRejected';
  command?: string;
  error: string;
  deviceId?: unknown;
}

export interface PilotUpdateMessage extends PilotStatus {
  op: 'pilotUpdate';
  save: string;
  speed: number;
  command?: string;
  tool?: number;
  cost?: number;
}

export type PilotMoveMessage = PilotRejectedMessage | PilotUpdateMessage;

export interface AwayModeOptions {
  snapshot: () => AwaySnapshot;
  restore: (save: string, speed: number) => boolean;
  changed: (showReport: boolean) => void;
  notice: (message: string) => void;
  onMove: (msg: PilotMoveMessage) => void;
  onActivity: (status: PilotStatus | null) => void;
}

export type AwayOpenRequest =
  | {
      op: 'awayStart';
      mode: PilotMode;
      device?: string;
      token: string;
      save: string;
      speed: number;
    }
  | {
      op: 'awayResume';
      device?: string;
      token: string;
    };

interface AwayStateMessage extends PilotStatus {
  op: 'awayState';
  save: string;
  speed: number;
}

interface AwayStoppedMessage {
  op: 'awayStopped';
  save?: string;
  speed?: number;
  message?: string;
}

interface AwayErrorMessage {
  op: 'awayError';
  code?: string;
  message: string;
  save?: string;
  speed?: number;
  deviceId?: unknown;
}

interface GenericErrorMessage {
  op: 'error';
  message: string;
}

const key = 'cityscape.away.v1';
const plannerName = (mode: PilotMode | string): string =>
  mode === 'gemini' ? 'Gemini 4 Neon' : 'Local planner';

function connect(): WebSocket {
  const url = new URL('/city-room', location.href);
  url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
  return new WebSocket(url);
}

function readKey(): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isPlanStroke(value: unknown): value is PlanStroke {
  return isRecord(value) && typeof value.tool === 'number' && Array.isArray(value.indices);
}

function isPilotStatusFields(msg: Record<string, unknown>): boolean {
  return (
    (msg.mode === 'local' || msg.mode === 'gemini') &&
    typeof msg.turns === 'number' &&
    typeof msg.paused === 'string' &&
    typeof msg.geminiCalls === 'number' &&
    typeof msg.serverNow === 'number' &&
    typeof msg.canResume === 'boolean' &&
    typeof msg.planning === 'boolean'
  );
}

function isAwayStateMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & AwayStateMessage {
  return (
    msg.op === 'awayState' &&
    typeof msg.save === 'string' &&
    typeof msg.speed === 'number' &&
    isPilotStatusFields(msg)
  );
}

function isPilotUpdateMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & PilotUpdateMessage {
  return (
    msg.op === 'pilotUpdate' &&
    typeof msg.save === 'string' &&
    typeof msg.speed === 'number' &&
    isPilotStatusFields(msg)
  );
}

function isPilotRejectedMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & PilotRejectedMessage {
  return msg.op === 'pilotRejected' && typeof msg.error === 'string';
}

function isAwayStoppedMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & AwayStoppedMessage {
  return msg.op === 'awayStopped';
}

function isAwayErrorMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & AwayErrorMessage {
  return msg.op === 'awayError' && typeof msg.message === 'string';
}

function isGenericErrorMessage(
  msg: Record<string, unknown>,
): msg is Record<string, unknown> & GenericErrorMessage {
  return msg.op === 'error' && typeof msg.message === 'string';
}

// Keep the private player channel separate from public room links. The server
// serializes both players’ moves, including when this tab is hidden.
export class AwayMode {
  private snapshot: () => AwaySnapshot;
  private restore: (save: string, speed: number) => boolean;
  private changed: (showReport: boolean) => void;
  private notice: (message: string) => void;
  private onMove: (msg: PilotMoveMessage) => void;
  private onActivity: (status: PilotStatus | null) => void;
  private token: string | null;
  locked: boolean;
  status: PilotStatus | null;
  private dialog: HTMLDialogElement;
  private nextTurnAt: number | null = null;
  private nextRefresh = 0;
  private online = false;
  private ready = false;
  private ws: WebSocket | null = null;
  private timer: ReturnType<typeof setTimeout> | undefined = undefined;

  constructor({ snapshot, restore, changed, notice, onMove, onActivity }: AwayModeOptions) {
    this.snapshot = snapshot;
    this.restore = restore;
    this.changed = changed;
    this.notice = notice;
    this.onMove = onMove;
    this.onActivity = onActivity;
    this.token = readKey();
    this.locked = !!this.token;
    this.status = null;
    this.dialog = document.createElement('dialog');
    this.dialog.className = 'surface away-dialog';
    this.dialog.setAttribute('aria-labelledby', 'handoffTitle');
    this.dialog.innerHTML = `<h2 id="handoffTitle">AI Autopilot</h2><p role="status" id="handoffText"></p><button class="primary" id="retryHandoff">Reconnect</button>`;
    document.body.append(this.dialog);
    this.dialog.oncancel = (e: Event) => e.preventDefault();
    window.addEventListener('online', () => {
      if (this.locked) this.resume();
    });
    $('retryHandoff')!.onclick = () => this.resume();
    window.addEventListener('storage', (e: StorageEvent) => {
      if (e.key !== key || e.newValue === this.token) return;
      // Only the original tab can actively edit a managed city.
      if (e.newValue) {
        this.token = e.newValue;
        this.block('AI Autopilot was opened in another tab. Close it before reconnecting.', true);
      } else if (this.token) location.reload();
    });
  }
  get active(): boolean {
    return !!this.token;
  }
  get label(): string {
    return this.status?.paused ? 'Paused' : this.active ? 'On' : 'Off';
  }
  block(text: string, retry = false): void {
    this.locked = true;
    $('handoffText')!.textContent = text;
    const retryBtn = $('retryHandoff')!;
    retryBtn.hidden = !retry;
    if (!this.dialog.open) this.dialog.showModal();
    if (retry) retryBtn.focus();
  }
  unlock(): void {
    this.locked = false;
    this.dialog.close();
  }
  markup(): [string, string] {
    const state = this.status;
    const label = state ? plannerName(state.mode) : 'Gemini 4 Neon';
    return [
      'AI Autopilot',
      `<section id="awayPanel">
      <div class="away-box"><div class="line"><b>Nova · <span id="awayPlanner">${label}</span></b>
        <button role="switch" aria-label="AI Autopilot" aria-describedby="awayInfo" id="awayToggle" aria-checked="${this.active}" ${state ? '' : 'disabled'}><span>${this.label}</span><i></i></button></div>
        <div id="nextTurn" hidden>
          <div class="line"><span>Next turn in</span><b role="timer" aria-live="off" id="turnTimer"></b></div>
          <div class="track" aria-hidden="true"><i id="turnProgress"></i></div>
        </div>
        <p id="awayInfo" role="status"></p></div>
      ${
        state
          ? `<p id="awayUsage"></p>
          <form id="pilotRestart" hidden>
            <p id="resumeHint"></p><div id="restartApproval" hidden></div>
            <small class="warning" role="alert" id="resumeError"></small>
            <button type="submit" id="resumePilot" class="primary">Resume Autopilot</button>
          </form>
          <button id="expandNow" class="primary">Expand now</button><small id="expandHint"></small><button id="watchNova" class="row" hidden>Show Nova’s work on the map</button><div id="awayReport"></div>`
          : `
        <label for="awayMode">City manager</label><select id="awayMode"><option value="gemini">Gemini 4 Neon</option><option value="local">Local planner · no API calls</option></select>
        <div id="awayApproval" hidden></div>
        <p id="awayPrice"></p>`
      }
      <h3>Play alongside Nova</h3>
      <p>Nova alternates new neighborhoods with services and transit. The next turn starts about a minute after construction finishes. New lots open in 2–4 game months.</p>
      <p>You can keep building. Nova skips conflicting sites and never bulldozes buildings. Pausing time doesn’t turn Nova off.</p>
      <p>Switch tabs or close the game and Nova keeps playing on the server. A turn while you’re away runs up to four game months. Return in this browser to see the results.</p>
    </section>`,
    ];
  }
  // The simulation clock can be paused or accelerated. This clock follows
  // the server's wall-time schedule and never starts a request itself.
  accept(status: PilotStatus | null): void {
    this.status = status;
    this.nextTurnAt = deadlineFor(status, Date.now());
    this.onActivity(status);
    this.refreshClock(true);
  }
  refreshClock(force = false): void {
    const state = this.status;
    const now = Date.now();
    if (!force && (this.nextTurnAt == null || now < this.nextRefresh)) return;
    const clock =
      this.nextTurnAt == null || !state || state.nextAt == null
        ? null
        : turnClock(this.nextTurnAt, now, state.nextAt - (state.scheduledAt ?? state.serverNow));
    this.nextRefresh =
      clock && this.nextTurnAt != null
        ? now + Math.max(30, (this.nextTurnAt - now) % 1000 || 1000)
        : Infinity;
    const badge = $('novaTimer')!;
    badge.hidden = !clock;
    if (clock) badge.textContent = clock.seconds ? `Next in ${clock.text}` : clock.text;
    const nextTurn = $('nextTurn');
    if (nextTurn) {
      nextTurn.hidden = !clock;
      if (clock) {
        $('turnTimer')!.textContent = clock.text;
        $('turnProgress')!.style.width = `${Math.round(clock.progress * 100)}%`;
      }
    }
    const awayLabel = $('awayLabel');
    if (awayLabel) {
      awayLabel.textContent = clock
        ? clock.text
        : state?.stroke
          ? 'Building'
          : state?.planning
            ? 'Planning'
            : this.label;
      $('pilotSubtitle')!.textContent = state?.paused
        ? pauseLabel(state.paused)
        : clock
          ? 'Nova’s next turn'
          : 'Play alongside Nova';
    }
  }
  render(): void {
    this.refreshClock(true);
    const awayPanel = $('awayPanel');
    if (!awayPanel) return;
    if (this.status) {
      const { paused, mode, turns, limit, geminiCalls, report, stroke, planning, site, canResume } =
        this.status;
      awayPanel.classList.toggle('paused', !!paused);
      const toggleBtn = $('awayToggle') as HTMLButtonElement;
      toggleBtn.querySelector('span')!.textContent = paused ? 'Turn off' : this.label;
      toggleBtn.setAttribute('aria-label', paused ? 'Turn off Autopilot' : 'AI Autopilot');
      toggleBtn.setAttribute('aria-describedby', 'awayInfo');
      if (paused) {
        toggleBtn.removeAttribute('role');
        toggleBtn.removeAttribute('aria-checked');
      } else {
        toggleBtn.setAttribute('role', 'switch');
        toggleBtn.setAttribute('aria-checked', 'true');
      }
      const info = paused
        ? `Paused · ${paused} No turn scheduled.`
        : stroke
          ? `Building ${stroke.label} · ${stroke.index}/${stroke.total}`
          : planning
            ? 'Nova is choosing a move…'
            : this.nextTurnAt != null
              ? `Scheduled for ${new Date(this.nextTurnAt).toLocaleTimeString()}`
              : 'Waiting for the server…';
      const awayInfo = $('awayInfo')!;
      if (awayInfo.textContent !== info) awayInfo.textContent = info;
      $('pilotRestart')!.hidden = !canResume;
      const resumeHint = $('resumeHint')!;
      resumeHint.hidden = mode !== 'gemini';
      if (canResume && mode === 'gemini')
        resumeHint.textContent = limit
          ? `Resume with ${limit - geminiCalls} paid requests left. Turn off and back on to start without a turn cap.`
          : 'Resuming allows paid Gemini requests until you turn Autopilot off, even when the tab is closed.';
      const expandNow = $('expandNow') as HTMLButtonElement;
      expandNow.hidden = !!paused;
      $('expandHint')!.hidden = !!paused;
      $('awayUsage')!.textContent =
        `${turns} ${turns === 1 ? 'turn' : 'turns'}` +
        (mode === 'gemini'
          ? ` · ${geminiCalls}${limit ? ` of ${limit}` : ''} API calls${limit ? '' : ' · No turn cap'}`
          : ' · No API calls');
      expandNow.disabled = !!(paused || planning || stroke);
      expandNow.textContent = planning || stroke ? 'Nova is working…' : 'Expand now';
      $('expandHint')!.textContent =
        `Build roads, homes, jobs and utilities together.${mode === 'gemini' ? ' Uses one Gemini request.' : ''}`;
      $('watchNova')!.hidden = !(stroke || Number.isInteger(site));
      if (report?.turns) {
        const section = $('awayReport')!;
        section.innerHTML = `<h3>City progress · Recent moves</h3><div class="away-summary"><b>${report.months} months</b><span>${report.growth > 0 ? '+' : ''}${fmt(report.growth)} residents</span><span>${report.balance > 0 ? '+' : ''}${cash(report.balance)} net</span></div><ol></ol>`;
        const list = section.querySelector('ol')!;
        for (const entry of report.actions) {
          const item = document.createElement('li');
          item.textContent = entry;
          list.append(item);
        }
      }
      return;
    }
    const select = $('awayMode') as HTMLSelectElement;
    const refresh = (): void => {
      const gemini = select.value === 'gemini';
      $('awayPlanner')!.textContent = plannerName(select.value);
      if (!gemini) $('awayApproval')!.hidden = true;
      ($('awayToggle') as HTMLButtonElement).disabled = !this.online || (gemini && !this.ready);
      $('awayInfo')!.textContent = !this.online
        ? 'Checking server…'
        : gemini && !this.ready
          ? 'Gemini is not configured on this server. Set up gemini-4-neon or choose the local planner.'
          : 'Off. Nothing will run until you turn this on.';
      $('awayPrice')!.textContent = gemini
        ? 'No turn cap. Gemini can make a paid request for each plan, even with this tab closed. Turn Autopilot off to stop charges. Only city statistics and possible moves go to Gemini.'
        : 'Local rules only. This does not use Gemini or spend API credits.';
    };
    select.onchange = refresh;
    this.online = false;
    refresh();
    const ws = connect();
    const timer = setTimeout(() => ws.close(), 8000);
    ws.onopen = () => ws.send(JSON.stringify({ op: 'awayInfo' }));
    ws.onmessage = ({ data }: MessageEvent) => {
      const msg: unknown = JSON.parse(String(data));
      if (select.isConnected && isRecord(msg) && msg.op === 'awayInfo') {
        this.ready = Boolean(msg.gemini);
        this.online = true;
        refresh();
      }
      ws.close();
    };
    ws.onclose = () => {
      clearTimeout(timer);
      if (select.isConnected && !this.online)
        $('awayInfo')!.textContent = 'Server unavailable. Reopen AI Autopilot to try again.';
    };
  }
  toggle(): void {
    if (this.locked) return;
    if (this.active) {
      if (this.ws?.readyState !== WebSocket.OPEN) return this.resume();
      this.block('Turning off Autopilot…');
      this.ws.send(JSON.stringify({ op: 'awayStop' }));
      this.deadline();
      return;
    }
    if (readKey()) return this.notice('AI Autopilot is already open. Reload to reconnect.');
    const mode = ($('awayMode') as HTMLSelectElement).value as PilotMode;
    const token = Array.from(crypto.getRandomValues(new Uint8Array(32)), (v) =>
      v.toString(16).padStart(2, '0'),
    ).join('');
    try {
      localStorage.setItem(key, token);
    } catch {
      return this.notice('Enable browser storage to use Autopilot.');
    }
    this.token = token;
    this.open({
      op: 'awayStart',
      mode,
      device: mode === 'gemini' ? browserProof() : undefined,
      token,
      ...this.snapshot(),
    });
  }
  deadline(): void {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.ws?.close(), 12000);
  }
  resume(): void {
    if (!this.token || this.ws || document.hidden) return;
    if (readKey() !== this.token) {
      location.reload();
      return;
    }
    this.open({ op: 'awayResume', token: this.token });
  }
  open(request: AwayOpenRequest): void {
    const starting = request.op === 'awayStart';
    this.block(starting ? 'Saving your city for Autopilot…' : 'Recovering your city…');
    const ws = (this.ws = connect());
    this.deadline();
    ws.onopen = () => {
      ws.send(JSON.stringify(request));
      delete request.device;
    };
    ws.onmessage = ({ data }: MessageEvent) => {
      if (this.ws !== ws) return;
      const msg: unknown = JSON.parse(String(data));
      if (!isRecord(msg) || typeof msg.op !== 'string') return;
      if (msg.op === 'pilotPlanning' || msg.op === 'pilotStroke') {
        if (!this.status) return;
        this.status.planning = true;
        this.status.stroke = isPlanStroke(msg.stroke)
          ? msg.stroke
          : msg.stroke === null
            ? null
            : undefined;
        this.accept(this.status);
        this.render();
        return;
      }
      if (isPilotRejectedMessage(msg)) {
        if (msg.command === 'continue') {
          clearTimeout(this.timer);
          this.unlock();
          const resumeError = $('resumeError');
          if (resumeError) {
            resumeError.textContent = msg.error;
            const restartApproval = $('restartApproval');
            if (msg.deviceId !== undefined && restartApproval)
              approvalNotice(restartApproval, msg.deviceId);
            $('resumePilot')!.focus();
          } else this.notice(msg.error);
          return;
        }
        this.render();
        this.onMove(msg);
        return;
      }
      if (isPilotUpdateMessage(msg)) {
        this.accept(msg);
        this.onMove(msg);
        this.render();
        return;
      }
      clearTimeout(this.timer);
      if (isAwayStateMessage(msg)) {
        const { save, speed, ...status } = msg;
        this.accept(status);
        this.unlock();
        const changed = !starting && this.restore(save, speed);
        this.changed((changed && !!status.report?.turns) || !!status.paused);
        if (document.hidden) this.release();
      } else if (
        isAwayStoppedMessage(msg) ||
        (isAwayErrorMessage(msg) && (msg.code === 'missing' || (starting && !this.status)))
      ) {
        this.ws = null;
        ws.close();
        this.token = null;
        this.accept(null);
        if (typeof msg.save === 'string' && typeof msg.speed === 'number')
          this.restore(msg.save, msg.speed);
        localStorage.removeItem(key);
        this.unlock();
        if (!starting || msg.op === 'awayStopped') this.changed(false);
        const message = msg.message || 'AI Autopilot is off. Your city is saved here.';
        const awayInfo = $('awayInfo');
        if (awayInfo) awayInfo.textContent = message;
        if (starting && msg.op === 'awayError' && msg.code === 'access') {
          const awayApproval = $('awayApproval');
          if (awayApproval) approvalNotice(awayApproval, msg.deviceId);
          $('awayToggle')?.focus();
        }
        this.notice(message);
      } else if (isAwayErrorMessage(msg) || isGenericErrorMessage(msg)) {
        this.ws = null;
        ws.close();
        this.block(msg.message, true);
      }
    };
    ws.onclose = () => {
      if (this.ws !== ws) return;
      this.ws = null;
      clearTimeout(this.timer);
      if (!document.hidden) {
        const retryActiveSession = !this.locked && !!this.status;
        this.block('Connection lost. Reconnect before editing to keep your progress.', true);
        if (retryActiveSession) this.resume();
      }
    };
  }
  continueAfterRestart(): void {
    if (!this.status?.canResume || this.locked || this.ws?.readyState !== WebSocket.OPEN) return;
    this.block('Resuming Autopilot…');
    this.deadline();
    this.ws.send(
      JSON.stringify({
        op: 'awayContinue',
        device: this.status.mode === 'gemini' ? browserProof() : undefined,
      }),
    );
  }
  expand(): void {
    if (
      this.locked ||
      this.status?.planning ||
      this.status?.paused ||
      this.ws?.readyState !== WebSocket.OPEN
    )
      return;
    ($('expandNow') as HTMLButtonElement).disabled = true;
    this.ws.send(JSON.stringify({ op: 'awayExpand' }));
  }
  edit(command: string, params: Record<string, unknown> = {}): boolean {
    if (this.ws?.readyState !== WebSocket.OPEN || this.locked) return false;
    this.ws.send(JSON.stringify({ op: 'pilotEdit', command, ...params }));
    return true;
  }
  release(): void {
    if (!this.token || !this.ws || this.locked) return;
    const ws = this.ws;
    this.ws = null;
    this.locked = true;
    if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ op: 'awayRelease' }));
    ws.close();
  }
}
