import { loadAtlas, regionalPanel, paintThumbnails } from './ui/atlas.ts';
import { geographies } from './shared/geography.ts';
import { centerPlan, applyCenterPlan } from './shared/centerPlan.ts';
import type { CenterPlan } from './shared/centerPlan.ts';
import { showFunding, showTrends } from './ui/reports.ts';
import { AwayMode } from './session/away.ts';
import { pauseLabel } from './shared/pilotClock.ts';
import { GameSession } from './session/session.ts';
import { Effects } from './audio/effects.ts';
import { milestonesPassed } from './shared/catalog.ts';
import {
  keepSave,
  readSaves,
  readBackup,
  makeBackup,
  backupName,
  restoreSave,
} from './session/saves.ts';
import type { EarlierSave } from './session/saves.ts';
import { Tour, steps } from './ui/tour.ts';
import type { TourAction, TourGame } from './ui/tour.ts';
import { densities, zoneGroup } from './shared/zoning.ts';
import { sizesFor, siteCost, siteSize, siteDescription, wholeSite } from './shared/sites.ts';
import './ui/style.css';
import './ui/bridgePicker.css';
import './ui/panels.css';
import { bridgeButton, bridgePanel } from './ui/bridgePicker.ts';
import { BRIDGE_STYLES, isBridgeTool } from './shared/bridgeStyles.ts';
import { towerSite, towerParcels } from './render/buildings/towerParcels.ts';
import { score, Soundtrack } from './audio/music.ts';
import { Growth } from './ui/growth.ts';
import { Multiplayer } from './session/network.ts';
import { City, TOOLS, TILE, isZone, isRoadType } from './shared/sim.ts';
import type { Regions } from './shared/regions.ts';
import type { LinkMode } from './shared/intercity.ts';
import { N, clamp } from './shared/world.ts';
import { View, zoneColors } from './render/view.ts';
import type { DetailLevel, ViewMode } from './render/view.ts';
import type { LightMode } from './render/sky.ts';
import type { Underground } from './render/underground.ts';
import { curvedFootprint } from './render/transport/curves.ts';
import { drawMini, footprint } from './ui/map.ts';
import type { MiniMapClick } from './ui/map.ts';
import {
  hud,
  icon,
  $,
  fmt,
  cash,
  groups,
  rank,
  button,
  panelMarkup,
  accounts,
  supply,
  toolOption,
  legend,
  savesPanel,
  restorePanel,
  monthsOfMoneyLeft,
} from './ui/hud.ts';
import type { IconName } from './ui/hud.ts';

interface Prefs {
  detail?: DetailLevel;
  reduced?: boolean;
  doBlur?: boolean;
  shortcuts?: boolean;
  musicVolume?: number;
  lighting?: LightMode;
  effectsVolume?: number;
  harbor?: boolean;
}

interface DragState {
  kind: 'orbit' | 'pan' | 'build';
  x: number;
  y: number;
  x0: number;
  y0: number;
  moved: boolean;
  wasOpen: boolean;
  start: number;
}

interface PinchState {
  x: number;
  y: number;
  d: number;
}

const byId = <T extends HTMLElement = HTMLElement>(id: string): T => $(id) as T;

const SAVE = 'cityscape.city.v1',
  PREFS = 'cityscape.prefs.v1';
let saved = false,
  loadedCity: City | undefined,
  prefs: Prefs = {};
try {
  const data = localStorage.getItem(SAVE);
  if (data) {
    loadedCity = City.load(data);
    saved = true;
  }
  const rawPrefs = localStorage.getItem(PREFS);
  prefs = (rawPrefs ? (JSON.parse(rawPrefs) as Prefs | null) : null) || {};
} catch {
  /* A blocked storage API should not prevent play. */
}
let city: City = loadedCity ?? new City();
const canvas = byId<HTMLCanvasElement>('city');
function initView(): View {
  if (!canvas.getContext('webgl2', { powerPreference: 'high-performance' })) {
    byId('hud').innerHTML =
      '<output>Zoneborough can’t start. Turn on hardware acceleration, or try another browser.</output>';
    throw new Error('WebGL 2 is unavailable');
  }
  return new View(canvas, city);
}
const view = initView();
const effects = new Effects(prefs);
const enableEffects = (): void => {
  effects.enable();
  effects.update(view);
};
canvas.addEventListener('pointerdown', enableEffects);
window.addEventListener('keydown', (e: KeyboardEvent) => {
  if (e.key === 'Enter' && e.target === canvas) enableEffects();
});
if (prefs.detail && ['low', 'auto', 'high'].includes(prefs.detail)) view.detail = prefs.detail;
if (typeof prefs.reduced === 'boolean') view.reduced = prefs.reduced;
if (typeof prefs.doBlur === 'boolean') view.doBlur = prefs.doBlur;
view.shortcuts = prefs.shortcuts !== false;
view.resize();
hud();
// Mount the overlay canvas immediately so toggling is synchronous, while
// deferring the 2D cutaway renderer chunk until the player opens subway view.
const underground = (() => {
  const el = document.createElement('canvas');
  el.id = 'underground';
  el.setAttribute('aria-hidden', 'true');
  el.hidden = true;
  Object.assign(el.style, {
    position: 'fixed',
    inset: '0',
    width: '100vw',
    height: '100dvh',
    pointerEvents: 'none',
    zIndex: '0',
    display: 'none',
  });
  const hudEl = byId('hud');
  hudEl.parentNode!.insertBefore(el, hudEl);
  let impl: Underground | null = null,
    loading: Promise<void> | null = null;
  return {
    visible: false,
    show(enable: boolean): void {
      this.visible = Boolean(enable);
      el.hidden = !this.visible;
      el.style.display = this.visible ? 'block' : 'none';
      if (impl) impl.show(this.visible);
      else if (this.visible && !loading) {
        loading = import('./render/underground.ts').then(({ Underground }) => {
          impl = new Underground(el);
          impl.show(this.visible);
          view.needsFrame = true;
        });
      }
    },
    draw(...args: Parameters<Underground['draw']>): void {
      if (impl) impl.draw(...args);
    },
  };
})();
let aboveGround: { mode: ViewMode; yaw: number; pitch: number } | null = null;
function cutaway(enable: boolean): void {
  if (enable === underground.visible) return;
  if (enable) {
    aboveGround = { mode: view.mode, yaw: view.yaw, pitch: view.pitch };
    view.setMode('2D');
  } else if (aboveGround) {
    view.setMode(aboveGround.mode);
    view.pitch = aboveGround.pitch;
    view.yaw = aboveGround.yaw;
    aboveGround = null;
  }
  view.cutaway = enable;
  underground.show(enable);
  byId('metroKey').hidden = !enable;
  hidePreview();
  view.needsFrame = true;
  update();
}
const music = new Soundtrack(prefs.musicVolume, renderMusic, (message) => notify(message));
function soundButton(id: string, glyph: IconName, title: string): void {
  const btn = byId(id);
  btn.innerHTML = icon(glyph);
  btn.title = title;
  btn.setAttribute('aria-label', title);
}
function renderMusic(): void {
  const { title } = score[music.index];
  const playing = music.enabled;
  const label = playing ? 'Pause music' : 'Play music';
  soundButton('music', playing ? 'AudioLines' : 'Music2', `${label} (M): ${title}`);
  const musicBtn = byId('music');
  musicBtn.classList.toggle('playing', playing);
  musicBtn.dataset.state = !playing
    ? 'paused'
    : music.active?.index === music.index
      ? 'playing'
      : 'loading';
  if (!$('scorePlay')) return;
  soundButton('scorePlay', playing ? 'Pause' : 'Play', label);
  soundButton(
    'scoreMute',
    music.muted ? 'VolumeX' : 'Volume2',
    music.muted ? 'Unmute music' : 'Mute music',
  );
  byId('trackName').textContent = title;
  const amount = Math.round(music.volume * 100);
  byId<HTMLInputElement>('musicVolume').value = String(amount);
  byId('musicPercent').textContent = music.muted ? 'Off' : amount + '%';
}
renderMusic();
// Start the soundtrack automatically on load; if the browser blocks unmuted
// autoplay before interaction, start quietly on the first pointer/key gesture.
void music.autoplay().then((started) => {
  if (started || music.enabled || music.userToggled) return;
  const startOnGesture = (e: Event): void => {
    window.removeEventListener('pointerdown', startOnGesture);
    window.removeEventListener('keydown', startOnGesture);
    if (e.target instanceof Element && e.target.closest('#music, #scorePlay')) return;
    if (!music.enabled && !music.userToggled) void music.toggle();
  };
  window.addEventListener('pointerdown', startOnGesture, { passive: true });
  window.addEventListener('keydown', startOnGesture);
});
function lighting(mode: string): void {
  view.setLighting(mode);
  music.followLight(view.lighting);
  const [glyph, desc, next] = (
    {
      day: ['Sun', 'Day', 'sunset'],
      sunset: ['Sunset', 'Sunset', 'night'],
      night: ['MoonStar', 'Night', 'day'],
    } as const
  )[view.lighting];
  byId('lightIcon').innerHTML = icon(glyph, 21);
  const lightCycle = byId('lightCycle');
  lightCycle.dataset.light = view.lighting;
  lightCycle.title = `${desc}. Switch to ${next} (L)`;
  lightCycle.setAttribute('aria-label', lightCycle.title);
  lightCycle.setAttribute('aria-describedby', 'date');
  const lightingEl = $('lighting') as HTMLSelectElement | null;
  if (lightingEl) lightingEl.value = view.lighting;
}
lighting(prefs.lighting || 'day');
let tool: number | null = null,
  panel = '',
  inspected = -1,
  keyboardTile = -1,
  speed = 1,
  priorSpeed = 1,
  progress = 0;
