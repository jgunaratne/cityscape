// Plays through a first visit: welcome, tour, naming, backups and earlier saves.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { chromium } from 'playwright-core';
import type { Browser, Page } from 'playwright-core';
import { preview } from 'vite';
import { City } from '../src/shared/sim.ts';

const server = await preview({ preview: { host: '127.0.0.1', port: 4195, strictPort: true } });
const issues: string[] = [];
let browser: Browser | undefined;
const visit = async (width: number, height: number): Promise<Page> => {
  const context = await browser!.newContext({
    viewport: { width, height },
    reducedMotion: 'reduce',
  });
  const page = await context.newPage();
  page.setDefaultTimeout(15000);
  page.on('pageerror', (e) => issues.push(e.message));
  page.on('console', (m) => {
    if (m.type() === 'error') issues.push(m.text());
  });
  await page.goto('http://127.0.0.1:4195/');
  await page.waitForSelector('#welcome');
  return page;
};
const saved = async (page: Page): Promise<City> =>
  City.load(await page.evaluate(() => localStorage.getItem('cityscape.city.v1')));
const step = (page: Page) => page.textContent('#tour h2 i');
try {
  browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
  });
  const p = await visit(1280, 780);
  // Time waits behind the welcome screen, and shortcuts don't reach the game.
  await p.keyboard.press('1');
  assert.equal(await p.isVisible('#brush'), false);
  await p.click('#welcome [value="tour"]');
  assert.equal(await step(p), '1/6');
  await p.click('#tourAction');
  assert.equal(await p.getAttribute('[data-group="1"]', 'aria-pressed'), 'true');
  await p.mouse.move(400, 130);
  await p.mouse.down();
  await p.mouse.move(300, 130, { steps: 4 });
  await p.mouse.up();
  await p.waitForFunction(() => document.querySelector('#tour h2 i')?.textContent === '2/6');
  for (const next of ['3/6', '4/6', '5/6', '6/6']) {
    await p.click('#tourSkip');
    assert.equal(await step(p), next);
  }
  await p.click('#tourAction');
  await p.mouse.click(640, 420);
  await p.waitForSelector('#lotStatus, #clearTile');
  await p.click('#close');
  await p.click('#tourFinish');
  assert.equal(await p.isVisible('#tour'), false);
  console.log('Passed welcome and the tour.');

  await p.click('.identity');
  await p.fill('#newName', 'Test <b>Bay</b>');
  await p.click('#save');
  assert.equal(await p.textContent('#name'), 'Test <b>Bay</b>');
  assert.equal((await saved(p)).name, 'Test <b>Bay</b>');
  await p.click('.identity');
  const [file] = await Promise.all([p.waitForEvent('download'), p.click('#exportCity')]);
  assert.match(file.suggestedFilename(), /^test-b-bay-b-.*\.zoneborough\.json$/);
  const path = await file.path();
  assert.ok((JSON.parse(await readFile(path, 'utf8')) as { entries: object }).entries);
  const [photo] = await Promise.all([p.waitForEvent('download'), p.click('#photo')]);
  const image = await readFile(await photo.path());
  // A blank canvas compresses to almost nothing.
  assert.ok(image.length > 200_000, `Photo is only ${image.length} bytes`);

  await p.reload();
  await p.waitForSelector('#settings');
  assert.equal(await p.isVisible('#welcome'), false);
  await p.click('.identity');
  await p.fill('#newName', 'Second town');
  await p.press('#newName', 'Enter');
  assert.equal(await p.textContent('#name'), 'Second town');
  await p.click('.identity');
  const pickFile = async (file: string | { name: string; mimeType: string; buffer: Buffer }) => {
    const [chooser] = await Promise.all([p.waitForEvent('filechooser'), p.click('#importCity')]);
    await chooser.setFiles(file);
  };
  await pickFile({ name: 'bad.json', mimeType: 'application/json', buffer: Buffer.from('{}') });
  await p.waitForFunction(() => document.querySelector('#note')?.textContent?.includes('damaged'));
  await pickFile(path);
  await p.waitForSelector('#confirmRestore');
  assert.equal(await p.textContent('#restoreName'), 'Test <b>Bay</b>');
  await p.click('#cancelRestore');
  assert.equal(await p.textContent('#name'), 'Second town');
  await pickFile(path);
  await p.click('#confirmRestore');
  assert.equal(await p.textContent('#name'), 'Test <b>Bay</b>');
  await p.click('.identity');
  await p.click('[data-open="saves"]');
  const previous = p.locator('[data-save]').first();
  assert.match((await previous.textContent()) ?? '', /Second town/);
  await previous.click();
  await p.click('#confirmRestore');
  assert.equal((await saved(p)).name, 'Second town');
  console.log('Passed naming, photo, backup, import and earlier saves.');

  // Every panel must fit the narrowest phones without sideways scrolling.
  for (const [width, height] of [
    [320, 568],
    [390, 844],
    [844, 390],
  ] as const) {
    const phone = await visit(width, height);
    const card = await phone.locator('#welcome').boundingBox();
    assert.ok(card && card.x >= 0 && card.y >= 0 && card.x + card.width <= width);
    await phone.click('#welcome [value="empty"]');
    await phone.waitForFunction(() => localStorage.getItem('cityscape.city.v1'));
    assert.equal((await saved(phone)).stats.pop, 0);
    for (const name of ['cityMenu', 'settings', 'budget', 'layers', 'milestones', 'help']) {
      await phone.evaluate((open) => {
        const link = document.createElement('button');
        link.dataset.open = open;
        document.getElementById('hud')!.append(link);
        link.click();
        link.remove();
      }, name);
      const wide = await phone.evaluate(() => {
        const panel = document.getElementById('panel')!;
        return panel.scrollWidth - panel.clientWidth;
      });
      assert.ok(wide <= 1, `${name} is ${wide}px too wide at ${width}px`);
      await phone.click('#close');
    }
    await phone.context().close();
  }
  assert.deepEqual(issues, []);
  console.log('Passed panel fit on small screens.');
} finally {
  await browser?.close();
  await server.close();
}
