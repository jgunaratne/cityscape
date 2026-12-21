import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TOOLS, TILE, N } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water } = terrainFor();
import {
  planTurn,
  generateCandidates,
  isGeminiConfigured,
  normalizeModelId,
  parseGeminiChoice,
  buildGeminiRequest,
} from '../server/ai/planner.ts';
import type { FetchLike } from '../server/ai/planner.ts';

function makeExtendedTools() {
  return [
    ...TOOLS,
    { id: 12, name: 'One-Way', cost: 12, unlock: 0, description: 'One-way street' },
    { id: 13, name: 'Avenue', cost: 25, unlock: 2000, description: 'High-capacity avenue' },
    { id: 14, name: 'Freeway', cost: 40, unlock: 10000, description: 'High-speed freeway' },
    { id: 15, name: 'Elevated Freeway', cost: 60, unlock: 15000, description: 'Elevated freeway' },
    { id: 16, name: 'Bus Stop', cost: 80, unlock: 1000, description: 'Local bus stop' },
    { id: 17, name: 'Rail', cost: 30, unlock: 5000, description: 'Passenger rail' },
    { id: 18, name: 'Station', cost: 250, unlock: 5000, description: 'Rail station' },
    { id: 19, name: 'Tunnel', cost: 90, unlock: 0, description: 'Underground tunnel' },
    { id: 20, name: 'Subway Station', cost: 500, unlock: 20000, description: 'Subway station' },
  ];
}

test('Configuration gate requires enabled=true, non-empty apiKey, and valid model without defaults', async () => {
  const city = new City(true);
  let fetchCalled = 0;
  const fetchImpl = async () => {
    fetchCalled++;
    throw new Error('Should not be called');
  };

  assert.equal(isGeminiConfigured({}), false);
  assert.equal(isGeminiConfigured({ enabled: true, apiKey: 'k' }), false);
  assert.equal(isGeminiConfigured({ enabled: true, model: 'gemini-4-neon' }), false);
  assert.equal(
    isGeminiConfigured({
      enabled: 'true' as unknown as boolean,
      apiKey: 'k',
      model: 'gemini-4-neon',
    }),
    false,
  );
  assert.equal(isGeminiConfigured({ enabled: true, apiKey: 'k', model: '../bad/model' }), false);
  assert.equal(normalizeModelId('models/gemini-4-neon'), 'gemini-4-neon');
  assert.equal(normalizeModelId('gemini-4-neon?key=bad'), '');

  const logs: string[] = [];
  const resOff = await planTurn(city, { fetchImpl, logger: (m) => logs.push(m) });
  assert.equal(resOff.source, 'local');
  assert.ok(resOff.tool !== null && Number.isInteger(resOff.tool) && resOff.tool > 0);
  assert.ok(resOff.indices.length > 0);
  assert.equal(fetchCalled, 0);

  // Enabled without model -> logs safe warning, uses local
  const resMissingModel = await planTurn(city, {
    enabled: true,
    apiKey: 'AIzaTestFakeSecretKey12345',
    fetchImpl,
    logger: (m) => logs.push(m),
  });
  assert.equal(resMissingModel.source, 'local');
  assert.equal(fetchCalled, 0);
  assert.equal(logs.length, 1);
  assert.equal(logs[0].includes('AIzaTestFakeSecretKey12345'), false);
});

test('Gemini REST request uses x-goog-api-key header, specified model, structured schema, and no user text', async () => {
  const city = new City(true);
  city.name = 'PRIVATE_USER_CITY_STRING_DO_NOT_SEND';
  const fakeKey = 'AIzaTestMockKey987654321';

  const captured: {
    url: string;
    init: RequestInit | null;
    body: {
      generationConfig: {
        responseMimeType: string;
        responseSchema: { type: string };
      };
    } | null;
  } = {
    url: '',
    init: null,
    body: null,
  };

  const fetchImpl: FetchLike = async (url, init) => {
    captured.url = url;
    captured.init = init;
    assert.ok(typeof init.body === 'string');
    captured.body = JSON.parse(init.body) as {
      generationConfig: {
        responseMimeType: string;
        responseSchema: { type: string };
      };
    };
    return {
      ok: true,
      status: 200,
      async json() {
        return {
          candidates: [
            {
              content: {
                parts: [
                  { thought: true, text: 'Internal reasoning ignored' },
                  { text: JSON.stringify({ optionId: 2, reason: 'Balanced zone expansion' }) },
                ],
              },
            },
          ],
        };
      },
    };
  };

  const result = await planTurn(city, {
    enabled: true,
    apiKey: fakeKey,
    model: 'gemini-4-neon',
    fetchImpl,
  });

  assert.equal(
    captured.url,
    'https://generativelanguage.googleapis.com/v1beta/models/gemini-4-neon:generateContent',
  );
  assert.equal(captured.url.includes(fakeKey), false);
  assert.ok(captured.init);
  assert.equal(captured.init.method, 'POST');
  assert.ok(
    captured.init.headers &&
      !(captured.init.headers instanceof Headers) &&
      !Array.isArray(captured.init.headers),
  );
  assert.equal(captured.init.headers['x-goog-api-key'], fakeKey);
  assert.ok(captured.body);
  assert.equal(captured.body.generationConfig.responseMimeType, 'application/json');
  assert.equal(captured.body.generationConfig.responseSchema.type, 'OBJECT');

  const serializedPayload = JSON.stringify(captured.body);
  assert.equal(serializedPayload.includes('PRIVATE_USER_CITY_STRING_DO_NOT_SEND'), false);

  assert.equal(result.source, 'gemini');
  assert.ok(result.tool !== null && Number.isInteger(result.tool) && result.tool > 0);
  assert.ok(Array.isArray(result.indices) && result.indices.length > 0);
  assert.equal(result.reason, 'Balanced zone expansion');
  assert.equal(city.quote(result.tool, result.indices).error, '');
});

