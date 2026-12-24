import { manageDevice } from '../server/devices.ts';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
// Use the real built game with an isolated test server, a short grace period
// and a mock model. No credentials or live Gemini calls are used in this test.
import { strict as assert } from 'node:assert';
import { createRequire } from 'node:module';
import { chromium } from 'playwright-core';
import type { Browser } from 'playwright-core';
import { preview } from 'vite';
import { attachRooms } from '../server/rooms.ts';
import { City } from '../src/shared/sim.ts';

function withResolvers<T>(): {
  promise: Promise<T>;
  resolve: (value: T | PromiseLike<T>) => void;
  reject: (reason?: unknown) => void;
} {
  let resolve!: (value: T | PromiseLike<T>) => void;
  let reject!: (reason?: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

const devices = mkdtempSync(join(process.env.TEST_TMPDIR || tmpdir(), 'cityscape-device-test-'));
const chosen = withResolvers<{ url: string; id: number | undefined }>();
const allowFirst = withResolvers<void>();
const second = withResolvers<number | undefined>();
let calls = 0;
const server = await preview({
  configFile: false,
  preview: { host: '127.0.0.1', port: 4196, strictPort: true },
  plugins: [
    {
      name: 'test-away',
      configurePreviewServer({ httpServer }) {
        attachRooms(httpServer, {
          enabled: true,
          model: 'gemini-4-neon',
          apiKey: 'test-only',
          deviceDirectory: devices,
          awayDelayMs: 60,
          builderStepMs: 650,
          awayIntervalMs: 2200,
          minGeminiIntervalMs: 0,
          maxGeminiCallsPerRoom: 2,
          fetchImpl: async (url, args) => {
            calls++;
            const request = JSON.parse(args.body as string) as {
              contents: Array<{ parts: Array<{ text: string }> }>;
            };
            const { candidates } = JSON.parse(request.contents[0].parts[0].text) as {
              candidates: Array<{ optionId: number; category: string }>;
            };
            const id = candidates.find(
              (c) => c.category === (calls === 1 ? 'district' : calls === 2 ? 'save' : 'recovery'),
            )?.optionId;
            if (calls === 1) {
              chosen.resolve({ url, id });
              await allowFirst.promise;
            } else second.resolve(id);
            return {
              ok: true,
              json: async () => ({
                candidates: [
                  {
                    content: {
                      parts: [{ text: JSON.stringify({ optionId: String(id) }) }],
                    },
                  },
                ],
              }),
            };
          },
        });
      },
    },
  ],
});
const errors: string[] = [];
let browser: Browser | undefined;
try {
  browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
  });
  const context = await browser.newContext({
    viewport: { width: 1280, height: 780 },
    reducedMotion: 'reduce',
  });
  async function visit() {
    const page = await context.newPage();
    page.on('pageerror', (e) => errors.push(e.message));
    page.on('console', (m) => {
      if (m.type() === 'error') errors.push(m.text());
    });
    page.setDefaultTimeout(15000);
    await page.goto('http://127.0.0.1:4196/');
    await page.waitForSelector('#settings');
    if (await page.isVisible('#welcome')) await page.click('#welcome [value="skip"]');
    return page;
  }
  const page = await visit();
  await page.click('[data-speed="0"]');
  await page.click('#grow');
  await page.click('[data-open="away"]');
  await page.waitForSelector('#awayToggle:enabled');
  assert.equal(await page.getAttribute('#awayToggle', 'aria-checked'), 'false');
  assert.equal(await page.locator('input[type="password"]').count(), 0);
  await page.click('#awayToggle');
  await page.waitForSelector('#approvalCommand');
  const id = (await page.textContent('#approvalCommand'))!.split(' ').at(-1)!;
  assert.match(id, /^[a-f0-9]{24}$/);
  assert.equal(calls, 0);
  manageDevice(devices, 'approve', id);
  await page.click('#awayToggle:enabled');
  await page.waitForSelector('#awayToggle[aria-checked=true]');
  await page.click('#close');
  await page.click('[data-mode="2D"]');
  await page.click('[data-group="16"]');
  await page.click('[data-tool="19"]');
  await page.mouse.click(645, 340);
  await page.click('#cancel');
  await page.waitForFunction(() => document.querySelector('#funds')?.textContent === '$4,430');
  const initial = City.load(
    (await page.evaluate(() => localStorage.getItem('cityscape.city.v1')))!,
  );
  assert.equal(initial.stats.pop, new City().stats.pop);
  assert.ok(initial.under.includes(19));
  const bounded = <T>(promise: Promise<T>): Promise<T> =>
    Promise.race([
      promise,
      new Promise<never>((_, reject) =>
        setTimeout(() => reject(new Error('No model request')), 12000).unref(),
      ),
    ]);
  const result = await bounded(chosen.promise);
  assert.match(result.url, /gemini-4-neon:generateContent$/);
  assert.ok(result.id);
  assert.equal(calls, 1); // First decision already in flight with a visible page.
  await page.click('#nova');
  allowFirst.resolve();
  // The new district is beyond the default 2D viewport. Nova never pans
  // another player's camera until they explicitly choose to visit the site.
  await page.click('#watchNova');
  await page.waitForSelector('#novaCursor:not([hidden])');
  await page.click('#nova');
  await page.waitForSelector('#awayReport li');
  assert.match((await page.textContent('#awayReport'))!, /road tiles.*new zones/i);
  const live = City.load((await page.evaluate(() => localStorage.getItem('cityscape.city.v1')))!);
  assert.ok(live.stats.roads > initial.stats.roads);
  assert.equal(live.month, 0);
  assert.ok(live.under.includes(19));
  assert.equal(calls, 1);
  await page.close();
  assert.ok(await bounded(second.promise));
  const again = await visit();
  await again.waitForSelector('#awayReport li');
  assert.match((await again.textContent('#awayUsage'))!, /2 API calls · No turn cap/);
  const after = City.load((await again.evaluate(() => localStorage.getItem('cityscape.city.v1')))!);
  assert.equal(after.month, 4);
  assert.ok(after.under.includes(19));
  assert.ok(after.stats.roads > initial.stats.roads);
  assert.equal(await again.getAttribute('[data-speed="0"]', 'aria-pressed'), 'true');
  await again.addScriptTag({ path: createRequire(import.meta.url).resolve('axe-core/axe.min.js') });
  const violations = await again.evaluate(async () => {
    const axe = (
      window as unknown as {
        axe: {
          run: (ctx: Document) => Promise<{
            violations: Array<{ id: string; impact?: string | null }>;
          }>;
        };
      }
    ).axe;
    return (await axe.run(document)).violations.map((v) => [v.id, v.impact ?? null] as const);
  });
  assert.deepEqual(
    violations.filter((v) => v[1] === 'critical'),
    [],
  );
  console.log('AI Autopilot accessibility:', violations);
  await again.setViewportSize({ width: 390, height: 844 });
  await again.click('#awayToggle');
  await again.waitForSelector('#awayToggle[aria-checked=false]');
  assert.equal(await again.evaluate(() => localStorage.getItem('cityscape.away.v1')), null);
  await again.click('#close');
  await again.click('#settings');
  await again.click('[data-open="away"]');
  await again.waitForSelector('#awayToggle:enabled');
  await again.selectOption('#awayMode', 'local');
  await again.click('#awayToggle');
  await again.waitForSelector('#awayToggle[aria-checked=true]');
  await again.click('#awayToggle');
  await again.waitForSelector('#awayToggle[aria-checked=false]');
  await again.click('#close');
  await again.goto('http://127.0.0.1:4196/#district=market');
  await again.waitForSelector('#buildDistrict');
  assert.equal(await again.textContent('#districtName'), 'Market district');
  const previewCash = await again.textContent('#funds');
  await again.click('#buildDistrict');
  assert.notEqual(await again.textContent('#funds'), previewCash);
  await again.reload();
  await again.waitForSelector('#settings');
  assert.equal(await again.isVisible('#awayReport'), false);
  assert.equal(calls, 2);
  const short = new City();
  for (let i = 0; i < short.type.length; i++) {
    if ([6, 7].includes(short.type[i])) short.build(0, [i]);
  }
  await again.evaluate((s) => localStorage.setItem('cityscape.city.v1', s), short.save());
  await again.goto('http://127.0.0.1:4196/');
  await again.reload();
  await again.click('[data-speed="0"]');
  await again.setViewportSize({ width: 1280, height: 780 });
  await again.click('#grow');
  await again.click('#resolveGrowth');
  await again.waitForSelector('#buildDistrict');
  assert.match((await again.textContent('#growth'))!, /Gemini · Growth recovery/);
  assert.match((await again.textContent('#buildDistrict'))!, /Build fix/);
  assert.equal(await again.evaluate(() => document.activeElement?.id), 'districtName');
  await again.setViewportSize({ width: 375, height: 667 });
  await again.keyboard.press('Tab');
  await again.waitForFunction(() => {
    const focused = document.activeElement;
    const panel = document.querySelector('#panel');
    if (!focused || !panel) return false;
    const bounds = focused.getBoundingClientRect();
    const panelBounds = panel.getBoundingClientRect();
    return (
      focused.id === 'buildDistrict' &&
      bounds.bottom <= panelBounds.bottom &&
      bounds.top >= panelBounds.top
    );
  });
  await again.setViewportSize({ width: 1280, height: 780 });
  await again.evaluate(() => {
    document.querySelector('#panel')!.scrollTop = 0;
  });
  assert.equal(calls, 3);
  const load = async () =>
    City.load((await again.evaluate(() => localStorage.getItem('cityscape.city.v1')))!);
  assert.equal((await load()).stats.power, 0);
  if (process.env.CITYSCAPE_CAPTURE)
    await again.screenshot({ path: join(process.env.CITYSCAPE_CAPTURE, 'capacity-fix.png') });
  await again.click('#buildDistrict');
  const restored = await load();
  assert.ok(
    restored.stats.power >= restored.stats.pop && restored.stats.water >= restored.stats.pop,
  );
  assert.equal(restored.money, short.money - 380);
  console.log(
    'Verified a simulated Gemini capacity fix: one request, preview, approval and restored power and water.',
  );
  assert.deepEqual(errors, []);
  console.log(
    'Verified on/off, one-time browser approval, concurrent player edit, visible Nova cursor, live district, real tab close, offline turn, four simulated months, reconnect and phone toggle.',
  );
} finally {
  await browser?.close();
  await server.close();
  rmSync(devices, { recursive: true, force: true });
}
