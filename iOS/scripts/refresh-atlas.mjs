// Developer-only: bake the current web generator into the native client.
// Run from the repository root with node --import tsx iOS/scripts/refresh-atlas.mjs.
import assert from 'node:assert/strict';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { buildExample, EXAMPLE_IDS } from '../../src/shared/examples.ts';
import { City } from '../../src/shared/sim.ts';
import { validateSites } from '../../src/shared/sites.ts';

const output = new URL('../Generated/atlas.json', import.meta.url);
const templates = {};
for (const id of EXAMPLE_IDS) {
  const city = buildExample(id);
  const json = city.save();
  const restored = City.load(json);
  validateSites(restored);
  assert.equal(restored.terrainId, id);
  assert.deepEqual(restored.stats, city.stats);
  templates[id] = JSON.parse(json);
  console.log(`${city.name}: ${city.stats.pop} residents, ${city.stats.activeStops} active stops`);
}

const snapshot = JSON.stringify(templates) + '\n';
if (process.argv.includes('--check')) {
  assert.ok(readFileSync(output, 'utf8') === snapshot, 'Regenerate the native atlas and sync assets.');
} else {
  mkdirSync(new URL('.', output), { recursive: true });
  writeFileSync(output, snapshot);
}
