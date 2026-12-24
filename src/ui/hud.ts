import { geographies } from '../shared/geography.ts';
import {
  civicLayers,
  layerKey,
  zoneScores,
  reportNav,
  policyPanel,
  trendsPanel,
} from './reports.ts';
import { siteSize, siteDescription } from '../shared/sites.ts';
import { densities, zoneGroup, housing, employment } from '../shared/zoning.ts';
import { BRIDGE_STYLES } from '../shared/bridgeStyles.ts';
import { score } from '../audio/music.ts';
import { towerParcels, towerSite } from '../render/buildings/towerParcels.ts';
import { isHillTunnel } from '../render/transport/gradedRoad.ts';
import {
  createElement,
  ChevronDown,
  Pause,
  Play,
  Settings,
  Layers3,
  Map,
  Box,
  Hand,
  Plus,
  Minus,
  RotateCw,
  RotateCcw,
  ChartNoAxesCombined,
  Trophy,
  X,
  Undo2,
  Lock,
  Zap,
  Droplets,
  School,
  BusFront,
  Check,
  Save,
  CircleHelp,
  ChevronRight,
  Target,
  House,
  Building2,
  Maximize2,
  Minimize2,
  Sun,
  Sunset,
  MoonStar,
  Music2,
  Volume2,
  VolumeX,
  SkipForward,
  AudioLines,
  Trees,
  UsersRound,
  UserPlus,
  Copy,
  LogOut,
  ChevronsUp,
  ChevronsDown,
  ArrowRight,
  Route,
  Bus,
  TrainFront,
  TrainFrontTunnel,
  TrainTrack,
  Milestone,
  ArrowRightLeft,
  Construction,
  Atom,
  Factory,
  Spline,
  CornerDownRight,
  FlipHorizontal2,
  Gauge,
  BetweenVerticalStart,
  Hospital,
  Flame,
  Shield,
  Library,
  PawPrint,
  Landmark,
  Sparkles,
  Anchor,
  Plane,
  Container,
  Umbrella,
  GraduationCap,
  University,
  Waypoints,
  Camera,
  Download,
  Upload,
  History,
} from 'lucide';
import { art, mixedIcon } from './art.ts';
import { N, terrainOf } from '../shared/world.ts';
import { TOOLS, TILE, isZone, isRoadType } from '../shared/sim.ts';
import { MILESTONES } from '../shared/catalog.ts';
import type { EarlierSave } from '../session/saves.ts';
import type { City } from '../shared/sim.ts';

const icons = {
  ChevronDown,
  Pause,
  Play,
  Settings,
  Layers3,
  Map,
  Box,
  Hand,
  Plus,
  Minus,
  RotateCw,
  RotateCcw,
  ChartNoAxesCombined,
  Trophy,
  X,
  Undo2,
  Lock,
  Zap,
  Droplets,
  School,
  BusFront,
  Check,
  Save,
  CircleHelp,
  ChevronRight,
  Target,
  House,
  Building2,
  Maximize2,
  Minimize2,
  Sun,
  Sunset,
  MoonStar,
  Music2,
  Volume2,
  VolumeX,
  SkipForward,
  AudioLines,
  Trees,
  UsersRound,
  UserPlus,
  Copy,
  LogOut,
  ChevronsUp,
  ChevronsDown,
  ArrowRight,
  Route,
  Bus,
  TrainFront,
  TrainFrontTunnel,
  TrainTrack,
  Milestone,
  ArrowRightLeft,
  Construction,
  Atom,
  Factory,
  Spline,
  CornerDownRight,
  FlipHorizontal2,
  Gauge,
  BetweenVerticalStart,
  Hospital,
  Flame,
  Shield,
  Library,
  PawPrint,
  Landmark,
  Sparkles,
  Anchor,
  Plane,
  Container,
  Umbrella,
  GraduationCap,
  University,
  Waypoints,
  Camera,
  Download,
  Upload,
  History,
};
export type IconName = keyof typeof icons;

export interface PanelView {
  readonly lighting: string;
  readonly detail: string;
  readonly doBlur: boolean;
  readonly reduced: boolean;
  readonly mode: string;
  readonly shortcuts?: boolean;
  readonly layer?: string;
}

export const icon = (key: IconName, size = 20): string =>
  createElement(icons[key], {
    width: size,
    height: size,
    'stroke-width': 2.2,
    'aria-hidden': 'true',
  }).outerHTML;