let noteTimer: ReturnType<typeof setTimeout> | undefined,
  miniClick: MiniMapClick | undefined,
  mapKey = '',
  dirty = false,
  previousButton: Element | null = null;
let drag: DragState | null = null,
  pinch: PinchState | null = null,
  hover = -1;
const pointers = new Map<number, { x: number; y: number }>(),
  held = new Set<string>();
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const each = <T extends Element = HTMLElement>(selector: string, fn: (el: T) => void): void =>
  document.querySelectorAll<T>(selector).forEach(fn);
const press = (node: Element, v: boolean): void => node.setAttribute('aria-pressed', String(v));
/** Announce rewards and unlocks when the peak population rises. */
function celebrate(before: number, after: number): void {
  const reached = milestonesPassed(before, after).at(-1);
  const opened = TOOLS.filter((t) => before < t.unlock && t.unlock <= after).at(-1);
  if (reached)
    notify(
      `${fmt(reached.pop)} residents! You earned ${cash(reached.grant)} and the ${TOOLS[reached.unlocks].name.toLowerCase()}.`,
    );
  else if (opened) notify(`You unlocked the ${opened.name.toLowerCase()}!`);
  if (opened) renderBrush();
}
function notify(message: string): void {
  clearTimeout(noteTimer);
  const noteEl = byId('note');
  noteEl.textContent = message;
  noteEl.hidden = false;
  noteTimer = setTimeout(() => (byId('note').hidden = true), 3100);
}
let solo: { city: City; speed: number; progress: number } | null = null,
  atlas: Regions | null = null,
  selectedSlot: string | null = null,
  densityDraft: CenterPlan | null = null,
  priorLayer: string | null = null;
