import type { IncomingMessage, Server as HttpServer } from 'node:http';
import type { Http2SecureServer } from 'node:http2';
import type { Duplex } from 'node:stream';
import { clamp } from '../src/shared/util.ts';
import { captureTile, matchesTile, restoreTile } from '../src/shared/layers.ts';
import type { TileSnapshot } from '../src/shared/layers.ts';
import type { DistrictPlan, RoomState } from '../src/shared/protocol.ts';
import { deviceId, approved } from './devices.ts';
import { AwayService } from './away.ts';
import type { AwayJob } from './away.ts';
import { expansionChoices, expansionReserve } from './ai/expansion.ts';
import crypto from 'node:crypto';
import { planDistrict } from './ai/district.ts';
import { recoveryChoices, chooseRecovery } from './ai/recovery.ts';
import { WebSocket, WebSocketServer } from 'ws';
import { City, TOOLS, TILE, N, isZone } from '../src/shared/sim.ts';
import { BRIDGE_STYLES } from '../src/shared/bridgeStyles.ts';
import type { FetchLike, PlannerOptions, PlanTurnResult } from './ai/planner.ts';

export interface AttachRoomsOptions {
  apiKey?: string;
  model?: string;
  enabled?: boolean;
  deviceDirectory?: string;
  awayDirectory?: string;
  fetchImpl?: FetchLike;
  planTurn?: (city: City, options: PlannerOptions) => Promise<PlanTurnResult> | PlanTurnResult;
  tickIntervalMs?: number;
  botIntervalMs?: number;
  maxMessageBytes?: number;
  maxRooms?: number;
  maxPlayersPerRoom?: number;
  maxTotalClients?: number;
  roomIdleTtlMs?: number;
  roomMaxLifetimeMs?: number;
  clientMaxLifetimeMs?: number;
  clientIdleTimeoutMs?: number;
  joinTimeoutMs?: number;
  heartbeatIntervalMs?: number;
  minGeminiIntervalMs?: number;
  maxGeminiCallsPerRoom?: number;
  maxGeminiCallsTotal?: number;
  plannerTimeoutMs?: number;
  awayDelayMs?: number;
  awayIntervalMs?: number;
  builderStepMs?: number;
}

export interface RoomsHandle {
  close: () => void;
}

interface LastMoveChange {
  prev: TileSnapshot;
  next: TileSnapshot;
}

interface LastMove {
  cost: number;
  changes: LastMoveChange[];
  toolName: string;
}

interface RoomClient {
  id: string;
  ws: WebSocket;
  name: string;
  room: Room | null;
  away?: AwayJob | null;
  planning?: boolean;
  district?: DistrictPlan | null;
  lastMove: LastMove | null;
  connectedAt: number;
  lastActiveAt: number;
  alive: boolean;
  msgWindowStart: number;
  msgCount: number;
  joinTimer: ReturnType<typeof setTimeout> | null;
}

interface Room {
  code: string;
  city: City;
  players: Map<string, RoomClient>;
  leaderId: string | null;
  speed: number;
  progress: number;
  simAnchorMs: number | null;
  tickTimer: ReturnType<typeof setTimeout> | null;
  bot: boolean;
  botTimer: ReturnType<typeof setTimeout> | null;
  botInFlight: boolean;
  gemini: boolean;
  approval: string | null;
  geminiCalls: number;
  lastGeminiAt: number;
  activity: string;
  createdAt: number;
  emptySince: number | null;
  closed: boolean;
}

interface QuotaTarget {
  approval?: string | null;
  geminiCalls: number;
  lastGeminiAt: number;
}

function isRecord(val: unknown): val is Record<string, unknown> {
  return typeof val === 'object' && val !== null && !Array.isArray(val);
}

const UPGRADE_PATH = '/city-room';
const SPEED_MULT = [0, 1, 4, 12];
const SPEED_LABELS = ['Paused', '1x', '4x', '12x'];
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // 32 unambiguous chars
const CODE_LENGTH = 10;
const GRID_LEN = N * N;

const DEFAULT_TICK_INTERVAL_MS = 18_000;
const DEFAULT_BOT_INTERVAL_MS = 12_000;
const DEFAULT_MAX_MESSAGE_BYTES = 512 * 1024;
const DEFAULT_MAX_ROOMS = 100;
const DEFAULT_MAX_PLAYERS_PER_ROOM = 16;
const DEFAULT_MAX_TOTAL_CLIENTS = 200;
const DEFAULT_ROOM_IDLE_TTL_MS = 30 * 60 * 1000;
const DEFAULT_ROOM_MAX_LIFETIME_MS = 6 * 60 * 60 * 1000;
const DEFAULT_CLIENT_MAX_LIFETIME_MS = 6 * 60 * 60 * 1000;
const DEFAULT_CLIENT_IDLE_TIMEOUT_MS = 5 * 60 * 1000;
const DEFAULT_JOIN_TIMEOUT_MS = 15 * 1000;
const DEFAULT_HEARTBEAT_INTERVAL_MS = 30 * 1000;
const DEFAULT_MIN_GEMINI_INTERVAL_MS = 10_000;
// A host may still specify a finite budget, including zero. The game itself
// no longer cuts off an approved planner after a fixed number of calls.
const DEFAULT_MAX_GEMINI_CALLS_PER_ROOM = Infinity;
const DEFAULT_MAX_GEMINI_CALLS_TOTAL = Infinity;
const DEFAULT_PLANNER_TIMEOUT_MS = 15_000;
const RATE_LIMIT_WINDOW_MS = 1000;
const RATE_LIMIT_MAX_MSGS = 40;

