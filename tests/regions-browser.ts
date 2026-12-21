// This suite uses a fresh in-memory browser profile. No existing city, room
// or Gemini subscription participates in the test.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { chromium } from 'playwright-core';
import { preview } from 'vite';
import { City } from '../src/shared/sim.ts';
const server = await preview({
  configFile: false,
  preview: { port: 4199, host: '127.0.0.1', strictPort: true },
});
let browser;
try {
  browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
  });
  const p = await browser.newPage({
    viewport: { width: 1440, height: 900 },
    reducedMotion: 'reduce',
  });
  const issues: string[] = [];
  p.on('pageerror', (e) => issues.push(e.message));
  p.on('console', (m) => {
    if (m.type() === 'error') issues.push(m.text().slice(0, 400));
  });
  p.setDefaultTimeout(25000);
  const snap = async (tag: string): Promise<void> => {
    if (!process.env.CITYSCAPE_CAPTURE) return;
    await p.evaluate(
      () => new Promise<void>((r) => requestAnimationFrame(() => requestAnimationFrame(() => r()))),
    );
    await p.screenshot({ path: join(process.env.CITYSCAPE_CAPTURE, `region-${tag}.png`) });
  };
  const open = async (): Promise<void> => {
    await p.click('.identity');
    await p.click('[data-open="regions"]');
    await p.waitForSelector('#atlas');
  };
  const save = async (): Promise<City> =>
    City.load(await p.evaluate(() => localStorage.getItem('cityscape.city.v1')));
  const pick = (slot: string) => p.click(`[data-slot="${slot}"]`);
  const travel = async (slot: string): Promise<void> => {
    await pick(slot);
    await p.click('#visitCity');
    await p.click('[data-speed="0"]');
    const c = await save();
    assert.equal(c.terrainId, slot === 'home' ? 'azure' : slot);
    assert.ok(c.stats.pop > 0);
    assert.equal(await p.textContent('#name'), c.name);
    console.log(c.name, c.stats.pop, c.stats.regional.links.length, 'links');
  };
  await p.goto('http://127.0.0.1:4199/#regions');
  await p.waitForSelector('#atlas');
  await p.addScriptTag({ path: createRequire(import.meta.url).resolve('axe-core/axe.min.js') });
  await pick('nyc');
  await snap('atlas');
  const audit = await p.evaluate(async () =>
    (
      await (
        window as unknown as {
          axe: {
            run: (doc: Document) => Promise<{
              violations: { id: string; impact: string; nodes: { target: string[] }[] }[];
            }>;
          };
        }
      ).axe.run(document)
    ).violations.map((v) => [v.id, v.impact, v.nodes[0].target] as const),
  );
  console.log('Atlas accessibility', audit);
  assert.deepEqual(
    audit.filter((a) => a[1] === 'critical'),
    [],
  );
  assert.equal(await p.locator('[data-slot]').count(), 5);
  await p.click('[data-link="road"]');
  await travel('nyc');
  await snap('nyc');
  await p.reload();
  await p.click('[data-speed="0"]');
  assert.equal((await save()).stats.regional.links.length, 1);
  await p.click('#atlasOpen');
  await pick('sf');
  await p.click('[data-link="rail"]');
  await snap('links');
  assert.ok((await save()).stats.regional.rail > 0);
  await travel('sf');
  await snap('sf');
  assert.ok((await save()).stats.regional.rail > 0);
  await p.click('#layers');
  await p.click('[data-place="1"]');
  await snap('strait');
  await p.keyboard.press('r');
  await p.waitForSelector('#atlas');
  await travel('sea');
  await snap('sea');
  await open();
  await travel('la');
  await snap('la');
  await p.click('[data-mode="2D"]');
  await p.click('#layers');
  await p.click('[data-layer="density"]');
  await p.click('#close');
  await p.click('#minus');
  await p.click('#minus');
  await snap('la-density');
  await open();
  await travel('home');
  const original = await save();
  assert.equal(original.money, 3300);
  await p.click('#layers');
  await p.click('[data-open="centerPlan"]');
  await p.check('#onlyRaise');
  await p.click('#cancelDensity');
  assert.equal((await save()).money, original.money);
  await p.setViewportSize({ width: 390, height: 844 });
  await open();
  await pick('sf');
  await snap('phone');
  assert.ok(
    await p.evaluate(
      () =>
        document.querySelector('#panel')!.scrollWidth <=
        document.querySelector('#panel')!.clientWidth,
    ),
  );
  await p.click('#createLocal');
  await p.fill('#localCityName', 'Heron Bay');
  await p.selectOption('#localTerrain', 'sf');
  await p.click('#localCityForm button');
  await p.waitForSelector('#atlas', { state: 'hidden' });
  const local = await save();
  assert.equal(local.name, 'Heron Bay');
  assert.equal(local.stats.pop, 0);
  assert.equal(local.terrainId, 'sf');
  await open();
  await p.click('#createRegion');
  await p.fill('#regionName', 'South Coast');
  await p.click('#regionNameForm button');
  await p.waitForSelector('#atlas', { state: 'hidden' });
  await open();
  assert.equal(await p.locator('[data-slot]').count(), 5);
  await p.selectOption('#chooseRegion', '0');
  await p.waitForSelector('#atlas', { state: 'hidden' });
  assert.equal((await save()).name, original.name);
  assert.equal((await save()).money, 3300);
  assert.deepEqual(issues, []);
  console.log('Verified switching, links, persistence, new town and new region.');
} finally {
  await browser?.close();
  await server.close();
}