function loadSession(next: City, rate: number, day: number): void {
  city = next;
  view.setCity(city);
  view.layers('');
  mapKey = '';
  progress = day;
  select(null);
  speed = rate;
}
const room = new Multiplayer({
  receive(state, first) {
    const next = City.load(state.save);
    if (typeof state.soundTool === 'number' && Number.isInteger(state.soundTool))
      effects.play(state.soundTool);
    if (first) {
      if (dirty) saveSolo();
      solo = { city, speed, progress };
      loadSession(next, state.speed, state.progress);
      openPanel('multiplayer');
      notify('Shared city connected');
    } else {
      const before = city.peak;
      city = next;
      view.city = next;
      progress = state.progress;
      speed = state.speed;
      celebrate(before, next.peak);
    }
    update();
  },
  notify,
  leave() {
    if (solo) loadSession(solo.city, solo.speed, solo.progress);
    solo = null;
    closePanel();
    update();
    room.refresh();
  },
  redraw() {
    if (panel === 'multiplayer') renderPanel();
  },
});
const away = new AwayMode({
  snapshot: () => ({ save: city.save(), speed }),
  onActivity(status) {
    const novaEl = byId('nova');
    novaEl.hidden = !status;
    view.showBuilder(status?.stroke);
    if (!status) {
      byId('novaCursor').hidden = true;
      return;
    }
    const stroke = status.stroke;
    novaEl.classList.toggle('paused', !!status.paused);
    const text = status.paused
      ? `Paused · ${pauseLabel(status.paused)}`
      : stroke
        ? `${stroke.label} · ${stroke.index}/${stroke.total}`
        : status.planning
          ? 'Planning…'
          : '';
    const activityEl = byId('novaActivity');
    activityEl.hidden = !text;
    if (activityEl.textContent !== text) activityEl.textContent = text;
    novaEl.title = `Nova · ${text || status.report?.actions[0] || 'AI Autopilot'}`;
    novaEl.setAttribute('aria-describedby', text ? 'novaActivity' : 'novaTimer');
  },
  onMove(msg) {
    if (msg.op === 'pilotRejected') {
      if (msg.command === 'district') growth.receive({ error: msg.error });
      else notify(msg.error);
      return;
    }
    // Keep the camera and active tools intact while the other player builds.
    const next = City.load(msg.save);
    const before = city.peak;
    city = next;
    view.city = next;
    speed = msg.speed;
    view.needsFrame = true;
    celebrate(before, next.peak);
    saveSolo();
    update();
    if (msg.command === 'plan') notify(msg.paused || `Nova · ${msg.report?.actions[0]}`);
    else if (msg.command === 'district') growth.receive({ built: true });
    else if (msg.command === 'undo') notify('Undone. You got your money back.');
    else if (typeof msg.tool === 'number' && Number.isInteger(msg.tool)) {
      effects.play(msg.tool);
      if (msg.command === 'build')
        notify(`${TOOLS[msg.tool].name} built for ${cash(msg.cost ?? 0)}`);
    }
  },
  restore(save, rate) {
    const next = City.load(save);
    const progressed =
      next.month !== city.month || next.revision !== city.revision || next.money !== city.money;
    if (progressed || save !== city.save()) {
      closePanel();
      select(null);
      city = next;
      view.setCity(city);
      mapKey = '';
      progress = 0;
    }
    speed = rate;
    return progressed;
  },
  changed(showReport) {
    saveSolo();
    update();
    if (!away.active && panel === 'regionGate') return openPanel('regions');
    if (openRegionLink()) return;
    if (openBlueprint()) return;
    if (showReport && !document.hidden) openPanel('away');
    else if (panel === 'away') renderPanel();
    if (panel === 'away')
      (byId<HTMLButtonElement>('awayToggle').disabled ? $('awayMode') : $('awayToggle'))?.focus({
        preventScroll: true,
      });
  },
  notice: notify,
});
const session = new GameSession({ getCity: () => city, room, away });
const growth = new Growth(room, view, (plan) => {
  if (!room.state) effects.play(plan.recovery ? plan.actions[0].tool : TILE.RES);
  if (!room.state) {
    dirty = true;
    save(true);
  }
  closePanel();
  update();
  notify(
    `${plan.name} ${plan.recovery ? 'built' : 'zoned'} for ${cash(plan.cost)}. Press Ctrl Z to undo.`,
  );
});
function save(silent = false) {
  if (room.state || away.locked) return;
  saveSolo(silent);
}
function saveSolo(silent = true) {
  try {
    const snapshot = city.save();
    localStorage.setItem(SAVE, snapshot);
    saved = true;
    dirty = false;
    keepEarlierSave();
    if (!silent) notify('City saved');
  } catch {
    notify('Your city couldn’t be saved. Free up some browser storage, then try again.');
  }
}
// Keep an earlier save every few minutes, once the city has moved on.
const saveSpacing = 5 * 60 * 1000;
function keepEarlierSave(): void {
  const last = readSaves(localStorage).find((s) => !s.replaced);
  if (
    last &&
    (Date.now() - last.at < saveSpacing || (last.name === city.name && last.month === city.month))
  )
    return;
  keepSave(localStorage, city);
}
let pendingRestore: EarlierSave | null = null;
const canReplaceCity = (): boolean => {
  if (!room.socket && !away.active && !away.locked) return true;
  notify(
    room.socket ? 'Leave the shared city first.' : 'Turn off Autopilot before replacing your city.',
  );
  return false;
};
function askToRestore(save: EarlierSave): void {
  if (!canReplaceCity()) return;
  pendingRestore = save;
  openPanel('restore');
}
function finishRestore(): void {
  if (!pendingRestore || !canReplaceCity()) return;
  try {
    const next = restoreSave(localStorage, city, pendingRestore);
    pendingRestore = null;
    atlas = null;
    tour.stop();
    switchCity(next, `Restored ${next.name}`);
  } catch (error) {
    notify(error instanceof Error ? error.message : 'That city couldn’t be restored.');
  }
}
function download(data: Blob, name: string): void {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(data);
  link.download = name;
  link.click();
  // Give the browser time to start reading the file before it is released.
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}
function importBackup(): void {
  if (!canReplaceCity()) return;
  const input = document.createElement('input');
  input.type = 'file';
  input.accept = '.json,application/json';
  input.onchange = async () => {
    const file = input.files?.[0];
    if (!file) return;
    try {
      askToRestore(readBackup(await file.text()));
    } catch (error) {
      notify(error instanceof Error ? error.message : 'That file couldn’t be opened.');
    }
  };
  input.click();
}
function savePhoto(): void {
  closePanel();
  // The drawing buffer is only readable in the same task that drew it.
  view.needsFrame = true;
  view.draw(elapsed);
  canvas.toBlob((blob) => {
    if (blob) download(blob, backupName(city).replace(/zoneborough\.json$/, 'png'));
    notify(blob ? 'Photo saved' : 'The photo couldn’t be taken. Try again.');
  }, 'image/png');
}
const tour = new Tour();
const tourGame = (): TourGame => ({
  city,
  speed,
  group: tool === null || handActive ? null : activeGroup(),
  inspecting: panel === 'inspect',
  busy: tool !== null || handActive,
});
const tourActions: Record<TourAction, () => void> = {
  roads: () => select(1),
  homes: () => select(2),
  shops: () => select(3),
  utilities: () => select(6),
  faster: () => setSpeed(2),
  putAway: () => select(null),
};
let tourKey = '';
function renderTour(): void {
  const el = byId('tour');
  const game = tourGame();
  if (tour.check(game)) tourKey = '';
  el.hidden = !tour.active;
  if (!tour.active) {
    tourKey = '';
    return;
  }
  const { status, action } = tour.help(game);
  const key = [tour.step, status, action?.[0]].join();
  if (key === tourKey) return;
  tourKey = key;
  const focused = el.contains(document.activeElement);
  el.innerHTML = tour.done
    ? `<h2>You’re ready${button('tourEnd', 'X', 'Close')}</h2><p>That’s everything you need. The tour is in How to play if you want it again.</p><button id="tourFinish" class="primary">Keep building</button>`
    : `<h2><i>${tour.step + 1}/${steps.length}</i>${steps[tour.step].title}${button('tourEnd', 'X', 'End the tour')}</h2>
      <p>${steps[tour.step].text}</p><div class="tour-row"><span role="status">${status}</span>${action ? `<button id="tourAction" data-tour="${action[0]}" class="primary">${action[1]}</button>` : ''}<button id="tourSkip">Skip</button></div>`;
  // A finished step replaces the buttons. Don't strand keyboard focus on the page.
  if (focused)
    el.querySelector<HTMLElement>('.primary, #tourSkip')?.focus({
      preventScroll: true,
    });
}
function startTour(): void {
  closePanel();
  select(null);
  if (!speed) setSpeed(1);
  tour.start(city);
  tourKey = '';
  renderTour();
}
function welcome(): void {
  const dialog = document.createElement('dialog');
  dialog.id = 'welcome';
  dialog.setAttribute('aria-labelledby', 'welcomeTitle');
  dialog.innerHTML = `<h1 id="welcomeTitle" tabindex="-1" autofocus>Welcome to Zoneborough</h1><p>Plan a town by the sea and watch it grow.</p>
    <button value="tour" class="primary"><span>Take the tour<small>Learn the basics in 5 minutes</small></span></button>
    <button value="empty" class="row">${icon('Trees', 18)}<span>Start from scratch<small>An empty coast, all yours</small></span></button>
    <button value="skip" class="row">${icon('Play', 18)}<span>Jump in<small>Take over Port Azure, a small town</small></span></button>`;
  dialog.addEventListener('click', (e) => {
    const choice = e.target instanceof Element ? e.target.closest('button') : null;
    if (choice) dialog.close(choice.value);
  });
  dialog.addEventListener('close', () => {
    dialog.remove();
    welcoming = false;
    if (dialog.returnValue === 'empty') {
      loadSession(new City(false), 1, 0);
      notify('Start with a road, then add homes beside it.');
    }
    // Remember the choice, so a reload doesn't ask again.
    saveSolo();
    update();
    canvas.focus({ preventScroll: true });
    if (dialog.returnValue === 'tour') startTour();
  });
  document.body.append(dialog);
  welcoming = true;
  dialog.showModal();
}
let welcoming = false;
function refreshReport(): void {
  if (panel === 'funding') showFunding(city, room.leader);
  if (panel === 'trends') showTrends(city);
}
function setPolicy(key: string, value: unknown): void {
  const res = session.setPolicy(key, value);
  if (res.remote) return;
  if (!res.ok) return notify('That couldn’t be changed. You may already have a loan.');
  dirty = true;
  save(true);
  update();
}
function update(): void {
  refreshReport();
  if (away.active && dirty && !away.locked && !room.state) saveSolo();
  const growBtn = byId('grow');
  growBtn.classList.toggle('away-on', away.active);
  growBtn.classList.toggle('away-paused', !!away.status?.paused);
  const shortage = city.stats.pop > Math.min(city.stats.power, city.stats.water);
  growBtn.classList.toggle('shortage', shortage);
  growBtn.querySelector('span')!.textContent = shortage ? 'Resolve growth' : 'Grow city';
  growBtn.title = shortage
    ? 'Resolve growth: see how to add power or water'
    : away.active
      ? `Grow city. AI Autopilot: ${away.label}`
      : 'Grow city with Nova';
  growBtn.setAttribute('aria-label', growBtn.title);
  const s = city.stats;
  byId('name').textContent = city.name;
  renderTour();
  document.title = `Zoneborough · ${city.name}`;
  byId('rank').textContent = rank(city.peak);
  byId('funds').textContent = cash(city.money);
  const netEl = byId('net');
  netEl.textContent = (s.net > 0 ? '+' : '') + cash(s.net) + ' a month';
  netEl.style.color = s.net < 0 ? '#ff8a7a' : '';
  byId('pop').textContent = fmt(s.pop);
  byId('happy').textContent = s.happy + '%';
  byId('date').textContent = `${months[city.month % 12]} ${2026 + Math.floor(city.month / 12)}`;
  s.demand.forEach((v, i) => (byId('d' + i).style.width = v + '%'));
  byId('demand').setAttribute(
    'aria-label',
    `City needs: homes ${s.demand[0]}%, shops ${s.demand[1]}%, industry ${s.demand[2]}%`,
  );
  each('[data-mode]', (el) => press(el, el.dataset.mode === view.mode));
  each('[data-speed]', (el) => press(el, Number(el.dataset.speed) === speed));
  each<HTMLButtonElement | HTMLInputElement>(
    '[data-speed],#tax',
    (el) => (el.disabled = !room.leader),
  );
  byId<HTMLButtonElement>('rotL').disabled = byId<HTMLButtonElement>('rotR').disabled =
    view.mode === '2D';
  const lotStatus = $('lotStatus');
  if (panel === 'inspect' && lotStatus) lotStatus.textContent = city.zoneStatus(inspected);
  if (panel === 'budget') {
    byId<HTMLInputElement>('tax').value = String(city.tax);
    byId('accounts').innerHTML = accounts(city);
    byId('supply').innerHTML = supply(city);
    byId('rate').textContent = city.tax + '%';
  }
  if (
    ['demandInfo', 'milestones', 'inspect', 'services'].includes(panel) &&
    !byId('panel').contains(document.activeElement)
  )
    renderPanel();
}
let moneyWarning: number | null = null;
function warnAboutMoney(before: number): void {
  if (before > 0 && city.money <= 0) {
    moneyWarning = city.month;
    return notify('You’re out of money. Raise taxes in City overview.');
  }
  const left = monthsOfMoneyLeft(city);
  if (city.money <= 0 || left === null || left > 3) return;
  // Loading an older save can move the calendar back.
  if (moneyWarning !== null && moneyWarning <= city.month && city.month - moneyWarning < 6) return;
  moneyWarning = city.month;
  notify('Money is running low. Raise taxes in City overview.');
}
function advance(): void {
  if (away.active) {
    away.edit('tick');
    return;
  }
  const before = city.peak,
    old = city.stats,
    oldMoney = city.money;
  city.tick();
  dirty = true;
  celebrate(before, city.peak);
  if (old.pop <= old.water && city.stats.pop > city.stats.water)
    notify('Your city needs more water. Choose Resolve growth for a fix.');
  else if (old.pop <= old.power && city.stats.pop > city.stats.power)
    notify('Your city needs more power. Choose Resolve growth for a fix.');
  else warnAboutMoney(oldMoney);
  update();
}
function setSpeed(v: number): void {
  const res = session.setSpeed(v);
  if (res.error) return notify(res.error);
  if (res.rememberPrior && v) priorSpeed = v;
  if (res.remote) return;
  speed = v;
  update();
}
function clearDensityPreview(): void {
  if (!densityDraft) return;
  view.densityTypes = null;
  view.layers(priorLayer);
  priorLayer = null;
  densityDraft = null;
}
function closePanel(focus = false): void {
  clearDensityPreview();
  if (panel === 'growth') growth.reset();
  if (panel === 'regions') atlas = null;
  panel = '';
  const p = byId('panel');
  p.hidden = true;
  p.replaceChildren();
  if (inspected >= 0) {
    inspected = -1;
    view.highlight([], 0);
  }
  if (focus && previousButton instanceof HTMLElement && previousButton.isConnected)
    previousButton.focus();
}
function renderPanel(): void {
  const [title, body] =
    panel === 'bridgeStyles'
      ? bridgePanel(bridgeStyle)
      : panel === 'regionGate'
        ? [
            'Regions',
            `<p>Turn off Autopilot to switch cities. Your city will be saved, and you can turn Nova back on at any time.</p><button id="stopForRegions" class="primary">Turn off Autopilot &amp; open Regions</button>`,
          ]
        : panel === 'regions'
          ? regionalPanel(atlas!, selectedSlot!)
          : panel === 'centerPlan'
            ? densityMarkup()
            : panel === 'preparing'
              ? ['Regions', '<p role="status">Preparing city maps…</p>']
              : panel === 'away'
                ? away.markup()
                : panel === 'growth'
                  ? growth.markup()
                  : panel === 'multiplayer'
                    ? room.markup()
                    : panel === 'saves'
                      ? savesPanel(readSaves(localStorage))
                      : panel === 'restore' && pendingRestore
                        ? restorePanel(pendingRestore)
                        : panelMarkup(panel, city, view, inspected, saved);
  const p = byId('panel');
  p.classList.toggle('atlas-panel', panel === 'regions');
  if (panel === 'bridgeStyles') p.setAttribute('role', 'dialog');
  else p.removeAttribute('role');
  p.innerHTML = `<h2 id="heading">${title}${button('close', 'X', 'Close')}</h2>` + body;
  p.hidden = false;
  if (panel === 'regions') {
    byId('note').hidden = true;
    paintThumbnails(atlas!);
  }
  p.setAttribute('aria-labelledby', 'heading');
  if (panel === 'saves')
    for (const save of readSaves(localStorage))
      p.querySelector(`[data-save-name="${save.at}"]`)!.textContent = save.name;
  if (panel === 'restore' && pendingRestore) byId('restoreName').textContent = pendingRestore.name;
  if (panel === 'settings') {
    renderMusic();
    byId<HTMLInputElement>('effectsVolume').value = String(Math.round(effects.volume * 100));
    byId<HTMLInputElement>('harbor').checked = effects.ambient;
  }
  refreshReport();
  if (panel === 'away') away.render();
  if ($('awayLabel')) away.refreshClock(true);
  if (panel === 'cityMenu') byId<HTMLInputElement>('newName').value = city.name;
  if (panel === 'multiplayer') room.refresh();
  if (panel === 'budget') byId<HTMLInputElement>('tax').disabled = !room.leader;
}
function openPanel(name: string): void {
  if (panel === 'centerPlan') clearDensityPreview();
  if (['regions', 'newCity', 'centerPlan', 'saves', 'restore'].includes(name) && room.socket)
    return notify('Return to solo play to manage your region.');
  if (name === 'regions') {
    if (!away.active) {
      void showAtlas();
      return;
    }
    name = 'regionGate';
  }
  if (name === 'centerPlan' && !away.active) {
    priorLayer = view.layer;
    prepareDensity(false);
  }

  if (name === 'away' && room.socket)
    return notify('Leave the shared room to use Autopilot in your solo city.');
  if (
    away.active &&
    ['multiplayer', 'newCity', 'regions', 'centerPlan', 'saves', 'restore'].includes(name)
  ) {
    name = 'away';
    notify('Turn off Autopilot first.');
  }
  if (panel === 'growth') growth.reset();
  if (room.state && name === 'cityMenu') name = 'sharedMenu';
  if (!panel) previousButton = document.activeElement;
  if (name !== 'inspect' && name !== 'bridgeStyles') {
    select(null);
    inspected = -1;
  }
  panel = name;
  renderPanel();
  byId('panel').scrollTop = 0;
  byId('close').focus({ preventScroll: true });
  renderTour();
}
function toggle(name: string): void {
  if (panel === name) closePanel();
  else openPanel(name);
}
let handActive = false;
function handMode(enabled: boolean): void {
  handActive = enabled;
  press(byId('hand'), enabled);
  drag = null;
  keyboardTile = -1;
  hidePreview();
  renderBrush();
}
let layerBefore: string | null = null;
let bridgeStyle = 0;
let bend = 0,
  footprintSize = 1;