function positiveMs(value: unknown, fallback: number, min = 1): number {
  const num = Number(value);
  return Number.isFinite(num) && num >= min ? num : fallback;
}

function positiveInt(value: unknown, fallback: number, min = 1): number {
  const num = Number(value);
  return Number.isInteger(num) && num >= min ? num : fallback;
}

function sanitizeText(raw: unknown, maxLen = 120): string {
  if (typeof raw !== 'string') return '';
  return raw
    .replace(/[\u0000-\u001F\u007F]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

function sanitizeName(raw: unknown, fallback: string): string {
  const clean = sanitizeText(raw, 24);
  return clean || fallback;
}

function normalizeCode(raw: unknown): string {
  if (typeof raw !== 'string') return '';
  const code = raw.trim().toUpperCase();
  return /^[A-Z0-9]{4,24}$/.test(code) ? code : '';
}

function generateRoomCode(existingRooms: ReadonlyMap<string, Room>): string {
  for (let attempt = 0; attempt < 32; attempt++) {
    const bytes = crypto.randomBytes(CODE_LENGTH);
    let code = '';
    for (let i = 0; i < CODE_LENGTH; i++) {
      code += CODE_ALPHABET[bytes[i] & 31];
    }
    if (!existingRooms.has(code)) return code;
  }
  throw new Error('Failed to allocate unique room code');
}

function generatePlayerId(): string {
  return 'p_' + crypto.randomBytes(8).toString('hex');
}

function normalizeHostForProtocol(host: string, protocol: string): string {
  const lower = host.toLowerCase();
  if (protocol === 'http:' && lower.endsWith(':80')) {
    return lower.slice(0, -3);
  }
  if (protocol === 'https:' && lower.endsWith(':443')) {
    return lower.slice(0, -4);
  }
  return lower;
}

function isOriginAllowed(
  req: IncomingMessage,
): { ok: true } | { ok: false; status: number; text: string } {
  const rawHost = req.headers.host;
  if (typeof rawHost !== 'string' || !rawHost || /[\s\u0000-\u001F]/.test(rawHost)) {
    return { ok: false, status: 400, text: 'Bad Request' };
  }

  const rawOrigin = req.headers.origin;
  if (rawOrigin === undefined) {
    // Non-browser WebSocket clients (e.g. Node ws) omit Origin; browser cross-origin requests always send Origin.
    return { ok: true };
  }
  if (typeof rawOrigin !== 'string') {
    return { ok: false, status: 403, text: 'Forbidden' };
  }

  let originUrl: URL;
  try {
    originUrl = new URL(rawOrigin);
  } catch {
    return { ok: false, status: 403, text: 'Forbidden' };
  }

  if (originUrl.protocol !== 'http:' && originUrl.protocol !== 'https:') {
    return { ok: false, status: 403, text: 'Forbidden' };
  }

  const expectedHost = normalizeHostForProtocol(rawHost, originUrl.protocol);
  if (originUrl.host.toLowerCase() !== expectedHost) {
    return { ok: false, status: 403, text: 'Forbidden' };
  }

  return { ok: true };
}

function sendJson(ws: WebSocket, payload: unknown): void {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(payload));
  }
}

function sendError(ws: WebSocket, message: string): void {
  sendJson(ws, { op: 'error', message });
}

function rejectUpgrade(socket: Duplex, status: number, text: string): void {
  if (!socket.destroyed) {
    socket.write(`HTTP/1.1 ${status} ${text}\r\nConnection: close\r\n\r\n`);
    socket.destroy();
  }
}

const MODEL_ID_RE = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/;

function normalizeModelId(raw: unknown): string {
  if (typeof raw !== 'string') return '';
  let trimmed = raw.trim();
  if (trimmed.startsWith('models/')) {
    trimmed = trimmed.slice('models/'.length);
  }
  return MODEL_ID_RE.test(trimmed) ? trimmed : '';
}

