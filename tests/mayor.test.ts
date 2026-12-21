import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TILE } from '../src/shared/sim.ts';
import { mayorTurn } from '../server/ai/mayor.ts';
import type { FetchLike } from '../server/ai/planner.ts';

function snapshotOccupied(city: City): Array<[number, number]> {
  const occupied: Array<[number, number]> = [];
  for (let i = 0; i < city.type.length; i++) {
    if (city.type[i] !== 0) {
      occupied.push([i, city.type[i]]);
    }
  }
  return occupied;
}

test('Local mode executes best local plan without network requests or ticking the clock', async () => {
  const city = new City(true);
  const startMonth = city.month;
  let fetchCalled = 0;
  const fetchImpl = async () => {
    fetchCalled++;
    throw new Error('Local mode must not call fetch');
  };

  const result = await mayorTurn(city, { mode: 'local', fetchImpl });
  assert.equal(fetchCalled, 0);
  assert.equal(city.month, startMonth, 'mayorTurn must not tick city.month');
  assert.ok(typeof result.action === 'string');
  assert.match(result.action, /\$[\d,]+/);
  assert.equal(result.error, undefined);
});

test('Gemini mode uses exactly one requestChoice call, forwards options, and never leaks user or model text', async () => {
  const city = new City(true);
  city.name = 'USER_SECRET_CITY_NAME_DO_NOT_LEAK';
  const fakeKey = 'AIzaMockMayorTestKey123456';

  let fetchCalls = 0;
  const captured: {
    url: string;
    headers: Record<string, string> | null;
    payload: { contents: Array<{ parts: Array<{ text: string }> }> } | null;
    timeoutSignal: AbortSignal | null | undefined;
  } = {
    url: '',
    headers: null,
    payload: null,
    timeoutSignal: null,
  };

  const fetchImpl: FetchLike = async (url, init) => {
    fetchCalls++;
    captured.url = url;
    assert.ok(init.headers && !(init.headers instanceof Headers) && !Array.isArray(init.headers));
    captured.headers = init.headers;
    captured.timeoutSignal = init.signal;
    assert.ok(typeof init.body === 'string');
    const parsedPayload = JSON.parse(init.body) as {
      contents: Array<{ parts: Array<{ text: string }> }>;
    };
    captured.payload = parsedPayload;
    const body = JSON.parse(parsedPayload.contents[0].parts[0].text) as {
      candidates: Array<{ optionId: number; category: string }>;
    };
    const serviceChoice = body.candidates.find((c) => c.category === 'service');
    assert.ok(serviceChoice, 'Should offer a service candidate');
    assert.ok(
      body.candidates.some((c) => c.category === 'district'),
      'Should offer a district candidate',
    );
    assert.ok(
      body.candidates.some((c) => c.category === 'save'),
      'Should offer a save candidate',
    );
    return Response.json({
      candidates: [
        {
          content: {
            parts: [
              {
                text: JSON.stringify({
                  optionId: serviceChoice.optionId,
                  reason: 'VERBATIM_MODEL_REASON_MUST_NOT_APPEAR',
                }),
              },
            ],
          },
        },
      ],
    });
  };

  const res = await mayorTurn(city, {
    mode: 'gemini',
    enabled: true,
    model: 'gemini-4-neon',
    apiKey: fakeKey,
    timeoutMs: 2500,
    fetchImpl,
  });

  assert.equal(fetchCalls, 1, 'planDistrict and candidate generation must not make extra requests');
  assert.match(captured.url, /\/models\/gemini-4-neon:generateContent$/);
  assert.ok(captured.headers);
  assert.equal(captured.headers['x-goog-api-key'], fakeKey);
  assert.ok(captured.timeoutSignal instanceof AbortSignal);
  assert.equal(
    JSON.stringify(captured.payload).includes('USER_SECRET_CITY_NAME_DO_NOT_LEAK'),
    false,
  );
  assert.equal(JSON.stringify(captured.payload).includes(fakeKey), false);

  assert.ok(typeof res.action === 'string');
  assert.match(res.action, /\$[\d,]+/);
  assert.equal(res.action.includes('VERBATIM_MODEL_REASON_MUST_NOT_APPEAR'), false);
  assert.equal(res.action.includes('USER_SECRET_CITY_NAME_DO_NOT_LEAK'), false);
  assert.equal(city.month, 0);
});

