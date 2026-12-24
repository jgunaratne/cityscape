import { bond, departments, fundingLevels } from '../shared/municipal.ts';
import type { CivicBands, DepartmentKey } from '../shared/municipal.ts';
import type { City } from '../shared/sim.ts';
import { densities, zoneGroup } from '../shared/zoning.ts';

const money = (n: number): string => (n < 0 ? '−' : '') + '$' + Math.abs(n).toLocaleString('en-US');
const names: Record<DepartmentKey, string> = {
  education: 'Education',
  health: 'Hospitals',
  safety: 'Fire and police',
  parks: 'Parks',
};
export const civicLayers = {
  density: 'Density',
  landValue: 'Land value',
  pollution: 'Air quality',
  education: 'Education',
  health: 'Health',
  safety: 'Safety',
  parks: 'Parks',
  rail: 'Transit access',
} as const;
export type CivicLayerKey = keyof typeof civicLayers;
type CivicBandKey = Exclude<CivicLayerKey, 'density'> & keyof CivicBands;
export type ReportTab = 'budget' | 'funding' | 'trends';

const ramp = [0xf64b4a, 0xff9038, 0xffdc50, 0x58dd92, 0x11d5dc];
const scoreTint = (score: number): number =>
  ramp[[25, 45, 65, 85].findIndex((limit) => score < limit)] ?? ramp[4];
const scoreColor = (score: number): string => '#' + scoreTint(score).toString(16).padStart(6, '0');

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
  return scoreTint(score);
}
export function layerKey(layer: string): string {
  if (!Object.hasOwn(civicLayers, layer)) return '';
  const k = layer as CivicLayerKey;
  const density = k === 'density';
  const key = density
    ? '<ul class="legend"><li><i style="background:#a8ee80"></i>Low</li><li><i style="background:#3da9ff"></i>Medium</li><li><i style="background:#c35bff"></i>High</li></ul>'
    : '<div class="ramp"></div><div class="line"><small>Poor</small><small>Great</small></div>';
  return `<section class="group"><h3>${civicLayers[k]}</h3><div class="card">${key}<p>Select a zone to see its score.</p></div></section>`;
}
const zoneScoreKeys = ['landValue', 'pollution', 'health', 'education', 'safety', 'rail'] as const;
export function zoneScores(city: City, i: number): string {
  const group = zoneGroup(city.type[i]);
  if (!group) return '';
  const bands = city.civic!.bands;
  return `<section class="group"><h3>Neighborhood</h3><div class="card spaced">${zoneScoreKeys
    .map((key) => {
      const score = key === 'pollution' ? 100 - bands[key][i] : bands[key][i];
      return `<div><div class="line"><span>${civicLayers[key]}</span><b>${score}</b></div><div class="track"><i style="width:${score}%;background:${scoreColor(score)}"></i></div></div>`;
    })
    .join('')}</div></section>`;
}