export const $ = (id: string): HTMLElement | null => document.getElementById(id);
export const fmt = (n: number): string => n.toLocaleString('en-US');
export const cash = (n: number): string => (n < 0 ? '−' : '') + '$' + fmt(Math.abs(n));
export const net = (n: number): string => (n > 0 ? '+' : '') + cash(n);
export const groups: number[] = [1, 2, 3, 4, 33, 5, 6, 8, 16, 0];
export const labels: string[] = [
  'Bulldoze',
  'Roads',
  'Homes',
  'Shops',
  'Industry',
  'Parks',
  'Utilities',
  '',
  'Services',
];
labels[16] = 'Transit';
labels[33] = 'Mixed use';
export const ranks: readonly (readonly [number, string])[] = [
  [0, 'Settlement'],
  [1000, 'Small town'],
  [6500, 'Town'],
  [16000, 'Small city'],
  [35000, 'City'],
  [55000, 'Large city'],
  [150000, 'Metropolis'],
  [1000000, 'Megacity'],
];
/** Months until the money runs out, or null when the city isn’t losing money. */
export const monthsOfMoneyLeft = (city: City): number | null =>
  city.stats.net < 0 ? Math.floor(Math.max(0, city.money) / -city.stats.net) : null;
export const rank = (n: number): string =>
  ranks.findLast(([limit]) => n >= limit)?.[1] ?? 'Settlement';
export const button = (id: string, svg: IconName, label: string, cls = ''): string =>
  `<button class="icon ${cls}" id="${id}" title="${label}" aria-label="${label}">${icon(svg)}</button>`;
const statIcons = [
  `<circle cx="20" cy="21" r="16" fill="#d48123"/><circle cx="20" cy="19" r="16" fill="#ffce4a"/><circle cx="20" cy="19" r="12.4" fill="#ffb833" stroke="#ffeb8d" stroke-width="2.2"/><path d="M24.4 14.2C22 11 15 12 15 16c0 4 10 2 10 6.5 0 3.9-7 5-10 1.5M20 10.5v17" fill="none" stroke="#a66119" stroke-width="2.9" stroke-linecap="round"/>`,
  `<g fill="#438cd4"><circle cx="8" cy="16" r="5"/><circle cx="32" cy="16" r="5"/><rect x="0" y="22" width="40" height="10" rx="5"/></g><circle cx="20" cy="12.5" r="7.5" fill="#8ad7ff"/><path d="M7 32c0-15 26-15 26 0q0 3-4 3H11q-4 0-4-3" fill="#66c6fd" stroke="#203049" stroke-width="1.8"/>`,
  `<circle cx="20" cy="21" r="16" fill="#31986a"/><circle cx="20" cy="19" r="16" fill="#63e6a9"/><path d="M14 14v3m12-3v3M13.5 23q6.5 8.5 13 0" stroke="#16543b" fill="none" stroke-width="3" stroke-linecap="round"/>`,
];
const stat = (i: number, id: string, label: string): string =>
  `<button data-open="budget" title="Open city overview" class="stat"><svg aria-hidden="true" viewBox="0 0 40 40">${statIcons[i]}</svg><span><b id="${id}"></b><small ${i === 0 ? 'id="net"' : ''}>${label}</small></span></button>`;