const singleSite = (): boolean => footprintSize > 1 || (tool !== null && tool >= 23 && tool <= 28);
const canBend = (): boolean =>
  tool !== null && (isRoadType(tool) || [17, 19, 36, 46].includes(tool));
const stroke = (start: number, end: number): number[] =>
  singleSite()
    ? [end]
    : bend && canBend()
      ? curvedFootprint(start, end, bend)
      : footprint(tool ?? -1, start, end);
function drawingMode(value: number): void {
  bend = value;
  hidePreview();
  renderBrush();
  if (drag?.kind === 'build') preview(view.tile(drag.x, drag.y), drag.x, drag.y);
}
function shapeControls(): string {
  if (tool === null) return '';
  if (sizesFor(tool).length > 1 || singleSite())
    return `<div class="path-mode" role="group" aria-label="Site size">${sizesFor(tool)
      .map(
        (size) =>
          `<button data-size="${size}" aria-pressed="${size === footprintSize}">${size}×${size}</button>`,
      )
      .join('')}</div>`;
  if (!canBend()) return '';
  return `<div class="path-mode" aria-label="Route shape" role="group">
  <button id="gridPath" aria-pressed="${!bend}" title="Straight">${icon('CornerDownRight', 15)}Straight</button>
  <button id="curvePath" aria-pressed="${!!bend}" title="Curve (C)">${icon('Spline', 15)}Curve</button>
  <button id="flipPath" ${!bend ? 'disabled' : ''} title="Flip curve (F)" aria-label="Flip curve">${icon('FlipHorizontal2', 16)}</button></div>`;
}
const shelves: readonly (readonly [string, readonly number[]])[] = [
  ['Education', [8, 27, 28, 42, 57]],
  ['Civic', [38, 39, 40, 41, 55]],
  ['Attractions', [43, 44, 45, 52, 54]],
  ['Monuments', [58, 59, 60, 61]],
  ['Transport', [23, 24, 25, 9, 53]],
];
const serviceTools = shelves.flatMap((row) => row[1]);
const parkTools = [5, 49, 26, 48];
const utilityTools = [6, 56, 21, 22, 7, 50, 51];
const roadTools = [1, 12, 13, 14, 47, 15],
  transitTools = [16, 17, 36, 62, 46, 18, 19, 20, 37];
