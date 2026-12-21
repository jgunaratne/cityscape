import { bond, departments, fundingLevels } from '../shared/municipal.ts';
import type { CivicBands, DepartmentKey } from '../shared/municipal.ts';
import type { City } from '../shared/sim.ts';
import { densities, zoneGroup } from '../shared/zoning.ts';

const money = (n: number): string => (n < 0 ? '−' : '') + '$' + Math.abs(n).toLocaleString('en-US');
const names: Record<DepartmentKey, string> = {
  education: 'Education',
  health: 'Hospitals',
  safety: 'Fire & police',
  parks: 'Parks & recreation',
};
export const civicLayers = {
  density: 'Zoning density',
  landValue: 'Land value',
  pollution: 'Air pollution',
  education: 'Education',
  health: 'Health care',
  safety: 'Fire & police',
  parks: 'Parks',
  rail: 'Rail access',
} as const;
export type CivicLayerKey = keyof typeof civicLayers;
type CivicBandKey = Exclude<CivicLayerKey, 'density'> & keyof CivicBands;
export type ReportTab = 'budget' | 'funding' | 'trends';

export function civicTint(
  city: City,
  layer: string,
  i: number,
  preview?: ArrayLike<number> | null,
): number {
  const t = preview?.[i] ?? city.type[i];
  if (layer === 'density')
    return [0xa8ee80, 0x3da9ff, 0xc35bff][densities[zoneGroup(t)].indexOf(t)];
  const value = city.civic!.bands[layer as CivicBandKey][i];
  const score = layer === 'pollution' ? 100 - value : value;
  return score < 25
    ? 0xf64b4a
    : score < 45
      ? 0xff9038
      : score < 65
        ? 0xffdc50
        : score < 85
          ? 0x58dd92
          : 0x11d5dc;
}
export function layerKey(layer: string): string {
  if (!Object.hasOwn(civicLayers, layer)) return '';
  const k = layer as CivicLayerKey;
  const density = k === 'density';
  return `<div class="layer-key"><b>${civicLayers[k]}</b><div class="ramp ${density ? 'density' : ''}"></div><small>${density ? 'Green: low · Blue: medium · Purple: high' : k === 'pollution' ? 'Red: polluted · Cyan: clean' : 'Red: low · Cyan: high'}</small><small>Click a zone for exact scores.</small></div>`;
}
const zoneScoreKeys = ['landValue', 'pollution', 'health', 'education', 'safety', 'rail'] as const;
export function zoneScores(city: City, i: number): string {
  const group = zoneGroup(city.type[i]);
  if (!group) return '';
  const bands = city.civic!.bands;
  const tier = densities[group].indexOf(city.type[i]);
  return `<h3>Neighborhood · ${['Low', 'Medium', 'High'][tier]} density</h3><div class="zone-scores">${zoneScoreKeys.map((key) => `<span>${civicLayers[key]}<b>${bands[key][i]}/100</b></span>`).join('')}</div>`;
}