export function attachRooms(
  httpServer: HttpServer | Http2SecureServer,
  options: AttachRoomsOptions = {},
): RoomsHandle {
  const apiKey = typeof options.apiKey === 'string' ? options.apiKey.trim() : '';
  const model = normalizeModelId(options.model);
  const customPlanner = typeof options.planTurn === 'function' ? options.planTurn : null;
  const serverGeminiReady =
    Boolean(apiKey) && options.enabled === true && (customPlanner !== null || Boolean(model));
  const trusted = (id: string | null | undefined): boolean => approved(options.deviceDirectory, id);
  const authorize = (proof: unknown): boolean => trusted(deviceId(proof));

  const tickIntervalMs = positiveMs(options.tickIntervalMs, DEFAULT_TICK_INTERVAL_MS, 20);
  const botIntervalMs = positiveMs(options.botIntervalMs, DEFAULT_BOT_INTERVAL_MS, 20);
  const maxMessageBytes = positiveInt(options.maxMessageBytes, DEFAULT_MAX_MESSAGE_BYTES, 1024);
  const maxRooms = positiveInt(options.maxRooms, DEFAULT_MAX_ROOMS, 1);
  const maxPlayersPerRoom = positiveInt(options.maxPlayersPerRoom, DEFAULT_MAX_PLAYERS_PER_ROOM, 1);
  const maxTotalClients = positiveInt(options.maxTotalClients, DEFAULT_MAX_TOTAL_CLIENTS, 1);
  const roomIdleTtlMs = positiveMs(options.roomIdleTtlMs, DEFAULT_ROOM_IDLE_TTL_MS, 20);
  const roomMaxLifetimeMs = positiveMs(options.roomMaxLifetimeMs, DEFAULT_ROOM_MAX_LIFETIME_MS, 50);
  const clientMaxLifetimeMs = positiveMs(
    options.clientMaxLifetimeMs,
    DEFAULT_CLIENT_MAX_LIFETIME_MS,
    50,
  );
  const clientIdleTimeoutMs = positiveMs(
    options.clientIdleTimeoutMs,
    DEFAULT_CLIENT_IDLE_TIMEOUT_MS,
    50,
  );
  const joinTimeoutMs = positiveMs(options.joinTimeoutMs, DEFAULT_JOIN_TIMEOUT_MS, 20);
  const heartbeatIntervalMs = positiveMs(
    options.heartbeatIntervalMs,
    Math.min(DEFAULT_HEARTBEAT_INTERVAL_MS, Math.max(20, Math.floor(clientIdleTimeoutMs / 2))),
    20,
  );
  const minGeminiIntervalMs = positiveMs(
    options.minGeminiIntervalMs,
    DEFAULT_MIN_GEMINI_INTERVAL_MS,
    0,
  );
  const maxGeminiCallsPerRoom = positiveInt(
    options.maxGeminiCallsPerRoom,
    DEFAULT_MAX_GEMINI_CALLS_PER_ROOM,
    0,
  );
  const maxGeminiCallsTotal = positiveInt(
    options.maxGeminiCallsTotal,
    DEFAULT_MAX_GEMINI_CALLS_TOTAL,
    0,
  );
  const plannerTimeoutMs = positiveMs(options.plannerTimeoutMs, DEFAULT_PLANNER_TIMEOUT_MS, 20);

  type PlannerFn = (
    city: City,
    options: PlannerOptions,
  ) => Promise<PlanTurnResult> | PlanTurnResult;
  let loadedPlannerPromise: Promise<PlannerFn | null> | null = null;
  let totalGeminiCalls = 0;

  async function resolvePlanner(): Promise<PlannerFn | null> {
    if (customPlanner) return customPlanner;
    if (!loadedPlannerPromise) {
      loadedPlannerPromise = import('./ai/planner.ts')
        .then((mod) => (typeof mod?.planTurn === 'function' ? mod.planTurn : null))
        .catch(() => null);
    }
    return loadedPlannerPromise;
  }

  const rooms = new Map<string, Room>();
  const clients = new Set<RoomClient>();
  const wss = new WebSocketServer({ noServer: true, maxPayload: maxMessageBytes });
  let closed = false;

  function getRoomProgress(room: Room, now = Date.now()): number {
    if (room.speed === 0 || room.players.size === 0 || room.simAnchorMs === null) {
      return clamp(room.progress, 0, 0.999999);
    }
    const mult = SPEED_MULT[room.speed];
    const delta = ((now - room.simAnchorMs) * mult) / tickIntervalMs;
    return clamp(room.progress + delta, 0, 0.999999);
  }

  function flushProgress(room: Room, now = Date.now()): void {
    room.progress = getRoomProgress(room, now);
    room.simAnchorMs = room.speed > 0 && room.players.size > 0 ? now : null;
  }

  function stopTick(room: Room): void {
    if (room.tickTimer !== null) {
      clearTimeout(room.tickTimer);
      room.tickTimer = null;
    }
    room.simAnchorMs = null;
  }

  function stopBot(room: Room): void {
    if (room.botTimer !== null) {
      clearTimeout(room.botTimer);
      room.botTimer = null;
    }
  }

  function destroyRoom(room: Room, reason = ''): void {
    if (room.closed) return;
    room.closed = true;
    stopTick(room);
    stopBot(room);
    rooms.delete(room.code);
    for (const player of [...room.players.values()]) {
      player.room = null;
      player.lastMove = null;
      if (reason) sendError(player.ws, reason);
      if (
        player.ws.readyState === WebSocket.OPEN ||
        player.ws.readyState === WebSocket.CONNECTING
      ) {
        player.ws.close(4001, reason || 'Room closed');
      }
    }
    room.players.clear();
  }

  function isRoomExpired(room: Room, now = Date.now()): boolean {
    if (room.closed) return true;
    if (now - room.createdAt >= roomMaxLifetimeMs) return true;
    if (
      room.players.size === 0 &&
      room.emptySince !== null &&
      now - room.emptySince >= roomIdleTtlMs
    ) {
      return true;
    }
    return false;
  }

  function broadcastRoomState(room: Room, soundTool?: number): void {
    if (room.closed || room.players.size === 0) return;
    const now = Date.now();
    const save = room.city.save();
    const progress = getRoomProgress(room, now);
    const players = Array.from(room.players.values(), (p) => ({ id: p.id, name: p.name }));
    const leader = room.leaderId || '';
    for (const p of room.players.values()) {
      const payload: RoomState = {
        op: 'state',
        save,
        code: room.code,
        you: p.id,
        leader,
        players,
        speed: room.speed,
        progress,
        bot: room.bot,
        gemini: room.gemini,
        activity: room.activity,
        soundTool,
      };
      sendJson(p.ws, payload);
    }
  }

  function scheduleTick(room: Room): void {
    stopTick(room);
    if (room.closed || room.speed === 0 || room.players.size === 0) {
      return;
    }
    const now = Date.now();
    room.simAnchorMs = now;
    const mult = SPEED_MULT[room.speed];
    const delay = Math.max(1, Math.round(((1 - room.progress) * tickIntervalMs) / mult));
    room.tickTimer = setTimeout(() => {
      room.tickTimer = null;
      if (room.closed || room.speed === 0 || room.players.size === 0) return;
      room.city.tick();
      room.progress = 0;
      scheduleTick(room);
      broadcastRoomState(room);
    }, delay);
  }

  function scheduleBot(room: Room): void {
    stopBot(room);
    if (
      room.closed ||
      !room.bot ||
      room.speed === 0 ||
      room.players.size === 0 ||
      room.botInFlight
    ) {
      return;
    }
    room.botTimer = setTimeout(() => {
      room.botTimer = null;
      void runBotTurn(room);
    }, botIntervalMs);
  }

  // Manual previews and unattended turns share any configured server budget.
  const soloQuota: QuotaTarget = { geminiCalls: 0, lastGeminiAt: 0 };
  function plannerOptions(room: QuotaTarget, authorized: boolean): PlannerOptions {
    const now = Date.now();
    const canUseGemini =
      authorized &&
      serverGeminiReady &&
      (room === soloQuota || trusted(room.approval)) &&
      room.geminiCalls < maxGeminiCallsPerRoom &&
      totalGeminiCalls < maxGeminiCallsTotal &&
      now - room.lastGeminiAt >= minGeminiIntervalMs;

    if (canUseGemini) {
      room.geminiCalls++;
      totalGeminiCalls++;
      room.lastGeminiAt = now;
    }

    return canUseGemini
      ? { apiKey, model, enabled: true, fetchImpl: options.fetchImpl }
      : { apiKey: '', model, enabled: false };
  }

  const away = new AwayService<RoomClient>({
    ready:
      options.enabled === true &&
      serverGeminiReady &&
      !!options.deviceDirectory &&
      model === 'gemini-4-neon',
    authorize,
    trusted,
    push: (client, message) => sendJson(client.ws, message),
    plannerOptions,
    directory: options.awayDirectory,
    delayMs: options.awayDelayMs,
    intervalMs: options.awayIntervalMs,
    stepMs: options.builderStepMs,
  });

  async function previewDistrict(client: RoomClient, msg: Record<string, unknown>): Promise<void> {
    const room = client.room;
    const fail = (error: string): void => sendJson(client.ws, { op: 'district', error });
    if (room && client.id !== room.leaderId) return fail('Only the host can plan an expansion.');
    if (client.planning) return fail('A preview is already in progress.');
    if (
      (msg.blocks !== 1 && msg.blocks !== 2 && msg.blocks !== 4) ||
      (msg.priority !== 'homes' && msg.priority !== 'jobs' && msg.priority !== 'balanced')
    )
      return fail('Invalid size or priority.');
    const blocks = msg.blocks;
    const priority = msg.priority;
    client.planning = true;
    client.district = null;
    try {
      const city = room ? room.city : City.load(msg.save);
      // A layout link carries only a public template name. Fit it to the
      // current solo map, without making a paid request or executing a build.
      if (msg.template && !room) {
        const key = msg.template;
        const choice = expansionChoices(city, expansionReserve(city)).find(
          (c) => c.plan.name.split(' ')[0].toLowerCase() === key,
        );
        if (!choice) return fail('This layout no longer fits. Try a smaller district.');
        const plan: DistrictPlan = {
          ...choice.plan,
          source: 'template',
          reason: choice.actionText,
        };
        return sendJson(client.ws, { op: 'district', plan });
      }
      const recovery = msg.recovery === true;
      if (recovery && msg.gemini && !(room ? room.gemini : serverGeminiReady))
        return fail('Gemini is not enabled here. Preview a local fix instead.');
      const authorized = room
        ? room.gemini && (!recovery || msg.gemini === true)
        : serverGeminiReady && msg.gemini === true && authorize(msg.device);
      if (!room && msg.gemini === true && !authorized) {
        sendJson(client.ws, {
          op: 'district',
          error: 'Gemini needs browser approval.',
          deviceId: deviceId(msg.device),
        });
        return;
      }
      const repairs = recovery ? recoveryChoices(city) : null;
      if (repairs?.error) return fail(repairs.error);
      const args = plannerOptions(room ?? soloQuota, authorized);
      if (recovery && authorized && !args.enabled)
        return fail('Gemini is unavailable or busy. Try again shortly or preview a local fix.');
      const plan = repairs?.choices
        ? await chooseRecovery(city, repairs.choices, args)
        : await planDistrict(city, blocks, priority, args);
      if (client.room !== room || room?.closed || client.ws.readyState !== WebSocket.OPEN) return;
      if ('error' in plan && plan.error) return fail(plan.error);
      if (!('actions' in plan)) return fail('Could not create a district preview.');
      if (!args.enabled && authorized) {
        plan.reason = 'Gemini usage limit reached. This is a local plan.';
      }
      if (room) {
        plan.id = generatePlayerId();
        client.district = plan;
      }
      sendJson(client.ws, { op: 'district', plan });
    } catch {
      fail('Could not create a district preview. Check the city and try again.');
    } finally {
      client.planning = false;
    }
  }

  function approveDistrict(client: RoomClient, msg: Record<string, unknown>): void {
    const room = client.room,
      plan = client.district;
    if (!room || client.id !== room.leaderId || !plan || plan.id !== msg.id) {
      return sendJson(client.ws, {
        op: 'district',
        error: 'Only the host can approve the current preview.',
      });
    }
    client.district = null;
    const result = room.city.buildDistrict(plan);
    if (result.error) return sendJson(client.ws, { op: 'district', error: result.error });
    rememberMove(client, plan.name);
    room.activity = `${client.name} ${plan.recovery ? 'built' : 'zoned'} ${plan.name} with Nova (${plan.source}) · ${result.tiles.length} tiles · $${plan.cost}`;
    broadcastRoomState(room, TILE.RES);
    sendJson(client.ws, { op: 'district', built: true });
  }

  async function runBotTurn(room: Room): Promise<void> {
    if (
      room.closed ||
      !room.bot ||
      room.speed === 0 ||
      room.players.size === 0 ||
      room.botInFlight
    ) {
      return;
    }
    room.botInFlight = true;
    try {
      const planTurnFn = await resolvePlanner();
      if (room.closed || !room.bot || room.speed === 0 || room.players.size === 0) return;

      if (room.gemini && !trusted(room.approval)) {
        room.bot = false;
        room.gemini = false;
        room.activity = 'Gemini browser approval expired. AI builder stopped.';
        broadcastRoomState(room);
        return;
      }
      const plannerArgs = plannerOptions(room, room.gemini);

      let plan: PlanTurnResult | null = null;
      if (typeof planTurnFn === 'function') {
        let timer: ReturnType<typeof setTimeout> | null = null;
        try {
          plan = await Promise.race([
            Promise.resolve(planTurnFn(room.city, plannerArgs)),
            new Promise<never>((_, reject) => {
              timer = setTimeout(() => reject(new Error('Planner timeout')), plannerTimeoutMs);
            }),
          ]);
        } catch {
          plan = { tool: null, indices: [], source: 'fallback', reason: 'Planner error' };
        } finally {
          if (timer !== null) clearTimeout(timer);
        }
      } else {
        plan = { tool: null, indices: [], source: 'fallback', reason: 'Planner unavailable' };
      }

      if (room.closed || !room.bot || room.speed === 0 || room.players.size === 0) return;

      const rawSource = plan && typeof plan.source === 'string' ? plan.source : 'fallback';
      const source =
        rawSource === 'local' || rawSource === 'gemini' || rawSource === 'fallback'
          ? rawSource
          : 'fallback';
      const reason = sanitizeText(plan?.reason, 100);

      if (plan && plan.tool !== null && plan.tool !== undefined) {
        const tool = plan.tool;
        const indices = Array.isArray(plan.indices) ? plan.indices : [];
        if (
          Number.isInteger(tool) &&
          tool >= 0 &&
          tool < TOOLS.length &&
          indices.length > 0 &&
          indices.length <= GRID_LEN &&
          indices.every((i) => Number.isInteger(i) && i >= 0 && i < GRID_LEN)
        ) {
          const safety = room.city.quote(tool, indices);
          const res = safety.cleared.length
            ? { error: 'Area is no longer clear', tiles: [] as number[], cost: 0 }
            : room.city.build(tool, indices);
          if (!res.error) {
            room.city.popUndo();
            const actionLabel =
              tool === TILE.CLEAR
                ? `cleared ${res.tiles.length}`
                : `${TOOLS[tool].name} (${res.tiles.length})`;
            room.activity = sanitizeText(
              `AI (${source}): ${actionLabel}${reason ? ' — ' + reason : ''}`,
              180,
            );
            broadcastRoomState(room, tool);
            return;
          }
          const skipActivity = sanitizeText(`AI (${source}): ${res.error}`, 180);
          if (skipActivity !== room.activity) {
            room.activity = skipActivity;
            broadcastRoomState(room);
          }
          return;
        }
      }

      const idleActivity = sanitizeText(`AI (${source}): ${reason || 'No action'}`, 180);
      if (idleActivity !== room.activity) {
        room.activity = idleActivity;
        broadcastRoomState(room);
      }
    } finally {
      room.botInFlight = false;
      if (!room.closed && room.bot && room.speed > 0 && room.players.size > 0) {
        scheduleBot(room);
      }
    }
  }

  function removeClientFromRoom(client: RoomClient): void {
    const room = client.room;
    if (!room) return;
    client.room = null;
    client.lastMove = null;
    if (!room.players.has(client.id)) return;

    const wasLeader = room.leaderId === client.id;
    room.players.delete(client.id);
    if (wasLeader) {
      room.gemini = false;
      room.approval = null;
      room.bot = false;
      stopBot(room);
    }

    if (room.players.size === 0) {
      flushProgress(room);
      stopTick(room);
      stopBot(room);
      room.leaderId = null;
      room.emptySince = Date.now();
      return;
    }

    let activity = `${client.name} left`;
    if (wasLeader) {
      const nextLeader = room.players.values().next().value;
      if (nextLeader) {
        room.leaderId = nextLeader.id;
        activity = `${client.name} left · ${nextLeader.name} is now leader`;
      }
    }
    room.activity = sanitizeText(activity, 180);
    broadcastRoomState(room);
  }

  function sweepExpired(): void {
    if (closed) return;
    const now = Date.now();
    away.sweep(now);
    for (const room of [...rooms.values()]) {
      if (isRoomExpired(room, now)) {
        destroyRoom(room, room.players.size > 0 ? 'Room lifetime expired' : '');
      }
    }
    for (const client of [...clients]) {
      if (now - client.connectedAt >= clientMaxLifetimeMs) {
        sendError(client.ws, 'Session lifetime expired');
        client.ws.close(4002, 'Session lifetime expired');
        continue;
      }
      if (now - client.lastActiveAt >= clientIdleTimeoutMs && !client.alive) {
        client.ws.terminate();
        continue;
      }
      if (client.ws.readyState === WebSocket.OPEN) {
        client.alive = false;
        try {
          client.ws.ping();
        } catch {
          client.ws.terminate();
        }
      }
    }
  }

  const sweepTimer = setInterval(sweepExpired, heartbeatIntervalMs);

  function handleCreate(client: RoomClient, msg: Record<string, unknown>): void {
    if (client.room) {
      return sendError(client.ws, 'Already in a room');
    }
    sweepExpired();
    if (rooms.size >= maxRooms) {
      return sendError(client.ws, 'Server room limit reached');
    }

    let city: City;
    if (msg.save !== undefined && msg.save !== null) {
      if (typeof msg.save !== 'string' || Buffer.byteLength(msg.save, 'utf8') > maxMessageBytes) {
        return sendError(client.ws, 'Invalid city save data');
      }
      try {
        city = City.load(msg.save);
      } catch {
        return sendError(client.ws, 'Invalid city save data');
      }
    } else {
      city = new City(true);
    }

    let speed = 1;
    if (msg.speed !== undefined) {
      if (
        typeof msg.speed !== 'number' ||
        !Number.isInteger(msg.speed) ||
        msg.speed < 0 ||
        msg.speed > 3
      ) {
        return sendError(client.ws, 'Speed must be an integer from 0 to 3');
      }
      speed = msg.speed;
    }

    const name = sanitizeName(msg.name, 'Mayor');
    client.name = name;

    const geminiAuthorized = serverGeminiReady && msg.gemini === true && authorize(msg.device);
    if (msg.gemini === true && !geminiAuthorized) {
      sendJson(client.ws, { op: 'deviceRequired', deviceId: deviceId(msg.device) });
      return;
    }

    const code = generateRoomCode(rooms);
    const now = Date.now();
    const room: Room = {
      code,
      city,
      players: new Map(),
      leaderId: client.id,
      speed,
      progress: 0,
      simAnchorMs: null,
      tickTimer: null,
      bot: false,
      botTimer: null,
      botInFlight: false,
      gemini: geminiAuthorized,
      approval: geminiAuthorized ? deviceId(msg.device) : null,
      geminiCalls: 0,
      lastGeminiAt: 0,
      activity: sanitizeText(`${name} created the room`, 180),
      createdAt: now,
      emptySince: null,
      closed: false,
    };

    rooms.set(code, room);
    room.players.set(client.id, client);
    client.room = room;
    client.lastMove = null;
    if (client.joinTimer !== null) {
      clearTimeout(client.joinTimer);
      client.joinTimer = null;
    }

    scheduleTick(room);
    broadcastRoomState(room);
  }

  function handleJoin(client: RoomClient, msg: Record<string, unknown>): void {
    if (client.room) {
      return sendError(client.ws, 'Already in a room');
    }
    const code = normalizeCode(msg.code);
    if (!code) {
      return sendError(client.ws, 'Room not found');
    }
    const room = rooms.get(code);
    if (!room || isRoomExpired(room)) {
      if (room && isRoomExpired(room)) destroyRoom(room);
      return sendError(client.ws, 'Room not found');
    }
    if (room.players.size >= maxPlayersPerRoom) {
      return sendError(client.ws, 'Room is full');
    }

    const name = sanitizeName(msg.name, 'Player');
    client.name = name;
    const wasEmpty = room.players.size === 0;
    room.emptySince = null;
    if (wasEmpty || !room.leaderId) {
      room.leaderId = client.id;
    }
    room.players.set(client.id, client);
    client.room = room;
    client.lastMove = null;
    if (client.joinTimer !== null) {
      clearTimeout(client.joinTimer);
      client.joinTimer = null;
    }

    room.activity = sanitizeText(wasEmpty ? `${name} joined as leader` : `${name} joined`, 180);

    if (wasEmpty) {
      scheduleTick(room);
      if (room.bot) scheduleBot(room);
    }
    broadcastRoomState(room);
  }

  function handleBuild(client: RoomClient, msg: Record<string, unknown>): void {
    const room = client.room;
    if (!room) return sendError(client.ws, 'Join or create a room first');

    const { tool, indices } = msg;
    if (typeof tool !== 'number' || !Number.isInteger(tool) || tool < 0 || tool >= TOOLS.length) {
      return sendError(client.ws, 'Unknown tool');
    }
    if (!Array.isArray(indices) || indices.length === 0 || indices.length > GRID_LEN) {
      return sendError(client.ws, 'Invalid tile selection');
    }
    const tileIndices: number[] = [];
    for (let i = 0; i < indices.length; i++) {
      const idx = indices[i];
      if (typeof idx !== 'number' || !Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) {
        return sendError(client.ws, 'Invalid tile index');
      }
      tileIndices.push(idx);
    }

    if (
      msg.bridgeStyle !== undefined &&
      (typeof msg.bridgeStyle !== 'number' ||
        !Number.isInteger(msg.bridgeStyle) ||
        msg.bridgeStyle < 0 ||
        msg.bridgeStyle >= BRIDGE_STYLES.length)
    ) {
      return sendError(client.ws, 'Invalid bridge style');
    }

    const size = typeof msg.size === 'number' ? msg.size : undefined;
    const res = room.city.build(tool, tileIndices, size, msg.bridgeStyle);
    if (res.error) {
      return sendError(client.ws, res.error);
    }

    rememberMove(client, TOOLS[tool].name);

    const verb = tool === TILE.CLEAR ? 'cleared' : isZone(tool) ? 'zoned' : 'built';
    const unit = res.tiles.length === 1 ? 'tile' : 'tiles';
    room.activity = sanitizeText(
      `${client.name} ${verb} ${res.tiles.length} ${unit} (${TOOLS[tool].name})`,
      180,
    );
    broadcastRoomState(room, tool);
  }

  function rememberMove(client: RoomClient, toolName: string): void {
    const room = client.room;
    if (!room) return;
    const undoEntry = room.city.popUndo();
    if (undoEntry) {
      client.lastMove = {
        cost: undoEntry.cost,
        changes: undoEntry.changes.map((prev) => ({
          prev,
          next: captureTile(room.city, prev.idx),
        })),
        toolName,
      };
    }
  }

  function handleUndo(client: RoomClient): void {
    const room = client.room;
    if (!room) return sendError(client.ws, 'Join or create a room first');

    const move = client.lastMove;
    if (!move) {
      return sendError(client.ws, 'No recent move to undo');
    }

    for (let i = 0; i < move.changes.length; i++) {
      if (!matchesTile(room.city, move.changes[i].next)) {
        return sendError(client.ws, 'Cannot undo: tile was modified by another action');
      }
    }

    for (let i = 0; i < move.changes.length; i++) {
      restoreTile(room.city, move.changes[i].prev);
    }
    room.city.money += move.cost;
    room.city.refresh();
    client.lastMove = null;

    room.activity = sanitizeText(`${client.name} undid ${move.toolName}`, 180);
    broadcastRoomState(room);
  }

  function handleTax(client: RoomClient, msg: Record<string, unknown>): void {
    const room = client.room;
    if (!room) return sendError(client.ws, 'Join or create a room first');
    if (room.leaderId !== client.id) {
      return sendError(client.ws, 'Only the room leader can change taxes');
    }
    const value = Number(msg.value);
    if (!Number.isFinite(value) || value < 0 || value > 20) {
      return sendError(client.ws, 'Tax rate must be between 0 and 20');
    }

    room.city.tax = value;
    room.city.refresh();
    room.activity = sanitizeText(`${client.name} set tax to ${room.city.tax}%`, 180);
    broadcastRoomState(room);
  }

  function handleSpeed(client: RoomClient, msg: Record<string, unknown>): void {
    const room = client.room;
    if (!room) return sendError(client.ws, 'Join or create a room first');
    if (room.leaderId !== client.id) {
      return sendError(client.ws, 'Only the room leader can change speed');
    }
    if (
      typeof msg.value !== 'number' ||
      !Number.isInteger(msg.value) ||
      msg.value < 0 ||
      msg.value > 3
    ) {
      return sendError(client.ws, 'Speed must be an integer from 0 to 3');
    }

    flushProgress(room);
    room.speed = msg.value;
    scheduleTick(room);
    if (room.speed === 0) {
      stopBot(room);
    } else if (room.bot) {
      scheduleBot(room);
    }
    room.activity = sanitizeText(`${client.name} set speed to ${SPEED_LABELS[msg.value]}`, 180);
    broadcastRoomState(room);
  }

  function handleBot(client: RoomClient, msg: Record<string, unknown>): void {
    const room = client.room;
    if (!room) return sendError(client.ws, 'Join or create a room first');
    if (room.leaderId !== client.id) {
      return sendError(client.ws, 'Only the room leader can toggle AI builder');
    }
    if (typeof msg.value !== 'boolean') {
      return sendError(client.ws, 'Bot value must be a boolean');
    }

    room.bot = msg.value;
    if (room.bot && room.speed > 0) {
      scheduleBot(room);
    } else {
      stopBot(room);
    }
    room.activity = sanitizeText(
      `${client.name} ${room.bot ? 'enabled' : 'disabled'} AI builder`,
      180,
    );
    broadcastRoomState(room);
  }

  wss.on('connection', (ws: WebSocket) => {
    const now = Date.now();
    const client: RoomClient = {
      id: generatePlayerId(),
      ws,
      name: 'Player',
      room: null,
      lastMove: null,
      connectedAt: now,
      lastActiveAt: now,
      alive: true,
      msgWindowStart: now,
      msgCount: 0,
      joinTimer: null,
    };
    clients.add(client);

    client.joinTimer = setTimeout(() => {
      client.joinTimer = null;
      if (!client.room && ws.readyState === WebSocket.OPEN) {
        sendError(ws, 'Timed out waiting for create or join');
        ws.close(4000, 'Join timeout');
      }
    }, joinTimeoutMs);

    ws.on('pong', () => {
      client.alive = true;
      client.lastActiveAt = Date.now();
    });

    ws.on('message', (data, isBinary) => {
      if (isBinary) {
        return sendError(ws, 'Expected JSON text message');
      }

      const text = typeof data === 'string' ? data : data.toString('utf8');
      if (Buffer.byteLength(text, 'utf8') > maxMessageBytes) {
        return sendError(ws, 'Message exceeds size limit');
      }

      const msgNow = Date.now();
      client.lastActiveAt = msgNow;
      client.alive = true;
      if (msgNow - client.msgWindowStart >= RATE_LIMIT_WINDOW_MS) {
        client.msgWindowStart = msgNow;
        client.msgCount = 1;
      } else {
        client.msgCount++;
        if (client.msgCount > RATE_LIMIT_MAX_MSGS) {
          return sendError(ws, 'Rate limit exceeded');
        }
      }

      let msg: unknown;
      try {
        msg = JSON.parse(text);
      } catch {
        return sendError(ws, 'Invalid JSON');
      }
      if (!isRecord(msg) || typeof msg.op !== 'string') {
        return sendError(ws, 'Invalid message format');
      }

      if (msg.op.startsWith('away') || msg.op === 'pilotEdit') {
        const response = away.handle(client, msg);
        if (client.away && client.joinTimer !== null) {
          clearTimeout(client.joinTimer);
          client.joinTimer = null;
        }
        if (response) sendJson(ws, response);
        return;
      }
      if (client.away) return sendError(ws, 'Finish away mode first.');
      switch (msg.op) {
        case 'create':
          handleCreate(client, msg);
          break;
        case 'join':
          handleJoin(client, msg);
          break;
        case 'build':
          handleBuild(client, msg);
          break;
        case 'undo':
          handleUndo(client);
          break;
        case 'policy': {
          const room = client.room;
          if (!room || room.leaderId !== client.id)
            return sendError(ws, 'Only the room leader can change the budget.');
          if (typeof msg.key !== 'string' || !room.city.setPolicy(msg.key, msg.value))
            return sendError(ws, 'Invalid funding level or bond.');
          room.activity =
            msg.key === 'bond' ? 'The city issued a bond.' : 'The host updated the service budget.';
          broadcastRoomState(room);
          break;
        }
        case 'tax':
          handleTax(client, msg);
          break;
        case 'speed':
          handleSpeed(client, msg);
          break;
        case 'district':
          void previewDistrict(client, msg);
          break;
        case 'approveDistrict':
          approveDistrict(client, msg);
          break;
        case 'bot':
          handleBot(client, msg);
          break;
        default:
          sendError(ws, 'Unsupported operation');
      }
    });

    const cleanup = (): void => {
      if (client.joinTimer !== null) {
        clearTimeout(client.joinTimer);
        client.joinTimer = null;
      }
      clients.delete(client);
      away.detach(client);
      removeClientFromRoom(client);
    };

    ws.on('close', cleanup);
    ws.on('error', cleanup);
  });

  function onUpgrade(req: IncomingMessage, socket: Duplex, head: Buffer): void {
    if (closed) return;

    let pathname = '';
    try {
      pathname = new URL(req.url || '/', 'http://localhost').pathname;
    } catch {
      return;
    }

    if (pathname !== UPGRADE_PATH) {
      // Leave other upgrade paths (such as Vite HMR) completely untouched.
      return;
    }

    const originCheck = isOriginAllowed(req);
    if (!originCheck.ok) {
      return rejectUpgrade(socket, originCheck.status, originCheck.text);
    }

    if (clients.size >= maxTotalClients) {
      return rejectUpgrade(socket, 503, 'Service Unavailable');
    }

    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit('connection', ws, req);
    });
  }

  function close(): void {
    if (closed) return;
    closed = true;
    clearInterval(sweepTimer);
    away.close();
    httpServer.off('upgrade', onUpgrade);
    httpServer.off('close', close);
    for (const room of [...rooms.values()]) {
      destroyRoom(room);
    }
    for (const client of [...clients]) {
      if (client.joinTimer !== null) {
        clearTimeout(client.joinTimer);
        client.joinTimer = null;
      }
      client.ws.terminate();
    }
    clients.clear();
    wss.close();
  }

  httpServer.on('upgrade', onUpgrade);
  httpServer.on('close', close);

  return { close };
}
