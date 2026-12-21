import { loadAtlas, regionalPanel, paintThumbnails } from './ui/atlas.js';
import { geographies } from './shared/geography.js';
import { centerPlan, applyCenterPlan } from './shared/centerPlan.js';
import { showFunding, showTrends } from './ui/reports.js';
import { AwayMode } from './session/away.js';
import { pauseLabel } from './shared/pilotClock.js';
import { GameSession } from './session/session.js';
import { Effects } from './audio/effects.js';
import { densities, zoneGroup } from './shared/zoning.js';
import { sizesFor, siteCost, siteSize, siteDescription, wholeSite } from './shared/sites.js';
import './ui/style.css';
import './ui/bridgePicker.css';
import { bridgeButton, bridgePanel } from './ui/bridgePicker.js';
import { BRIDGE_STYLES, isBridgeTool } from './shared/bridgeStyles.js';
import { towerSite, towerParcels } from './render/buildings/towerParcels.js';
import { score, Soundtrack } from './audio/music.js';
import { Growth } from './ui/growth.js';
import { Multiplayer } from './session/network.js';
import { City, TOOLS, TILE, isZone, isRoadType } from './shared/sim.js';
import { N, clamp } from './shared/world.js';
import { View, zoneColors } from './render/view.js';
import { curvedFootprint } from './render/transport/curves.js';
import { drawMini, footprint } from './ui/map.js';
import {
  hud,
  icon,
  $,
  fmt,
  cash,
  net,
  groups,
  rank,
  button,
  panelMarkup,
  accounts,
  supply,
  toolOption,
} from './ui/hud.js';

const SAVE = 'cityscape.city.v1',
  PREFS = 'cityscape.prefs.v1';
let saved = false,
  city,
  prefs = {};
try {
  const data = localStorage.getItem(SAVE);
  if (data) {
    city = City.load(data);
    saved = true;
  }
  prefs = JSON.parse(localStorage.getItem(PREFS)) || {};
} catch {
  /* A blocked storage API should not prevent play. */
}
city ??= new City();
const canvas = $('city');
function initView() {
  if (!canvas.getContext('webgl2', { powerPreference: 'high-performance' })) {
    $('hud').innerHTML =
      '<output>Cityscape needs WebGL 2. Enable hardware acceleration or try a different browser.</output>';
    throw new Error('WebGL 2 is unavailable');
  }
  return new View(canvas, city);
}
const view = initView();
const effects = new Effects(prefs);
const enableEffects = () => {
  effects.enable();
  effects.update(view);
};
canvas.addEventListener('pointerdown', enableEffects);
window.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && e.target === canvas) enableEffects();
});
if (['low', 'auto', 'high'].includes(prefs.detail)) view.detail = prefs.detail;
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
  const hudEl = $('hud');
  hudEl.parentNode.insertBefore(el, hudEl);
  let impl = null,
    loading = null;
  return {
    visible: false,
    show(enable) {
      this.visible = Boolean(enable);
      el.hidden = !this.visible;
      el.style.display = this.visible ? 'block' : 'none';
      if (impl) impl.show(this.visible);
      else if (this.visible && !loading) {
        loading = import('./render/underground.js').then(({ Underground }) => {
          impl = new Underground(el);
          impl.show(this.visible);
          view.needsFrame = true;
        });
      }
    },
    draw(...args) {
      if (impl) impl.draw(...args);
    },
  };
})();
let aboveGround = null;
function cutaway(enable) {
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
  $('metroKey').hidden = !enable;
  hidePreview();
  view.needsFrame = true;
  update();
}
const music = new Soundtrack(prefs.musicVolume, renderMusic, (message) => notify(message));
function soundButton(id, glyph, title) {
  const button = $(id);
  button.innerHTML = icon(glyph);
  button.title = title;
  button.setAttribute('aria-label', title);
}
function renderMusic() {
  const { title } = score[music.index];
  const playing = music.enabled;
  const label = playing ? 'Pause music' : 'Play music';
  soundButton('music', playing ? 'AudioLines' : 'Music2', `${label} (M) · ${title}`);
  $('music').classList.toggle('playing', playing);
  $('music').dataset.state = !playing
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
  $('trackName').textContent = title;
  const amount = Math.round(music.volume * 100);
  $('musicVolume').value = amount;
  $('musicPercent').textContent = music.muted ? 'Off' : amount + '%';
}
renderMusic();
function lighting(mode) {
  view.setLighting(mode);
  music.followLight(view.lighting);
  const [glyph, desc, next] = {
    day: ['Sun', 'Daylight', 'golden hour'],
    sunset: ['Sunset', 'Golden hour', 'night'],
    night: ['MoonStar', 'Night', 'daylight'],
  }[view.lighting];
  $('lightIcon').innerHTML = icon(glyph, 21);
  $('lightCycle').dataset.light = view.lighting;
  $('lightCycle').title = `${desc} · Switch to ${next} (L)`;
  $('lightCycle').setAttribute('aria-label', $('lightCycle').title);
  $('lightCycle').setAttribute('aria-describedby', 'date');
  if ($('lighting')) $('lighting').value = view.lighting;
}
lighting(prefs.lighting || 'day');
let tool = null,
  panel = '',
  inspected = -1,
  keyboardTile = -1,
  speed = 1,
  priorSpeed = 1,
  progress = 0;