test('Gemini errors, timeouts, and malformed responses fall back cleanly without leaking secrets', async () => {
  const city = new City(true);
  const fakeKey = 'AIzaMockSecretNeverLeak112233';
  const logs: string[] = [];

  // 1. Timeout via AbortController
  const slowFetch: FetchLike = (_url, init) =>
    new Promise((_resolve, reject) => {
      assert.ok(init.signal);
      init.signal.addEventListener('abort', () => {
        const err = new Error(`Aborted with ${fakeKey}`);
        err.name = 'AbortError';
        reject(err);
      });
    });

  const timeoutRes = await planTurn(city, {
    enabled: true,
    apiKey: fakeKey,
    model: 'gemini-4-neon',
    timeoutMs: 50,
    fetchImpl: slowFetch,
    logger: (m) => logs.push(m),
  });
  assert.equal(timeoutRes.source, 'fallback');
  assert.ok(timeoutRes.tool !== null && timeoutRes.tool > 0);
  assert.ok(timeoutRes.reason.includes('fallback: timeout'));

  // 2. HTTP 503 error
  const httpErrRes = await planTurn(city, {
    enabled: true,
    apiKey: fakeKey,
    model: 'gemini-4-neon',
    fetchImpl: async () => ({ ok: false, status: 503 }),
    logger: (m) => logs.push(m),
  });
  assert.equal(httpErrRes.source, 'fallback');
  assert.ok(httpErrRes.reason.includes('fallback: http_503'));

  // 3. Invalid optionId / malformed JSON from model
  const badChoiceRes = await planTurn(city, {
    enabled: true,
    apiKey: fakeKey,
    model: 'gemini-4-neon',
    fetchImpl: async () => ({
      ok: true,
      status: 200,
      async json() {
        return {
          candidates: [
            { content: { parts: [{ text: '{"optionId": 9999, "reason": "hallucinated"}' }] } },
          ],
        };
      },
    }),
    logger: (m) => logs.push(m),
  });
  assert.equal(badChoiceRes.source, 'fallback');
  assert.ok(badChoiceRes.reason.includes('fallback: unknown_option_id'));

  // Verify no secret leaked in any log or return reason
  for (const log of logs) {
    assert.equal(log.includes(fakeKey), false);
  }
  assert.equal(timeoutRes.reason.includes(fakeKey), false);
  assert.equal(httpErrRes.reason.includes(fakeKey), false);
});

test('parseGeminiChoice handles fences, snake_case, and rejects invalid numeric types', () => {
  const candidates = [{ id: 1, tool: TILE.RES, indices: [10], reason: 'Fallback reason' }];
  const fakeKey = 'AIzaSecretToken00001111';

  const fenced = parseGeminiChoice(
    {
      candidates: [
        {
          content: {
            parts: [
              { text: '```json\n{"option_id": 1, "reason": "Use AIzaSecretToken00001111"}\n```' },
            ],
          },
        },
      ],
    },
    candidates,
    fakeKey,
  );
  assert.equal(fenced.ok, true);
  assert.equal(fenced.candidate.id, 1);
  assert.equal(fenced.reason.includes(fakeKey), false);
  assert.equal(fenced.reason.includes('[REDACTED]'), true);

  for (const badId of [true, null, 1.5, '1.2', 'NaN', 'abc']) {
    const res = parseGeminiChoice(
      { candidates: [{ content: { parts: [{ text: JSON.stringify({ optionId: badId }) }] } }] },
      candidates,
    );
    assert.equal(res.ok, false);
  }
});

