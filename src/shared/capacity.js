import { housing, isZone } from './zoning.js';

// Construction needs the first residents of a new building to fit, not just
// today's population. Count only lots that can actually reach a road.
export function growthNeeds(city) {
  const { pop, power, water, happy } = city.stats;
  let ready = 0,
    waiting = 0,
    isolated = 0;
  for (let i = 0; i < city.type.length; i++) {
    const t = city.type[i];
    if (!isZone(t) || city.level[i]) continue;
    if (!city.access[i]) {
      isolated++;
      continue;
    }
    ready++;
    waiting += housing[t]?.[1] ?? 0;
  }
  if (!pop && !ready && !isolated) return null;
  const target = Math.max(1, pop + waiting);
  const lackPower = Math.max(0, target - power);
  const lackWater = Math.max(0, target - water);
  const deficits = [];
  if (lackPower) deficits.push('power');
  if (lackWater) deficits.push('water');
  const issue = deficits.length
    ? 'utilities'
    : isolated
      ? 'access'
      : happy < 38
        ? 'happiness'
        : null;
  if (!issue) return null;
  const reason =
    issue === 'utilities'
      ? `More ${deficits.join(' and ')} needed for ${target.toLocaleString('en-US')} residents.`
      : issue === 'access'
        ? `${isolated} zoned ${isolated === 1 ? 'lot needs' : 'lots need'} a nearby road.`
        : `Happiness is ${happy}%. New buildings need 38%.`;
  return { issue, reason, target, lackPower, lackWater, ready, isolated };
}