test('Gemini mode can choose district, tax, and save candidates cleanly', async () => {
  // 1. Tax choice
  const taxCity = new City(true);
  const taxRes = await mayorTurn(taxCity, {
    mode: 'gemini',
    enabled: true,
    model: 'gemini-4-neon',
    apiKey: 'AIzaMockKeyTax111111',
    fetchImpl: async (_url, init) => {
      assert.ok(typeof init.body === 'string');
      const body = JSON.parse(
        (JSON.parse(init.body) as { contents: Array<{ parts: Array<{ text: string }> }> })
          .contents[0].parts[0].text,
      ) as { candidates: Array<{ optionId: number; category: string }> };
      const taxChoice = body.candidates.find((c) => c.category === 'tax');
      assert.ok(taxChoice, 'Expected tax candidate');
      return Response.json({
        candidates: [
          {
            content: {
              parts: [
                { text: JSON.stringify({ optionId: taxChoice.optionId, reason: 'Adjust tax' }) },
              ],
            },
          },
        ],
      });
    },
  });
  assert.ok(typeof taxRes.action === 'string');
  assert.match(taxRes.action, /tax rate/i);
  assert.match(taxRes.action, /\$0/);
  assert.ok(taxCity.tax >= 7 && taxCity.tax <= 12);
  assert.equal(Math.abs(taxCity.tax - 9), 1);

  // 2. Save choice
  const saveCity = new City(true);
  const moneyBefore = saveCity.money;
  const saveRes = await mayorTurn(saveCity, {
    mode: 'gemini',
    enabled: true,
    model: 'gemini-4-neon',
    apiKey: 'AIzaMockKeySave222222',
    fetchImpl: async (_url, init) => {
      assert.ok(typeof init.body === 'string');
      const body = JSON.parse(
        (JSON.parse(init.body) as { contents: Array<{ parts: Array<{ text: string }> }> })
          .contents[0].parts[0].text,
      ) as { candidates: Array<{ optionId: number; category: string }> };
      const saveChoice = body.candidates.find((c) => c.category === 'save');
      assert.ok(saveChoice, 'Expected save candidate');
      return Response.json({
        candidates: [
          {
            content: {
              parts: [
                { text: JSON.stringify({ optionId: saveChoice.optionId, reason: 'Hold funds' }) },
              ],
            },
          },
        ],
      });
    },
  });
  assert.ok(typeof saveRes.action === 'string');
  assert.match(saveRes.action, /\$0/);
  assert.equal(saveCity.money, moneyBefore);
});