function activeGroup(): number | null {
  if (tool === null) return null;
  if (zoneGroup(tool)) return zoneGroup(tool);
  if (roadTools.includes(tool)) return 1;
  if (transitTools.includes(tool)) return 16;
  if (utilityTools.includes(tool)) return 6;
  if (serviceTools.includes(tool)) return 8;
  return parkTools.includes(tool) ? 5 : tool;
}
function renderBrush(): void {
  const el = byId('brush');
  const focused = el.contains(document.activeElement) ? document.activeElement : null;
  const previousGroup = document.querySelector<HTMLElement>('[data-group][aria-pressed="true"]');
  press(byId('hand'), handActive);
  const group = activeGroup();
  el.classList.toggle('services', group === 8 || group === 16);
  el.classList.toggle('shelves', group === 8);
  each('[data-group]', (btn) => press(btn, !handActive && Number(btn.dataset.group) === group));
  canvas.classList.toggle('building', tool !== null && !handActive);
  view.grid.visible = tool !== null && !handActive;
  view.needsFrame = true;
  el.hidden = tool === null || handActive;
  if (tool === null || handActive) {
    if (focused) previousGroup?.focus({ preventScroll: true });
    el.replaceChildren();
    return;
  }
  const activeTool = tool;
  const optionsMap: Record<number, readonly number[] | undefined> = {
    1: roadTools,
    16: transitTools,
    ...densities,
    5: parkTools,
    6: utilityTools,
    8: shelves.find((row) => row[1].includes(activeTool))?.[1],
  };
  const options = group !== null ? optionsMap[group] : undefined;
  const t = TOOLS[activeTool];
  const hint = [10, 11, 35].includes(activeTool)
    ? `${t.description} Zone a 2×2 block for taller towers.`
    : isZone(activeTool)
      ? `${t.description} Opens in 2–4 months.`
      : singleSite()
        ? `${cash(siteCost(t, footprintSize))} for ${footprintSize}×${footprintSize}. ${siteDescription(t, footprintSize)}`
        : t.description;
  const categories =
    group === 8
      ? `<div class="shelf">${shelves.map(([name, items]) => `<button data-first="${items[0]}" data-shelf="${name}" aria-pressed="${items.includes(activeTool)}">${name}</button>`).join('')}</div>`
      : '';
  el.innerHTML =
    categories +
    (options
      ? options.map((k) => toolOption(city, k, activeTool)).join('')
      : `<div class="info">${t.name}, ${cash(t.cost)} per lot<small>${t.description}</small></div>`) +
    button('undo', 'Undo2', 'Undo last build (Ctrl Z)') +
    button('cancel', 'X', 'Finish building (Esc)') +
    shapeControls() +
    (isBridgeTool(activeTool)
      ? `<div class="hint with-bridge">${bridgeButton(bridgeStyle)}<span class="tool-description">${hint}</span></div>`
      : options
        ? `<div class="hint">${hint}</div>`
        : '');
  // Replacing the tool palette must not strand keyboard focus on the page body.
  if (focused) {
    const target = focused.id
      ? el.querySelector<HTMLElement>(`#${focused.id}`)
      : focused instanceof HTMLElement && focused.dataset.size
        ? el.querySelector<HTMLElement>(`[data-size="${footprintSize}"]`)
        : focused instanceof HTMLElement && focused.dataset.shelf
          ? el.querySelector<HTMLElement>('[data-shelf][aria-pressed="true"]')
          : null;
    (target || el.querySelector<HTMLElement>('[data-tool][aria-pressed="true"]') || canvas).focus({
      preventScroll: true,
    });
  }
}
function select(k: number | null): void {
  if (k !== null && city.peak < TOOLS[k].unlock) {
    notify(`${TOOLS[k].name} opens at ${fmt(TOOLS[k].unlock)} residents.`);
    return;
  }
  if (k !== null) closePanel();
  if (k !== null && [19, 20, 37].includes(k)) cutaway(true);
  else if (k !== 0 && underground.visible) cutaway(false);
  if (k !== null && transitTools.includes(k)) {
    if (layerBefore === null) layerBefore = view.layer || '';
    view.layers('transit');
  } else if (k === 51 || k === 50) {
    if (layerBefore === null) layerBefore = view.layer || '';
    view.layers('water');
  } else if (layerBefore !== null) {
    view.layers(layerBefore);
    layerBefore = null;
  }
  handActive = false;
  tool = k;
  footprintSize = sizesFor(k ?? 0)[0];
  drag = null;
  hover = -1;
  keyboardTile = -1;
  hidePreview();
  renderBrush();
}
function group(k: number): void {
  if (document.querySelector(`[data-group="${k}"]`)?.getAttribute('aria-pressed') === 'true')
    select(null);
  else if (k === 8 && city.peak < TOOLS[8].unlock) toggle('services');
  else select(k);
}
function undo(): void {
  const res = session.undo();
  if (!res.remote) {
    if (res.ok) {
      dirty = true;
      notify('Undone. You got your money back.');
      update();
    } else notify('Nothing to undo');
  }
  hidePreview();
}
function build(target: number, indices: number[]): void {
  const size = target === tool ? footprintSize : sizesFor(target)[0];
  const style = isBridgeTool(target) ? bridgeStyle : 0;
  const upgrading =
    isRoadType(target) && indices.some((i) => isRoadType(city.type[i]) && target !== city.type[i]);
  const result = session.build(target, indices, size, style);
  if (result.remote) {
    if (result.error) notify(result.error);
    hidePreview();
    return;
  }
  if (result.error) notify(result.error);
  else {
    dirty = true;
    update();
    effects.play(target);
    if (style && !result.cost) notify('Bridge style changed');
    else if (
      (isRoadType(target) || target === 15) &&
      result.tiles.some((i) => {
        const x = i % N,
          z = (i / N) | 0;
        return x === 0 || x === N - 1 || z === 0 || z === N - 1;
      })
    ) {
      notify('This road leaves the city. Open Regions to connect it to another one.');
    } else if (upgrading) notify(`Upgraded for ${cash(result.cost)}`);
    else if (isZone(target)) {
      const blocked = result.tiles.find((i) => city.constructionBlocker(i));
      const message =
        blocked !== undefined
          ? city.constructionBlocker(blocked)
          : speed
            ? 'Buildings open in 2–4 months.'
            : 'Press play to start building.';
      notify(
        `${result.tiles.length} ${result.tiles.length === 1 ? 'lot' : 'lots'} zoned. ${message}`,
      );
    } else
      notify(
        `${result.tiles.length} ${result.tiles.length === 1 ? 'tile' : 'tiles'} ${target === 0 ? 'cleared' : 'built'} for ${cash(result.cost)}`,
      );
  }
  hidePreview();
}
function inspect(i: number): void {
  if (i < 0) return;
  inspected = i;
  openPanel('inspect');
  view.highlight(towerSite(towerParcels(city), i)?.tiles ?? wholeSite(city, i), 0xffce47);
}
function mini(): void {
  miniClick = drawMini(
    byId<HTMLCanvasElement>('radar'),
    view,
    byId('mini').classList.contains('large'),
  );
}
function prepareDensity(infill: boolean): void {
  densityDraft = centerPlan(city, infill);
  view.densityTypes = densityDraft.types;
  view.layers('density');
}
function densityMarkup(): [string, string] {
  const { cost, up, down, residents } = densityDraft!;
  return [
    'Downtown density',
    `<p>Tall buildings in the center, lower ones toward the edge. Homes stay homes, and shops stay shops.</p>
    ${legend([
      ['#a8ee80', 'Low'],
      ['#3da9ff', 'Medium'],
      ['#c35bff', 'High'],
    ])}
    <label class="line">Only raise density <input type="checkbox" id="onlyRaise" ${densityDraft!.infill ? 'checked' : ''}></label>
    <div class="line">Denser<b>${fmt(up)} lots</b></div><div class="line">Less dense<b>${fmt(down)} lots</b></div>
    <p class="warning">${up + down ? `${fmt(residents)} residents will move out while ${fmt(up + down)} lots are rebuilt. That takes 2–4 months.` : 'No changes needed.'}</p>
    <button id="applyDensity" class="primary" ${cost > city.money || !cost ? 'disabled' : ''}>Rezone for ${cash(cost)}</button>
    ${cost > city.money ? `<p>You need ${cash(cost)}.</p>` : ''}<button class="secondary" id="cancelDensity">Cancel</button>`,
  ];
}
async function showAtlas(starter?: boolean): Promise<void> {
  if (away.active || room.socket) return;
  openPanel('preparing');
  try {
    atlas = await loadAtlas(city);
    if (panel !== 'preparing') return;
    if (starter !== undefined) {
      const name = 'Region ' + (atlas.data.regions.length + 1);
      return switchCity(atlas.addRegion(name, starter));
    }
    // Yield between terrains so opening the atlas never locks the game.
    for (const slot of atlas.slots) {
      await new Promise(requestAnimationFrame);
      if (panel !== 'preparing') return;
      atlas.city(slot);
    }
    selectedSlot = atlas.active;
    panel = 'regions';
    renderPanel();
    byId('close').focus({ preventScroll: true });
  } catch (error) {
    closePanel();
    notify(
      error instanceof Error && error.message ? error.message : 'The city maps couldn’t be loaded.',
    );
  }
}
function switchCity(next: City, message = `Now playing ${next.name}`): void {
  closePanel();
  loadSession(next, 1, 0);
  saved = true;
  dirty = false;
  update();
  canvas.focus({ preventScroll: true });
  notify(message);
}
function manageRegion(operation: () => void): void {
  if (panel !== 'regions' || room.socket || away.active) return;
  try {
    operation();
  } catch (error) {
    byId('regionError').textContent = error instanceof Error ? error.message : String(error);
  }
}
function fresh(starter: boolean): Promise<void> {
  return showAtlas(starter);
}
function rotate(dir: number): void {
  view.turn(dir * (view.mode === 'ISO' ? Math.PI / 2 : Math.PI / 8));
}
const actions: Record<string, (() => void | Promise<void>) | undefined> = {
  stopForRegions: () => away.toggle(),
  atlasOpen: () => toggle('regions'),
  closeAtlas: () => closePanel(true),
  createLocal: () => {
    byId('regionNameForm').hidden = true;
    const form = byId('localCityForm');
    form.hidden = !form.hidden;
    if (!form.hidden) byId('localCityName').focus();
  },
  createRegion: () => {
    byId('localCityForm').hidden = true;
    const form = byId('regionNameForm');
    form.hidden = !form.hidden;
    if (!form.hidden) byId('regionName').focus();
  },
  visitCity: () => manageRegion(() => switchCity(atlas!.visit(selectedSlot!))),
  applyDensity: () => {
    const error = applyCenterPlan(city, densityDraft);
    if (error) return notify(error);
    closePanel();
    dirty = true;
    save(true);
    update();
    notify('Downtown rezoned. Press Ctrl Z to undo.');
  },
  cancelDensity: () => closePanel(true),
  exitMetro: () => cutaway(false),
  hand: () => {
    closePanel();
    handMode(!handActive);
  },
  gridPath: () => drawingMode(0),
  curvePath: () => drawingMode(1),
  flipPath: () => drawingMode(-bend),
  bridgePicker: () => {
    hidePreview();
    toggle('bridgeStyles');
    if (panel === 'bridgeStyles')
      document.querySelector<HTMLElement>('[data-bridge][aria-pressed="true"]')?.focus();
  },
  music: async () => {
    await music.toggle();
    if (music.enabled && music.active)
      notify(
        music.muted || !music.volume
          ? 'Music is off. Turn it up in Settings.'
          : `Now playing: ${score[music.index].title}`,
      );
  },
  scorePlay: () => music.toggle(),
  scoreMute: () => music.mix(music.volume, !music.muted),
  nextTrack: () => {
    music.select((music.index + 1) % score.length);
    if (!music.enabled) music.toggle();
  },
  lightCycle: () => {
    lighting(({ day: 'sunset', sunset: 'night', night: 'day' } as const)[view.lighting]);
    savePreferences();
  },
  borrow: () => {
    setPolicy('bond', true);
    byId<HTMLDetailsElement>('borrowTerms').open = false;
    byId('close').focus({ preventScroll: true });
  },
  grow: () => toggle('growth'),
  nova: () => toggle('away'),
  awayToggle: () => {
    if (!room.socket) {
      saveSolo();
      away.toggle();
    }
  },
  planDistrict: () => growth.preview(city),
  resolveGrowth: () => growth.preview(city, undefined, 'gemini'),
  localFix: () => growth.preview(city, undefined, 'local'),
  buildDistrict: () => growth.approve(city, away),
  expandNow: () => away.expand(),
  watchNova: () => {
    const idx = away.status?.stroke?.indices[0] ?? away.status?.site;
    if (idx === undefined || !Number.isInteger(idx)) return;
    closePanel();
    canvas.focus({ preventScroll: true });
    view.move(idx % N, Math.floor(idx / N));
    view.zoom = Math.max(view.zoom, 1.05);
    view.cameraDirty = true;
  },
  reviseDistrict: () => openPanel('growth'),
  network: () => toggle('multiplayer'),
  host: () => room.connect(true, city, speed),
  join: () => room.connect(false, city, speed),
  copy: () => room.copy(),
  leave: () => room.disconnect(),
  bot: () => room.send('bot', { value: !room.state?.bot }),
  keep: () => {
    solo = null;
    room.disconnect();
    dirty = true;
    save();
  },
  upTilt: () => view.turn(0, -0.12),
  downTilt: () => view.turn(0, 0.12),
  close: () => closePanel(true),
  settings: () => toggle('settings'),
  budget: () => toggle('budget'),
  layers: () => toggle('layers'),
  help: () => toggle('help'),
  milestones: () => toggle('milestones'),
  demand: () => toggle('demandInfo'),
  rotL: () => rotate(-1),
  rotR: () => rotate(1),
  plus: () => view.scale(1.24),
  minus: () => view.scale(1 / 1.24),
  home: () => view.home(),
  cancel: () => select(null),
  undo,
  starter: () => fresh(true),
  empty: () => fresh(false),
  enlarge: () => {
    const big = byId('mini').classList.toggle('large');
    const enlargeBtn = byId('enlarge');
    enlargeBtn.innerHTML = icon(big ? 'Minimize2' : 'Maximize2');
    enlargeBtn.setAttribute('aria-label', big ? 'Shrink map' : 'Expand map');
    mini();
  },
  photo: savePhoto,
  exportCity: () => {
    download(
      new Blob([makeBackup(localStorage, city)], { type: 'application/json' }),
      backupName(city),
    );
    notify('Backup downloaded');
  },
  importCity: importBackup,
  confirmRestore: finishRestore,
  cancelRestore: () => {
    pendingRestore = null;
    openPanel('cityMenu');
  },
  tourStart: startTour,
  tourSkip: () => {
    tour.skip(city);
    renderTour();
  },
  tourEnd: () => {
    tour.stop();
    renderTour();
    canvas.focus({ preventScroll: true });
  },
  tourFinish: () => actions.tourEnd?.(),
  clearTile: () => {
    build(0, [inspected]);
    closePanel();
  },
};
byId('hud').addEventListener('click', (e: MouseEvent) => {
  const btn = e.target instanceof Element ? e.target.closest('button') : null;
  if (!btn) return;
  const d = btn.dataset;
  if ('bridge' in d) {
    bridgeStyle = Number(d.bridge);
    closePanel(true);
    hidePreview();
    renderBrush();
    $('bridgePicker')?.focus({ preventScroll: true });
    return;
  }
  if ('size' in d) {
    footprintSize = Number(d.size);
    hidePreview();
    renderBrush();
    return;
  }
  if (d.tour) {
    tourActions[d.tour as TourAction]();
    renderTour();
    return;
  }
  if (d.save) {
    const save = readSaves(localStorage).find((s) => String(s.at) === d.save);
    if (save) askToRestore(save);
    return;
  }
  if (d.slot) {
    const slot = d.slot;
    manageRegion(() => {
      selectedSlot = slot;
      renderPanel();
      document.querySelector<HTMLElement>(`[data-slot="${slot}"]`)?.focus({ preventScroll: true });
    });
    return;
  }
  if (d.link) {
    const link = d.link as LinkMode;
    if (btn.getAttribute('aria-disabled') === 'true') return;
    manageRegion(() => {
      city = atlas!.link(selectedSlot!, link);
      view.city = city;
      saved = true;
      dirty = false;
      update();
      renderPanel();
      document.querySelector<HTMLElement>(`[data-link="${link}"]`)?.focus({ preventScroll: true });
    });
    return;
  }
  if (d.report) {
    openPanel(d.report);
    document
      .querySelector<HTMLElement>(`[data-report="${d.report}"]`)
      ?.focus({ preventScroll: true });
  } else if (d.advice) {
    const i = Number(d.index);
    closePanel();
    cutaway(false);
    if (i >= 0) {
      view.move(i % N, Math.floor(i / N));
      view.zoom = 1.45;
      view.cameraDirty = true;
      view.highlight([i], 0xffcf57);
    }
    view.layers(d.advice);
    canvas.focus({ preventScroll: true });
    notify(btn.querySelector('span')?.textContent ?? '');
  } else if (d.open) toggle(d.open);
  else if ('group' in d) group(Number(d.group));
  else if ('speed' in d) setSpeed(Number(d.speed));
  else if ('mode' in d) {
    if (underground.visible) cutaway(false);
    view.setMode(d.mode as ViewMode);
    hidePreview();
    update();
  } else if ('layer' in d) {
    const layer = d.layer ?? '';
    cutaway(layer === 'underground');
    view.layers(layer === 'underground' ? '' : layer);
    if (layer === 'underground') closePanel();
    else renderPanel();
  } else if ('place' in d) {
    const place = geographies[city.terrainId]?.places[Number(d.place)];
    const [x, z, zoom]: readonly [number, number, number] = place
      ? [place[1], place[2], place[3]]
      : ([
          [79.85, 79.25, 1],
          [23, 35, 0.72],
          [22, 66, 0.84],
          [126, 125, 0.72],
        ][Number(d.place)] as [number, number, number]);
    view.home();
    view.zoom = zoom;
    view.move(x, z);
    closePanel();
  } else if ('first' in d) select(Number(d.first));
  else if ('tool' in d) select(Number(d.tool));
  else actions[btn.id]?.();
});
byId('hud').addEventListener('submit', (e: SubmitEvent) => {
  e.preventDefault();
  const form = e.target;
  if (!(form instanceof HTMLFormElement)) return;
  if (form.id === 'localCityForm')
    return manageRegion(() =>
      switchCity(
        atlas!.addCity(
          byId<HTMLInputElement>('localCityName').value,
          byId<HTMLSelectElement>('localTerrain').value,
        ),
      ),
    );
  if (form.id === 'regionNameForm')
    return manageRegion(() =>
      switchCity(atlas!.addRegion(byId<HTMLInputElement>('regionName').value)),
    );
  if (form.id === 'pilotRestart') return away.continueAfterRestart();
  if (form.id !== 'rename') return;
  const name = byId<HTMLInputElement>('newName').value.trim();
  if (!name) {
    notify('Give your city a name first.');
    return;
  }
  if (away.active) {
    away.edit('name', { value: name });
    closePanel();
    return;
  }
  city.name = name;
  dirty = true;
  update();
  closePanel();
  save();
});
byId('hud').addEventListener('input', (e: Event) => {
  const t = e.target;
  if (!(t instanceof HTMLInputElement || t instanceof HTMLSelectElement)) return;
  if (t.id === 'onlyRaise' && t instanceof HTMLInputElement) {
    prepareDensity(t.checked);
    renderPanel();
    byId('onlyRaise').focus();
    return;
  }
  if (t.id === 'chooseRegion')
    return manageRegion(() => switchCity(atlas!.changeRegion(Number(t.value))));
  if (t.dataset.policy) {
    setPolicy(
      t.dataset.policy,
      t instanceof HTMLInputElement && t.type === 'checkbox' ? t.checked : Number(t.value),
    );
    return;
  }
  if (t.id === 'trendMetric') {
    refreshReport();
    return;
  }
  if (t.id === 'tax') {
    const res = session.setTax(+t.value);
    if (res.remote) {
      if (res.sent) byId('rate').textContent = t.value + '%';
      return;
    }
    dirty = true;
    update();
    return;
  }
  if (t.id === 'musicVolume') {
    music.mix(Number(t.value) / 100);
    savePreferences();
    return;
  }
  if (t.id === 'effectsVolume' || t.id === 'harbor') {
    effects.ambient = byId<HTMLInputElement>('harbor').checked;
    effects.setVolume(Number(byId<HTMLInputElement>('effectsVolume').value) / 100);
    effects.update(view);
    savePreferences();
    return;
  }
  if (t.id === 'quality') {
    view.detail = t.value as DetailLevel;
    view.resize();
    byId<HTMLInputElement>('blur').disabled = t.value === 'low';
  } else if (t.id === 'lighting') lighting(t.value);
  else if (t.id === 'blur' && t instanceof HTMLInputElement) view.doBlur = t.checked;
  else if (t.id === 'motion' && t instanceof HTMLInputElement) view.reduced = t.checked;
  else if (t.id === 'shortcuts' && t instanceof HTMLInputElement) view.shortcuts = t.checked;
  else return;
  view.needsFrame = true;
  savePreferences();
});
function savePreferences(): void {
  try {
    localStorage.setItem(
      PREFS,
      JSON.stringify({
        lighting: view.lighting,
        musicVolume: music.volume,
        effectsVolume: effects.volume,
        harbor: effects.ambient,
        shortcuts: view.shortcuts,
        detail: view.detail,
        doBlur: view.doBlur,
        reduced: view.reduced,
      }),
    );
  } catch {
    notify('Your settings will last until you reload.');
  }
}
byId('radar').addEventListener('pointerdown', (e: PointerEvent) => {
  miniClick?.(e.offsetX, e.offsetY);
  if (byId('mini').classList.contains('large')) actions.enlarge?.();
});

