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
} from 'lucide';
import { art, mixedIcon } from './art.ts';
import { N, terrainOf } from '../shared/world.ts';
import { TOOLS, TILE, isZone, isRoadType } from '../shared/sim.ts';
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
  'Residential',
  'Commercial',
  'Industrial',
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
  const label = ['Pause', 'Play', 'Fast speed', 'Very fast speed'][i];
  return `<button title="${label}" aria-label="${label}" data-speed="${i}">${glyph}</button>`;
}
export function hud(): void {
  const favicon = document.querySelector<HTMLLinkElement>('link[rel=icon]');
  if (favicon) favicon.href = 'data:image/svg+xml,' + encodeURIComponent(art('logo'));
  $('hud')!.innerHTML = `
    <header>
      <button class="surface identity" data-open="cityMenu" title="Manage city"><span class="logo">${art('logo')}</span><span><b id="name"></b><small><i></i><span id="rank"></span></small></span>${icon('ChevronDown', 17)}</button>
      <section aria-label="City statistics" class="surface stats">${stat(0, 'funds', '')}${stat(1, 'pop', 'Population')}${stat(2, 'happy', 'Happiness')}</section>
      <div class="time-group"><section class="surface time" aria-label="Simulation controls"><button id="lightCycle" class="date"><span id="lightIcon"></span><span id="date"></span><i id="progress"></i></button><div class="speeds">${[0, 1, 2, 3].map(speedButton).join('')}</div></section>${button('settings', 'Settings', 'Game settings', 'surface')}</div>
    </header>
    ${button('music', 'Music2', 'Play background music (M)', 'surface')}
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
    <nav class="surface left tools" aria-label="City tools">${button('budget', 'ChartNoAxesCombined', 'City overview and budget')}${button('layers', 'Layers3', 'Map layers')}${button('milestones', 'Trophy', 'City milestones')}<button id="network" class="icon" title="Multiplayer and AI builder" aria-label="Multiplayer and AI builder">${icon('UsersRound')}<span id="online" hidden></span></button>${button('help', 'CircleHelp', 'How to play')}</nav>
    <button class="surface" id="grow" aria-label="Grow city with Nova" title="Grow city with Nova">${icon('Sparkles', 19)}<span>Grow city</span></button>
    <button id="nova" hidden class="surface" aria-label="Nova · AI Autopilot"><b>${icon('Sparkles', 16)} Nova</b><span id="novaActivity" aria-live="polite"></span><span id="novaTimer" role="timer" aria-live="off" hidden></span></button>
    <div id="novaCursor" hidden aria-hidden="true"><svg viewBox="0 0 22 25" width="22" height="25"><path d="M2 2L20 14L12 15L8 23Z" fill="#62e4ff" stroke="#122642" stroke-width="2" stroke-linejoin="round"/></svg><b>Nova</b></div>
    <nav class="right tools" aria-label="Camera controls"><div class="surface">${button('hand', 'Hand', 'Pan map (P)')}${button('plus', 'Plus', 'Zoom in (+)')}${button('minus', 'Minus', 'Zoom out (−)')}</div><div class="surface">${button('rotL', 'RotateCcw', 'Rotate left (Q)')}${button('rotR', 'RotateCw', 'Rotate right (E)')}${button('home', 'Target', 'Center camera (H)')}</div></nav>
    <section class="surface mini" id="mini" aria-label="Navigation map"><canvas id="radar" tabindex="0" aria-label="Mini map. Click to travel, or use the arrow keys to pan."></canvas>${button('enlarge', 'Maximize2', 'Expand map')}<button id="atlasOpen">${icon('Map', 16)} Regions</button><span class="north">N<svg viewBox="0 0 20 25" aria-hidden="true"><path d="M10 0 1 24l9-5z" fill="white"/><path d="M10 0v19l9 5z" fill="#ff705e"/></svg></span></section>
    <nav class="surface dock" aria-label="Construction">${groups.map((k, i) => `<button data-group="${k}" title="${labels[k]} (${(i + 1) % 10})"><span>${k === 33 ? mixedIcon() : art(k)}</span>${labels[k]}</button>`).join('')}</nav>
    <button class="surface demand" id="demand" title="View zone demand"><b>Zone demand</b>${['R', 'C', 'I'].map((letter, i) => `<span class="meter m${i}">${letter}<span class="track"><i id="d${i}"></i></span></span>`).join('')}</button>
    <div class="surface" id="metroKey" hidden><b>Underground</b><span>Violet: subway · Cyan: rail · Coral: elevated · Gold: portal</span><button id="exitMetro">Surface ↑</button></div>
    <aside class="surface" id="panel" hidden></aside>
    <section id="brush" class="surface" hidden aria-label="Active tool"></section>
    <output id="note" hidden></output><div id="preview" hidden></div>
  `;
}