test('Gemini errors, invalid responses, timeouts, and aborts do not fall back or mutate city', async () => {
  const fakeKey = 'AIzaMockSecretNeverLeak99999';

  // 1. Not enabled
  {
    const city = new City(true);
    const before = city.save();
    let called = 0;
    const res = await mayorTurn(city, {
      mode: 'gemini',
      enabled: false,
      model: 'gemini-4-neon',
      apiKey: fakeKey,
      fetchImpl: async () => {
        called++;
        throw new Error('Should not call fetch');
      },
    });
    assert.equal(called, 0);
    assert.equal(typeof res.error, 'string');
    assert.equal(res.action, undefined);
    assert.equal(city.save(), before);
  }

  // 2. HTTP 503
  {
    const city = new City(true);
    const before = city.save();
    const res = await mayorTurn(city, {
      mode: 'gemini',
      enabled: true,
      model: 'gemini-4-neon',
      apiKey: fakeKey,
      fetchImpl: async () => ({ ok: false, status: 503 }),
    });
    assert.ok(typeof res.error === 'string');
    assert.equal(res.error.includes(fakeKey), false);
    assert.equal(city.save(), before);
  }

  // 3. Unknown optionId / malformed choice
  {
    const city = new City(true);
    const before = city.save();
    const res = await mayorTurn(city, {
      mode: 'gemini',
      enabled: true,
      model: 'gemini-4-neon',
      apiKey: fakeKey,
      fetchImpl: async () =>
        Response.json({
          candidates: [
            {
              content: {
                parts: [{ text: JSON.stringify({ optionId: 99999, reason: 'Bad choice' }) }],
              },
            },
          ],
        }),
    });
    assert.ok(typeof res.error === 'string');
    assert.equal(res.error.includes('Bad choice'), false);
    assert.equal(city.save(), before);
  }

  // 4. Timeout
  {
    const city = new City(true);
    const before = city.save();
    const res = await mayorTurn(city, {
      mode: 'gemini',
      enabled: true,
      model: 'gemini-4-neon',
      apiKey: fakeKey,
      timeoutMs: 50,
      fetchImpl: (_url, init) =>
        new Promise((_resolve, reject) => {
          assert.ok(init.signal);
          init.signal.addEventListener('abort', () => {
            const err = new Error(`Timed out ${fakeKey}`);
            err.name = 'AbortError';
            reject(err);
          });
        }),
    });
    assert.ok(typeof res.error === 'string');
    assert.equal(res.error.includes(fakeKey), false);
    assert.equal(city.save(), before);
  }

  // 5. Aborted signal
  {
    const city = new City(true);
    const before = city.save();
    const controller = new AbortController();
    controller.abort();
    let called = 0;
    const res = await mayorTurn(city, {
      mode: 'gemini',
      enabled: true,
      model: 'gemini-4-neon',
      apiKey: fakeKey,
      signal: controller.signal,
      fetchImpl: async () => {
        called++;
        throw new Error('Should not call fetch after abort');
      },
    });
    assert.equal(called, 0);
    assert.equal(typeof res.error, 'string');
    assert.equal(city.save(), before);
  }
});

test('Respects prudent reserve, never clears occupied lots, and responds to utility deficits', async () => {
  // 1. Prudent reserve guard
  const tight = new City(true);
  tight.money = 120;
  const tightRes = await mayorTurn(tight, { mode: 'local' });
  assert.ok(typeof tightRes.action === 'string');
  assert.match(tightRes.action, /Saved|\$0/);
  assert.equal(tight.money, 120);

  // 2. Explicit reserve guard
  const explicit = new City(true);
  explicit.money = 4500;
  const expRes = await mayorTurn(explicit, { mode: 'local', reserve: 4490 });
  assert.ok(typeof expRes.action === 'string');
  assert.match(expRes.action, /\$0/);
  assert.equal(explicit.money, 4500);

  // 3. Utility deficit takes priority without demolishing
  const crisis = new City(true);
  // Demolish one Wind Turbine manually before mayor turn to induce power deficit
  const turbineIdx = Array.from(crisis.type).findIndex((t) => t === TILE.POWER);
  assert.ok(turbineIdx >= 0);
  crisis.build(TILE.CLEAR, [turbineIdx]);
  // Add enough residents via a medium lot so pop > 4000
  const emptyAcc = Array.from(crisis.type).findIndex((t, i) => t === 0 && crisis.access[i] === 1);
  assert.ok(emptyAcc >= 0);
  // Confirm starter turbine removal puts power=4000 while pop=2486; remove 2nd turbine for 0 power
  const turbine2 = Array.from(crisis.type).findIndex((t) => t === TILE.POWER);
  crisis.build(TILE.CLEAR, [turbine2]);
  assert.equal(crisis.stats.power, 0);
  const occupiedBefore = snapshotOccupied(crisis);
  const crisisRes = await mayorTurn(crisis, { mode: 'local' });
  assert.ok(typeof crisisRes.action === 'string');
  assert.match(crisisRes.action, /Wind Turbine|Coal|Nuclear/i);
  assert.ok(crisis.stats.power > 0);
  for (const [idx, t] of occupiedBefore) {
    assert.equal(crisis.type[idx], t, 'Must never clear or overwrite occupied lot');
  }
});

