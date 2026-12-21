import { browserProof, approvalNotice } from './device.js';
import { deadlineFor, pauseLabel, turnClock } from '../shared/pilotClock.js';
import { $, cash, fmt } from '../ui/hud.js';

const key = 'cityscape.away.v1';
const plannerName = (mode) => (mode === 'gemini' ? 'Gemini 4 Neon' : 'Local planner');
function connect() {
  const url = new URL('/city-room', location.href);
  url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
  return new WebSocket(url);
}
function readKey() {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

// Keep the private player channel separate from public room links. The server
// serializes both players’ moves, including when this tab is hidden.
export class AwayMode {
  constructor({ snapshot, restore, changed, notice, onMove, onActivity }) {
    Object.assign(this, { snapshot, restore, changed, notice, onMove, onActivity });
    this.token = readKey();
    this.locked = !!this.token;
    this.status = null;
    this.dialog = document.createElement('dialog');
    this.dialog.className = 'surface away-dialog';
    this.dialog.setAttribute('aria-labelledby', 'handoffTitle');
    this.dialog.innerHTML = `<h2 id="handoffTitle">AI Autopilot</h2><p role="status" id="handoffText"></p><button class="primary" id="retryHandoff">Reconnect</button>`;
    document.body.append(this.dialog);
    this.dialog.oncancel = (e) => e.preventDefault();
    window.addEventListener('online', () => {
      if (this.locked) this.resume();
    });
    $('retryHandoff').onclick = () => this.resume();
    window.addEventListener('storage', (e) => {
      if (e.key !== key || e.newValue === this.token) return;
      // Only the original tab can actively edit a managed city.
      if (e.newValue) {
        this.token = e.newValue;
        this.block('AI Autopilot was opened in another tab. Close it before reconnecting.', true);
      } else if (this.token) location.reload();
    });
  }
  get active() {
    return !!this.token;
  }
  get label() {
    return this.status?.paused ? 'Paused' : this.active ? 'On' : 'Off';
  }
  block(text, retry = false) {
    this.locked = true;
    $('handoffText').textContent = text;
    $('retryHandoff').hidden = !retry;
    if (!this.dialog.open) this.dialog.showModal();
    if (retry) $('retryHandoff').focus();
  }
  unlock() {
    this.locked = false;
    this.dialog.close();
  }
  markup() {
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
  accept(status) {
    this.status = status;
    this.nextTurnAt = deadlineFor(status, Date.now());
    this.onActivity(status);
    this.refreshClock(true);
  }
  refreshClock(force = false) {
    const state = this.status;
    const now = Date.now();
    if (!force && (this.nextTurnAt == null || now < this.nextRefresh)) return;
    const clock =
      this.nextTurnAt == null
        ? null
        : turnClock(this.nextTurnAt, now, state.nextAt - (state.scheduledAt ?? state.serverNow));
    this.nextRefresh = clock
      ? now + Math.max(30, (this.nextTurnAt - now) % 1000 || 1000)
      : Infinity;
    const badge = $('novaTimer');
    badge.hidden = !clock;
    if (clock) badge.textContent = clock.seconds ? `Next in ${clock.text}` : clock.text;
    if ($('nextTurn')) {
      $('nextTurn').hidden = !clock;
      if (clock) {
        $('turnTimer').textContent = clock.text;
        $('turnProgress').style.width = `${Math.round(clock.progress * 100)}%`;
      }
    }
    if ($('awayLabel')) {
      $('awayLabel').textContent = clock
        ? clock.text
        : state?.stroke
          ? 'Building'
          : state?.planning
            ? 'Planning'
            : this.label;
      $('pilotSubtitle').textContent = state?.paused
        ? pauseLabel(state.paused)
        : clock
          ? 'Nova’s next turn'
          : 'Play alongside Nova';
    }
  }
  render() {
    this.refreshClock(true);
    if (!$('awayPanel')) return;
    if (this.status) {
      const { paused, mode, turns, limit, geminiCalls, report, stroke, planning, site, canResume } =
        this.status;
      $('awayPanel').classList.toggle('paused', !!paused);
      $('awayToggle').querySelector('span').textContent = paused ? 'Turn off' : this.label;
      $('awayToggle').setAttribute('aria-label', paused ? 'Turn off Autopilot' : 'AI Autopilot');
      $('awayToggle').setAttribute('aria-describedby', 'awayInfo');
      if (paused) {
        $('awayToggle').removeAttribute('role');
        $('awayToggle').removeAttribute('aria-checked');
      } else {
        $('awayToggle').setAttribute('role', 'switch');
        $('awayToggle').setAttribute('aria-checked', 'true');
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
      if ($('awayInfo').textContent !== info) $('awayInfo').textContent = info;
      $('pilotRestart').hidden = !canResume;
      $('resumeHint').hidden = mode !== 'gemini';
      if (canResume && mode === 'gemini')
        $('resumeHint').textContent = limit
          ? `Resume with ${limit - geminiCalls} paid requests left. Turn off and back on to start without a turn cap.`
          : 'Resuming allows paid Gemini requests until you turn Autopilot off, even when the tab is closed.';
      $('expandNow').hidden = !!paused;
      $('expandHint').hidden = !!paused;
      $('awayUsage').textContent =
        `${turns} ${turns === 1 ? 'turn' : 'turns'}` +
        (mode === 'gemini'
          ? ` · ${geminiCalls}${limit ? ` of ${limit}` : ''} API calls${limit ? '' : ' · No turn cap'}`
          : ' · No API calls');
      $('expandNow').disabled = !!(paused || planning || stroke);
      $('expandNow').textContent = planning || stroke ? 'Nova is working…' : 'Expand now';
      $('expandHint').textContent =
        `Build roads, homes, jobs and utilities together.${mode === 'gemini' ? ' Uses one Gemini request.' : ''}`;
      $('watchNova').hidden = !(stroke || Number.isInteger(site));
      if (report?.turns) {
        const section = $('awayReport');
        section.innerHTML = `<h3>City progress · Recent moves</h3><div class="away-summary"><b>${report.months} months</b><span>${report.growth > 0 ? '+' : ''}${fmt(report.growth)} residents</span><span>${report.balance > 0 ? '+' : ''}${cash(report.balance)} net</span></div><ol></ol>`;
        for (const entry of report.actions) {
          const item = document.createElement('li');
          item.textContent = entry;
          section.querySelector('ol').append(item);
        }
      }
      return;
    }
    const select = $('awayMode');
    const refresh = () => {
      const gemini = select.value === 'gemini';
      $('awayPlanner').textContent = plannerName(select.value);
      if (!gemini) $('awayApproval').hidden = true;
      $('awayToggle').disabled = !this.online || (gemini && !this.ready);
      $('awayInfo').textContent = !this.online
        ? 'Checking server…'
        : gemini && !this.ready
          ? 'Gemini is not configured on this server. Set up gemini-4-neon or choose the local planner.'
          : 'Off. Nothing will run until you turn this on.';
      $('awayPrice').textContent = gemini
        ? 'No turn cap. Gemini can make a paid request for each plan, even with this tab closed. Turn Autopilot off to stop charges. Only city statistics and possible moves go to Gemini.'
        : 'Local rules only. This does not use Gemini or spend API credits.';
    };
    select.onchange = refresh;
    this.online = false;
    refresh();
    const ws = connect();
    const timer = setTimeout(() => ws.close(), 8000);
    ws.onopen = () => ws.send(JSON.stringify({ op: 'awayInfo' }));
    ws.onmessage = ({ data }) => {
      const msg = JSON.parse(data);
      if (select.isConnected && msg.op === 'awayInfo') {
        this.ready = msg.gemini;
        this.online = true;
        refresh();
      }
      ws.close();
    };
    ws.onclose = () => {
      clearTimeout(timer);
      if (select.isConnected && !this.online)
        $('awayInfo').textContent = 'Server unavailable. Reopen AI Autopilot to try again.';
    };
  }
  toggle() {
    if (this.locked) return;
    if (this.active) {
      if (this.ws?.readyState !== WebSocket.OPEN) return this.resume();
      this.block('Turning off Autopilot…');
      this.ws.send(JSON.stringify({ op: 'awayStop' }));
      this.deadline();
      return;
    }
    if (readKey()) return this.notice('AI Autopilot is already open. Reload to reconnect.');
    const mode = $('awayMode').value;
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
  deadline() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.ws?.close(), 12000);
  }
  resume() {
    if (!this.token || this.ws || document.hidden) return;
    if (readKey() !== this.token) {
      location.reload();
      return;
    }
    this.open({ op: 'awayResume', token: this.token });
  }
  open(request) {
    const starting = request.op === 'awayStart';
    this.block(starting ? 'Saving your city for Autopilot…' : 'Recovering your city…');
    const ws = (this.ws = connect());
    this.deadline();
    ws.onopen = () => {
      ws.send(JSON.stringify(request));
      delete request.device;
    };
    ws.onmessage = ({ data }) => {
      if (this.ws !== ws) return;
      const msg = JSON.parse(data);
      if (msg.op === 'pilotPlanning' || msg.op === 'pilotStroke') {
        if (!this.status) return;
        this.status.planning = true;
        this.status.stroke = msg.stroke;
        this.accept(this.status);
        this.render();
        return;
      }
      if (msg.op === 'pilotRejected') {
        if (msg.command === 'continue') {
          clearTimeout(this.timer);
          this.unlock();
          if ($('resumeError')) {
            $('resumeError').textContent = msg.error;
            if (msg.deviceId !== undefined) approvalNotice($('restartApproval'), msg.deviceId);
            $('resumePilot').focus();
          } else this.notice(msg.error);
          return;
        }
        this.render();
        this.onMove(msg);
        return;
      }
      if (msg.op === 'pilotUpdate') {
        this.accept(msg);
        this.onMove(msg);
        this.render();
        return;
      }
      clearTimeout(this.timer);
      if (msg.op === 'awayState') {
        const { save, speed, ...status } = msg;
        this.accept(status);
        this.unlock();
        const changed = !starting && this.restore(save, speed);
        this.changed((changed && !!status.report?.turns) || !!status.paused);
        if (document.hidden) this.release();
      } else if (
        msg.op === 'awayStopped' ||
        (msg.op === 'awayError' && (msg.code === 'missing' || (starting && !this.status)))
      ) {
        this.ws = null;
        ws.close();
        this.token = null;
        this.accept(null);
        if (msg.save) this.restore(msg.save, msg.speed);
        localStorage.removeItem(key);
        this.unlock();
        if (!starting || msg.op === 'awayStopped') this.changed(false);
        const message = msg.message || 'AI Autopilot is off. Your city is saved here.';
        if ($('awayInfo')) $('awayInfo').textContent = message;
        if (starting && msg.op === 'awayError' && msg.code === 'access') {
          if ($('awayApproval')) approvalNotice($('awayApproval'), msg.deviceId);
          $('awayToggle')?.focus();
        }
        this.notice(message);
      } else if (msg.op === 'awayError' || msg.op === 'error') {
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
  continueAfterRestart() {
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
  expand() {
    if (
      this.locked ||
      this.status?.planning ||
      this.status?.paused ||
      this.ws?.readyState !== WebSocket.OPEN
    )
      return;
    $('expandNow').disabled = true;
    this.ws.send(JSON.stringify({ op: 'awayExpand' }));
  }
  edit(command, params = {}) {
    if (this.ws?.readyState !== WebSocket.OPEN || this.locked) return false;
    this.ws.send(JSON.stringify({ op: 'pilotEdit', command, ...params }));
    return true;
  }
  release() {
    if (!this.token || !this.ws || this.locked) return;
    const ws = this.ws;
    this.ws = null;
    this.locked = true;
    if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ op: 'awayRelease' }));
    ws.close();
  }
}