function hidePreview(): void {
  byId('preview').hidden = true;
  view.highlight([], 0);
  hover = -1;
}
function preview(i: number, x: number, y: number): void {
  if (handActive || tool === null || i < 0) return hidePreview();
  const activeTool = tool;
  const el = byId('preview');
  if (i !== hover || el.hidden) {
    const ids = stroke(drag?.kind === 'build' ? drag.start : i, i);
    const result = city.quote(
      activeTool,
      ids,
      footprintSize,
      isBridgeTool(activeTool) ? bridgeStyle : 0,
    );
    hover = i;
    el.hidden = false;
    const bridgeCount = isBridgeTool(activeTool)
      ? result.tiles.filter((index) => city.terrain.water(index % N, Math.floor(index / N))).length
      : 0;
    const crossings = result.tiles.filter((idx) =>
      activeTool === TILE.RAIL || activeTool === TILE.HIGH_SPEED
        ? isRoadType(city.type[idx])
        : isRoadType(activeTool) && city.type[idx] === TILE.RAIL,
    ).length;
    const upgrading =
      isRoadType(activeTool) &&
      result.tiles.some((j) => isRoadType(city.type[j]) && city.type[j] !== activeTool);
    const rezone = isZone(activeTool) && result.tiles.some((j) => isZone(city.type[j]));
    const count = (n: number, noun: string): string => `${n} ${noun}${n === 1 ? '' : 's'}`;
    const name = TOOLS[activeTool].name;
    const label = result.cleared.length
      ? `Clears ${count(result.cleared.length, 'lot')}`
      : rezone
        ? `Rezone ${count(result.tiles.length, 'lot')}`
        : upgrading
          ? `Upgrade to ${name.toLowerCase()}`
          : crossings
            ? count(crossings, 'rail crossing')
            : bridgeCount
              ? `${name} with bridge`
              : name;
    const finish = bridgeCount && bridgeStyle ? ` (${BRIDGE_STYLES[bridgeStyle]})` : '';
    el.textContent = result.error || `${label}${finish}, ${cash(result.cost)}`;
    view.highlight(
      result.tiles.length ? result.tiles : ids,
      result.error ? 0xff4c39 : zoneColors[activeTool],
      result.cleared,
    );
  }
  el.style.left = clamp(x + 19, 5, view.w - el.offsetWidth - 8) + 'px';
  el.style.top = clamp(y + 17, 5, view.h - el.offsetHeight - 5) + 'px';
}
canvas.oncontextmenu = (e) => e.preventDefault();
canvas.addEventListener(
  'wheel',
  (e: WheelEvent) => {
    e.preventDefault();
    view.scale(Math.exp(-clamp(e.deltaY, -150, 150) * 0.00175), e.clientX, e.clientY);
    if (tool !== null) preview(view.tile(e.clientX, e.clientY), e.clientX, e.clientY);
  },
  { passive: false },
);
function gesture(): PinchState {
  const [a, b] = [...pointers.values()];
  return {
    x: (a.x + b.x) / 2,
    y: (a.y + b.y) / 2,
    d: Math.max(1, Math.hypot(b.x - a.x, b.y - a.y)),
  };
}
canvas.addEventListener('pointerdown', (e: PointerEvent) => {
  const { clientX: x, clientY: y, pointerId: id } = e;
  canvas.setPointerCapture(id);
  pointers.set(id, { x, y });
  if (pointers.size > 1) {
    drag = null;
    pinch = gesture();
    hidePreview();
    return;
  }
  view.orbit = null;
  const wasOpen = !!panel;
  const choosingStyle = panel === 'bridgeStyles';
  closePanel();
  if (choosingStyle) return;
  keyboardTile = -1;
  const kind =
    e.button === 2
      ? 'orbit'
      : e.button === 1 || e.shiftKey || tool === null || handActive
        ? 'pan'
        : 'build';
  drag = {
    kind,
    x,
    y,
    x0: x,
    y0: y,
    moved: false,
    wasOpen,
    start: view.tile(x, y),
  };
  if (kind === 'build') preview(drag.start, x, y);
});
canvas.addEventListener('pointermove', (e: PointerEvent) => {
  const { clientX: x, clientY: y, pointerId: id } = e;
  if (pointers.has(id)) pointers.set(id, { x, y });
  if (pinch && pointers.size > 1) {
    const now = gesture();
    const a = view.point(pinch.x, pinch.y),
      b = view.point(now.x, now.y);
    if (a && b) view.move(view.x + a.x - b.x, view.z + a.z - b.z);
    view.scale(now.d / pinch.d, now.x, now.y);
    pinch = now;
    return;
  }
  if (drag) {
    if (Math.hypot(drag.x0 - x, drag.y0 - y) > 4) drag.moved = true;
    if (drag.kind === 'orbit' && view.mode === '3D')
      view.turn((drag.x - x) * 0.008, (y - drag.y) * 0.007, true);
    else if (drag.kind === 'pan') {
      const prev = view.point(drag.x, drag.y),
        next = view.point(x, y);
      const panSpeed = handActive ? 1.55 : 1;
      if (prev && next)
        view.move(view.x + (prev.x - next.x) * panSpeed, view.z + (prev.z - next.z) * panSpeed);
    }
    drag.x = x;
    drag.y = y;
  }
  if (tool !== null && (!drag || drag.kind === 'build')) preview(view.tile(x, y), x, y);
});
canvas.addEventListener('pointerup', (e: PointerEvent) => {
  pointers.delete(e.pointerId);
  pinch = null;
  if (!drag) return;
  const { clientX: x, clientY: y } = e;
  const { kind, moved, wasOpen, start } = drag;
  drag = null;
  if (kind === 'build' && tool !== null)
    build(tool, stroke(start, view.tile(x, y, tool === 0 && !moved)));
  else if (kind === 'pan' && !moved && !wasOpen && tool === null && !handActive)
    inspect(view.tile(x, y, true));
  else if (kind === 'orbit' && !moved) select(null);
});
canvas.addEventListener('pointercancel', () => {
  drag = pinch = null;
  pointers.clear();
  hidePreview();
});
canvas.addEventListener('pointerleave', () => {
  if (!drag && tool !== null) hidePreview();
});

