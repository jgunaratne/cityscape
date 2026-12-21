import { browserProof, approvalNotice } from '../session/device.ts';
import { $, icon, cash, fmt } from './hud.ts';
import { TOOLS } from '../shared/sim.ts';
import type { City } from '../shared/sim.ts';
import { growthNeeds } from '../shared/capacity.ts';
import type { DistrictPlan, PlanSource } from '../shared/protocol.ts';

export interface GrowthMessage {
  error?: string;
  deviceId?: unknown;
  built?: boolean;
  plan?: DistrictPlan;
}

export interface GrowthRoom {
  readonly leader: boolean;
  readonly state: { readonly gemini: boolean } | null;
  onDistrict?: ((message: GrowthMessage) => void) | null;
  send(op: string, params?: Record<string, unknown>): void;
}

export interface GrowthView {
  readonly city: City;
  showDistrict(plan: DistrictPlan | null): void;
}

export interface GrowthPilot {
  readonly active: boolean;
  edit(command: string, params?: Record<string, unknown>): boolean;
}

interface DistrictSocketPayload extends GrowthMessage {
  op?: string;
  message?: string;
}

const sourceLabels: Record<PlanSource, string> = {
  gemini: 'Gemini',
  local: 'Local planner',
  fallback: 'Local fallback',
  template: 'District blueprint',
};

// The preview has no authority over a shared city: only the host may return
// the server-issued plan ID. The server keeps the actual construction list.
export class Growth {
  room: GrowthRoom;
  view: GrowthView;
  done: (plan: DistrictPlan) => void;
  blocks: number;
  priority: string;
  pending = false;
  timer: ReturnType<typeof setTimeout> | undefined;
  soloSocket: WebSocket | null = null;
  plan: DistrictPlan | null = null;