export function reportNav(current: ReportTab | string): string {
  return `<nav class="report-tabs" aria-label="City reports">${[
    ['budget', 'Overview'],
    ['funding', 'Funding'],
    ['trends', 'Trends'],
  ]
    .map(
      ([id, label]) =>
        `<button data-report="${id}" ${id === current ? 'aria-current="page"' : ''}>${label}</button>`,
    )
    .join('')}</nav>`;
}
export function policyPanel(): string {
  return `${reportNav('funding')}<div class="financeStrip" id="monthlyNet"></div><p id="hostOnly" hidden>Only the host can change these settings.</p>
    <h3>Service budgets</h3><p>More funding extends the reach of existing facilities. A department with no buildings costs nothing.</p>
    ${departments.map((key) => `<div class="policy"><label for="fund-${key}">${names[key]}<small id="cost-${key}"></small></label><select data-policy="${key}" id="fund-${key}">${fundingLevels.map((n) => `<option value="${n}">${n}%</option>`).join('')}</select></div>`).join('')}
    <h3>Clean air ordinance</h3><label class="policy" for="cleanAir"><span>Control emissions<small id="airCost"></small></span><input type="checkbox" id="cleanAir" data-policy="cleanAir"></label>
    <p>Cut industrial and port air pollution by 45%. Traffic pollution stays the same.</p>
    <h3>Municipal bond</h3><p id="debtInfo"></p>
    <details id="borrowTerms"><summary>Review loan terms</summary><p>Borrow ${money(bond.principal)} today. Repay ${money(bond.payment)} a month for ${bond.months} months, ${money(bond.months * bond.payment)} in total. You can have one outstanding bond.</p><button class="primary" id="borrow">Issue ${money(bond.principal)} bond</button></details>`;
}
export function showFunding(city: City, allowed: boolean): void {
  const byId = <T extends HTMLElement = HTMLElement>(id: string): T =>
    document.getElementById(id) as T;
  const s = city.stats;
  byId('hostOnly').hidden = allowed;
  byId('monthlyNet').innerHTML =
    `<span>Monthly balance</span><b class="${s.net < 0 ? 'loss' : ''}">${s.net > 0 ? '+' : ''}${money(s.net)}</b>`;
  for (const key of departments) {
    const input = byId<HTMLSelectElement>('fund-' + key);
    input.value = String(city.funding[key]);
    input.disabled = !allowed;
    byId('cost-' + key).textContent = `${money(s.conditions.costs[key])} / mo`;
  }
  const cleanAir = byId<HTMLInputElement>('cleanAir');
  cleanAir.checked = city.funding.cleanAir;
  cleanAir.disabled = !allowed;
  byId('airCost').textContent = `${money(s.conditions.cleanAirCost)} / mo when on`;
  byId('debtInfo').textContent = city.bondMonths
    ? `${city.bondMonths} payments left · ${money(bond.payment)} / mo · ${money(city.bondMonths * bond.payment)} remaining`
    : 'No outstanding bond.';
  byId('borrowTerms').hidden = !!city.bondMonths || !allowed;
  byId<HTMLButtonElement>('borrow').disabled = !!city.bondMonths || !allowed;
}
const metrics = [
  '',
  'Population',
  'Monthly balance',
  'Happiness',
  'Road congestion',
  'Daily riders',
];
export function trendsPanel(): string {
  return `${reportNav('trends')}<label for="trendMetric">Monthly history</label><select id="trendMetric">${metrics
    .slice(1)
    .map((value, i) => `<option value="${i + 1}">${value}</option>`)
    .join(
      '',
    )}</select><div id="trendChart"></div><div id="trendSummary"></div><h3>City advisor</h3><div id="advisor"></div>`;
}
function chart(city: City, k: number): string {
  const rows = city.history;
  if (rows.length < 2)
    return '<p>Run the city for two months to see trends. The chart keeps up to 24 months.</p>';
  const values = rows.map((row) => row[k]),
    lo = Math.min(...values),
    hi = Math.max(...values);
  const format = (n: number): string =>
    k === 2 ? money(n) : n.toLocaleString('en-US') + ([3, 4].includes(k) ? '%' : '');
  const points = values
    .map(
      (v, i) =>
        `${4 + (252 * i) / (values.length - 1)},${hi === lo ? 40 : 74 - ((v - lo) * 65) / (hi - lo)}`,
    )
    .join(' ');
  const first = values[0],
    latest = values.at(-1)!;
  return `<div class="history"><div class="line"><span>${rows.length} months</span><b>${format(latest)}</b></div>
    <svg viewBox="0 0 260 84" role="img" aria-label="${metrics[k]}: ${format(first)} to ${format(latest)}, low ${format(lo)}, high ${format(hi)}"><path d="M4 10H256 M4 42H256 M4 74H256" stroke="#354c66" stroke-dasharray="3 4"/><polygon fill="#73e6e51e" points="4,82 ${points} 256,82"/><polyline points="${points}" fill="none" stroke="#8ae8f6" stroke-linejoin="round" stroke-width="3"/></svg>
    <div class="line"><small>Low ${format(lo)}</small><small>High ${format(hi)}</small></div></div>`;
}
export function showTrends(city: City): void {
  const s = city.stats,
    c = s.conditions;
  const key = Number((document.getElementById('trendMetric') as HTMLSelectElement).value);
  document.getElementById('trendChart')!.innerHTML = chart(city, key);
  const total = c.mix.reduce((a, b) => a + b, 0) || 1;
  document.getElementById('trendSummary')!.innerHTML =
    `<h3>Zoned lots by density</h3><div class="density-mix">${c.mix.map((n) => `<i style="width:${(100 * n) / total}%"></i>`).join('')}</div><div class="mix-legend">${c.mix.map((n, i) => `<small>${['Low', 'Med', 'High'][i]} ${n.toLocaleString('en-US')}</small>`).join('')}</div><p>${c.construction} vacant lots · ${c.unserved} without roads</p><h3>Residents with coverage</h3>${(['education', 'health', 'safety'] as const).map((d) => `<div class="line"><span>${names[d]}</span><b>${c[d]}%</b></div>`).join('')}`;
  const tips: [string, string, number][] = [];
  if (s.pop > Math.min(s.power, s.water))
    tips.push([
      'Utilities are limiting growth. Add ' +
        (s.water < s.power ? 'water towers.' : 'power generation.'),
      'access',
      -1,
    ]);
  if (c.isolated >= 0)
    tips.push(['Bring roads within two tiles of isolated zones.', 'access', c.isolated]);
  if (s.traffic >= 45)
    tips.push([
      'Link homes to jobs with rail to ease busy roads.',
      'traffic',
      city.traffic.indexOf(s.worst),
    ]);
  if (c.worstAir >= 0 && city.civic!.bands.pollution[c.worstAir] >= 25)
    tips.push([
      'Air quality is poor near these homes. Plant parks or fund clean air.',
      'pollution',
      c.worstAir,
    ]);
  if (c.leastSafe >= 0 && c.safety < 70)
    tips.push([
      'Add fire and police stations near homes with low coverage.',
      'safety',
      c.leastSafe,
    ]);
  if (!tips.length) tips.push(['See where land values favor new homes.', 'landValue', -1]);
  const advisor = document.getElementById('advisor');
  // Avoid replacing a focused button when the next month rolls over.
  if (advisor && !advisor.contains(document.activeElement))
    advisor.innerHTML = tips
      .slice(0, 3)
      .map(
        ([text, layer, index]) =>
          `<button data-advice="${layer}" data-index="${index}" class="row">${text}<span aria-hidden="true">→</span></button>`,
      )
      .join('');
}