const line = (a: string, b: string): string =>
  `<div class="line"><span>${a}</span><b>${b}</b></div>`;
const choose = (key: string, title: string, text = ''): string =>
  `<button class="row" data-open="${key}"><span>${title}${text ? `<small>${text}</small>` : ''}</span>${icon('ChevronRight', 16)}</button>`;
const bar = (v: number, max: number): string =>
  `<div class="track"><i style="width:${Math.min(100, (100 * v) / Math.max(1, max))}%;background:${v > max ? '#ff745e' : '#69d8ff'}"></i></div>`;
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
        'Manage city',
        `
      ${choose('regions', 'Regions', 'Visit four cities · Connect road and rail')}
      <form id="rename"><label for="newName">City name</label><div class="inline"><input maxlength="22" id="newName" required>${button('apply', 'Check', 'Rename city')}</div></form>
      ${line('Current rank', rank(city.peak))}
      <button id="save" class="primary">${icon('Save', 17)} Save city</button>
      <p>${saved ? 'Autosave is on. Your last city loads when you return.' : 'Saves are stored in this browser.'}</p>
      ${choose('milestones', 'City milestones')}${choose('newCity', 'Start a new city')}`,
      ];
    case 'newCity':
      return [
        'New city',
        `<p>Start a new region. Your current city will stay in its own region.</p>
      ${choose('regions', 'Play an example city', 'New York, San Francisco, Seattle or Los Angeles')}<button class="row" id="starter">${icon('Building2')} Port Azure · Starter city</button>
      <button class="row" id="empty">${icon('Trees')} Empty river valley</button>${choose('cityMenu', 'Cancel')}`,
      ];
    case 'sharedMenu':
      return [
        'Shared city',
        `<p>Shared cities live on the server. To rename or reset this city, first save it as your solo city.</p>${choose('multiplayer', 'Players and room controls')}`,
      ];
    case 'settings':
      return [
        'Settings',
        `
      <button class="row away-link" data-open="away">${icon('Sparkles', 18)}<span>AI Autopilot<small id="pilotSubtitle">Play alongside Nova</small></span><b id="awayLabel" aria-live="off"></b></button>
      <div class="soundtrack"><div class="line"><b>Soundtrack</b><small>Lyria · ${score.length} tracks</small></div>
        <div class="audio-controls">${button('scorePlay', 'Play', 'Play music')}<span id="trackName" aria-live="polite"></span>${button('nextTrack', 'SkipForward', 'Next track')}</div>
        <div class="audio-controls">${button('scoreMute', 'Volume2', 'Mute music')}<input type="range" id="musicVolume" aria-label="Music volume" min="0" max="100" step="1"><span id="musicPercent"></span></div>
      </div>
      <label for="effectsVolume">Sound effects</label><input type="range" min="0" max="100" id="effectsVolume">
      <label class="line">Harbor ambience <input type="checkbox" id="harbor"></label>
      <label for="lighting">Lighting</label><select id="lighting">${[
        ['day', 'Daylight'],
        ['sunset', 'Golden hour'],
        ['night', 'Night'],
      ]
        .map(
          ([value, name]) =>
            `<option value="${value}" ${value === view.lighting ? 'selected' : ''}>${name}</option>`,
        )
        .join('')}</select>
      <label for="quality">Graphics quality</label><select id="quality">${[
        ['auto', 'Balanced'],
        ['high', 'High detail'],
        ['low', 'Performance'],
      ]
        .map(
          ([v, label]) =>
            `<option value="${v}" ${view.detail === v ? 'selected' : ''}>${label}</option>`,
        )
        .join('')}</select>
      <label class="line">Tilt-shift blur <input type="checkbox" id="blur" ${view.doBlur ? 'checked' : ''} ${view.detail === 'low' ? 'disabled' : ''}></label>
      <label class="line">Reduce motion <input id="motion" type="checkbox" ${view.reduced ? 'checked' : ''}></label>
      <p>Performance mode lowers resolution and turns off textures and blur. Reduced motion stops decorative animations.</p>
      ${view.mode === '3D' ? `<div class="line">Camera tilt <div class="inline">${button('upTilt', 'ChevronsUp', 'Tilt up')}${button('downTilt', 'ChevronsDown', 'Tilt down')}</div></div>` : ''}
      <label class="line">Keyboard shortcuts <input id="shortcuts" type="checkbox" ${view.shortcuts ? 'checked' : ''}></label>
      ${choose('growth', 'Grow city with Nova')}${choose('multiplayer', 'Multiplayer and AI')}${choose('layers', 'Map layers')}${choose('regions', 'Regions')}${choose('cityMenu', 'Manage city', 'Rename, save or start over')}${choose('help', 'How to play')}`,
      ];
    case 'funding':
      return ['Service funding', policyPanel()];
    case 'trends':
      return ['City trends', trendsPanel()];
    case 'budget':
      return [
        'City overview',
        `
      ${reportNav('budget')}<div id="accounts">${accounts(city)}</div>
      <label class="line" for="tax">Tax rate <b id="rate">${city.tax}%</b></label>
      <input id="tax" type="range" min="0" max="20" value="${city.tax}">
      <p>Higher taxes raise income but lower happiness and demand.</p>
      <div id="supply">${supply(city)}</div>
      ${choose('demandInfo', 'Zone demand')}`,
      ];
    case 'demandInfo':
      return [
        'Zone demand',
        `<p>High demand means new lots of that type will grow faster.</p>${s.demand.map((v, i) => `<div class="m${i}">${line(labels[i + 2], v + '%')}<div class="track"><i style="width:${v}%"></i></div></div>`).join('')}
      <p>Build homes for workers, shops for customers and industry for jobs. Keep factories away from homes, or add parks to reduce smog.</p>${choose('budget', 'City overview')}`,
      ];
    case 'layers': {
      const activeLayer = view.layer || '';
      return [
        'Map layers',
        `<p>Use the 2D view to see each lot clearly.</p>${layerKey(activeLayer)}<div class="layer-grid">${[
          ['', 'Natural'],
          ['traffic', 'Traffic'],
          ['zones', 'Zones'],
          ['access', 'Road access'],
          ['water', 'Water and pipes'],
          ['transit', 'Transit and subways'],
          ['underground', 'Underground'],
          ...Object.entries(civicLayers),
        ]
          .map(
            ([v, l]) =>
              `<button class="row" data-layer="${v}" aria-pressed="${view.layer === v || (!v && !view.layer)}">${l}${activeLayer === v ? icon('Check', 17) : ''}</button>`,
          )
          .join('')}
      </div><p>${Object.hasOwn(civicLayers, activeLayer) ? '' : activeLayer === 'traffic' ? 'Green: under 25% · Yellow: 25–44% · Orange: 45–69% · Red: 70%+. Click a road to inspect peak-hour trips.' : activeLayer === 'transit' ? 'Cyan: bus stops · Orange: rail · Violet: subway · White: stations' : activeLayer === 'zones' ? 'Green: homes · Blue: commerce · Yellow: industry · Purple: mixed use' : activeLayer === 'water' ? 'Cyan: towers & pumps · Blue: pressurized pipes · Amber: dry pipes · Aqua: hydrated (6-tile reach) · Red: unpiped zones' : activeLayer === 'access' ? 'Green: within two lots of a road. Red: too far away.' : 'See the landscape without overlays.'}</p>
      ${choose('centerPlan', 'Plan downtown density', 'Preview high, medium and low bands')}<h3>Explore this city</h3><div id="places">${(geographies[city.terrainId]?.places.map((p) => p[0]) ?? ['Port Azure', 'North Ridge', 'Pine Lake', 'South Coast']).map((name, i) => `<button class="row" data-place="${i}">${i === 0 ? 'City center' : name}</button>`).join('')}</div>`,
      ];
    }
    case 'milestones':
      return [
        'City milestones',
        `${line('Peak population', fmt(city.peak))}
      ${ranks
        .slice(1)
        .map(([goal, name]) => {
          const ready = city.peak >= goal;
          return `<div class="row milestone ${ready ? 'won' : ''}">${icon(ready ? 'Check' : 'Lock', 16)}<span>${name}<small>${TOOLS.find((t) => t.unlock === goal)?.name || 'City rank'}</small></span><b>${fmt(goal)}</b></div>`;
        })
        .join('')}`,
      ];
    case 'help':
      return [
        'How to play',
        `
      <h3>Explore the region</h3><p>Press R to visit neighboring cities or start your own. Connect them by road or rail to share jobs and freight. Only your current city advances.</p><h3>Build a neighborhood</h3><p>Choose Roads and drag a street, then drag out green homes, blue shops or yellow factories. Select Low, Medium or High density. Purple mixed-use lots combine homes and shops. New zones start empty. With a road within two tiles, power and water, buildings open in 2–4 game months. Click a lot to check progress. Choose Bridge in Roads or Transit to pick a style. Drag straight across water to build a span, or trace an existing bridge with the same tool to change its style for free. Build stations on land. Adjacent high-density lots of the same type can share a taller skyscraper once they mature. Draw over roads to upgrade them. Roads clear buildings in their path, including the entire site of a large building. Check the red preview before releasing. Cross rail with a road in either order to add a $60 overpass. Continue a standard street with an avenue or freeway to taper the lanes. Choose Curve (C) to bend a drag and Flip (F) to reverse it.</p>
      <h3>Manage city services</h3><p>Open City overview. Funding changes how far schools, hospitals, fire and police stations and parks reach. Trends shows the past two years. Click an advisor tip to find the affected neighborhood.</p><h3>Keep your city growing</h3><p>Use Utilities to keep power and water above your population. Add parks, balance jobs with homes and unlock services and high-rises at population milestones.</p>
      <h3>Transit</h3><p>Connect two bus stops by road or two stations by rail. Put one stop near homes and the other near jobs to reduce car trips. Draw High speed over existing tracks to upgrade them. End Elevated in line with a surface track to add a ramp. Select Subway for the underground map (U). Start a tunnel on the last surface track, or use Portal where a tunnel crosses a track.</p><h3>Services</h3><p>Choose Education, Civic, Attractions or Transport. Pick a size before placing a campus. For beaches, open Parks.</p><h3>Explore</h3><p>Choose the hand tool (P) to pan faster without placing anything. Press it again to restore the previous tool. Scroll or pinch to zoom. Right-drag to orbit in 3D. Click any lot with no tool selected to inspect it.</p>
      ${line('Build tools', '1 – 9, 0')}${line('Cancel / undo', 'Esc / Ctrl Z')}${line('Pan / rotate', 'WASD / Q E')}${line('Select / build', 'Arrows / Enter')}${line('Zoom / center', '+ − / H')}${line('Pause or play', 'Space')}${line('Regions', 'R')}${line('Underground map', 'U')}${line('Play or pause music', 'M')}`,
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
        ? `${line('Tower footprint', `${tower.width} × ${tower.depth} · ${lots.length} tiles`)}<p>Totals include the entire tower. Clearing one lot leaves the others zoned.</p>`
        : bridge
          ? line('Bridge style', BRIDGE_STYLES[bridge])
          : '';
      const extras = [city.viaduct[tile], city.over[tile], city.bus[tile], city.under[tile]].filter(
        Boolean,
      );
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
        `${line('Location', `${x + 1}, ${z + 1}`)}${building}${isRoadType(id) || city.over[tile] ? line('Estimated peak trips', fmt(Math.round(city.trips[tile]))) : ''}${isRoadType(id) ? line('Road congestion', city.traffic[tile] + '%') : ''}${city.over[tile] ? line('Elevated congestion', city.elevatedTraffic[tile] + '%') : ''}${cap || jobs ? line('Local congestion', city.localTraffic[tile] + '%') : ''}${size > 1 ? line('Footprint', `${size} × ${size}`) : ''}${cap ? line('Residents', fmt(cap)) : ''}${jobs ? line('Jobs', fmt(jobs)) : ''}${city.crossing[tile] ? '<p>Road overpass with rail below. Bulldoze once to remove the road deck and leave the track.</p>' : ''}${id ? `<p>${siteDescription(TOOLS[id], size)}</p>` : ''}${id > 1 && id !== TILE.RAIL ? line('Road access', city.access[tile] ? 'Connected' : 'Out of reach') : ''}${isZone(id) ? `<p class="lot-status" id="lotStatus" role="status">${city.zoneStatus(tile)}</p>${!city.level[tile] && city.constructionBlocker(tile) ? '<button data-open="growth" class="row">Resolve growth →</button>' : ''}` : ''}
      ${zoneScores(city, tile)}${extras.map((t) => line('Network', TOOLS[t].name)).join('')}${id || extras.length ? `<button id="clearTile" class="row">Bulldoze ${size > 1 ? 'entire site' : 'this lot'} · ${cash(5 * size * size)}</button>` : `<p>Choose a tool below to build here.</p>`}`,
      ];
    }
    case 'services':
      return [
        'Services',
        `<p>Grow your city to unlock more services.</p>${[8, 9].map((k) => toolOption(city, k)).join('')}${choose('milestones', 'See all milestones')}`,
      ];
    default:
      return ['', ''];
  }
}
export function accounts(city: City): string {
  const s = city.stats;
  return (
    line('Treasury', cash(city.money)) +
    line('Tax income', cash(s.income - s.regional.revenue)) +
    (s.regional.links.length ? line('Regional income', cash(s.regional.revenue)) : '') +
    line('Upkeep', cash(s.expenses - s.debtPayment)) +
    (s.debtPayment ? line('Bond payment', cash(s.debtPayment)) : '') +
    line('Monthly balance', net(s.net))
  );
}
export function supply(city: City): string {
  const s = city.stats;
  return (
    line(
      'Schools · High schools · Universities',
      `${s.schools} · ${s.highSchools} · ${s.universities}`,
    ) +
    line('Seaports · Airports · Yards', `${s.seaports} · ${s.airports} · ${s.shippingYards}`) +
    (s.regional.links.length
      ? `<h3>Intercity travel</h3>${line('Arriving · departing', `${fmt(s.regional.inbound)} · ${fmt(s.regional.outbound)}`)}${line('Rail passengers', fmt(s.regional.rail))}${line('Freight units', fmt(s.regional.freight))}${line('Route upkeep', cash(s.regional.upkeep))}`
      : '') +
    line('Public beaches', fmt(s.beaches)) +
    line('Home land value', s.conditions.landValue + '/100') +
    line('Air pollution at homes', s.conditions.pollution + '/100') +
    line('Overpasses', fmt(s.overpasses)) +
    line('Road congestion', s.traffic + '%') +
    line('Peak-hour trips', fmt(s.peakTrips)) +
    line('Congested segments', fmt(s.hotspots)) +
    line('Daily riders', fmt(s.riders)) +
    line('Peak car trips avoided by rail', fmt(Math.round(s.railCommuters ?? 0))) +
    line('Express · elevated rails', `${fmt(s.fastTrack)} · ${fmt(s.elevatedRails)}`) +
    line('Civic buildings', fmt(s.civicCount)) +
    line('Connected stops', fmt(s.activeStops)) +
    line('Residents · Jobs', `${fmt(s.pop)} · ${fmt(s.jobs)}`) +
    line(
      'Wind · Coal · Nuclear',
      `${fmt(s.turbines)} · ${fmt(s.coalPlants)} · ${fmt(s.nuclearPlants)}`,
    ) +
    line('Electricity', `${fmt(s.pop)} / ${fmt(s.power)}`) +
    bar(s.pop, s.power) +
    line('Water', `${fmt(s.pop)} / ${fmt(s.water)}`) +
    bar(s.pop, s.water) +
    (Math.min(s.power, s.water) < s.pop
      ? '<p class="warning">Growth paused. Power or water capacity is too low.</p><button data-open="growth" class="row">Resolve growth →</button>'
      : '')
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
  1: 'Standard',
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
  19: 'Subway',
  20: 'Metro stop',
  21: 'Coal',
  22: 'Nuclear',
  25: 'Shipping',
  26: 'Beach',
  46: 'Elevated',
  47: '8-lane hwy',
  48: 'Pier',
  36: 'High speed',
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
  return `<button class="choice" data-tool="${k}" aria-pressed="${active === k}" ${locked ? 'aria-disabled="true"' : ''} title="${t.description}">${icon(locked ? 'Lock' : sym, 16)}<span>${title}<small>${locked ? fmt(t.unlock) + ' people' : cash(t.cost)}</small></span></button>`;
}