test('Empty start builds connected road grid, utilities, and zones sustainably without demolishing', async () => {
  const city = new City(false);
  const builtTools = [];

  for (let turn = 0; turn < 25; turn++) {
    const plan = await planTurn(city, { silent: true });
    assert.equal(plan.source, 'local');
    assert.notEqual(plan.tool, TILE.CLEAR, 'Planner must never demolish');
    if (plan.tool !== null) {
      const res = city.build(plan.tool, plan.indices);
      assert.equal(res.error, '', `Turn ${turn} build failed: ${res.error}`);
      builtTools.push(plan.tool);
    }
    city.tick();
  }

  assert.equal(builtTools[0], TILE.ROAD, 'First move on empty map should lay starter road');
  assert.ok(builtTools.includes(TILE.POWER), 'Should build Wind Turbine');
  assert.ok(builtTools.includes(TILE.WATER), 'Should build Water Tower');
  assert.ok(builtTools.includes(TILE.RES), 'Should zone Residential');
  assert.ok(
    builtTools.includes(TILE.COM) || builtTools.includes(TILE.IND),
    'Should zone Commercial or Industrial',
  );
  assert.ok(city.stats.pop > 0, `Expected population growth, got ${city.stats.pop}`);
  assert.ok(city.stats.power >= city.stats.pop, 'Power should cover population');
  assert.ok(city.stats.water >= city.stats.pop, 'Water should cover population');
});

test('Starter city expands connected 5x5 grid and grows over 24 turns', async () => {
  const city = new City(true);
  const startPop = city.stats.pop;
  const startRoads = city.stats.roads;

  for (let turn = 0; turn < 24; turn++) {
    const plan = await planTurn(city, { silent: true });
    assert.notEqual(plan.tool, TILE.CLEAR);
    if (plan.tool !== null) {
      const q = city.quote(plan.tool, plan.indices);
      assert.equal(q.error, '');
      const b = city.build(plan.tool, plan.indices);
      assert.equal(b.error, '');
    }
    city.tick();
  }

  assert.ok(city.stats.pop > startPop, `Expected pop growth: ${startPop} -> ${city.stats.pop}`);
  assert.ok(city.stats.roads >= startRoads, 'Roads should not shrink');
  assert.ok(city.stats.power >= city.stats.pop, 'Utilities should keep pace with growth');
  assert.ok(city.stats.water >= city.stats.pop, 'Water should keep pace with growth');
});

test('Respects reserve funds, water, rugged terrain, economic constraints, and densification', async () => {
  // 1. Reserve funds guard
  const lowFunds = new City(true);
  lowFunds.money = 250;
  const blocked = await planTurn(lowFunds, { reserve: 245, silent: true });
  assert.equal(blocked.tool, null);
  assert.deepEqual(blocked.indices, []);
  assert.equal(blocked.source, 'local');

  // 2. Rugged terrain avoidance
  const ruggedCity = new City(false);
  const rugged = (x: number, z: number): boolean => x % 2 === 1 && z % 2 === 1;
  const ruggedPlan = await planTurn(ruggedCity, { rugged, silent: true });
  assert.notEqual(ruggedPlan.tool, null);
  for (const idx of ruggedPlan.indices) {
    const x = idx % N;
    const z = Math.floor(idx / N);
    assert.equal(rugged(x, z), false, 'Should avoid rugged tile');
    assert.equal(water(x, z), false, 'Should avoid water tile');
  }

  // 3. Economic constraints: negative net suppresses upkeep services
  const deficitCity = new City(true);
  deficitCity.peak = 20000;
  deficitCity.tax = 2; // causes negative net income
  deficitCity.refresh();
  assert.ok(deficitCity.stats.net < 0);
  const { candidates: deficitCands } = generateCandidates(deficitCity, { silent: true });
  const topDeficit = deficitCands[0];
  assert.ok(
    topDeficit.tool !== TILE.SCHOOL &&
      topDeficit.tool !== TILE.TRANSIT &&
      topDeficit.tool !== TILE.PARK,
    `Expected revenue/growth focus under negative net, got tool ${topDeficit.tool}`,
  );

  // 4. Densification when peak >= 55k
  const denseCity = new City(true);
  denseCity.peak = 60000;
  denseCity.money = 50000;
  const { candidates: denseCands } = generateCandidates(denseCity, { silent: true });
  assert.ok(
    denseCands.some((c) => c.tool === TILE.DENSE_RES || c.tool === TILE.DENSE_COM),
    'Should propose Dense Residential or Dense Commercial upgrades when unlocked',
  );
});

test('Supports sim tools 12-20 when available and unlocked', async () => {
  const city = new City(true);
  city.peak = 30000;
  city.money = 25000;

  // Test against real TOOLS (which now includes 12-20) or fallback extended tools
  const toolsToUse = TOOLS.length >= 21 ? TOOLS : makeExtendedTools();
  const { candidates } = generateCandidates(city, { tools: toolsToUse, maxCandidates: 20 });
  const extToolsProposed = candidates.filter((c) => c.tool >= 12 && c.tool <= 20);
  assert.ok(extToolsProposed.length > 0, 'Should generate candidates for unlocked tools 12-20');
  for (const c of extToolsProposed) {
    assert.equal(
      city.quote(c.tool, c.indices).error,
      '',
      `Tool ${c.tool} candidate must pass city.quote`,
    );
  }

  // Also test buildGeminiRequest stays purely numeric/enum
  const req = buildGeminiRequest(city, candidates, { reserve: 200, explicit: false });
  assert.ok(req.contents[0].parts[0].text.includes('"gameStats"'));
  assert.ok(req.contents[0].parts[0].text.includes('"trafficPct"'));
});
