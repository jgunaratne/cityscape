import { manageDevice } from '../server/devices.ts';
// Exercise the actual restart boundary with a private temporary save directory.
// The test model cannot send requests to an external service.
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createRequire } from 'node:module';
import { chromium } from 'playwright-core';
import type { Browser, BrowserContext, Page } from 'playwright-core';
import { preview } from 'vite';
import type { PreviewServer } from 'vite';
import { attachRooms } from '../server/rooms.ts';

const directory = mkdtempSync(
  join(process.env.TEST_TMPDIR || tmpdir(), 'cityscape-clock-browser-'),
);
const address = 'http://127.0.0.1:4198/';
const errors: string[] = [];
let server: PreviewServer | null = null;
const activeServer = (): PreviewServer | null => server;
let browser: Browser | undefined;
let context: BrowserContext;
let calls = 0;
async function open() {
  server = await preview({
    configFile: false,
    preview: { host: '127.0.0.1', port: 4198, strictPort: true },
    plugins: [
      {
        name: 'test-schedule',
        configurePreviewServer({ httpServer }) {
          attachRooms(httpServer, {
            awayDirectory: directory,
            enabled: true,
            model: 'gemini-4-neon',
            apiKey: 'unit-test',
            deviceDirectory: join(directory, 'devices'),
            awayDelayMs: 60000,
            fetchImpl: async () => {
              calls++;
              return Response.json({});
            },
          });
        },
      },
    ],
  });
  const page = await context.newPage();
  page.setDefaultTimeout(15000);
  page.on('pageerror', (e) => errors.push(e.message));
  await page.goto(address);
  await page.waitForSelector('#grow');
  if (await page.isVisible('#welcome')) await page.click('#welcome [value="skip"]');
  return page;
}
async function countDown(page: Page, selector: string): Promise<void> {
  await page.waitForSelector(selector);
  const start = (await page.textContent(selector))!;
  assert.match(start, /\d:\d\d/);
  await page.waitForFunction(
    ([sel, initial]: [string, string]) => document.querySelector(sel)?.textContent !== initial,
    [selector, start] as [string, string],
    { timeout: 5000 },
  );
  const seconds = (s: string): number => {
    const [, mins, secs] = s.match(/(\d+):(\d+)/)!;
    return Number(mins) * 60 + Number(secs);
  };
  assert.ok(seconds((await page.textContent(selector))!) < seconds(start));
}
try {
  browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/usr/bin/google-chrome',
  });
  context = await browser.newContext({
    viewport: { width: 1366, height: 820 },
    reducedMotion: 'reduce',
  });
  const first = await open();
  await first.click('[data-speed="0"]');
  await first.click('#grow');
  await first.click('[data-open="away"]');
  await first.click('#awayToggle:enabled');
  await first.waitForSelector('#approvalCommand');
  const id = (await first.textContent('#approvalCommand'))!.split(' ').at(-1)!;
  manageDevice(join(directory, 'devices'), 'approve', id);
  await first.click('#awayToggle:enabled');
  await countDown(first, '#turnTimer');
  await first.click('#close');
  await countDown(first, '#novaTimer');
  await first.click('#grow');
  await countDown(first, '#awayLabel');
  await first.close();
  await activeServer()?.close();
  server = null;
  const again = await open();
  await again.waitForSelector('#resumePilot');
  assert.equal(await again.isVisible('#turnTimer'), false);
  assert.match((await again.textContent('#awayInfo'))!, /Server restarted.*No turn scheduled/);
  await again.click('#close');
  assert.match((await again.textContent('#novaActivity'))!, /Paused.*Server restarted/);
  await again.click('#nova');
  await again.setViewportSize({ width: 390, height: 844 });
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
  console.log('Paused panel accessibility:', violations);
  assert.deepEqual(
    violations.filter((v) => v[1] === 'critical'),
    [],
  );
  assert.equal(await again.locator('input[type="password"]').count(), 0);
  manageDevice(join(directory, 'devices'), 'revoke', id);
  await again.press('#resumePilot', 'Enter');
  await again.waitForSelector('#resumeError:not(:empty)');
  assert.equal(await again.isVisible('#turnTimer'), false);
  manageDevice(join(directory, 'devices'), 'approve', id);
  await again.press('#resumePilot', 'Enter');
  await countDown(again, '#turnTimer');
  assert.equal(await again.isVisible('#resumePilot'), false);
  assert.equal(await again.getAttribute('[data-speed="0"]', 'aria-pressed'), 'true');
  await again.click('#awayToggle');
  await again.waitForSelector('#awayToggle[aria-checked=false]');
  assert.equal(await again.isVisible('#turnTimer'), false);
  assert.equal(calls, 0);
  assert.deepEqual(errors, []);
  console.log(
    'Passed timer in three views, pause on restart, revoked approval, keyboard resume and turning off. No live Gemini calls.',
  );
} finally {
  await browser?.close();
  await activeServer()?.close();
  rmSync(directory, { recursive: true, force: true });
}