let noteTimer,
  miniClick,
  mapKey = '',
  dirty = false,
  previousButton;
let drag = null,
  pinch = null,
  hover = -1;
const pointers = new Map(),
  held = new Set();
const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const each = (selector, fn) => document.querySelectorAll(selector).forEach(fn);
const press = (node, v) => node.setAttribute('aria-pressed', String(v));
function notify(message) {
  clearTimeout(noteTimer);
  $('note').textContent = message;
  $('note').hidden = false;
  noteTimer = setTimeout(() => ($('note').hidden = true), 3100);
}
let solo = null,
  atlas = null,
  selectedSlot = null,
  densityDraft = null,
  priorLayer = null;
function loadSession(next, rate, day) {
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
    if (Number.isInteger(state.soundTool)) effects.play(state.soundTool);
    if (first) {
      if (dirty) saveSolo();
      solo = { city, speed, progress };
      loadSession(next, state.speed, state.progress);
      openPanel('multiplayer');
      notify('Shared city connected');
    } else {
      const unlocked =
        city.peak < next.peak && TOOLS.some((t) => city.peak < t.unlock && t.unlock <= next.peak);
      city = next;
      view.city = next;
      progress = state.progress;
      speed = state.speed;
      if (unlocked) renderBrush();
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
    $('nova').hidden = !status;
    view.showBuilder(status?.stroke);
    if (!status) {
      $('novaCursor').hidden = true;
      return;
    }
    const stroke = status.stroke;
    $('nova').classList.toggle('paused', !!status.paused);
    const text = status.paused
      ? `Paused · ${pauseLabel(status.paused)}`
      : stroke
        ? `${stroke.label} · ${stroke.index}/${stroke.total}`
        : status.planning
          ? 'Planning…'
          : '';
    $('novaActivity').hidden = !text;
    if ($('novaActivity').textContent !== text) $('novaActivity').textContent = text;
    $('nova').title = `Nova · ${text || status.report?.actions[0] || 'AI Autopilot'}`;
    $('nova').setAttribute('aria-describedby', text ? 'novaActivity' : 'novaTimer');
  },
  onMove(msg) {
    if (msg.op === 'pilotRejected') {
      if (msg.command === 'district') growth.receive({ error: msg.error });
      else notify(msg.error);
      return;
    }
    // Keep the camera and active tools intact while the other player builds.
    const next = City.load(msg.save);
    const unlocked = TOOLS.some((t) => city.peak < t.unlock && next.peak >= t.unlock);
    city = next;
    view.city = next;
    speed = msg.speed;
    view.needsFrame = true;
    if (unlocked) renderBrush();
    saveSolo();
    update();
    if (msg.command === 'plan') notify(msg.paused || `Nova · ${msg.report.actions[0]}`);
    else if (msg.command === 'district') growth.receive({ built: true });
    else if (msg.command === 'undo') notify('Build undone · cost refunded');
    else if (Number.isInteger(msg.tool)) {
      effects.play(msg.tool);
      if (msg.command === 'build') notify(`${TOOLS[msg.tool].name} · −${cash(msg.cost)}`);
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
      ($('awayToggle').disabled ? $('awayMode') : $('awayToggle'))?.focus({ preventScroll: true });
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
    `${plan.name} ${plan.recovery ? 'built' : 'zoned'} · −${cash(plan.cost)} · Ctrl Z to undo`,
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
    if (!silent) notify('City saved in this browser');
  } catch {
    notify('Could not save. Check available browser storage.');
  }
}
function refreshReport() {
  if (panel === 'funding') showFunding(city, room.leader);
  if (panel === 'trends') showTrends(city);
}
function setPolicy(key, value) {
  const res = session.setPolicy(key, value);
  if (res.remote) return;
  if (!res.ok) return notify('Check the service level or outstanding bond.');
  dirty = true;
  save(true);
  update();
}
function update() {
  refreshReport();
  if (away.active && dirty && !away.locked && !room.state) saveSolo();
  $('grow').classList.toggle('away-on', away.active);
  $('grow').classList.toggle('away-paused', !!away.status?.paused);
  const shortage = city.stats.pop > Math.min(city.stats.power, city.stats.water);
  $('grow').classList.toggle('shortage', shortage);
  $('grow').querySelector('span').textContent = shortage ? 'Resolve growth' : 'Grow city';
  $('grow').title = shortage
    ? 'Resolve growth · Preview a capacity fix'
    : away.active
      ? `Grow city · AI Autopilot: ${away.label}`
      : 'Grow city with Nova';
  $('grow').setAttribute('aria-label', $('grow').title);
  const s = city.stats;
  $('name').textContent = city.name;
  document.title = `Cityscape · ${city.name}`;
  $('rank').textContent = rank(city.peak);
  $('funds').textContent = cash(city.money);
  $('net').textContent = net(s.net) + ' / mo';
  $('net').style.color = s.net < 0 ? '#ff937e' : '';
  $('pop').textContent = fmt(s.pop);
  $('happy').textContent = s.happy + '%';
  $('date').textContent = `${months[city.month % 12]} ${2026 + Math.floor(city.month / 12)}`;
  s.demand.forEach((v, i) => ($('d' + i).style.width = v + '%'));
  $('demand').setAttribute(
    'aria-label',
    `Zone demand: residential ${s.demand[0]}%, commercial ${s.demand[1]}%, industrial ${s.demand[2]}%`,
  );
  each('[data-mode]', (el) => press(el, el.dataset.mode === view.mode));
  each('[data-speed]', (el) => press(el, +el.dataset.speed === speed));
  each('[data-speed],#tax', (el) => (el.disabled = !room.leader));
  $('rotL').disabled = $('rotR').disabled = view.mode === '2D';
  if (panel === 'inspect' && $('lotStatus'))
    $('lotStatus').textContent = city.zoneStatus(inspected);
  if (panel === 'budget') {
    $('tax').value = city.tax;
    $('accounts').innerHTML = accounts(city);
    $('supply').innerHTML = supply(city);
    $('rate').textContent = city.tax + '%';
  }
  if (
    ['demandInfo', 'milestones', 'inspect', 'services'].includes(panel) &&
    !$('panel').contains(document.activeElement)
  )
    renderPanel();
}
function advance() {
  if (away.active) {
    away.edit('tick');
    return;
  }
  const before = city.peak,
    old = city.stats;
  city.tick();
  dirty = true;
  for (const t of TOOLS)
    if (before < t.unlock && city.peak >= t.unlock) {
      notify(`${t.name} unlocked at ${fmt(t.unlock)} residents!`);
      renderBrush();
    }
  if (old.pop <= old.water && city.stats.pop > city.stats.water)
    notify('Growth paused: not enough water. Choose Resolve growth for a fix.');
  else if (old.pop <= old.power && city.stats.pop > city.stats.power)
    notify('Growth paused: not enough power. Choose Resolve growth for a fix.');
  update();
}
function setSpeed(v) {
  const res = session.setSpeed(v);
  if (res.error) return notify(res.error);
  if (res.rememberPrior && v) priorSpeed = v;
  if (res.remote) return;
  speed = v;
  update();
}
function clearDensityPreview() {
  if (!densityDraft) return;
  view.densityTypes = null;
  view.layers(priorLayer);
  priorLayer = null;
  densityDraft = null;
}
function closePanel(focus = false) {
  clearDensityPreview();
  if (panel === 'growth') growth.reset();
  if (panel === 'regions') atlas = null;
  panel = '';
  $('panel').hidden = true;
  $('panel').replaceChildren();
  if (inspected >= 0) {
    inspected = -1;
    view.highlight([], 0);
  }
  if (focus && previousButton?.isConnected) previousButton.focus();
}
function renderPanel() {
  const [title, body] =
    panel === 'bridgeStyles'
      ? bridgePanel(bridgeStyle)
      : panel === 'regionGate'
        ? [
            'Regions',
            `<p>Turn off Autopilot to switch cities safely. Your current city and all completed work will be saved. You can turn Nova back on in any city.</p><button id="stopForRegions" class="primary">Turn off Autopilot &amp; open Regions</button>`,
          ]
        : panel === 'regions'
          ? regionalPanel(atlas, selectedSlot)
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
                    : panelMarkup(panel, city, view, inspected, saved);
  const p = $('panel');
  p.classList.toggle('atlas-panel', panel === 'regions');
  if (panel === 'bridgeStyles') p.setAttribute('role', 'dialog');
  else p.removeAttribute('role');
  p.innerHTML = `<h2 id="heading">${title}${button('close', 'X', 'Close')}</h2>` + body;
  p.hidden = false;
  if (panel === 'regions') {
    $('note').hidden = true;
    paintThumbnails(atlas);
  }
  p.setAttribute('aria-labelledby', 'heading');
  if (panel === 'settings') {
    renderMusic();
    $('effectsVolume').value = Math.round(effects.volume * 100);
    $('harbor').checked = effects.ambient;
  }
  refreshReport();
  if (panel === 'away') away.render();
  if ($('awayLabel')) away.refreshClock(true);
  if (panel === 'cityMenu') $('newName').value = city.name;
  if (panel === 'multiplayer') room.refresh();
  if (panel === 'budget') $('tax').disabled = !room.leader;
}
function openPanel(name) {
  if (panel === 'centerPlan') clearDensityPreview();
  if (['regions', 'newCity', 'centerPlan'].includes(name) && room.socket)
    return notify('Return to solo play to manage your region.');
  if (name === 'regions') {
    if (!away.active) return showAtlas();
    name = 'regionGate';
  }
  if (name === 'centerPlan' && !away.active) {
    priorLayer = view.layer;
    prepareDensity(false);
  }

  if (name === 'away' && room.socket)
    return notify('Leave the shared room to use Autopilot in your solo city.');
  if (away.active && ['multiplayer', 'newCity', 'regions', 'centerPlan'].includes(name)) {
    name = 'away';
    notify('Turn off Autopilot before switching cities or rezoning.');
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
  $('panel').scrollTop = 0;
  $('close').focus({ preventScroll: true });
}
function toggle(name) {
  if (panel === name) closePanel();
  else openPanel(name);
}
let handActive = false;
function handMode(enabled) {
  handActive = enabled;
  press($('hand'), enabled);
  drag = null;
  keyboardTile = -1;
  hidePreview();
  renderBrush();
}
let layerBefore = null;
let bridgeStyle = 0;
let bend = 0,
  footprintSize = 1;
const singleSite = () => footprintSize > 1 || (tool >= 23 && tool <= 28);
const canBend = () => isRoadType(tool) || [17, 19, 36, 46].includes(tool);
const stroke = (start, end) =>
  singleSite()
    ? [end]
    : bend && canBend()
      ? curvedFootprint(start, end, bend)
      : footprint(tool, start, end);
function drawingMode(value) {
  bend = value;
  hidePreview();
  renderBrush();
  if (drag?.kind === 'build') preview(view.tile(drag.x, drag.y), drag.x, drag.y);
}
function shapeControls() {
  if (sizesFor(tool).length > 1 || singleSite())
    return `<div class="path-mode" role="group" aria-label="Site size">${sizesFor(tool)
      .map(
        (size) =>
          `<button data-size="${size}" aria-pressed="${size === footprintSize}">${size}×${size}</button>`,
      )
      .join('')}</div>`;
  if (!canBend()) return '';
  return `<div class="path-mode" aria-label="Route shape" role="group">
  <button id="gridPath" aria-pressed="${!bend}" title="Straight runs">${icon('CornerDownRight', 15)}Grid</button>
  <button id="curvePath" aria-pressed="${!!bend}" title="Curve (C)">${icon('Spline', 15)}Curve</button>
  <button id="flipPath" ${!bend ? 'disabled' : ''} title="Flip curve (F)" aria-label="Flip curve">${icon('FlipHorizontal2', 16)}</button></div>`;
}
const shelves = [
  ['Education', [8, 27, 28, 42]],
  ['Civic', [38, 39, 40, 41]],
  ['Attractions', [43, 44, 45]],
  ['Transport', [23, 24, 25, 9]],
];
const serviceTools = shelves.flatMap((row) => row[1]);
const utilityTools = [6, 7, 21, 22];
const roadTools = [1, 12, 13, 14, 15],
  transitTools = [16, 17, 36, 46, 18, 19, 20, 37];
function renderBrush() {
  const el = $('brush');
  const focused = el.contains(document.activeElement) ? document.activeElement : null;
  const previousGroup = document.querySelector('[data-group][aria-pressed="true"]');
  press($('hand'), handActive);
  const group =
    zoneGroup(tool) ||
    (roadTools.includes(tool)
      ? 1
      : transitTools.includes(tool)
        ? 16
        : utilityTools.includes(tool)
          ? 6
          : serviceTools.includes(tool)
            ? 8
            : tool === 26
              ? 5
              : tool);
  el.classList.toggle('services', group === 8 || group === 16);
  el.classList.toggle('shelves', group === 8);
  each('[data-group]', (btn) => press(btn, !handActive && +btn.dataset.group === group));
  canvas.classList.toggle('building', tool !== null && !handActive);
  view.grid.visible = tool !== null && !handActive;
  view.needsFrame = true;
  el.hidden = tool === null || handActive;
  if (tool === null || handActive) {
    if (focused) previousGroup?.focus({ preventScroll: true });
    el.replaceChildren();
    return;
  }
  const options = {
    1: roadTools,
    16: transitTools,
    ...densities,
    5: [5, 26],
    6: utilityTools,
    8: shelves.find((row) => row[1].includes(tool))?.[1],
  }[group];
  const t = TOOLS[tool];
  const hint = [10, 11, 35].includes(tool)
    ? `${t.description} · Zone adjacent lots or a 2×2 block to grow taller towers.`
    : isZone(tool)
      ? `${t.description} · Opens in 2–4 months with roads and utilities.`
      : singleSite()
        ? `${footprintSize}×${footprintSize} · ${cash(siteCost(t, footprintSize))} · ${siteDescription(t, footprintSize)}`
        : t.description;
  const categories =
    group === 8
      ? `<div class="shelf">${shelves.map(([name, items]) => `<button data-first="${items[0]}" data-shelf="${name}" aria-pressed="${items.includes(tool)}">${name}</button>`).join('')}</div>`
      : '';
  el.innerHTML =
    categories +
    (options
      ? options.map((k) => toolOption(city, k, tool)).join('')
      : `<div class="info">${t.name} · ${cash(t.cost)} / tile<small>${tool === 1 ? 'Drag to draw · Bridges $25' : tool === 0 ? 'Drag to clear lots' : 'Drag to plant parks'}</small></div>`) +
    button('undo', 'Undo2', 'Undo last build (Ctrl Z)') +
    button('cancel', 'X', 'Finish building (Esc)') +
    shapeControls() +
    (isBridgeTool(tool)
      ? `<div class="hint with-bridge">${bridgeButton(bridgeStyle)}<span class="tool-description">${hint}</span></div>`
      : options
        ? `<div class="hint">${hint}</div>`
        : '');
  // Replacing the tool palette must not strand keyboard focus on the page body.
  if (focused) {
    const target = focused.id
      ? el.querySelector(`#${focused.id}`)
      : focused.dataset.size
        ? el.querySelector(`[data-size="${footprintSize}"]`)
        : focused.dataset.shelf
          ? el.querySelector('[data-shelf][aria-pressed="true"]')
          : null;
    (target || el.querySelector('[data-tool][aria-pressed="true"]') || canvas).focus({
      preventScroll: true,
    });
  }
}
function select(k) {
  if (k !== null && city.peak < TOOLS[k].unlock) {
    notify(`Reach ${fmt(TOOLS[k].unlock)} residents to unlock ${TOOLS[k].name}.`);
    return;
  }
  if (k !== null) closePanel();
  if ([19, 20, 37].includes(k)) cutaway(true);
  else if (k !== 0 && underground.visible) cutaway(false);
  if (transitTools.includes(k)) {
    if (layerBefore === null) layerBefore = view.layer || '';
    view.layers('transit');
  } else if (layerBefore !== null) {
    view.layers(layerBefore);
    layerBefore = null;
  }
  handActive = false;
  tool = k;
  footprintSize = sizesFor(k)[0];
  drag = null;
  hover = -1;
  keyboardTile = -1;
  hidePreview();
  renderBrush();
}
function group(k) {
  if (document.querySelector(`[data-group="${k}"]`).getAttribute('aria-pressed') === 'true')
    select(null);
  else if (k === 8 && city.peak < TOOLS[8].unlock) toggle('services');
  else select(k);
}
function undo() {
  const res = session.undo();
  if (!res.remote) {
    if (res.ok) {
      dirty = true;
      notify('Build undone · cost refunded');
      update();
    } else notify('No builds to undo');
  }
  hidePreview();
}
function build(target, indices) {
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
    if (style && !result.cost) notify(`Bridge updated · ${BRIDGE_STYLES[style]}`);
    else if (upgrading) notify(`Road upgraded to ${TOOLS[target].name} · −${cash(result.cost)}`);
    else if (isZone(target)) {
      const blocked = result.tiles.find((i) => city.constructionBlocker(i));
      const message =
        blocked !== undefined
          ? city.constructionBlocker(blocked)
          : speed
            ? 'Buildings open in 2–4 months'
            : 'Resume time to start construction';
      notify(
        `${result.tiles.length} ${result.tiles.length === 1 ? 'lot' : 'lots'} zoned · ${message}`,
      );
    } else
      notify(
        `${result.tiles.length} ${result.tiles.length === 1 ? 'tile' : 'tiles'} ${target === 0 ? 'cleared' : 'built'} · −${cash(result.cost)}`,
      );
  }
  hidePreview();
}
function inspect(i) {
  if (i < 0) return;
  inspected = i;
  openPanel('inspect');
  view.highlight(towerSite(towerParcels(city), i)?.tiles ?? wholeSite(city, i), 0xffce47);
}
function mini() {
  miniClick = drawMini($('radar'), view, $('mini').classList.contains('large'));
}
function prepareDensity(infill) {
  densityDraft = centerPlan(city, infill);
  view.densityTypes = densityDraft.types;
  view.layers('density');
}
function densityMarkup() {
  const { cost, up, down, residents } = densityDraft;
  return [
    'Downtown density',
    `<p>Preview a dense center, a mid-rise belt and low-density outskirts. Uses stay the same: homes remain homes, shops remain shops.</p>
    <div class="ramp density"></div><small>Green: low · Blue: medium · Purple: high</small>
    <label class="line">Only raise density <input type="checkbox" id="onlyRaise" ${densityDraft.infill ? 'checked' : ''}></label>
    <div class="line">Upzone<b>${fmt(up)} lots</b></div><div class="line">Downzone<b>${fmt(down)} lots</b></div>
    <p class="warning">${up + down ? `Rebuilding vacates ${fmt(up + down)} lots, displacing ${fmt(residents)} residents. New buildings need road access, utilities and 2–4 game months.` : 'No changes needed.'}</p>
    <button id="applyDensity" class="primary" ${cost > city.money || !cost ? 'disabled' : ''}>Rezone · ${cash(cost)}</button>
    ${cost > city.money ? '<p>Not enough funds.</p>' : ''}<button class="row" id="cancelDensity">Cancel preview</button>`,
  ];
}
async function showAtlas(starter) {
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
    $('close').focus({ preventScroll: true });
  } catch (error) {
    closePanel();
    notify(error.message || 'Could not load city maps.');
  }
}
function switchCity(next) {
  closePanel();
  loadSession(next, 1, 0);
  saved = true;
  dirty = false;
  update();
  canvas.focus({ preventScroll: true });
  notify(`Now playing ${city.name}`);
}
function manageRegion(operation) {
  if (panel !== 'regions' || room.socket || away.active) return;
  try {
    operation();
  } catch (error) {
    $('regionError').textContent = error.message;
  }
}
function fresh(starter) {
  return showAtlas(starter);
}
function rotate(dir) {
  view.turn(dir * (view.mode === 'ISO' ? Math.PI / 2 : Math.PI / 8));
}
const actions = {
  stopForRegions: () => away.toggle(),
  atlasOpen: () => toggle('regions'),
  closeAtlas: () => closePanel(true),
  createLocal: () => {
    $('regionNameForm').hidden = true;
    const form = $('localCityForm');
    form.hidden = !form.hidden;
    if (!form.hidden) $('localCityName').focus();
  },
  createRegion: () => {
    $('localCityForm').hidden = true;
    const form = $('regionNameForm');
    form.hidden = !form.hidden;
    if (!form.hidden) $('regionName').focus();
  },
  visitCity: () => manageRegion(() => switchCity(atlas.visit(selectedSlot))),
  applyDensity: () => {
    const error = applyCenterPlan(city, densityDraft);
    if (error) return notify(error);
    closePanel();
    dirty = true;
    save(true);
    update();
    notify('Density plan applied · Ctrl Z to undo');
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
      document.querySelector('[data-bridge][aria-pressed="true"]').focus();
  },
  music: async () => {
    await music.toggle();
    if (music.enabled && music.active)
      notify(
        music.muted || !music.volume
          ? 'Music is muted. Adjust the volume in Settings.'
          : `Now playing: ${score[music.index].title} · Volume in Settings`,
      );
  },
  scorePlay: () => music.toggle(),
  scoreMute: () => music.mix(music.volume, !music.muted),
  nextTrack: () => {
    music.select((music.index + 1) % score.length);
    if (!music.enabled) music.toggle();
  },
  lightCycle: () => {
    lighting({ day: 'sunset', sunset: 'night', night: 'day' }[view.lighting]);
    savePreferences();
  },
  borrow: () => {
    setPolicy('bond', true);
    $('borrowTerms').open = false;
    $('close').focus({ preventScroll: true });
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
    if (!Number.isInteger(idx)) return;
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
  bot: () => room.send('bot', { value: !room.state.bot }),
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
  save: () => {
    save();
    renderPanel();
  },
  starter: () => fresh(true),
  empty: () => fresh(false),
  enlarge: () => {
    const big = $('mini').classList.toggle('large');
    $('enlarge').innerHTML = icon(big ? 'Minimize2' : 'Maximize2');
    $('enlarge').setAttribute('aria-label', big ? 'Shrink map' : 'Expand map');
    mini();
  },
  clearTile: () => {
    build(0, [inspected]);
    closePanel();
  },
};
$('hud').addEventListener('click', (e) => {
  const btn = e.target.closest('button');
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
  if (d.slot) {
    manageRegion(() => {
      selectedSlot = d.slot;
      renderPanel();
      document.querySelector(`[data-slot="${d.slot}"]`).focus({ preventScroll: true });
    });
    return;
  }
  if (d.link) {
    if (btn.getAttribute('aria-disabled') === 'true') return;
    manageRegion(() => {
      city = atlas.link(selectedSlot, d.link);
      view.city = city;
      saved = true;
      dirty = false;
      update();
      renderPanel();
      document.querySelector(`[data-link="${d.link}"]`).focus({ preventScroll: true });
    });
    return;
  }
  if (d.report) {
    openPanel(d.report);
    document.querySelector(`[data-report="${d.report}"]`).focus({ preventScroll: true });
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
    notify(btn.textContent.replace('→', ''));
  } else if (d.open) toggle(d.open);
  else if ('group' in d) group(+d.group);
  else if ('speed' in d) setSpeed(+d.speed);
  else if ('mode' in d) {
    if (underground.visible) cutaway(false);
    view.setMode(d.mode);
    hidePreview();
    update();
  } else if ('layer' in d) {
    cutaway(d.layer === 'underground');
    view.layers(d.layer === 'underground' ? '' : d.layer);
    if (d.layer === 'underground') closePanel();
    else renderPanel();
  } else if ('place' in d) {
    const [x, z, zoom] =
      geographies[city.terrainId]?.places[Number(d.place)]?.slice(1) ??
      [
        [79.85, 79.25, 1],
        [23, 35, 0.72],
        [22, 66, 0.84],
        [126, 125, 0.72],
      ][Number(d.place)];
    view.home();
    view.zoom = zoom;
    view.move(x, z);
    closePanel();
  } else if ('first' in d) select(+d.first);
  else if ('tool' in d) select(+d.tool);
  else actions[btn.id]?.();
});
$('hud').addEventListener('submit', (e) => {
  e.preventDefault();
  if (e.target.id === 'localCityForm')
    return manageRegion(() =>
      switchCity(atlas.addCity($('localCityName').value, $('localTerrain').value)),
    );
  if (e.target.id === 'regionNameForm')
    return manageRegion(() => switchCity(atlas.addRegion($('regionName').value)));
  if (e.target.id === 'pilotRestart') return away.continueAfterRestart();
  const name = $('newName').value.trim();
  if (!name) {
    notify('Enter a city name first.');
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
  save(true);
});
$('hud').addEventListener('input', (e) => {
  const t = e.target;
  if (t.id === 'onlyRaise') {
    prepareDensity(t.checked);
    renderPanel();
    $('onlyRaise').focus();
    return;
  }
  if (t.id === 'chooseRegion')
    return manageRegion(() => switchCity(atlas.changeRegion(Number(t.value))));
  if (t.dataset.policy) {
    setPolicy(t.dataset.policy, t.type === 'checkbox' ? t.checked : Number(t.value));
    return;
  }
  if (t.id === 'trendMetric') {
    refreshReport();
    return;
  }
  if (t.id === 'tax') {
    const res = session.setTax(+t.value);
    if (res.remote) {
      if (res.sent) $('rate').textContent = t.value + '%';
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
    effects.ambient = $('harbor').checked;
    effects.setVolume(Number($('effectsVolume').value) / 100);
    effects.update(view);
    savePreferences();
    return;
  }
  if (t.id === 'quality') {
    view.detail = t.value;
    view.resize();
    $('blur').disabled = t.value === 'low';
  } else if (t.id === 'lighting') lighting(t.value);
  else if (t.id === 'blur') view.doBlur = t.checked;
  else if (t.id === 'motion') view.reduced = t.checked;
  else if (t.id === 'shortcuts') view.shortcuts = t.checked;
  else return;
  view.needsFrame = true;
  savePreferences();
});
function savePreferences() {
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
    notify('Preferences will last until you reload.');
  }
}
$('radar').addEventListener('pointerdown', (e) => {
  miniClick?.(e.offsetX, e.offsetY);
  if ($('mini').classList.contains('large')) actions.enlarge();
});

function hidePreview() {
  $('preview').hidden = true;
  view.highlight([], 0);
  hover = -1;
}
function preview(i, x, y) {
  if (handActive || tool === null || i < 0) return hidePreview();
  const el = $('preview');
  if (i !== hover || el.hidden) {
    const ids = stroke(drag?.kind === 'build' ? drag.start : i, i);
    const result = city.quote(tool, ids, footprintSize, isBridgeTool(tool) ? bridgeStyle : 0);
    hover = i;
    el.hidden = false;
    const bridgeCount = isBridgeTool(tool)
      ? result.tiles.filter((index) => city.terrain.water(index % N, Math.floor(index / N))).length
      : 0;
    const crossings = result.tiles.filter((idx) =>
      tool === TILE.RAIL || tool === TILE.HIGH_SPEED
        ? isRoadType(city.type[idx])
        : isRoadType(tool) && city.type[idx] === TILE.RAIL,
    ).length;
    const upgrading =
      isRoadType(tool) &&
      result.tiles.some((j) => isRoadType(city.type[j]) && city.type[j] !== tool);
    const rezone = isZone(tool) && result.tiles.some((j) => isZone(city.type[j]));
    const label = result.cleared.length
      ? `Clear ${result.cleared.length} · ${cash(result.cleared.length * 5)} + road · Total`
      : rezone
        ? `Rezone ${result.tiles.length} lots`
        : upgrading
          ? `Upgrade to ${TOOLS[tool].name}`
          : crossings
            ? `Road over rail · ${crossings} crossing${crossings === 1 ? '' : 's'}`
            : bridgeCount
              ? `${TOOLS[tool].name} · ${bridgeCount} bridge tile${bridgeCount === 1 ? '' : 's'}`
              : TOOLS[tool].name;
    const finish = bridgeCount && bridgeStyle ? ` · ${BRIDGE_STYLES[bridgeStyle]}` : '';
    el.textContent = result.error || `${label}${finish} · ${cash(result.cost)}`;
    view.highlight(
      result.tiles.length ? result.tiles : ids,
      result.error ? 0xff4c39 : zoneColors[tool],
      result.cleared,
    );
  }
  el.style.left = clamp(x + 19, 5, view.w - el.offsetWidth - 8) + 'px';
  el.style.top = clamp(y + 17, 5, view.h - el.offsetHeight - 5) + 'px';
}
canvas.oncontextmenu = (e) => e.preventDefault();
canvas.addEventListener(
  'wheel',
  (e) => {
    e.preventDefault();
    view.scale(Math.exp(-clamp(e.deltaY, -150, 150) * 0.00175), e.clientX, e.clientY);
    if (tool !== null) preview(view.tile(e.clientX, e.clientY), e.clientX, e.clientY);
  },
  { passive: false },
);
function gesture() {
  const [a, b] = [...pointers.values()];
  return {
    x: (a.x + b.x) / 2,
    y: (a.y + b.y) / 2,
    d: Math.max(1, Math.hypot(b.x - a.x, b.y - a.y)),
  };
}
canvas.addEventListener('pointerdown', (e) => {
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
  drag = { kind, x, y, x0: x, y0: y, moved: false, wasOpen, start: view.tile(x, y) };
  if (kind === 'build') preview(drag.start, x, y);
});
canvas.addEventListener('pointermove', (e) => {
  const { clientX: x, clientY: y, pointerId: id } = e;
  if (pointers.has(id)) pointers.set(id, { x, y });
  if (pinch && pointers.size > 1) {
    const now = gesture();
    const a = view.point(pinch.x, pinch.y),
      b = view.point(now.x, now.y);
    view.move(view.x + a.x - b.x, view.z + a.z - b.z);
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
      const speed = handActive ? 1.55 : 1;
      view.move(view.x + (prev.x - next.x) * speed, view.z + (prev.z - next.z) * speed);
    }
    drag.x = x;
    drag.y = y;
  }
  if (tool !== null && (!drag || drag.kind === 'build')) preview(view.tile(x, y), x, y);
});
canvas.addEventListener('pointerup', (e) => {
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

function keyDown(e) {
  if (away.locked) return;
  const k = e.key.toLowerCase();
  if (panel === 'bridgeStyles' && k === 'tab') {
    const buttons = [...$('panel').querySelectorAll('button')];
    const current = buttons.indexOf(document.activeElement);
    const offset = e.shiftKey ? -1 : 1;
    e.preventDefault();
    buttons[(current + offset + buttons.length) % buttons.length].focus();
    return;
  }
  if (k === 'escape') {
    if (panel) closePanel(true);
    else if (handActive) handMode(false);
    else select(null);
    return;
  }
  if (
    e.target.matches('input,select,textarea') ||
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
  if (k === 'p' && !e.repeat) return actions.hand();
  if (k === 'u' && !e.repeat) {
    closePanel();
    cutaway(!underground.visible);
    return;
  }
  if (k === 'c' && canBend() && !e.repeat) return drawingMode(bend ? 0 : 1);
  if (k === 'f' && bend && canBend() && !e.repeat) return drawingMode(-bend);
  if (k === ' ' && e.target.matches('button') && e.target.matches(':focus-visible')) return;
  if (k === ' ') {
    e.preventDefault();
    if (!e.repeat) setSpeed(speed ? 0 : priorSpeed);
  } else if (/^[0-9]$/.test(k)) {
    group(groups[(+k + 9) % 10]);
    document
      .querySelector('#brush [data-tool][aria-pressed="true"]')
      ?.focus({ preventScroll: true });
  } else if (k === '+' || k === '=') actions.plus();
  else if (k === '-') actions.minus();
  else if (k === 'q' || k === 'e') rotate(k === 'q' ? -1 : 1);
  else if (k === 'm' && !e.repeat) actions.music();
  else if (k === 'l') actions.lightCycle();
  else if (k === 'h') view.home();
  else if (k === 'pageup' || k === 'pagedown') view.turn(0, k === 'pageup' ? -0.12 : 0.12);
  else if ('wasd'.includes(k)) held.add(k);
  else if (k.startsWith('arrow')) {
    e.preventDefault();
    const dx = Number(k === 'arrowright') - Number(k === 'arrowleft'),
      dz = Number(k === 'arrowdown') - Number(k === 'arrowup');
    if (e.target === $('radar')) view.pan(dx * 2, dz * 2);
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
  } else if (k === 'enter' && e.target === canvas) {
    const i = keyboardTile >= 0 ? keyboardTile : view.tile(view.w / 2, view.h / 2);
    if (handActive) return;
    if (tool !== null) build(tool, [i]);
    else inspect(i);
  }
}
window.addEventListener('keydown', keyDown);
window.addEventListener('keyup', (e) => held.delete(e.key.toLowerCase()));
window.addEventListener('blur', () => held.clear());
window.addEventListener('resize', () => {
  view.resize();
  mapKey = '';
});
function handoff() {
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
  lastSave = last;
function loop(now) {
  const delta = Math.max(0, Math.min(0.5, (now - last) / 1000));
  last = now;
  view.stepTurn(delta);
  if (held.size) {
    const amount = view.span * delta * (handActive ? 0.94 : 0.52);
    view.pan((held.has('d') - held.has('a')) * amount, (held.has('s') - held.has('w')) * amount);
  }
  if (!document.hidden && !away.locked && !['regions', 'preparing', 'centerPlan'].includes(panel)) {
    if (away.active) away.refreshClock();
    progress += (delta * [0, 1, 4, 12][speed]) / 18;
    if (room.state) progress = Math.min(1, progress);
    else if (progress >= 1) {
      progress -= 1;
      advance();
    }
    $('progress').style.setProperty('--day', `${Math.floor(progress * 100)}%`);
    if (!view.reduced && speed) elapsed += delta * [0, 1, 1.7, 2.5][speed];
  }
  if (dirty && now - lastSave > 8000) {
    save(true);
    lastSave = now;
  }
  if (
    view.cameraDirty ||
    view.needsFrame ||
    view.rev !== city.revision ||
    now - frame > 1000 / 40
  ) {
    view.drawBuilder(now, $('novaCursor'));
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
    }
  }
  requestAnimationFrame(loop);
}
update();
renderBrush();
loop(last);
function openBlueprint() {
  const layout = new URLSearchParams(location.hash.slice(1)).get('district');
  if (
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
function openRegionLink() {
  if (location.hash !== '#regions' || away.locked || document.hidden || room.socket) return false;
  history.replaceState(null, '', location.pathname + location.search);
  openPanel('regions');
  return true;
}
window.addEventListener('hashchange', () => openRegionLink() || openBlueprint());
if (away.active) away.resume();
else if (room.code) openPanel('multiplayer');
else if (!openRegionLink()) openBlueprint();
