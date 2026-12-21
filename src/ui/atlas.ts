import { geographies } from '../shared/geography.ts';
import { linkKinds, census } from '../shared/intercity.ts';
import type { LinkMode } from '../shared/intercity.ts';
import { N, hash } from '../shared/world.ts';
import { zoneGroup } from '../shared/zoning.ts';
import { City } from '../shared/sim.ts';
import { Regions } from '../shared/regions.ts';
import { icon, fmt, cash } from './hud.ts';
import './atlas.css';

const points: Record<string, readonly [number, number]> = {
  north: [50, 17],
  south: [50, 83],
  home: [50, 50],
  sea: [18, 21],
  nyc: [82, 21],
  sf: [18, 79],
  la: [82, 79],
};
const typeNames: Record<string, string> = {
  north: 'Local city',
  south: 'Local city',
  nyc: 'Harbor islands',
  sf: 'Hilly peninsula',
  la: 'Coastal basin',
  sea: 'Lake corridor',
  home: 'Home city',
};
const escape = (s: unknown): string =>
  String(s)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
const number = (n: number): string => n.toLocaleString('en-US');
const labels: Record<string, string> = {
  nyc: 'New York',
  sf: 'San Francisco',
  sea: 'Seattle',
  la: 'Los Angeles',
};
const compact = (n: number): string =>
  n >= 1000000 ? `${(n / 1e6).toFixed(2)}M` : n >= 10000 ? `${Math.round(n / 1000)}k` : number(n);
export async function loadAtlas(city: City): Promise<Regions> {
  const { default: saves } = await import('../shared/atlas.json');
  const bySlot = saves as Record<string, unknown>;
  return new Regions(localStorage, city, (id) => City.load(JSON.stringify(bySlot[id])));
}

const zoneInk: Record<number, number> = {
  2: 0xbebca6,
  3: 0x71859c,
  4: 0xdb9f54,
  33: 0x948ab2,
};

// Province thumbnails are drawn from the actual selected save, including its
// landforms and local development, not stock imagery or decorative maps.
function thumbnail(canvas: HTMLCanvasElement, city: City): void {
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  const image = ctx.createImageData(N, N);
  for (let i = 0; i < N * N; i++) {
    const x = i % N,
      z = Math.floor(i / N),
      t = city.type[i],
      h = city.terrain.elevation(x, z),
      d = city.terrain.bank(x, z);
    const ink = city.viaduct[i]
      ? 0x994235
      : t === 1
        ? 0xeff1de
        : t >= 12 && t <= 18
          ? 0xffeb9e
          : t === 5
            ? 0x368553
            : t
              ? zoneInk[zoneGroup(t)] || 0xfffee5
              : d < 0.39
                ? d < -2
                  ? 0x1878a4
                  : 0x40aebe
                : h > 5.5
                  ? 0xe2e7d9
                  : h > 2.5
                    ? 0x6a8676
                    : h > 0.25
                      ? 0x3b826a
                      : d < 1
                        ? 0xe6d595
                        : 0x8fc384;
    const shade = t ? 1 : 0.94 + hash(x, z, 6) * 0.11;
    image.data[4 * i] = (ink >> 16) * shade;
    image.data[4 * i + 1] = ((ink >> 8) & 255) * shade;
    image.data[4 * i + 2] = (ink & 255) * shade;
    image.data[4 * i + 3] = 255;
  }
  canvas.width = canvas.height = N;
  ctx.putImageData(image, 0, 0);
}

