// Exercises the built bundle and its real same-origin WebSocket server. The
// browser does not opt in to Gemini: this test must never spend API quota.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { chromium } from 'playwright-core';
import type { Browser, Page } from 'playwright-core';
import { preview } from 'vite';
import { City } from '../src/shared/sim.ts';
import { buildMegacity } from './benchmark.ts';
import { score } from '../src/audio/music.ts';

const server = await preview({ preview: { host: '127.0.0.1', port: 4186 } });
const base = 'http://127.0.0.1:4186/';
const issues: string[] = [];
const loadedEffects = new Set<string>();
let browser: Browser | undefined;
async function createPlayer(url: string): Promise<Page> {
  const page = await browser!.newPage({
    viewport: { width: 1280, height: 780 },
    reducedMotion: 'reduce',
  });
  page.on('response', (response) => {
    if (response.ok() && response.url().includes('/sfx/')) {
      const file = response.url().split('/').at(-1);
      if (file) loadedEffects.add(file);
    }
  });
  page.on('pageerror', (e) => {
    issues.push(e.message);
    console.error(e.message);
  });
  page.on('console', (m) => {
    if (m.type() === 'error') issues.push(m.text());
  });
  await page.goto(url);
  await page.waitForSelector('#settings', { timeout: 15000 });
  if (await page.isVisible('#welcome')) await page.click('#welcome [value="skip"]');
  await page.evaluate(() => document.fonts.ready);
  return page;
}
const drag = async (page: Page, x: number, y: number, toX: number, toY: number) => {
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(toX, toY, { steps: 2 });
  await page.mouse.up();
};
const checkSync = async (a: Page, b: Page) => {
  const balance = await a.textContent('#funds');
  await b.waitForFunction((v) => document.getElementById('funds')?.textContent === v, balance, {
    timeout: 7000,
  });
};
try {
  browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
  });
  const p = await createPlayer(base);
  await p.click('[data-speed="0"]');
  await p.addScriptTag({ path: createRequire(import.meta.url).resolve('axe-core/axe.min.js') });
  const violations = await p.evaluate(async () => {
    const axe = (
      window as unknown as {
        axe: {
          run: (ctx: Document) => Promise<{
            violations: Array<{
              id: string;
              impact?: string | null;
              nodes: Array<{ target: unknown }>;
            }>;
          }>;
        };
      }
    ).axe;
    return (await axe.run(document)).violations.map(
      (v) => [v.id, v.impact, v.nodes[0].target] as const,
    );
  });
  console.log('HUD accessibility checks:', violations);
  assert.equal(violations.filter(([, severity]) => severity === 'critical').length, 0);
  for (const preset of ['sunset', 'night', 'day']) {
    await p.click('#lightCycle');
    assert.equal(await p.getAttribute('#lightCycle', 'data-light'), preset);
  }
  await p.waitForFunction(
    () =>
      performance
        .getEntriesByType('resource')
        .filter(
          (entry) =>
            entry.name.includes('/materials/') &&
            (entry as PerformanceResourceTiming).decodedBodySize > 0,
        ).length === 12,
  );
  if ((await p.getAttribute('#music', 'data-state')) === 'paused') {
    await p.click('#music');
  }
  await p.waitForSelector('#music[data-state=playing]');
  await p.click('#settings');
  const opening = await p.textContent('#trackName');
  const first = score.findIndex((track) => track.title === opening);
  assert.ok(first >= 0);
  assert.equal(score.length, 12);
  for (let n = 1; n <= score.length; n++) {
    await p.click('#nextTrack');
    await p.waitForSelector('#music[data-state=playing]');
    assert.equal(await p.textContent('#trackName'), score[(first + n) % score.length].title);
  }
  await p.click('#scoreMute');
  assert.equal(await p.textContent('#musicPercent'), 'Off');
  await p.click('#scoreMute');
  await p.locator('#musicVolume').evaluate((el) => {
    (el as HTMLInputElement).value = '31';
    el.dispatchEvent(new Event('input', { bubbles: true }));
  });
  assert.equal(await p.textContent('#musicPercent'), '31%');
  await p.click('#scorePlay');
  await p.click('#close');
  console.log('Passed texture delivery, twelve Lyria tracks, wraparound, volume and mute.');
  await p.click('#layers');
  await p.click('[data-layer="transit"]');
  assert.equal(await p.getAttribute('[data-layer="transit"]', 'aria-pressed'), 'true');
  await p.click('[data-layer="underground"]');
  assert.ok(await p.isVisible('#underground'));
  await p.click('#exitMetro');
  await p.click('#layers');
  await p.click('[data-layer="traffic"]');
  assert.match((await p.textContent('#panel')) ?? '', /Jammed/);
  await p.click('[data-layer=""]');
  await p.click('#close');
  await p.click('#budget');
  assert.match((await p.textContent('#supply')) ?? '', /Trips at rush hour/);
  await p.click('#close');
  await p.click('[data-group="2"]');
  await p.click('#hand');
  assert.equal(await p.getAttribute('#hand', 'aria-pressed'), 'true');
  const startingCash = await p.textContent('#funds');
  await drag(p, 650, 384, 360, 304);
  assert.equal(await p.textContent('#funds'), startingCash);
  await p.keyboard.press('p');
  assert.equal(await p.getAttribute('[data-tool="2"]', 'aria-pressed'), 'true');
  await p.click('#cancel');
  await p.click('#home');
  console.log('Hand pans without building, restores prior tool.');
  const beforePlan = await p.textContent('#funds');
  const basePop = await p.textContent('#pop');
  await p.click('#grow');
  await p.selectOption('#blocks', '4');
  await p.selectOption('#priority', 'jobs');
  await p.click('#planDistrict');
  await p.waitForSelector('#buildDistrict', { timeout: 9000 });
  assert.equal(await p.textContent('#funds'), beforePlan);
  await p.click('#buildDistrict');
  assert.notEqual(await p.textContent('#funds'), beforePlan);
  assert.equal(await p.textContent('#pop'), basePop);
  await p.keyboard.press('Control+z');
  assert.equal(await p.textContent('#funds'), beforePlan);
  assert.equal(await p.textContent('#pop'), basePop);
  await p.click('#home');
  console.log('Passed lighting presets, multi-block preview, approval and undo.');
  for (const mode of ['ISO', '2D', '3D', '2D']) {
    await p.click(`[data-mode="${mode}"]`);
    assert.equal(await p.getAttribute(`[data-mode="${mode}"]`, 'aria-pressed'), 'true');
  }
  await p.click('.identity');
  await p.click('[data-open="newCity"]');
  await p.click('#empty');
  await p.click('[data-speed="0"]');
  // Make sure the selected footprint, not the number of mouse events, defines the purchase.
  await p.click('[data-group="6"]');
  await p.click('[data-tool="21"]');
  assert.equal(await p.getAttribute('[data-size="3"]', 'aria-pressed'), 'true');
  await p.click('[data-size="4"]');
  await p.mouse.click(520, 290);
  assert.equal(await p.textContent('#funds'), '$3,500');
  await p.click('#undo');
  await p.click('[data-size="3"]');
  await p.mouse.click(520, 290);
  assert.equal(await p.textContent('#funds'), '$3,750');
  await p.click('[data-group="1"]');
  await p.mouse.move(520, 290);
  assert.match((await p.textContent('#preview')) ?? '', /Clears 9 lots, \$55/);
  await p.mouse.click(520, 290);
  assert.equal(await p.textContent('#funds'), '$3,695');
  await p.click('#undo');
  assert.equal(await p.textContent('#funds'), '$3,750');
  await p.click('#undo');
  await p.click('[data-group="8"]');
  await p.click('[data-shelf="Civic"]');
  await p.click('[data-tool="39"]');
  await p.mouse.click(520, 290);
  assert.equal(await p.textContent('#funds'), '$3,350');
  await p.click('#undo');
  await p.click('[data-shelf="Attractions"]');
  await p.click('[data-tool="45"]');
  await p.mouse.click(520, 290);
  assert.equal(await p.textContent('#funds'), '$3,100');
  await p.click('#undo');
  await p.click('[data-shelf="Transport"]');
  await p.click('[data-tool="24"]');
  assert.equal(await p.getAttribute('[data-size="8"]', 'aria-pressed'), 'true');
  await p.mouse.click(420, 160);
  assert.equal(await p.textContent('#funds'), '$1,900');
  await p.click('#undo');
  await p.click('[data-shelf="Education"]');
  await p.click('[data-tool="8"]');
  await p.mouse.click(440, 255);
  assert.equal(await p.textContent('#funds'), '$4,050');
  await p.click('#undo');
  await p.click('[data-group="33"]');
  await p.click('[data-tool="34"]');
  await p.mouse.click(500, 270);
  assert.equal(await p.textContent('#funds'), '$4,415');
  await p.click('[data-group="1"]');
  await p.mouse.click(500, 270);
  assert.equal(await p.textContent('#funds'), '$4,405');
  await p.click('#undo');
  await p.click('#undo');
  await p.click('#curvePath');
  await drag(p, 460, 230, 840, 412);
  assert.notEqual(await p.textContent('#funds'), '$4,500');
  await p.click('#undo');
  await p.click('#gridPath');
  await p.click('#cancel');
  console.log(
    'Passed traffic, 3×3 and 4×4 plants, hospital, zoo, airport, school, mixed zones and curved streets.',
  );
  // The Transit button must open the real overlay, not just change the selected group.
  await p.keyboard.press('9');
  assert.equal(await p.locator('#brush [data-tool]').count(), 9);
  for (let i = 0; i < 6; i++) await p.keyboard.press('Tab');
  await p.keyboard.press('Enter');
  assert.equal(
    await p.evaluate(() => (document.activeElement as HTMLElement | null)?.dataset.tool),
    '19',
  );
  assert.ok(await p.isVisible('#underground'));
  for (const id of [16, 17, 36, 62, 46, 18, 19, 20, 37]) {
    await p.click(`[data-tool="${id}"]`);
    assert.equal(await p.getAttribute(`[data-tool="${id}"]`, 'aria-pressed'), 'true');
    assert.equal(await p.isVisible('#underground'), [19, 20, 37].includes(id));
  }
  await p.mouse.click(700, 340);
  assert.equal(await p.textContent('#funds'), '$4,260');
  await p.click('#undo');
  await p.click('#exitMetro');
  assert.equal(await p.isVisible('#underground'), false);
  await p.click('[data-tool="46"]');
  await drag(p, 400, 340, 590, 340);
  assert.equal(await p.textContent('#funds'), '$4,025');
  await p.click('[data-tool="18"]');
  await p.mouse.click(400, 340);
  await p.click('[data-tool="36"]');
  await drag(p, 640, 340, 790, 340);
  await p.click('[data-tool="19"]');
  await drag(p, 790, 340, 935, 340);
  await p.click('[data-tool="20"]');
  await p.mouse.click(935, 340);
  await p.click('#cancel');
  await p.click('.identity');
  await p.click('#save');
  const connected = City.load(await p.evaluate(() => localStorage.getItem('cityscape.city.v1')));
  assert.equal(connected.stats.activeStops, 2);
  assert.equal(connected.stats.elevatedRails, 5);
  assert.equal(connected.stats.fastTrack, 4);
  assert.equal(
    connected.portals.reduce((sum, n) => sum + n),
    1,
  );
  for (let k = 0; k < 5; k++) await p.keyboard.press('Control+z');
  assert.equal(await p.textContent('#funds'), '$4,500');
  await p.click('[data-mode="3D"]');
  await p.keyboard.press('u');
  assert.ok(await p.isVisible('#metroKey'));
  await p.keyboard.press('u');
  assert.equal(await p.getAttribute('[data-mode="3D"]', 'aria-pressed'), 'true');
  await p.click('[data-mode="2D"]');
  console.log(
    'Passed Transit palette, elevated-to-express ramp, subway portal, through service and camera restore.',
  );
  // Pan a flat, north-up view to a straight reach of the starter river.
  // At this viewport these points span x=75, z=82..90 (5 water, 4 land).
  await drag(p, 701, 538, 701, 148);
  await p.click('[data-group="16"]');
  await p.click('[data-tool="17"]');
  await p.click('#bridgePicker');
  assert.equal(await p.locator('[data-bridge]').count(), 6);
  await p.focus('[data-bridge="5"]');
  await p.keyboard.press('Tab');
  assert.equal(await p.evaluate(() => document.activeElement?.id), 'close');
  await p.keyboard.press('Shift+Tab');
  assert.equal(
    await p.evaluate(() => (document.activeElement as HTMLElement | null)?.dataset.bridge),
    '5',
  );
  await p.click('[data-bridge="2"]');
  assert.match((await p.textContent('#bridgePicker')) ?? '', /Golden Gate/);
  await p.mouse.move(400, 135);
  await p.mouse.down();
  await p.mouse.move(400, 529, { steps: 3 });
  assert.match((await p.textContent('#preview')) ?? '', /with bridge \(Golden Gate\), \$280/);
  await p.mouse.up();
  assert.equal(await p.textContent('#funds'), '$4,220');
  await p.click('[data-tool="18"]');
  await p.mouse.click(400, 135);
  await p.mouse.click(400, 529);
  await p.click('#cancel');
  await p.click('.identity');
  await p.click('#save');
  const line = City.load(await p.evaluate(() => localStorage.getItem('cityscape.city.v1')));
  assert.equal(line.stats.bridges, 5);
  assert.equal(line.bridgeStyle.filter((style) => style === 2).length, 5);
  assert.equal(line.stats.activeStops, 2);
  await p.mouse.click(400, 350);
  assert.match((await p.textContent('#heading')) ?? '', /Rail bridge/);
  await p.click('#close');
  for (let k = 0; k < 3; k++) await p.keyboard.press('Control+z');
  assert.equal(await p.textContent('#funds'), '$4,500');
  await p.click('#home');
  console.log('Passed rail drag across water, price, station connections, inspection and undo.');
  await p.click('[data-group="1"]');
  await p.click('[data-tool="12"]');
  await drag(p, 460, 310, 795, 310);
  const roadBalance = await p.textContent('#funds');
  assert.notEqual(roadBalance, '$4,500');
  await p.click('#undo');
  assert.equal(await p.textContent('#funds'), '$4,500');
  await p.click('[data-tool="13"]');
  await drag(p, 460, 310, 795, 310);
  await p.click('[data-group="2"]');
  await drag(p, 470, 356, 714, 356);
  assert.equal(await p.textContent('#pop'), '0');
  await p.click('#cancel');
  await p.mouse.click(570, 356);
  assert.match((await p.textContent('#lotStatus')) ?? '', /Needs more power/);
  await p.click('#close');
  await p.click('[data-group="6"]');
  await p.mouse.click(360, 255);
  await p.click('[data-tool="7"]');
  await p.mouse.click(435, 255);
  assert.equal(await p.textContent('#pop'), '0');
  // Transit needs a real destination, not just two stops near houses.
  await p.click('[data-group="3"]');
  await drag(p, 655, 255, 792, 255);
  await p.click('[data-speed="3"]');
  await p.waitForFunction(
    () =>
      Number(document.querySelector('#pop')?.textContent) > 0 &&
      document.querySelector('#date')?.textContent !== 'Jan 2026' &&
      !/^(Feb|Mar|Apr) 2026/.test(document.querySelector('#date')?.textContent ?? ''),
    null,
    {
      timeout: 15000,
    },
  );
  await p.click('[data-speed="0"]');
  console.log('Passed vacant zoning and delayed, utility-served construction.');
  await p.click('[data-group="16"]');
  await p.click('[data-tool="16"]');
  await p.mouse.click(460, 310);
  await p.mouse.click(795, 310);
  await p.click('[data-tool="19"]');
  await drag(p, 470, 405, 710, 405);
  await p.click('[data-tool="20"]');
  await p.mouse.click(470, 405);
  await p.mouse.click(710, 405);
  await p.click('#cancel');
  await p.click('.identity');
  await p.fill('#newName', 'Test Bay');
  await p.press('#newName', 'Enter');
  const saved = City.load(await p.evaluate(() => localStorage.getItem('cityscape.city.v1')));
  assert.equal(saved.name, 'Test Bay');
  assert.equal(saved.stats.activeStops, 4);
  assert.ok(saved.stats.riders > 0);
  await p.reload();
  await p.waitForSelector('#network');
  assert.equal(await p.textContent('#name'), 'Test Bay');
  console.log('Passed view changes, zoning, road drag, undo, transit and local save.');
  await p.click('[data-speed="0"]');
  await p.click('#network');
  await p.fill('#playerName', 'Alex');
  await p.click('#host');
  await p.waitForSelector('#invite', { timeout: 7000 });
  const invite = await p.inputValue('#invite');
  assert.ok(invite.startsWith(base + '#room='));
  const guest = await createPlayer(invite);
  await guest.fill('#playerName', 'Sam');
  await guest.click('#join');
  await guest.waitForSelector('#invite', { timeout: 7000 });
  assert.ok(await guest.isDisabled('[data-speed="1"]'));
  await p.waitForFunction(() => document.querySelector('#players')?.textContent?.includes('Sam'));
  await guest.click('#close');
  await guest.click('[data-mode="2D"]');
  await guest.click('[data-group="5"]');
  await guest.mouse.click(640, 470);
  await guest.waitForFunction(() =>
    document.querySelector('#note')?.textContent?.includes('Sam built'),
  );
  await checkSync(guest, p);
  await p.click('#bot');
  await p.waitForFunction(() => document.querySelector('#bot')?.textContent?.includes('Remove'));
  await p.click('[data-speed="1"]');
  await p.waitForFunction(
    () => document.querySelector('#activity')?.textContent?.includes('(local)'),
    null,
    { timeout: 24000 },
  );
  console.log('Bot turn:', await p.textContent('#activity'));
  await checkSync(p, guest);
  await p.click('#bot');
  await p.click('#leave');
  await guest.waitForFunction(
    () => !(document.querySelector('[data-speed="1"]') as HTMLButtonElement | null)?.disabled,
  );
  console.log(
    'Passed independent clients, invite, shared edit, automated player and host transfer.',
  );
  await guest.close();
  for (const [width, height] of [
    [640, 400],
    [390, 844],
    [320, 710],
    [1024, 768],
    [1440, 900],
  ]) {
    await p.setViewportSize({ width, height });
    const fits = await p.evaluate(() =>
      [...document.querySelectorAll('.dock button,header button,.modes button')].every((btn) => {
        const r = btn.getBoundingClientRect();
        return r.x >= -1 && r.right <= innerWidth + 1;
      }),
    );
    assert.ok(fits, `HUD overflows ${width}x${height}`);
  }
  await p.setViewportSize({ width: 320, height: 710 });
  await p.click('[data-group="16"]');
  await p.click('[data-tool="19"]');
  assert.ok(await p.isVisible('#underground'));
  assert.ok(
    await p.locator('#brush button').evaluateAll((buttons) =>
      buttons.every((button) => {
        const { left, top, right, bottom } = button.getBoundingClientRect();
        return left >= 0 && right <= innerWidth && top >= 0 && bottom <= innerHeight;
      }),
    ),
  );
  await p.click('#cancel');
  await p.setViewportSize({ width: 1440, height: 900 });
  assert.ok(
    loadedEffects.has('rail.mp3') &&
      loadedEffects.has('road.mp3') &&
      loadedEffects.has('build.mp3'),
  );
  console.log('Omni audio delivered:', [...loadedEffects]);
  const large = buildMegacity();
  await p.evaluate((save) => localStorage.setItem('cityscape.city.v1', save), large.save());
  await p.reload();
  await p.waitForSelector('#network');
  assert.equal(await p.textContent('#pop'), large.stats.pop.toLocaleString('en-US'));
  await p.click('#enlarge');
  const map = await p.locator('#radar').boundingBox();
  assert.ok(map);
  await p.mouse.click(map.x + map.width * 0.48, map.y + map.height * 0.15);
  await p.click('#minus');
  await p.click('[data-mode="ISO"]');
  await p.click('#budget');
  assert.ok((await p.textContent('#supply'))?.includes(large.stats.riders.toLocaleString('en-US')));
  console.log('Opened million-resident save, navigated to dense core and changed views.');
  assert.deepEqual(issues, []);
  console.log('Passed compact, phone, tablet and desktop checks.');
} finally {
  await browser?.close();
  await server.close();
}