function keyDown(e: KeyboardEvent): void {
  if (away.locked || welcoming) return;
  const k = e.key.toLowerCase();
  if (panel === 'bridgeStyles' && k === 'tab') {
    const buttons = [...byId('panel').querySelectorAll('button')];
    const current =
      document.activeElement instanceof HTMLButtonElement
        ? buttons.indexOf(document.activeElement)
        : -1;
    const offset = e.shiftKey ? -1 : 1;
    e.preventDefault();
    buttons[(current + offset + buttons.length) % buttons.length]?.focus();
    return;
  }
  if (k === 'escape') {
    if (panel) closePanel(true);
    else if (handActive) handMode(false);
    else select(null);
    return;
  }
  const target = e.target;
  if (
    (target instanceof Element && target.matches('input,select,textarea')) ||
    ['regions', 'preparing', 'centerPlan', 'bridgeStyles'].includes(panel)
  )
    return;
  if ((e.ctrlKey || e.metaKey) && k === 'z') {
    e.preventDefault();
    undo();
    return;
  }
  if (e.ctrlKey || e.metaKey || e.altKey || !view.shortcuts) return;
  if (k === 'r' && !e.repeat) return toggle('regions');
  if (k === 'p' && !e.repeat) {
    actions.hand?.();
    return;
  }
  if (k === 'u' && !e.repeat) {
    closePanel();
    cutaway(!underground.visible);
    return;
  }
  if (k === 'c' && canBend() && !e.repeat) return drawingMode(bend ? 0 : 1);
  if (k === 'f' && bend && canBend() && !e.repeat) return drawingMode(-bend);
  if (
    k === ' ' &&
    target instanceof Element &&
    target.matches('button') &&
    target.matches(':focus-visible')
  )
    return;
  if (k === ' ') {
    e.preventDefault();
    if (!e.repeat) setSpeed(speed ? 0 : priorSpeed);
  } else if (/^[0-9]$/.test(k)) {
    group(groups[(+k + 9) % 10]);
    document
      .querySelector<HTMLElement>('#brush [data-tool][aria-pressed="true"]')
      ?.focus({ preventScroll: true });
  } else if (k === '+' || k === '=') actions.plus?.();
  else if (k === '-') actions.minus?.();
  else if (k === 'q' || k === 'e') rotate(k === 'q' ? -1 : 1);
  else if (k === 'm' && !e.repeat) actions.music?.();
  else if (k === 'l') actions.lightCycle?.();
  else if (k === 'h') view.home();
  else if (k === 'pageup' || k === 'pagedown') view.turn(0, k === 'pageup' ? -0.12 : 0.12);
  else if ('wasd'.includes(k)) held.add(k);
  else if (k.startsWith('arrow')) {
    e.preventDefault();
    const dx = Number(k === 'arrowright') - Number(k === 'arrowleft'),
      dz = Number(k === 'arrowdown') - Number(k === 'arrowup');
    if (target === $('radar')) view.pan(dx * 2, dz * 2);
    else {
      if (keyboardTile < 0) keyboardTile = Math.round(view.z) * N + Math.round(view.x);
      keyboardTile =
        clamp((keyboardTile % N) + dx, 0, N - 1) +
        clamp(Math.floor(keyboardTile / N) + dz, 0, N - 1) * N;
      view.move(keyboardTile % N, Math.floor(keyboardTile / N));
      canvas.focus();
      if (tool !== null) preview(keyboardTile, view.w / 2, view.h / 2);
      else view.highlight([keyboardTile], 0xffcc55);
    }
  } else if (k === 'enter' && target === canvas) {
    const i = keyboardTile >= 0 ? keyboardTile : view.tile(view.w / 2, view.h / 2);
    if (handActive) return;
    if (tool !== null) build(tool, [i]);
    else inspect(i);
  }
}
window.addEventListener('keydown', keyDown);
window.addEventListener('keyup', (e: KeyboardEvent) => held.delete(e.key.toLowerCase()));
window.addEventListener('blur', () => held.clear());
window.addEventListener('resize', () => {
  view.resize();
  mapKey = '';
});
function handoff(): void {
  if (dirty) save(true);
  if (away.active) {
    held.clear();
    drag = pinch = null;
    pointers.clear();
    if (panel === 'growth') closePanel();
    away.release();
  }
}
window.addEventListener('pagehide', handoff);
window.addEventListener('pageshow', () => away.resume());
document.addEventListener('visibilitychange', () => {
  effects.visibility();
  music.visibility().catch(() => music.failed());
  if (document.hidden) handoff();
  else away.resume();
  last = performance.now();
});
let last = performance.now(),
  elapsed = 0,
  frame = 0,
  lastSave = last,
  lastMove = last;
