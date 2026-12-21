import { writeFileSync } from 'node:fs';
import { buildExample, EXAMPLE_IDS } from '../src/shared/examples.ts';

// Ship actual playable saves, not preview images or a request-time generator.
// Keep the catalog out of the initial WebGL bundle until the atlas opens.
const saves: Record<string, unknown> = {};
for (const id of EXAMPLE_IDS) {
  const city = buildExample(id);
  saves[id] = JSON.parse(city.save());
  console.log(
    `${city.name}: ${city.stats.pop.toLocaleString('en-US')} residents, ${city.stats.activeStops} connected stops`,
  );
}
writeFileSync(new URL('../src/shared/atlas.json', import.meta.url), JSON.stringify(saves) + '\n');