  constructor(room: GrowthRoom, view: GrowthView, done: (plan: DistrictPlan) => void) {
    this.room = room;
    this.view = view;
    this.done = done;
    this.blocks = 2;
    this.priority = 'balanced';
    this.room.onDistrict = (message) => this.receive(message);
  }
  markup(): [string, string] {
    if (!this.room.leader)
      return ['Grow city', '<p>Only the host can approve a new district in this room.</p>'];
    const gated = this.room.state?.gemini;
    const needs = growthNeeds(this.view.city);
    const resolve = needs
      ? `<div class="repair"><h3>Resolve growth</h3><p>${needs.reason}</p>
      ${!this.room.state || gated ? `<button class="primary" id="resolveGrowth" aria-describedby="repairCost">${icon('Sparkles', 18)} Ask Gemini to resolve</button><small id="repairCost">One paid request. Review the site and price before building.</small>` : ''}
      <button id="localFix" class="row">Preview a local fix ${icon('ChevronRight', 16)}</button></div>`
      : '';
    const details = this.room.state
      ? `<p>${gated ? 'Gemini can choose a plan. One preview uses at most one paid API request.' : 'This room uses the local planner.'}</p>`
      : `<label class="gemini-opt" for="useGemini"><input type="checkbox" id="useGemini"> Use Gemini · one paid request</label><div id="growthApproval" hidden></div>`;
    return [
      'Grow city',
      `<section id="growth">
      ${this.room.state ? '' : `<button class="row away-link" data-open="away">${icon('Sparkles', 18)}<span>AI Autopilot<small id="pilotSubtitle">Play alongside Nova</small></span><b id="awayLabel" aria-live="off"></b></button>`}
      ${resolve}
      <p>Nova can add a connected neighborhood without replacing existing buildings.</p>
      <label for="blocks">District size</label>
      <select id="blocks">${[1, 2, 4].map((n) => `<option value="${n}" ${this.blocks === n ? 'selected' : ''}>${n} block${n === 1 ? '' : 's'} · ${n * 16} lots</option>`).join('')}</select>
      <label for="priority">Priority</label><select id="priority">${[
        ['balanced', 'Balanced growth'],
        ['homes', 'More homes'],
        ['jobs', 'More jobs'],
      ]
        .map(
          ([v, name]) =>
            `<option value="${v}" ${this.priority === v ? 'selected' : ''}>${name}</option>`,
        )
        .join('')}</select>
      ${details}
      <button id="planDistrict" class="primary">${icon('Sparkles', 18)} Preview district</button>
      <small id="growthInfo" role="status">Preview first. No city funds are spent until you build.</small></section>`,
    ];
  }
  reset(): void {
    clearTimeout(this.timer);
    this.pending = false;
    this.soloSocket?.close();
    this.soloSocket = null;
    this.plan = null;
    this.view.showDistrict(null);
  }
  preview(city: City, template?: string | null, fix?: string): void {
    if (this.pending) return;
    this.blocks = Number(($('blocks') as HTMLSelectElement).value);
    this.priority = ($('priority') as HTMLSelectElement).value;
    const gemini = fix
      ? fix === 'gemini'
      : !this.room.state && !template && ($('useGemini') as HTMLInputElement).checked;
    const params = {
      blocks: this.blocks,
      priority: this.priority,
      template,
      recovery: !!fix,
      gemini,
    };
    this.pending = true;
    for (const id of ['planDistrict', 'localFix', 'resolveGrowth']) {
      const btn = $(id) as HTMLButtonElement | null;
      if (btn) btn.disabled = true;
    }
    const approval = $('growthApproval');
    if (approval) approval.hidden = true;
    const info = $('growthInfo')!;
    info.textContent = fix
      ? gemini
        ? 'Asking Gemini to choose a safe site…'
        : 'Checking utility needs and clear sites…'
      : 'Checking connections, costs and demand…';
    if (fix) info.scrollIntoView({ block: 'nearest' });
    this.timer = setTimeout(
      () => this.receive({ error: 'Preview timed out. Please try again.' }),
      fix ? 36000 : 16000,
    );
    if (this.room.state) {
      this.room.send('district', params);
      return;
    }
    const url = new URL('/city-room', location.href);
    url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const socket = (this.soloSocket = new WebSocket(url));
    socket.onopen = () =>
      socket.send(
        JSON.stringify({
          op: 'district',
          ...params,
          device: gemini ? browserProof() : undefined,
          save: city.save(),
        }),
      );
    socket.onmessage = ({ data }: MessageEvent<string>) => {
      if (this.soloSocket !== socket) return;
      const msg = JSON.parse(data) as DistrictSocketPayload;
      this.receive(
        msg.op === 'district' ? msg : { error: msg.message || 'Could not plan this district.' },
      );
    };
    socket.onclose = () => {
      if (this.soloSocket === socket)
        this.receive({ error: 'Could not reach the planning server.' });
    };
  }
  receive(message: GrowthMessage): void {
    const growthEl = $('growth');
    if (!this.pending || !growthEl) return;
    this.pending = false;
    clearTimeout(this.timer);
    this.soloSocket?.close();
    this.soloSocket = null;
    if (message.error) {
      const approval = $('growthApproval');
      if (message.deviceId !== undefined && approval) approvalNotice(approval, message.deviceId);
      const info = $('growthInfo')!;
      info.textContent = message.error;
      for (const id of ['planDistrict', 'localFix', 'resolveGrowth']) {
        const btn = $(id) as HTMLButtonElement | null;
        if (btn) btn.disabled = false;
      }
      info.scrollIntoView({ block: 'nearest' });
      return;
    }
    if (message.built) {
      if (this.plan) this.done(this.plan);
      return;
    }
    if (!message.plan) return;
    this.plan = message.plan;
    const { name, blocks, reason, source, actions, residents, jobs, cost } = this.plan;
    this.view.showDistrict(this.plan);
    const label = source ? sourceLabels[source] : '';
    const summary = actions
      .map(({ tool, indices }) => `${fmt(indices.length)} ${TOOLS[tool].name.toLowerCase()}`)
      .join(' · ');
    const { recovery, addedPower, addedWater } = this.plan;
    if (recovery) {
      growthEl.innerHTML = `<small class="source">${label} · Growth recovery</small>
        <h3 id="districtName"></h3><p id="reason"></p>
        ${addedPower || addedWater ? `<small>Added capacity · residents served</small><div class="estimates"><span>Power<b>+${fmt(addedPower ?? 0)}</b></span><span>Water<b>+${fmt(addedWater ?? 0)}</b></span></div>` : ''}
        <p>${summary}</p><button id="buildDistrict" class="primary">Build fix · ${cash(cost)}</button>
        <button id="reviseDistrict" class="row">Back without building ${icon('Undo2', 16)}</button><small id="growthInfo" role="status"></small>`;
    } else
      growthEl.innerHTML = `<small class="source">${label} · ${blocks} ${blocks === 1 ? 'block' : 'blocks'}</small>
      <h3 id="districtName"></h3><p id="reason"></p>
      <small>Estimated after construction · 2–4 game months</small>
      <div class="estimates"><span>Residents<b>+${fmt(residents ?? 0)}</b></span><span>Jobs<b>+${fmt(jobs ?? 0)}</b></span></div>
      <p>${summary}</p><button id="buildDistrict" class="primary">Zone district · ${cash(cost)}</button>
      <button id="reviseDistrict" class="row">Change plan ${icon('Undo2', 16)}</button><small id="growthInfo" role="status"></small>`;
    const nameEl = $('districtName')!;
    nameEl.textContent = name;
    $('reason')!.textContent = reason ?? '';
    $('panel')!.scrollTop = 0;
    nameEl.tabIndex = -1;
    nameEl.focus();
  }
  approve(city: City, pilot?: GrowthPilot | null): void {
    if (!this.plan || this.pending) return;
    ($('buildDistrict') as HTMLButtonElement).disabled = true;
    this.pending = true;
    if (this.room.state) {
      this.room.send('approveDistrict', { id: this.plan.id });
    } else if (pilot?.active) {
      if (!pilot.edit('district', { plan: this.plan }))
        this.receive({ error: 'Reconnect before building.' });
    } else {
      const result = city.buildDistrict(this.plan);
      this.receive(result.error ? result : { built: true });
    }
  }
}