function loop(now: number): void {
  const delta = Math.max(0, Math.min(0.5, (now - last) / 1000));
  last = now;
  view.stepTurn(delta);
  if (held.size) {
    const amount = view.span * delta * (handActive ? 0.94 : 0.52);
    view.pan(
      (Number(held.has('d')) - Number(held.has('a'))) * amount,
      (Number(held.has('s')) - Number(held.has('w'))) * amount,
    );
  }
  if (
    !document.hidden &&
    !away.locked &&
    !welcoming &&
    !['regions', 'preparing', 'centerPlan'].includes(panel)
  ) {
    if (away.active) away.refreshClock();
    progress += (delta * [0, 1, 4, 12][speed]) / 18;
    if (room.state) progress = Math.min(1, progress);
    else if (progress >= 1) {
      progress -= 1;
      advance();
    }
    byId('progress').style.setProperty('--day', `${Math.floor(progress * 100)}%`);
    if (!view.reduced && speed) elapsed += delta * [0, 1, 1.7, 2.5][speed];
  }
  // Saving takes a moment, so wait until the player stops moving. Leaving always saves.
  const busy = drag || pinch || held.size || now - lastMove < 600;
  if (dirty && now - lastSave > (busy ? 30_000 : 8000)) {
    save(true);
    lastSave = now;
  }
  if (
    view.cameraDirty ||
    view.needsFrame ||
    view.rev !== city.revision ||
    now - frame > 1000 / 40
  ) {
    view.drawBuilder(now, byId('novaCursor'));
    view.draw(elapsed);
    if (underground.visible) {
      view.paused = speed === 0;
      underground.draw(view, city, elapsed, view.selection, handActive ? null : tool);
    }
    frame = now;
    const key = [
      view.x,
      view.z,
      view.yaw,
      view.pitch,
      view.zoom,
      view.mode,
      city.revision,
      tool,
    ].join();
    if (key !== mapKey) {
      mini();
      effects.update(view);
      mapKey = key;
      lastMove = now;
    }
  }
  requestAnimationFrame(loop);
}
update();
renderBrush();
loop(last);
function openBlueprint(): boolean {
  const layout = new URLSearchParams(location.hash.slice(1)).get('district');
  if (
    !layout ||
    !['market', 'garden', 'mixed'].includes(layout) ||
    room.socket ||
    room.code ||
    away.locked ||
    document.hidden
  )
    return false;
  history.replaceState(null, '', location.pathname + location.search);
  openPanel('growth');
  growth.preview(city, layout);
  return true;
}
function openRegionLink(): boolean {
  if (location.hash !== '#regions' || away.locked || document.hidden || room.socket) return false;
  history.replaceState(null, '', location.pathname + location.search);
  openPanel('regions');
  return true;
}
window.addEventListener('hashchange', () => openRegionLink() || openBlueprint());
if (away.active) away.resume();
else if (room.code) openPanel('multiplayer');
else if (!saved && !location.hash) welcome();
else if (!openRegionLink()) openBlueprint();
