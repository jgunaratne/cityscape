import type { CityStats } from '../../src/shared/sim.ts';
import { clamp } from '../../src/shared/util.ts';

const DEFAULT_TIMEOUT_MS = 8000;
const MIN_TIMEOUT_MS = 50;
const MAX_TIMEOUT_MS = 30000;
const MODEL_ID_RE = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/;

export interface GeminiResponseLike {
  ok: boolean;
  status?: number;
  json?: () => Promise<unknown>;
}

export type FetchLike = (url: string, init: RequestInit) => Promise<GeminiResponseLike>;

export interface GeminiClientOptions {
  enabled?: boolean;
  apiKey?: string;
  model?: string;
  fetchImpl?: FetchLike;
  logger?: (message: string) => void;
  silent?: boolean;
  timeoutMs?: number;
  signal?: AbortSignal;
  choiceOnly?: boolean;
}

export interface ReserveInfo {
  reserve?: number;
  explicit?: boolean;
}

export interface GeminiCandidate {
  id: number;
  tool?: number;
  toolName: string;
  category: string;
  indices: number[];
  cost: number;
  score: number;
  reason: string;
}

export interface GeminiCityInput {
  month?: number;
  money?: number;
  tax?: number;
  peak?: number;
  stats?: Partial<CityStats>;
}

export interface GeminiResponseSchema {
  type: 'OBJECT';
  properties: Record<string, { type: string; enum?: string[] }>;
  required: string[];
}

export interface GeminiRequestPayload {
  systemInstruction: {
    parts: Array<{ text: string }>;
  };
  contents: Array<{
    role: string;
    parts: Array<{ text: string }>;
  }>;
  generationConfig: {
    temperature: number;
    maxOutputTokens: number;
    responseMimeType: string;
    responseSchema: GeminiResponseSchema;
  };
}

export type GeminiChoiceResult<T> =
  | { ok: true; candidate: T; reason: string }
  | { ok: false; errorCode: string };

function isRecord(val: unknown): val is Record<string, unknown> {
  return typeof val === 'object' && val !== null && !Array.isArray(val);
}

const SYSTEM_PROMPT = [
  'You are an urban planning AI advisor for a tile-based city simulation.',
  'Each turn you receive aggregate numeric city stats and a list of pre-validated candidate actions.',
  'Choose exactly one candidate optionId that best supports sustainable growth: balanced R/C/I demand,',
  'connected road grids, sufficient power and water utilities, citizen happiness, services, and healthy net income.',
  'Reply with JSON matching the schema: {"optionId": <integer>, "reason": "<brief explanation>"}.',
  'Only pick an optionId present in the provided candidates list.',
].join(' ');