function speedButton(i: number): string {
  const glyph =
    i < 2
      ? icon(i === 0 ? 'Pause' : 'Play', 18)
      : `<svg width="${i === 3 ? 26 : 21}" height="18" viewBox="0 0 ${i * 10 + 1} 16" fill="currentColor" aria-hidden="true">${[...Array(i)].map((_, k) => `<path d="M${k * 10} 2q0-2 2-1l8 6q1.4 1 0 2l-8 6q-2 1-2-1z"/>`).join('')}</svg>`;
  const label = ['Pause', 'Normal speed', 'Fast', 'Fastest'][i];
  return `<button title="${label}" aria-label="${label}" data-speed="${i}">${glyph}</button>`;
}
export function hud(): void {
  const favicon = document.querySelector<HTMLLinkElement>('link[rel=icon]');
  if (favicon) favicon.href = 'data:image/svg+xml,' + encodeURIComponent(art('logo'));
  $('hud')!.innerHTML = `
    <header>
      <button class="surface identity" data-open="cityMenu" title="Your city"><span class="logo">${art('logo')}</span><span><b id="name"></b><small><i></i><span id="rank"></span></small></span>${icon('ChevronDown', 17)}</button>
      <section aria-label="City statistics" class="surface stats">${stat(0, 'funds', '')}${stat(1, 'pop', 'Residents')}${stat(2, 'happy', 'Happiness')}</section>
      <div class="time-group"><section class="surface time" aria-label="Simulation controls"><button id="lightCycle" class="date"><span id="lightIcon"></span><span id="date"></span><i id="progress"></i></button><div class="speeds">${[0, 1, 2, 3].map(speedButton).join('')}</div></section>${button('settings', 'Settings', 'Settings', 'surface')}</div>
    </header>
    ${button('music', 'Music2', 'Play music (M)', 'surface')}
    <nav class="surface modes" aria-label="Camera mode">${(
      [
        ['2D', 'Map', '2D'],
        ['ISO', 'Layers3', 'Iso'],
        ['3D', 'Box', '3D'],
      ] as const
    )
      .map(
        ([mode, sym, label]) =>
          `<button data-mode="${mode}" aria-label="${mode === 'ISO' ? 'Isometric' : mode} view" title="${mode === 'ISO' ? 'Isometric' : mode} view">${icon(sym, 17)}${label}</button>`,
      )
      .join('')}</nav>
    <nav class="surface left tools" aria-label="City tools">${button('budget', 'ChartNoAxesCombined', 'City overview')}${button('layers', 'Layers3', 'Map layers')}${button('milestones', 'Trophy', 'Milestones')}<button id="network" class="icon" title="Multiplayer and AI builder" aria-label="Multiplayer and AI builder">${icon('UsersRound')}<span id="online" hidden></span></button>${button('help', 'CircleHelp', 'How to play')}</nav>
    <button class="surface" id="grow" aria-label="Grow city with Nova" title="Grow city with Nova">${icon('Sparkles', 19)}<span>Grow city</span></button>
    <button id="nova" hidden class="surface" aria-label="Nova · AI Autopilot"><b>${icon('Sparkles', 16)} Nova</b><span id="novaActivity" aria-live="polite"></span><span id="novaTimer" role="timer" aria-live="off" hidden></span></button>
    <div id="novaCursor" hidden aria-hidden="true"><svg viewBox="0 0 22 25" width="22" height="25"><path d="M2 2L20 14L12 15L8 23Z" fill="#62e4ff" stroke="#122642" stroke-width="2" stroke-linejoin="round"/></svg><b>Nova</b></div>
    <nav class="right tools" aria-label="Camera controls"><div class="surface">${button('hand', 'Hand', 'Move map (P)')}${button('plus', 'Plus', 'Zoom in (+)')}${button('minus', 'Minus', 'Zoom out (−)')}</div><div class="surface">${button('rotL', 'RotateCcw', 'Rotate left (Q)')}${button('rotR', 'RotateCw', 'Rotate right (E)')}${button('home', 'Target', 'Center camera (H)')}</div></nav>
    <section class="surface mini" id="mini" aria-label="Navigation map"><canvas id="radar" tabindex="0" aria-label="Mini map. Click to travel, or use the arrow keys to pan."></canvas>${button('enlarge', 'Maximize2', 'Expand map')}<button id="atlasOpen">${icon('Map', 16)} Regions</button><span class="north">N<svg viewBox="0 0 20 25" aria-hidden="true"><path d="M10 0 1 24l9-5z" fill="white"/><path d="M10 0v19l9 5z" fill="#ff705e"/></svg></span></section>
    <nav class="surface dock" aria-label="Construction">${groups.map((k, i) => `<button data-group="${k}" title="${labels[k]} (${(i + 1) % 10})"><span>${k === 33 ? mixedIcon() : art(k)}</span>${labels[k]}</button>`).join('')}</nav>
    <button class="surface demand" id="demand" title="What your city needs"><b>City needs</b>${['Homes', 'Shops', 'Industry'].map((letter, i) => `<span class="meter m${i}"><span>${letter}</span><span class="track"><i id="d${i}"></i></span></span>`).join('')}</button>
    <div class="surface" id="metroKey" hidden><b>Underground</b>${legend([
      ['#aa55ff', 'Subway'],
      ['#42c4ff', 'Rail'],
      ['#ff9674', 'Elevated'],
      ['#ffbd2e', 'Portal'],
    ])}<button id="exitMetro">Surface ↑</button></div>
    <aside class="surface" id="panel" hidden></aside>
    <section id="brush" class="surface" hidden aria-label="Active tool"></section>
    <section id="tour" class="surface" aria-label="Tour" hidden></section>
    <output id="note" hidden></output><div id="preview" hidden></div>
  `;
}

/** One titled group of related facts or controls. */
const card = (title: string, body: string, cls = ''): string =>
  `<section class="group">${title ? `<h3>${title}</h3>` : ''}<div class="card ${cls}">${body}</div></section>`;
export const legend = (items: readonly (readonly [string, string])[]): string =>
  `<ul class="legend">${items.map(([color, name]) => `<li><i style="background:${color}"></i>${name}</li>`).join('')}</ul>`;
const action = (id: string, glyph: IconName, title: string, text = ''): string =>
  `<button class="row" id="${id}">${icon(glyph, 18)}<span>${title}${text ? `<small>${text}</small>` : ''}</span></button>`;
const line = (a: string, b: string): string =>
  `<div class="line"><span>${a}</span><b>${b}</b></div>`;