export function reportNav(current: ReportTab | string): string {
  return `<nav class="report-tabs" aria-label="City reports">${[
    ['budget', 'Now'],
    ['funding', 'Funding'],
    ['trends', 'Over time'],
  ]
    .map(
      ([id, label]) =>
        `<button data-report="${id}" ${id === current ? 'aria-current="page"' : ''}>${label}</button>`,
    )
    .join('')}</nav>`;
}
export function policyPanel(): string {
  return `${reportNav('funding')}<div class="card" id="monthlyNet"></div><p id="hostOnly" hidden>Only the host can change these settings.</p>
    <section class="group"><h3>Services</h3><div class="card">${departments.map((key) => `<div class="policy"><label for="fund-${key}">${names[key]}<small id="cost-${key}"></small></label><select data-policy="${key}" id="fund-${key}">${fundingLevels.map((n) => `<option value="${n}">${n}%</option>`).join('')}</select></div>`).join('')}<p>More money helps each building reach more homes.</p></div></section>
    <section class="group"><h3>Clean air</h3><div class="card"><label class="policy" for="cleanAir"><span>Cut factory smog<small id="airCost"></small></span><input type="checkbox" id="cleanAir" data-policy="cleanAir"></label><p>Factories and ports make 45% less smog. Traffic doesn’t change.</p></div></section>
    <section class="group"><h3>Loan</h3><div class="card"><p id="debtInfo"></p>
    <details id="borrowTerms"><summary>See loan terms</summary><p>Borrow ${money(bond.principal)} now. Repay ${money(bond.payment)} a month for ${bond.months} months, or ${money(bond.months * bond.payment)} in total. You can have one loan at a time.</p><button class="primary" id="borrow">Borrow ${money(bond.principal)}</button></details></div></section>`;
}
export function showFunding(city: City, allowed: boolean): void {
  const byId = <T extends HTMLElement = HTMLElement>(id: string): T =>
    document.getElementById(id) as T;
  const s = city.stats;
  byId('hostOnly').hidden = allowed;
  byId('monthlyNet').innerHTML =
    `<div class="line total ${s.net < 0 ? 'loss' : ''}"><span>${s.net < 0 ? 'Losing' : 'Saving'} each month</span><b>${money(Math.abs(s.net))}</b></div>`;
  for (const key of departments) {
    const input = byId<HTMLSelectElement>('fund-' + key);
    input.value = String(city.funding[key]);
    input.disabled = !allowed;
    byId('cost-' + key).textContent = `${money(s.conditions.costs[key])} a month`;
  }
  const cleanAir = byId<HTMLInputElement>('cleanAir');
  cleanAir.checked = city.funding.cleanAir;
  cleanAir.disabled = !allowed;
  byId('airCost').textContent = `${money(s.conditions.cleanAirCost)} a month`;
  byId('debtInfo').textContent = city.bondMonths
    ? `You owe ${money(city.bondMonths * bond.payment)}. ${city.bondMonths} payments of ${money(bond.payment)} left.`
    : 'You have no loan.';
  byId('borrowTerms').hidden = !!city.bondMonths || !allowed;
  byId<HTMLButtonElement>('borrow').disabled = !!city.bondMonths || !allowed;
}
const metrics = [
  '',
  'Population',
  'Money each month',
  'Happiness',
  'Road traffic',
  'Transit riders',
];
export function trendsPanel(): string {
  return `${reportNav('trends')}<div class="line"><label for="trendMetric">Show</label><select id="trendMetric">${metrics
    .slice(1)
    .map((value, i) => `<option value="${i + 1}">${value}</option>`)
    .join(
      '',
    )}</select></div><div id="trendChart"></div><section class="group"><h3>Suggestions</h3><div class="card menu" id="advisor"></div></section><div id="trendSummary"></div>`;
}
function chart(city: City, k: number): string {
  const rows = city.history;
  if (rows.length < 2)
    return '<p>Come back in a couple of months to see how your city is changing.</p>';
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
  return `<div class="history"><div class="line"><span>Last ${rows.length} months</span><b>${format(latest)}</b></div>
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
    `<section class="group"><h3>Homes covered by services</h3><div class="card">${(['education', 'health', 'safety'] as const).map((d) => `<div class="line"><span>${civicLayers[d]}</span><b>${c[d]}%</b></div>`).join('')}</div></section>
    <section class="group"><h3>Zoned lots</h3><div class="card"><div class="density-mix">${c.mix.map((n) => `<i style="width:${(100 * n) / total}%"></i>`).join('')}</div><ul class="legend">${c.mix.map((n, i) => `<li><i style="background:${['#a8ee80', '#3da9ff', '#c35bff'][i]}"></i>${['Low', 'Medium', 'High'][i]}: ${n.toLocaleString('en-US')}</li>`).join('')}</ul>${c.construction || c.unserved ? `<p>${c.construction} still empty. ${c.unserved} too far from a road.</p>` : ''}</div></section>`;
  const tips: [string, string, number][] = [];
  if (s.pop > Math.min(s.power, s.water))
    tips.push([
      s.water < s.power ? 'Add a water tower to keep growing.' : 'Add power to keep growing.',
      'access',
      -1,
    ]);
  if (c.isolated >= 0) tips.push(['Some zones are too far from a road.', 'access', c.isolated]);
  if (s.traffic >= 45)
    tips.push([
      'Roads are busy. Link homes to jobs with transit.',
      'traffic',
      city.traffic.indexOf(s.worst),
    ]);
  if (c.worstAir >= 0 && city.civic!.bands.pollution[c.worstAir] >= 25)
    tips.push(['The air is smoggy near some homes. Add parks.', 'pollution', c.worstAir]);
  if (c.leastSafe >= 0 && c.safety < 70)
    tips.push(['Some homes need a fire or police station nearby.', 'safety', c.leastSafe]);
  if (!tips.length) tips.push(['All good. See where land is worth the most.', 'landValue', -1]);
  const advisor = document.getElementById('advisor');
  // Avoid replacing a focused button when the next month rolls over.
  if (advisor && !advisor.contains(document.activeElement))
    advisor.innerHTML = tips
      .slice(0, 3)
      .map(
        ([text, layer, index]) =>
          `<button data-advice="${layer}" data-index="${index}" class="row">${text}<b>Show</b></button>`,
      )
      .join('');
}