export function sanitizeText(text: unknown, apiKey = '', maxLen = 160): string {
  if (typeof text !== 'string') return '';
  let clean = text
    .replace(/[\u0000-\u001f\u007f]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (apiKey) {
    clean = clean.split(apiKey).join('[REDACTED]');
  }
  clean = clean.replace(/AIza[A-Za-z0-9_-]{10,}/g, '[REDACTED]');
  if (clean.length > maxLen) {
    clean = `${clean.slice(0, maxLen - 3).trimEnd()}...`;
  }
  return clean;
}

export function safeWarn(
  options: Pick<GeminiClientOptions, 'logger' | 'silent'> | undefined,
  message: string,
  apiKey = '',
): void {
  const safeMsg = sanitizeText(`[planner] ${message}`, apiKey, 240);
  if (typeof options?.logger === 'function') {
    options.logger(safeMsg);
    return;
  }
  if (options?.silent === true) return;
  console.warn(safeMsg);
}

export function normalizeModelId(model: unknown): string {
  if (typeof model !== 'string') return '';
  let trimmed = model.trim();
  if (trimmed.startsWith('models/')) {
    trimmed = trimmed.slice('models/'.length);
  }
  return MODEL_ID_RE.test(trimmed) ? trimmed : '';
}

export function isGeminiConfigured(options: GeminiClientOptions = {}): boolean {
  if (options?.enabled !== true) return false;
  if (typeof options.apiKey !== 'string' || options.apiKey.trim().length === 0) {
    return false;
  }
  return normalizeModelId(options.model).length > 0;
}

export function buildGeminiRequest(
  city: GeminiCityInput,
  candidates: readonly GeminiCandidate[],
  reserveInfo?: ReserveInfo,
): GeminiRequestPayload {
  const s: Partial<CityStats> = city.stats || {};
  // Strictly send only numeric game stats and structured candidate options (never user text like city.name)
  const gameStats = {
    month: Number(city.month ?? 0),
    money: Number(city.money ?? 0),
    reserveFloor: Number(reserveInfo?.reserve ?? 0),
    taxRatePct: Number(city.tax ?? 9),
    peakPop: Number(city.peak ?? 0),
    pop: Number(s.pop ?? 0),
    jobs: Number(s.jobs ?? 0),
    commercialJobs: Number(s.cJobs ?? 0),
    industrialJobs: Number(s.iJobs ?? 0),
    happyPct: Number(s.happy ?? 0),
    netMonthly: Number(s.net ?? 0),
    incomeMonthly: Number(s.income ?? 0),
    expensesMonthly: Number(s.expenses ?? 0),
    demandRCI: Array.isArray(s.demand) ? s.demand.slice(0, 3).map(Number) : [50, 50, 50],
    powerCapacity: Number(s.power ?? 0),
    waterCapacity: Number(s.water ?? 0),
    counts: {
      roads: Number(s.roads ?? 0),
      bridges: Number(s.bridges ?? 0),
      parks: Number(s.parks ?? 0),
      turbines: Number(s.turbines ?? 0),
      nuclearPlants: Number(s.nuclearPlants ?? 0),
      coalPlants: Number(s.coalPlants ?? 0),
      waterTowers: Number(s.waterTowers ?? 0),
      schools: Number(s.schools ?? 0),
      transitHubs: Number(s.transit ?? 0),
      busStops: Number(s.busStops ?? 0),
      trainStations: Number(s.trainStations ?? 0),
      subwayStations: Number(s.subwayStations ?? 0),
    },
    trafficPct: Number(s.traffic ?? 0),
    transitRiders: Number(s.riders ?? 0),
    peakTripsAvoidedByRail: Number(s.railCommuters ?? 0),
    averageResidentialValue: Number(s.conditions?.landValue ?? 0),
    residentialPollution: Number(s.conditions?.pollution ?? 0),
  };

  const optionSummaries = candidates.map((c) => ({
    optionId: c.id,
    tool: c.tool,
    toolName: c.toolName,
    category: c.category,
    tileCount: c.indices.length,
    cost: c.cost,
    heuristicScore: Math.round(c.score),
    summary: c.reason,
  }));

  return {
    systemInstruction: {
      parts: [{ text: SYSTEM_PROMPT }],
    },
    contents: [
      {
        role: 'user',
        parts: [
          {
            text: JSON.stringify({
              gameStats,
              candidates: optionSummaries,
            }),
          },
        ],
      },
    ],
    generationConfig: {
      temperature: 0.2,
      maxOutputTokens: 256,
      responseMimeType: 'application/json',
      responseSchema: {
        type: 'OBJECT',
        properties: {
          optionId: { type: 'INTEGER' },
          reason: { type: 'STRING' },
        },
        required: ['optionId', 'reason'],
      },
    },
  };
}

function stripMarkdownFences(rawText: string): string {
  const trimmed = rawText.trim();
  const match = /^```(?:json)?\s*([\s\S]*?)\s*```$/i.exec(trimmed);
  return match ? match[1].trim() : trimmed;
}

function coerceStrictInteger(val: unknown): number | null {
  if (typeof val === 'boolean' || val === null || val === undefined) return null;
  if (typeof val === 'number') {
    return Number.isInteger(val) ? val : null;
  }
  if (typeof val === 'string' && /^-?\d+$/.test(val.trim())) {
    const n = Number(val.trim());
    return Number.isSafeInteger(n) ? n : null;
  }
  return null;
}

export function parseGeminiChoice<T extends Pick<GeminiCandidate, 'id' | 'reason'>>(
  apiResponse: unknown,
  candidates: readonly T[],
  apiKey = '',
): GeminiChoiceResult<T> {
  const rawCandidates = isRecord(apiResponse) ? apiResponse.candidates : undefined;
  const firstCandidate = Array.isArray(rawCandidates) ? rawCandidates[0] : undefined;
  const content = isRecord(firstCandidate) ? firstCandidate.content : undefined;
  const parts = isRecord(content) ? content.parts : undefined;
  if (!Array.isArray(parts) || parts.length === 0) {
    return { ok: false, errorCode: 'empty_response' };
  }

  const textParts = parts
    .filter(
      (p): p is { text: string; thought?: unknown } =>
        isRecord(p) && p.thought !== true && typeof p.text === 'string',
    )
    .map((p) => p.text);

  if (textParts.length === 0) {
    return { ok: false, errorCode: 'missing_text' };
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(stripMarkdownFences(textParts.join('\n')));
  } catch {
    return { ok: false, errorCode: 'invalid_json' };
  }

  if (!isRecord(parsed)) {
    return { ok: false, errorCode: 'invalid_shape' };
  }

  const rawId = parsed.optionId ?? parsed.option_id ?? parsed.id;
  const optionId = coerceStrictInteger(rawId);
  if (optionId === null) {
    return { ok: false, errorCode: 'invalid_option_id' };
  }

  const chosen = candidates.find((c) => c.id === optionId);
  if (!chosen) {
    return { ok: false, errorCode: 'unknown_option_id' };
  }

  const rawReason = parsed.reason ?? parsed.rationale;
  const reason = sanitizeText(rawReason, apiKey, 160) || chosen.reason;

  return { ok: true, candidate: chosen, reason };
}

export async function requestChoice<T extends GeminiCandidate>(
  city: GeminiCityInput,
  candidates: readonly T[],
  reserveInfo: ReserveInfo | undefined,
  options: GeminiClientOptions = {},
): Promise<GeminiChoiceResult<T>> {
  if (!isGeminiConfigured(options)) return { ok: false, errorCode: 'not_configured' };
  const apiKey = options.apiKey!.trim();
  const model = normalizeModelId(options.model);
  const fetchFn: FetchLike | undefined =
    typeof options.fetchImpl === 'function' ? options.fetchImpl : globalThis.fetch;

  if (typeof fetchFn !== 'function') {
    safeWarn(
      options,
      'Gemini enabled but fetch implementation is unavailable; falling back',
      apiKey,
    );
    return { ok: false, errorCode: 'no_fetch' };
  }

  const timeoutMs = clamp(
    typeof options.timeoutMs === 'number' && Number.isFinite(options.timeoutMs)
      ? options.timeoutMs
      : DEFAULT_TIMEOUT_MS,
    MIN_TIMEOUT_MS,
    MAX_TIMEOUT_MS,
  );
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const payload = buildGeminiRequest(city, candidates, reserveInfo);
  if (options.choiceOnly) {
    // The server writes the activity log. Ask for just the ID; leave room
    // for reasoning tokens before the model emits the structured selection.
    payload.systemInstruction.parts[0].text = [
      'You are Nova, a second player building a shared simulated city.',
      'Choose a listed move that expands connected neighborhoods, balances jobs and housing, and keeps the treasury healthy.',
      candidates.every((c) => c.category === 'recovery')
        ? 'Resolve the reported growth blocker. Prefer full power and water coverage for current residents and pending homes at sustainable upkeep, with utilities near existing infrastructure and away from housing. For road or park proposals, favor lots served per dollar.'
        : candidates.every((c) => c.category === 'rail')
          ? 'Choose a connected rail corridor linking homes and jobs. Prefer the highest reduction in peak road trips and good ridership at sustainable upkeep.'
          : candidates.every((c) => c.category === 'district')
            ? 'This is a growth turn. Pick a connected neighborhood that adds homes and workplaces. Its price includes roads, power and water.'
            : 'Address urgent shortages. If utility capacity is close to demand, prefer neighborhoods that include utilities over single turbines or towers.',
      'Return only the selected optionId as a string in the specified JSON object.',
    ].join(' ');
    payload.generationConfig.maxOutputTokens = 4096;
    payload.generationConfig.responseSchema = {
      type: 'OBJECT',
      properties: { optionId: { type: 'STRING', enum: candidates.map((c) => String(c.id)) } },
      required: ['optionId'],
    };
  }

  const controller = new AbortController();
  const timer = setTimeout(() => {
    controller.abort(new Error('Gemini request timed out'));
  }, timeoutMs);

  let response: GeminiResponseLike;
  try {
    response = await fetchFn(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: JSON.stringify(payload),
      signal: options.signal
        ? AbortSignal.any([controller.signal, options.signal])
        : controller.signal,
    });
  } catch (err: unknown) {
    if (options.signal?.aborted) return { ok: false, errorCode: 'cancelled' };
    const errName = err instanceof Error ? err.name : isRecord(err) ? err.name : undefined;
    const isAbort = errName === 'AbortError' || controller.signal.aborted;
    const errorCode = isAbort ? 'timeout' : 'network_error';
    safeWarn(options, `Gemini call failed (${errorCode}); falling back to local planner`, apiKey);
    return { ok: false, errorCode };
  } finally {
    clearTimeout(timer);
  }

  if (!response || !response.ok) {
    const status = Number.isInteger(response?.status) ? response.status : 'unknown';
    const errorCode = `http_${status}`;
    safeWarn(options, `Gemini HTTP error (${errorCode}); falling back to local planner`, apiKey);
    return { ok: false, errorCode };
  }

  let data: unknown;
  if (typeof response.json !== 'function') {
    safeWarn(options, 'Gemini returned non-JSON body; falling back to local planner', apiKey);
    return { ok: false, errorCode: 'bad_http_json' };
  }
  try {
    data = await response.json();
  } catch {
    safeWarn(options, 'Gemini returned non-JSON body; falling back to local planner', apiKey);
    return { ok: false, errorCode: 'bad_http_json' };
  }

  const firstCand =
    isRecord(data) && Array.isArray(data.candidates) ? data.candidates[0] : undefined;
  if (isRecord(firstCand) && firstCand.finishReason === 'MAX_TOKENS') {
    return { ok: false, errorCode: 'output_limit' };
  }
  const choice = parseGeminiChoice(data, candidates, apiKey);
  if (!choice.ok) {
    safeWarn(
      options,
      `Gemini response rejected (${choice.errorCode}); falling back to local planner`,
      apiKey,
    );
    return choice;
  }

  return choice;
}