const choose = (key: string, title: string, text = '', glyph?: IconName): string =>
  `<button class="row" data-open="${key}">${glyph ? icon(glyph, 18) : ''}<span>${title}${text ? `<small>${text}</small>` : ''}</span>${icon('ChevronRight', 16)}</button>`;
const bar = (v: number, max: number): string =>
  `<div class="track"><i style="width:${Math.min(100, (100 * v) / Math.max(1, max))}%;background:${v > max ? '#ff705e' : '#69d8ff'}"></i></div>`;
export function panelMarkup(
  key: string,
  city: City,
  view: PanelView,
  tile: number,
  saved: boolean,
): [string, string] {
  const s = city.stats;
  switch (key) {
    case 'cityMenu':
      return [
        'Your city',
        `
      <form id="rename">${card(
        'Name',
        `<label class="sr" for="newName">City name</label><input maxlength="22" id="newName" required>${line('Size', rank(city.peak))}${line('Residents', fmt(s.pop))}`,
      )}
      <button id="save" class="primary">Save</button></form>
      <p class="center">${saved ? 'Your city saves as you play.' : 'Your city saves in this browser as you play.'}</p>
      ${card(
        'Photos and backups',
        action('photo', 'Camera', 'Save a photo') +
          action('exportCity', 'Download', 'Download a backup') +
          action('importCity', 'Upload', 'Open a backup', 'Works with the iPhone and iPad app') +
          choose('saves', 'Restore an earlier save', '', 'History'),
        'menu',
      )}
      ${card(
        '',
        choose('regions', 'Regions', 'Visit other cities and connect them') +
          choose('milestones', 'Milestones') +
          choose('newCity', 'Start a new city'),
        'menu',
      )}`,
      ];
    case 'newCity':
      return [
        'New city',
        `<p>Your current city stays in its own region.</p>
      ${card(
        '',
        action('starter', 'Building2', 'Port Azure', 'A small town, ready to grow') +
          action('empty', 'Trees', 'Empty coast', 'Build everything yourself') +
          choose(
            'regions',
            'Example city',
            'New York, San Francisco, Seattle or Los Angeles',
            'Map',
          ),
        'menu',
      )}`,
      ];
    case 'sharedMenu':
      return [
        'Shared city',
        `<p>To rename or replace this city, save it as your own city first.</p>${card('', choose('multiplayer', 'Players and room'), 'menu')}`,
      ];
    case 'settings': {
      const options = (items: readonly (readonly [string, string])[], current: string): string =>
        items
          .map(
            ([value, name]) =>
              `<option value="${value}" ${value === current ? 'selected' : ''}>${name}</option>`,
          )
          .join('');
      return [
        'Settings',
        `
      ${card(
        'Sound',
        `<div class="audio-controls">${button('scorePlay', 'Play', 'Play music')}<span id="trackName" aria-live="polite"></span>${button('nextTrack', 'SkipForward', 'Next song')}</div>
        <div class="line"><label for="musicVolume">Music</label><span id="musicPercent"></span></div>
        <div class="audio-controls"><input type="range" id="musicVolume" min="0" max="100" step="1">${button('scoreMute', 'Volume2', 'Mute music')}</div>
        <div class="line"><label for="effectsVolume">Sound effects</label></div><input type="range" min="0" max="100" id="effectsVolume">
        <label class="line">Harbor sounds <input type="checkbox" id="harbor"></label>`,
      )}
      ${card(
        'Display',
        `<div class="line"><label for="lighting">Time of day</label><select id="lighting">${options(
          [
            ['day', 'Day'],
            ['sunset', 'Sunset'],
            ['night', 'Night'],
          ],
          view.lighting,
        )}</select></div>
        <div class="line"><label for="quality">Graphics</label><select id="quality">${options(
          [
            ['auto', 'Balanced'],
            ['high', 'High detail'],
            ['low', 'Faster'],
          ],
          view.detail,
        )}</select></div>
        <label class="line">Tilt-shift blur <input type="checkbox" id="blur" ${view.doBlur ? 'checked' : ''} ${view.detail === 'low' ? 'disabled' : ''}></label>
        <label class="line"><span>Reduce motion<small>Stops moving water, traffic and sky</small></span><input id="motion" type="checkbox" ${view.reduced ? 'checked' : ''}></label>
        ${view.mode === '3D' ? `<div class="line">Camera tilt <span class="inline">${button('upTilt', 'ChevronsUp', 'Tilt up')}${button('downTilt', 'ChevronsDown', 'Tilt down')}</span></div>` : ''}`,
      )}
      ${card('Controls', `<label class="line">Keyboard shortcuts <input id="shortcuts" type="checkbox" ${view.shortcuts ? 'checked' : ''}></label>`, 'keys')}
      ${card(
        'Play with others',
        `<button class="row away-link" data-open="away">${icon('Sparkles', 18)}<span>AI Autopilot<small id="pilotSubtitle">Play alongside Nova</small></span><b id="awayLabel" aria-live="off"></b></button>` +
          choose('growth', 'Grow city with Nova') +
          choose('multiplayer', 'Multiplayer'),
        'menu',
      )}
      ${card('', choose('cityMenu', 'City and backups') + choose('help', 'How to play'), 'menu')}`,
      ];
    }
    case 'funding':
      return ['City overview', policyPanel()];
    case 'trends':
      return ['City overview', trendsPanel()];
    case 'budget':
      return [
        'City overview',
        `
      ${reportNav('budget')}<div id="accounts">${accounts(city)}</div>
      ${card(
        'Taxes',
        `<label class="line" for="tax">Tax rate <b id="rate">${city.tax}%</b></label>
      <input id="tax" type="range" min="0" max="20" value="${city.tax}">
      <p>Higher taxes bring in more money but slow growth.</p>`,
      )}
      <div id="supply">${supply(city)}</div>
      ${card('', choose('demandInfo', 'What your city needs', 'Demand for homes, shops and industry'), 'menu')}`,
      ];
    case 'demandInfo':
      return [
        'City needs',
        `<p>Zone more of whatever is highest. It will fill in fastest.</p>${card(
          '',
          s.demand
            .map(
              (v, i) =>
                `<div class="m${i}">${line(labels[i + 2], v + '%')}<div class="track"><i style="width:${v}%"></i></div><small>${['Places for workers to live', 'Services and jobs', 'Jobs, but some smog'][i]}</small></div>`,
            )
            .join(''),
          'spaced',
        )}
      <p>Keep industry away from homes. Parks help clear smog.</p>`,
      ];
    case 'layers': {
      const activeLayer = view.layer || '';
      return [
        'Map layers',
        `${mapKey(activeLayer) || layerKey(activeLayer) || '<p>Color the map to see how your city is doing.</p>'}${layerGrid(
          'Map',
          [
            ['', 'None'],
            ['zones', 'Zones'],
            ['access', 'Road access'],
            ['traffic', 'Traffic'],
            ['transit', 'Transit'],
            ['underground', 'Underground'],
            ['water', 'Water'],
          ],
          activeLayer,
        )}${layerGrid('Neighborhoods', Object.entries(civicLayers), activeLayer)}
      ${card('', choose('centerPlan', 'Plan downtown density', 'Preview high, medium and low areas'), 'menu')}
      <section class="group"><h3>Go to</h3><div id="places">${(geographies[city.terrainId]?.places.map((p) => p[0]) ?? ['Port Azure', 'North Ridge', 'Pine Lake', 'South Coast']).map((name, i) => `<button class="row" data-place="${i}">${i === 0 ? 'City center' : name}</button>`).join('')}</div></section>`,
      ];
    }
    case 'milestones': {
      const next = MILESTONES.find((m) => city.peak < m.pop);
      return [
        'Milestones',
        `<p>${next ? 'Grow your population to earn money and unlock landmarks.' : 'You’ve reached every milestone.'}</p>${MILESTONES.map(
          (m) => {
            const won = city.peak >= m.pop;
            return `<div class="card milestone ${won ? 'won' : m === next ? 'next' : ''}">${icon(won ? 'Check' : m === next ? 'Target' : 'Lock', 18)}<span><b>${fmt(m.pop)} residents</b><small>${cash(m.grant)} and the ${TOOLS[m.unlocks].name.toLowerCase()}</small>${m === next ? `<div class="track"><i style="width:${Math.min(100, (100 * city.peak) / m.pop)}%"></i></div><small>${fmt(m.pop - city.peak)} to go</small>` : ''}</span></div>`;
          },
        ).join('')}`,
      ];
    }
    case 'help':
      return [
        'How to play',
        `<button id="tourStart" class="primary">Take the tour</button>
      ${tips('Build a neighborhood', [
        'Choose Roads, then drag to lay a street.',
        'Drag homes, shops or industry beside it. Zones must be within two tiles of a road.',
        'Add power and water. Buildings open in 2–4 months.',
        'Select any lot to see how it’s doing.',
      ])}
      ${tips('Keep it growing', [
        'Keep power and water above your population.',
        'Balance homes with jobs.',
        'Parks, schools and safety services make people happier.',
        'Set service budgets in City overview, under Funding.',
        'Reach milestones to earn money and unlock landmarks.',
      ])}
      ${tips('Roads and bridges', [
        'Draw a bigger road over an old one to upgrade it.',
        'Drag straight across water to build a bridge.',
        'Use the road options to add a curve or change the bridge style.',
        'Roads clear any buildings in their way. Check the red preview before you let go.',
      ])}
      ${tips('Transit', [
        'Put one stop near homes and another near jobs.',
        'Link bus stops by road and train stations by track.',
        'Choose Subway to build underground.',
        'Use a portal to join a subway to a surface line.',
      ])}
      ${tips('Explore the region', [
        'Open Regions to visit other cities or start your own.',
        'Connect cities by road or rail to share jobs and freight.',
      ])}
      ${tips('Move around', [
        'Drag to move. Scroll or pinch to zoom.',
        'Use the turn buttons, or right-drag with a mouse in 3D.',
        'While building, use the hand button to move the map.',
      ])}
      <details class="card keys"><summary>Keyboard shortcuts</summary>${[
        ['Build tools', '1–9, 0'],
        ['Cancel', 'Esc'],
        ['Undo', 'Ctrl Z'],
        ['Move', 'W A S D'],
        ['Turn', 'Q, E'],
        ['Choose a tile', 'Arrow keys'],
        ['Build', 'Enter'],
        ['Zoom', '+, −'],
        ['Center', 'H'],
        ['Pause or play', 'Space'],
        ['Curve a road', 'C'],
        ['Regions', 'R'],
        ['Underground', 'U'],
        ['Time of day', 'L'],
        ['Music', 'M'],
      ]
        .map(([name, key]) => line(name, key))
        .join('')}</details>`,
      ];
    case 'inspect': {
      const id = city.type[tile],
        z = Math.floor(tile / N),
        x = tile % N;
      const size = siteSize(city.site[tile]);
      const tower = isZone(id) ? towerSite(towerParcels(city), tile) : null;
      const lots = tower?.tiles ?? [tile];
      const cap = lots.reduce((sum, i) => sum + (housing[id]?.[city.level[i]] || 0), 0);
      const jobs = lots.reduce((sum, i) => sum + (employment[id]?.[city.level[i]] || 0), 0);
      const bridge =
        city.over[tile] || city.viaduct[tile]
          ? city.upperBridgeStyle[tile]
          : city.bridgeStyle[tile];
      const building = tower
        ? line('Tower size', `${tower.width} × ${tower.depth} lots`)
        : bridge
          ? line('Bridge style', BRIDGE_STYLES[bridge])
          : '';
      const extras = [city.viaduct[tile], city.over[tile], city.bus[tile], city.under[tile]].filter(
        Boolean,
      );
      const road = isRoadType(id);
      const waiting = isZone(id) && !city.level[tile] && !!city.constructionBlocker(tile);
      const facts = [
        cap && line('Residents', fmt(cap)),
        jobs && line('Jobs', fmt(jobs)),
        building,
        road && line('Traffic', city.traffic[tile] + '% full'),
        city.over[tile] && line('Elevated traffic', city.elevatedTraffic[tile] + '% full'),
        (road || city.over[tile]) && line('Trips at rush hour', fmt(Math.round(city.trips[tile]))),
        (cap || jobs) && line('Nearby traffic', city.localTraffic[tile] + '% full'),
        id > 1 &&
          id !== TILE.RAIL &&
          !road &&
          line('Road access', city.access[tile] ? 'Yes' : 'Too far from a road'),
        size > 1 && line('Size', `${size} × ${size}`),
        ...extras.map((t) => line('Also here', TOOLS[t].name)),
        city.crossing[tile] && '<p>Bulldoze once to remove the road and keep the track.</p>',
      ]
        .filter(Boolean)
        .join('');
      return [
        city.viaduct[tile] === 18
          ? 'Elevated train station'
          : city.viaduct[tile]
            ? city.railRamps[tile]
              ? 'Rail ramp'
              : 'Elevated rail'
            : city.portals[tile]
              ? 'Rail portal'
              : city.fast[tile]
                ? 'High-speed rail'
                : city.crossing[tile]
                  ? 'Road over rail'
                  : id === TILE.RAIL && terrainOf(city).water(x, z)
                    ? 'Rail bridge'
                    : isHillTunnel(city, x, z, id)
                      ? id === TILE.FREEWAY || id === TILE.MEGA_HIGHWAY
                        ? 'Highway tunnel'
                        : 'Road tunnel'
                      : id === TILE.RES && terrainOf(city).water(x, z)
                        ? 'Houseboat'
                        : id
                          ? TOOLS[id].name
                          : terrainOf(city).terrainName(x, z),
        `${
          isZone(id)
            ? `<p class="lot-status ${waiting ? 'waiting' : ''}" id="lotStatus" role="status">${city.zoneStatus(tile)}</p>${waiting ? card('', choose('growth', 'Resolve growth'), 'menu') : ''}`
            : id
              ? `<p>${siteDescription(TOOLS[id], size)}</p>`
              : ''
        }${facts ? card('', facts) : ''}
      ${zoneScores(city, tile)}${id || extras.length ? `<button id="clearTile" class="secondary danger">Bulldoze ${size > 1 ? 'site' : 'lot'} for ${cash(5 * size * size)}</button>` : `<p>Nothing here yet. Choose a tool below to build.</p>`}`,
      ];
    }
    case 'services':
      return [
        'Services',
        `<p>Grow your city to unlock more services.</p>${[8, 9].map((k) => toolOption(city, k)).join('')}${card('', choose('milestones', 'See milestones'), 'menu')}`,
      ];
    default:
      return ['', ''];
  }
}
// These match the overlay colors in `View.layers`.
const mapKeys: Record<string, readonly (readonly [string, string])[]> = {
  traffic: [
    ['#39ec9a', 'Clear'],
    ['#ffde46', 'Busy'],
    ['#ff8e26', 'Heavy'],
    ['#f0333f', 'Jammed'],
  ],
  transit: [
    ['#23dcff', 'Bus stop'],
    ['#ffb230', 'Rail'],
    ['#ffffff', 'Train station'],
    ['#ba70ff', 'Subway'],
    ['#ff96fb', 'Subway station'],
  ],
  zones: [
    ['#44e788', 'Homes'],
    ['#39aaff', 'Shops'],
    ['#ffc443', 'Industry'],
    ['#c9b4d6', 'Mixed use'],
  ],
  water: [
    ['#00f5ff', 'Towers and pumps'],
    ['#0066ff', 'Working pipes'],
    ['#ffa62b', 'Dry pipes'],
    ['#4dd6ff', 'Has water'],
    ['#ff5a45', 'No water'],
  ],
  access: [
    ['#5ce584', 'Near a road'],
    ['#ff4932', 'Too far away'],
  ],
};
const mapKey = (layer: string): string =>
  mapKeys[layer] ? card('What the colors mean', legend(mapKeys[layer])) : '';