function routes(atlas: Regions): string {
  const paths: string[] = [];
  for (const { a, b, mode } of atlas.region.links) {
    const [x, z] = points[a],
      [u, v] = points[b];
    const curved = a !== 'home' && b !== 'home' && x !== u && z !== v;
    const offset = mode === 'rail' ? 1.5 : -1.5;
    const mid = curved ? ((x < 50 && z < 50) || (u < 50 && v < 50) ? 10 : 90) : (z + v) / 2;
    const line = `M${x},${z} Q${(x + u) / 2 + offset},${mid + offset} ${u},${v}`;
    paths.push(
      `<path d="${line}" fill="none" vector-effect="non-scaling-stroke" stroke="${mode === 'road' ? '#ffce5f' : '#70ebff'}" stroke-width="4" ${mode === 'rail' ? 'stroke-dasharray="6 4"' : ''}/>`,
    );
  }
  return `<svg class="route-lines" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">${paths.join('')}</svg>`;
}
function node(atlas: Regions, key: string, selected: string): string {
  const c = atlas.city(key),
    [left, top] = points[key];
  return `<button class="city-node" aria-label="${escape(c.name)} · ${fmt(c.stats.pop)} residents" style="left:${left}%;top:${top}%" data-slot="${key}" aria-pressed="${key === selected}">
    <canvas data-terrain="${key}" aria-hidden="true"></canvas>
    <b>${escape(c.name === geographies[key]?.name ? labels[key] : c.name)}</b><small>${key === atlas.active ? 'Playing · ' : ''}${compact(c.stats.pop)}</small></button>`;
}
function connection(atlas: Regions, slot: string, mode: LinkMode): string {
  const route = linkKinds[mode],
    active = atlas.city(atlas.active),
    other = atlas.city(slot);
  const linked = atlas.connections(slot).some((l) => l.mode === mode);
  const needsRail = mode === 'rail' && [active, other].some((c) => census(c).rail < 2);
  const needsRoad = mode === 'road' && [active, other].some((c) => !c.stats.roads);
  const detail = linked
    ? 'Remove link'
    : needsRail
      ? 'Needs 2 linked stations per city'
      : needsRoad
        ? 'Both cities need roads'
        : active.money < route.cost
          ? 'Not enough funds'
          : `${cash(route.cost)} · ${cash(route.upkeep)}/mo per city`;
  return `<button data-link="${mode}" class="row" aria-disabled="${!linked && (needsRail || needsRoad || active.money < route.cost)}" aria-pressed="${linked}">${icon(mode === 'road' ? 'Route' : 'TrainFront', 19)}<span>${route.name} ${linked ? 'connected' : 'link'}<small>${detail}</small></span>${icon(linked ? 'Check' : 'Plus', 17)}</button>`;
}
export function regionalPanel(atlas: Regions, selected: string): [string, string] {
  const active = atlas.city(atlas.active),
    target = atlas.city(selected),
    s = target.stats;
  const info = geographies[target.terrainId];
  const title = escape(target.name);
  const links = atlas.region.links;
  const count = atlas.slots.reduce((n, k) => n + atlas.city(k).stats.pop, 0);
  const summary = atlas.slots.map((k) => node(atlas, k, selected)).join('');
  const routeList = links
    .map(
      ({ a, b, mode }) =>
        `<li>${escape(atlas.city(a).name)} ↔ ${escape(atlas.city(b).name)} · ${linkKinds[mode].name}</li>`,
    )
    .join('');
  return [
    'Regions',
    `<div id="atlas">
    <div class="region-toolbar"><select id="chooseRegion" aria-label="Current region">${atlas.data.regions.map((item, k) => `<option value="${k}" ${k === atlas.data.current ? 'selected' : ''}>${escape(item.name)}</option>`).join('')}</select><button id="createRegion">${icon('Plus', 16)} New region</button><span>${number(count)} residents · ${links.length} links</span></div>
    <div class="local-actions"><button id="createLocal" ${atlas.slots.length >= 7 ? 'disabled' : ''}>${icon('Plus', 16)} Build a city here</button><small>Use an empty landscape in this region.</small></div>
    <form id="localCityForm" hidden><input id="localCityName" maxlength="22" aria-label="New city name" placeholder="City name" required><select id="localTerrain" aria-label="Landscape"><option value="azure">River valley</option>${Object.entries(
      geographies,
    )
      .map(([id, g]) => `<option value="${id}">${escape(g.name)}</option>`)
      .join('')}</select><button class="primary" type="submit">Start city</button></form>
    <div id="regionError" role="alert"></div><form hidden id="regionNameForm"><label for="regionName">Region name</label><input id="regionName" maxlength="30" required placeholder="Name this region"><button class="primary" type="submit">Create region</button></form>
    <div class="atlas-grid"><div><div class="region-chart ${atlas.slots.length > 5 ? 'extra-nodes' : ''}">${routes(atlas)}${summary}</div>
      <div class="route-key"><span>Road</span><span>Rail</span><small>Regional routes · not to scale</small></div>
      ${routeList ? `<ul class="route-list">${routeList}</ul>` : ''}</div>
    <section aria-label="Selected city" class="city-card"><small>${typeNames[selected]}</small><h3>${title}</h3>
      <p class="city-story">${escape(info?.description ?? 'Your original city and its local save. Visit a neighbor and come back here at any time.')}</p>
      <div class="atlas-stats"><span>Population<b>${fmt(s.pop)}</b></span><span>Jobs<b>${fmt(s.jobs)}</b></span><span>Budget<b>${cash(target.money)}</b></span><span>Active stops<b>${s.activeStops}</b></span></div>
      ${
        selected === atlas.active
          ? `<button id="closeAtlas" class="primary">Return to city</button><p>Select a neighboring city on the map to play it or add a connection.</p>`
          : `<button class="primary" id="visitCity">Play ${title} ${icon('ArrowRight', 17)}</button>
      <h4>Connect from ${escape(active.name)}</h4><small>${cash(active.money)} available · shared commuter and freight routes</small>
      ${connection(atlas, selected, 'road')}${connection(atlas, selected, 'rail')}`
      }
      ${active.stats.regional.links
        .filter((link) => link.name === target.name)
        .map(
          (link) =>
            `<small class="route-result">${linkKinds[link.mode].name}: ${link.ready ? `${fmt(link.inbound + link.outbound)} commuters · ${fmt(link.freight)} freight · ${cash(link.net)}/mo` : 'Waiting for transport access'}</small>`,
        )
        .join('')}
      <p class="region-note">Your city saves before switching. Only the city you’re playing advances.</p></section></div></div>`,
  ];
}
export function paintThumbnails(atlas: Regions): void {
  for (const canvas of document.querySelectorAll<HTMLCanvasElement>('[data-terrain]')) {
    const slot = canvas.dataset.terrain;
    if (slot) thumbnail(canvas, atlas.city(slot));
  }
}