test('Manages tax within 7..12 by at most 1 per turn', async () => {
  const lowTax = new City(true);
  lowTax.tax = 5;
  lowTax.refresh();
  const r1 = await mayorTurn(lowTax, { mode: 'local' });
  assert.ok(typeof r1.action === 'string');
  assert.match(r1.action, /tax/i);
  assert.equal(lowTax.tax, 6);

  const highTax = new City(true);
  highTax.tax = 15;
  highTax.refresh();
  const r2 = await mayorTurn(highTax, { mode: 'local' });
  assert.ok(typeof r2.action === 'string');
  assert.match(r2.action, /tax/i);
  assert.equal(highTax.tax, 14);

  // At ceiling 12 with deficit, must not exceed 12
  const capped = new City(true);
  capped.tax = 12;
  capped.refresh();
  const r3 = await mayorTurn(capped, { mode: 'local' });
  assert.ok(capped.tax >= 7 && capped.tax <= 12);
  assert.equal(typeof r3.action, 'string');
});

test('Starter city achieves substantive balanced growth with variety over 8 turns (4 ticks each)', async () => {
  const city = new City(true);
  const startPop = city.stats.pop;
  const startJobs = city.stats.jobs;
  const actions: string[] = [];
  let occupied = snapshotOccupied(city);

  for (let turn = 0; turn < 8; turn++) {
    const res = await mayorTurn(city, { mode: 'local' });
    assert.equal(res.error, undefined, `Turn ${turn} failed: ${res.error}`);
    assert.ok(typeof res.action === 'string');
    assert.match(res.action, /\$[\d,]+/);
    actions.push(res.action);

    for (const [idx, t] of occupied) {
      assert.equal(city.type[idx], t, `Turn ${turn} modified existing lot at ${idx}`);
    }
    occupied = snapshotOccupied(city);

    for (let m = 0; m < 4; m++) city.tick();
  }

  assert.ok(city.stats.pop > startPop * 3, `Expected >3x pop growth, got ${city.stats.pop}`);
  assert.ok(city.stats.jobs > startJobs * 1.8, `Expected job growth, got ${city.stats.jobs}`);
  assert.ok(city.stats.net > 0, `Expected positive net income, got ${city.stats.net}`);
  assert.ok(city.stats.power >= city.stats.pop, 'Power should cover pop');
  assert.ok(city.stats.water >= city.stats.pop, 'Water should cover pop');
  assert.ok(city.stats.schools >= 1, 'Should build at least one School');
  assert.ok(
    actions.some((a) => /district/i.test(a)) && actions.some((a) => !/district/i.test(a)),
    `Expected action variety, got: ${actions.join(' | ')}`,
  );
});

test('Empty valley achieves substantive sustainable growth with variety over 8 turns (4 ticks each)', async () => {
  const city = new City(false);
  const actions: string[] = [];
  let occupied = snapshotOccupied(city);

  for (let turn = 0; turn < 8; turn++) {
    const res = await mayorTurn(city, { mode: 'local' });
    assert.equal(res.error, undefined, `Turn ${turn} failed: ${res.error}`);
    assert.ok(typeof res.action === 'string');
    assert.match(res.action, /\$[\d,]+/);
    actions.push(res.action);

    for (const [idx, t] of occupied) {
      assert.equal(city.type[idx], t, `Turn ${turn} modified existing lot at ${idx}`);
    }
    occupied = snapshotOccupied(city);

    for (let m = 0; m < 4; m++) city.tick();
  }

  assert.ok(
    city.stats.pop >= 1200,
    `Expected pop >= 1200 from empty valley, got ${city.stats.pop}`,
  );
  assert.ok(
    city.stats.jobs >= 800,
    `Expected jobs >= 800 from empty valley, got ${city.stats.jobs}`,
  );
  assert.ok(city.stats.net > 0, `Expected positive net income, got ${city.stats.net}`);
  assert.ok(city.stats.power >= city.stats.pop, 'Power should cover pop');
  assert.ok(city.stats.water >= city.stats.pop, 'Water should cover pop');
  assert.ok(
    actions.some((a) => /district/i.test(a)) && actions.some((a) => !/district/i.test(a)),
    `Expected action variety, got: ${actions.join(' | ')}`,
  );
});

test('Rejects invalid city or unsupported mode cleanly', async () => {
  const noCity = await mayorTurn(null, { mode: 'local' });
  assert.equal(typeof noCity.error, 'string');

  const badMode = await mayorTurn(new City(true), { mode: 'invalid' });
  assert.equal(typeof badMode.error, 'string');
});