const layerGrid = (
  title: string,
  layers: readonly (readonly [string, string])[],
  active: string,
): string =>
  `<section class="group"><h3>${title}</h3><div class="layer-grid">${layers
    .map(
      ([key, name]) =>
        `<button class="row" data-layer="${key}" aria-pressed="${active === key}">${name}${active === key ? icon('Check', 16) : ''}</button>`,
    )
    .join('')}</div></section>`;
const tips = (title: string, items: readonly string[]): string =>
  card(title, `<ul class="tips">${items.map((tip) => `<li>${tip}</li>`).join('')}</ul>`);
export function savesPanel(saves: readonly EarlierSave[]): [string, string] {
  // City names come from files and storage, so they are added as text later.
  const row = (save: EarlierSave): string => {
    const when = new Date(save.at).toLocaleString('en-US', {
      dateStyle: 'medium',
      timeStyle: 'short',
    });
    return `<button class="row" data-save="${save.at}">${icon('History', 18)}<span><b data-save-name="${save.at}"></b><small>${when}, ${fmt(save.pop)} residents</small></span></button>`;
  };
  const replaced = saves.filter((s) => s.replaced),
    rolling = saves.filter((s) => !s.replaced);
  return [
    'Earlier saves',
    `${replaced.length ? card('Before your last restore', replaced.map(row).join(''), 'menu') : ''}${
      rolling.length
        ? card('Recent', rolling.map(row).join(''), 'menu')
        : '<p>No earlier saves yet. They appear as you play.</p>'
    }<p>Saves are kept in this browser. Download a backup to keep a copy somewhere else.</p>`,
  ];
}
export function restorePanel(save: EarlierSave): [string, string] {
  return [
    'Replace your city?',
    `<p><b id="restoreName"></b> has ${fmt(save.pop)} residents. It will replace your current city${save.regions === null ? '' : ' and regions'}. We’ll keep a copy in Earlier saves.</p>
    <button id="confirmRestore" class="primary">Replace city</button><button id="cancelRestore" class="secondary">Cancel</button>`,
  ];
}
export function accounts(city: City): string {
  const s = city.stats;
  const left = monthsOfMoneyLeft(city);
  const warning =
    city.money <= 0
      ? 'You’re out of money. Raise taxes to start building again.'
      : left === null || left > 12
        ? ''
        : left === 0
          ? 'Your money runs out next month. Raise taxes or add more homes and shops.'
          : `At this rate, your money lasts ${left} more month${left === 1 ? '' : 's'}. Raise taxes or add more homes and shops.`;
  return card(
    'Money',
    line('Funds', cash(city.money)) +
      line('Income', `${cash(s.income - s.regional.revenue)} a month`) +
      (s.regional.links.length
        ? line('From other cities', `${cash(s.regional.revenue)} a month`)
        : '') +
      line('Running costs', `${cash(s.expenses - s.debtPayment)} a month`) +
      (s.debtPayment ? line('Loan payment', `${cash(s.debtPayment)} a month`) : '') +
      `<div class="line total ${s.net < 0 ? 'loss' : ''}"><span>${s.net < 0 ? 'Losing' : 'Saving'}</span><b>${cash(Math.abs(s.net))} a month</b></div>` +
      (warning && `<p class="warning">${warning}</p>`),
  );
}
export function supply(city: City): string {
  const s = city.stats;
  const usage = (name: string, max: number, fix: string): string =>
    line(name, `${fmt(s.pop)} of ${fmt(max)} used`) +
    bar(s.pop, max) +
    (s.pop > max ? `<p class="warning">${fix}</p>` : '');
  return (
    card(
      'Power and water',
      usage('Power', s.power, 'Add a wind turbine to keep growing.') +
        usage('Water', s.water, 'Add a water tower to keep growing.') +
        (Math.min(s.power, s.water) < s.pop
          ? '<button data-open="growth" class="secondary">Resolve growth</button>'
          : ''),
    ) +
    card(
      'People',
      line('Residents', fmt(s.pop)) +
        line('Jobs', fmt(s.jobs)) +
        line('Happiness', s.happy + '%') +
        line('Land value', `${s.conditions.landValue} of 100`) +
        line('Air quality', `${100 - s.conditions.pollution} of 100`),
    ) +
    card(
      'Getting around',
      line('Road traffic', s.traffic + '% full') +
        line('Trips at rush hour', fmt(s.peakTrips)) +
        line('Transit riders', `${fmt(s.riders)} a day`) +
        line('Working stops', fmt(s.activeStops)) +
        (s.regional.links.length
          ? line('Arriving from other cities', fmt(s.regional.inbound)) +
            line('Leaving for other cities', fmt(s.regional.outbound)) +
            line('Rail passengers', fmt(s.regional.rail)) +
            line('Freight units', fmt(s.regional.freight))
          : ''),
    )
  );
}
const symbols: Record<number, IconName> = {
  1: 'Route',
  5: 'Trees',
  6: 'Zap',
  7: 'Droplets',
  8: 'School',
  9: 'BusFront',
  12: 'ArrowRight',
  13: 'ArrowRightLeft',
  14: 'Milestone',
  15: 'Construction',
  16: 'Bus',
  17: 'TrainTrack',
  18: 'TrainFront',
  19: 'Waypoints',
  20: 'TrainFrontTunnel',
  21: 'Factory',
  22: 'Atom',
  23: 'Anchor',
  24: 'Plane',
  25: 'Container',
  26: 'Umbrella',
  27: 'GraduationCap',
  28: 'University',
  46: 'TrainTrack',
  47: 'Gauge',
  48: 'Anchor',
  36: 'Gauge',
  37: 'BetweenVerticalStart',
  38: 'Landmark',
  39: 'Hospital',
  40: 'Flame',
  41: 'Shield',
  42: 'Library',
  43: 'Atom',
  44: 'Trophy',
  45: 'PawPrint',
};
const shortLabels: Record<number, string> = {
  1: 'Road',
  5: 'Park',
  6: 'Wind',
  7: 'Water',
  8: 'School',
  9: 'Transit hub',
  12: 'One-way',
  13: 'Avenue',
  14: 'Freeway',
  15: 'Elevated',
  16: 'Bus stop',
  17: 'Tracks',
  18: 'Train station',
  19: 'Subway line',
  20: 'Subway stop',
  21: 'Coal',
  22: 'Nuclear',
  25: 'Freight yard',
  26: 'Beach',
  46: 'Elevated',
  47: '8-lane',
  48: 'Pier',
  36: 'Fast rail',
  37: 'Portal',
  40: 'Fire',
  41: 'Police',
  42: 'Library',
  43: 'Museum',
};
const densityIcons: readonly IconName[] = ['House', 'Building2', 'Landmark'];
export function toolOption(city: City, k: number, active?: number): string {
  const t = TOOLS[k],
    locked = city.peak < t.unlock;
  const density = densities[zoneGroup(k)]?.indexOf(k);
  const title = density != null ? ['Low', 'Medium', 'High'][density] : shortLabels[k] || t.name;
  const sym = density != null ? densityIcons[density] : symbols[k];
  return `<button class="choice" data-tool="${k}" aria-pressed="${active === k}" ${locked ? 'aria-disabled="true"' : ''} title="${t.description}">${icon(locked ? 'Lock' : sym, 16)}<span>${title}<small>${locked ? `At ${fmt(t.unlock)} people` : cash(t.cost)}</small></span></button>`;
}
