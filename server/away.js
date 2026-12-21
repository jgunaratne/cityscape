import { deviceId } from './devices.js';
import { createHash } from 'node:crypto';
import {
  mkdirSync,
  readFileSync,
  readdirSync,
  statSync,
  renameSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { City, TOOLS, N } from '../src/shared/sim.js';
import { BRIDGE_STYLES } from '../src/shared/bridgeStyles.js';
import { mayorTurn } from './ai/mayor.js';
import { expansionChoices, expansionReserve } from './ai/expansion.js';

// One authoritative city and one planner schedule per private session. A tab
// may attach or leave without resetting the timer or cancelling a decision.
const retention = 7 * 24 * 60 * 60 * 1000;
const maxCities = 24;
const restartReason = 'Server restarted. Autopilot stopped to prevent unexpected charges.';
const atLimit = (job) => !!job.limit && (job.turns >= job.limit || job.geminiCalls >= job.limit);
const canResume = (job) => job.paused?.startsWith('Server restarted.') && !atLimit(job);
const idFor = (token) =>
  typeof token === 'string' && /^[a-f0-9]{64}$/.test(token)
    ? createHash('sha256').update(token).digest('hex')
    : null;
const failure = (code, message) => ({ op: 'awayError', code, message });

export class AwayService {
  jobs = new Map();
  constructor({
    ready,
    authorize,
    trusted,
    plannerOptions,
    directory,
    push = () => {},
    delayMs = 1500,
    intervalMs = 60000,
    stepMs = 1600,
    turn = mayorTurn,
  }) {
    Object.assign(this, {
      ready,
      authorize,
      trusted,
      plannerOptions,
      directory,
      delayMs,
      intervalMs,
      stepMs,
      turn,
      push,
    });
  }
  path(id) {
    return join(this.directory, `${id}.json`);
  }
  persist(job) {
    if (!this.directory) return;
    const path = this.path(job.id);
    const { save, speed, mode, limit, turns, paused, report, geminiCalls, lastGeminiAt } = job;
    mkdirSync(this.directory, { recursive: true, mode: 0o700 });
    writeFileSync(
      path + '.tmp',
      JSON.stringify({
        save,
        speed,
        mode,
        limit,
        turns,
        paused,
        report,
        geminiCalls,
        lastGeminiAt,
        updated: Date.now(),
      }),
      { mode: 0o600 },
    );
    renameSync(path + '.tmp', path);
  }
  recover(id) {
    if (this.jobs.has(id)) return this.jobs.get(id);
    if (!this.directory) return null;
    let stored;
    try {
      stored = JSON.parse(readFileSync(this.path(id), 'utf8'));
    } catch (error) {
      if (error.code === 'ENOENT') return null;
      throw error;
    }
    if (Date.now() - stored.updated > retention) {
      rmSync(this.path(id), { force: true });
      return null;
    }
    const city = City.load(stored.save);
    // A restarted process can return progress, but cannot restart billing.
    const job = {
      ...stored,
      city,
      id,
      paused:
        !stored.paused || stored.paused.startsWith('Server restarted.')
          ? atLimit(stored)
            ? 'Safety limit reached. Turn Autopilot off and on to renew.'
            : restartReason
          : stored.paused,
    };
    this.jobs.set(id, job);
    return job;
  }
  cancel(job) {
    clearTimeout(job.timer);
    job.controller?.abort();
    job.controller = null;
    job.timer = null;
  }
  forget(job) {
    if (this.directory) rmSync(this.path(job.id), { force: true });
    this.cancel(job);
    this.jobs.delete(job.id);
  }
  sweep(now) {
    // Clean up expired checkpoints even if the process restarted and their
    // owners never reconnected. Restrict cleanup to this service's own files.
    if (this.directory && (!this.nextCleanup || now >= this.nextCleanup)) {
      this.nextCleanup = now + 60 * 60 * 1000;
      try {
        for (const name of readdirSync(this.directory)) {
          const id = /^([0-9a-f]{64})\.json(?:\.tmp)?$/.exec(name)?.[1];
          if (!id || this.jobs.has(id)) continue;
          const file = join(this.directory, name);
          if (now - statSync(file).mtimeMs > retention) rmSync(file, { force: true });
        }
      } catch (error) {
        if (error.code !== 'ENOENT') console.warn('Away checkpoint cleanup unavailable.');
      }
    }
    for (const job of this.jobs.values()) {
      if (!job.owner && now - job.detachedAt > retention) {
        try {
          this.forget(job);
        } catch {
          job.paused = 'Server storage unavailable.';
        }
      }
    }
  }
  close() {
    for (const job of this.jobs.values()) this.cancel(job);
    this.jobs.clear();
  }
  snapshot(job) {
    const { save, speed, mode, limit, turns, paused, report, geminiCalls } = job;
    return {
      op: 'awayState',
      save,
      speed,
      mode,
      limit,
      turns,
      paused,
      report,
      geminiCalls,
      serverNow: Date.now(),
      nextAt: job.paused || job.controller ? null : job.nextAt,
      scheduledAt: job.scheduledAt,
      canResume: canResume(job),
      planning: !!job.controller,
      stroke: job.stroke,
      site: job.site,
    };
  }
  handle(client, msg) {
    try {
      if (msg.op === 'awayInfo') return { op: 'awayInfo', gemini: this.ready };
      if (client.room) return failure('room', 'Away mode is only for solo cities.');
      if (msg.op === 'awayStart' || msg.op === 'awayResume') {
        const id = idFor(msg.token);
        if (!id || client.away) return failure('invalid', 'Invalid city session.');
        let job = this.recover(id);
        if (msg.op === 'awayStart') {
          if (job) return failure('busy', 'An Autopilot session already exists.');
          if (this.jobs.size >= maxCities)
            return failure('limit', 'The server is at its away city limit.');
          // A new activation runs until the player switches it off. Preserve
          // explicit limits from older clients and saved sessions.
          const limit = msg.limit ?? null;
          if (
            !['local', 'gemini'].includes(msg.mode) ||
            (limit !== null && ![6, 24, 60].includes(limit))
          )
            return failure('invalid', 'Choose a planner and a turn limit.');
          if (msg.mode === 'gemini' && !(this.ready && this.authorize(msg.device)))
            return {
              ...failure('access', 'This browser needs approval for Gemini.'),
              deviceId: deviceId(msg.device),
            };
          job = {
            id,
            mode: msg.mode,
            approval: msg.mode === 'gemini' ? deviceId(msg.device) : null,
            limit,
            turns: 0,
            geminiCalls: 0,
            lastGeminiAt: 0,
            paused: '',
            report: null,
          };
          if (typeof msg.save !== 'string' || ![0, 1, 2, 3].includes(msg.speed))
            return failure('invalid', 'Invalid starting city.');
          job.city = City.load(msg.save);
          job.save = job.city.save();
          job.speed = msg.speed;
          job.report = {
            month: job.city.month,
            pop: job.city.stats.pop,
            funds: job.city.money,
            actions: [],
            turns: 0,
            months: 0,
            growth: 0,
            balance: 0,
          };
          this.persist(job);
          this.jobs.set(id, job);
        }
        if (!job)
          return failure(
            'missing',
            'This session expired. Your last browser save is still available.',
          );
        if (job.owner)
          return failure('busy', 'This city is open in another tab. Close that tab, then retry.');
        job.owner = client;
        client.away = job;
        this.schedule(job, this.delayMs);
        return this.snapshot(job);
      }
      const job = client.away;
      if (!job || job.owner !== client) return failure('missing', 'No active Autopilot session.');
      if (msg.op === 'awayContinue') {
        const fail = (error) => ({ op: 'pilotRejected', command: 'continue', error });
        if (!canResume(job) || job.controller || job.timer)
          return fail('This session cannot resume. Check its status.');
        if (job.mode === 'gemini' && (!this.ready || !this.authorize(msg.device)))
          return {
            ...fail('This browser needs approval for Gemini.'),
            deviceId: deviceId(msg.device),
          };
        job.approval = job.mode === 'gemini' ? deviceId(msg.device) : null;
        // Explicitly renew authorization, not the budget. Leave the existing
        // counters, city, settings and action history exactly as they were.
        job.paused = '';
        this.persist(job);
        const cooldown = job.mode === 'gemini' ? job.lastGeminiAt + 10000 - Date.now() : 0;
        this.schedule(job, Math.max(cooldown, this.delayMs));
        return this.snapshot(job);
      }
      if (msg.op === 'awayExpand') {
        if (job.paused || job.controller)
          return { op: 'pilotRejected', error: 'Wait for the current plan or restart Autopilot.' };
        if (job.mode === 'gemini' && Date.now() - job.lastGeminiAt < 10000)
          return { op: 'pilotRejected', error: 'Please wait ten seconds between Gemini requests.' };
        const choices = expansionChoices(job.city, expansionReserve(job.city));
        if (!choices.length)
          return {
            op: 'pilotRejected',
            error: 'No connected expansion fits the available land and budget.',
          };
        void this.run(job, choices);
        return null;
      }
      if (msg.op === 'awayStop') {
        this.forget(job);
        job.owner = null;
        client.away = null;
        return { op: 'awayStopped', save: job.save, speed: job.speed };
      }
      if (msg.op === 'awayRelease') {
        this.detach(client);
        return null;
      }
      // A pre-upgrade tab cannot replace the authoritative map with a stale save.
      if (msg.op === 'awaySync')
        return { op: 'pilotRejected', error: 'Refresh Cityscape to enable live edits.' };
      if (msg.op !== 'pilotEdit')
        return failure('invalid', 'Refresh to use the new Autopilot controls.');
      return this.edit(job, msg);
    } catch {
      if (client.away) client.away.paused = 'Could not save your last changes. Planning paused.';
      return failure(
        'save',
        'Could not save this city on the server. Check storage and try again.',
      );
    }
  }
  edit(job, msg) {
    const city = job.city;
    const rejected = (error) => ({ op: 'pilotRejected', command: msg.command, error });
    let result;
    switch (msg.command) {
      case 'tick':
        if (!job.speed) return null;
        city.tick();
        break;
      case 'speed':
        if (![0, 1, 2, 3].includes(msg.value)) return rejected('Choose a valid speed.');
        job.speed = msg.value;
        break;
      case 'policy':
        if (!city.setPolicy(msg.key, msg.value))
          return rejected('Check the service level or outstanding bond.');
        break;
      case 'tax':
        if (!Number.isFinite(msg.value)) return rejected('Choose a tax rate.');
        city.tax = msg.value;
        city.refresh();
        break;
      case 'name':
        if (typeof msg.value !== 'string' || !msg.value.trim())
          return rejected('Enter a city name.');
        city.name = msg.value.trim().slice(0, 22);
        break;
      case 'undo':
        if (!city.undo()) return rejected('No builds to undo.');
        break;
      case 'build': {
        if (
          !Array.isArray(msg.indices) ||
          msg.indices.length > city.type.length ||
          !msg.indices.every((i) => Number.isInteger(i) && i >= 0 && i < city.type.length)
        )
          return rejected('Invalid selection.');
        if (
          msg.bridgeStyle !== undefined &&
          (!Number.isInteger(msg.bridgeStyle) ||
            msg.bridgeStyle < 0 ||
            msg.bridgeStyle >= BRIDGE_STYLES.length)
        )
          return rejected('Invalid bridge style.');
        const quote = city.quote(msg.tool, msg.indices, msg.size, msg.bridgeStyle);
        // A new AI lot must not be auto-cleared by a stale road preview.
        if (
          quote.cost !== msg.cost ||
          quote.tiles.length !== msg.count ||
          quote.cleared.length !== msg.cleared
        )
          return rejected('This site changed. Check the new preview and try again.');
        result = city.build(msg.tool, msg.indices, msg.size, msg.bridgeStyle);
        break;
      }
      case 'district': {
        const plan = msg.plan;
        if (
          !Array.isArray(plan?.actions) ||
          !Array.isArray(plan.anchors) ||
          !Number.isFinite(plan.reserve) ||
          plan.reserve < 0 ||
          !plan.actions.every((a) => Array.isArray(a?.indices))
        )
          return rejected('Invalid district.');
        result = city.buildDistrict(plan);
        break;
      }
      default:
        return rejected('Unknown city edit.');
    }
    if (result?.error) return rejected(result.error);
    this.checkpoint(job);
    return {
      ...this.snapshot(job),
      op: 'pilotUpdate',
      command: msg.command,
      tool: msg.tool,
      cost: result?.cost,
    };
  }
  checkpoint(job) {
    job.save = job.city.save();
    if (job.report) {
      job.report.months = job.city.month - job.report.month;
      job.report.growth = job.city.stats.pop - job.report.pop;
      job.report.balance = job.city.money - job.report.funds;
    }
    this.persist(job);
  }
  schedule(job, delay) {
    if (job.paused || job.timer || job.controller || !this.jobs.has(job.id)) return;
    job.scheduledAt = Date.now();
    job.nextAt = job.scheduledAt + delay;
    job.timer = setTimeout(() => this.run(job), delay);
  }
  detach(client) {
    const job = client.away;
    if (!job || job.owner !== client) return;
    client.away = job.owner = null;
    if (!this.jobs.has(job.id)) return;
    job.detachedAt = Date.now();
    try {
      this.persist(job);
    } catch {
      job.paused = 'Server storage unavailable. No turns were started.';
    }
    // The existing timer continues, including any model call already in flight.
  }
  async run(job, requested = null) {
    if (job.controller || job.paused || this.jobs.get(job.id) !== job) return;
    clearTimeout(job.timer);
    job.timer = null;
    job.nextAt = null;
    const controller = (job.controller = new AbortController());
    const { signal } = controller;
    try {
      if (job.mode === 'gemini' && this.trusted && !this.trusted(job.approval)) {
        job.paused = 'Gemini browser approval expired. Restart Autopilot after approval.';
        return;
      }
      const args =
        job.mode === 'gemini' && !atLimit(job)
          ? this.plannerOptions(job, true)
          : { enabled: false };
      if (job.mode === 'gemini' && !args.enabled) {
        job.paused = 'Gemini usage limit reached. No local actions were substituted.';
        return;
      }
      if (job.owner) this.push(job.owner, { op: 'pilotPlanning' });
      // Candidate generation reads a snapshot. Only the winning command can
      // mutate the current city, after rechecking funds, lots and player edits.
      const choice = await this.turn(City.load(job.save), {
        ...args,
        mode: job.mode,
        signal,
        timeoutMs: 30000,
        deferCommit: true,
        // Alternate expansion and maintenance; the first decision builds.
        // Never allow routine single-tile utility choices to starve growth.
        expand: !!requested || job.turns % 2 === 0,
        transit: !requested && job.turns % 4 === 1,
        optionsForExpansion: requested,
      });
      if (signal.aborted) return;
      if (choice.error) {
        job.paused = choice.error;
        return;
      }
      let applied = true;
      const strokes = choice.strokes ?? [];
      let built = 0;
      if (!strokes.length) applied = choice.commit?.(job.city) ?? true;
      for (const [index, stroke] of strokes.entries()) {
        const label = TOOLS[stroke.tool].name;
        job.stroke = { ...stroke, label, index: index + 1, total: strokes.length };
        if (job.owner) this.push(job.owner, { op: 'pilotStroke', stroke: job.stroke });
        if (this.stepMs) await wait(this.stepMs, undefined, { signal });
        if (signal.aborted) return;
        if (!choice.commit(job.city, stroke, index)) {
          applied = false;
          break;
        }
        // Ctrl+Z belongs to the human player. Never refund a Nova purchase or
        // restore an older edit over a newer AI-owned lot.
        const purchase = job.city.popUndo();
        if (purchase) {
          job.city.pruneUndoTouching(new Set(purchase.changes.map((change) => change.idx)));
        }
        job.site = stroke.indices[0];
        built += stroke.indices.length;
        job.stroke = null;
        this.checkpoint(job);
        if (job.owner)
          this.push(job.owner, {
            ...this.snapshot(job),
            op: 'pilotUpdate',
            command: 'placed',
            tool: stroke.tool,
          });
      }
      const report = job.report;
      if (applied && choice.district) {
        const [x, z] = choice.district.center;
        job.site = Math.round(z) * N + Math.round(x);
      }
      job.turns++;
      report.turns++;
      report.actions = [
        applied
          ? choice.action
          : `Site or budget changed. Kept ${built} completed tiles and skipped the rest.`,
        ...report.actions,
      ].slice(0, 5);
      // A connected player sends normal game ticks. Only an absent player
      // needs simulation catch-up; never advance the visible clock twice.
      if (!job.owner) {
        for (let n = 0; n < 4; n++) {
          if (job.city.money + job.city.stats.net < 0) {
            job.paused = 'Treasury at risk. Review the budget before continuing.';
            break;
          }
          job.city.tick();
        }
      }
      if (atLimit(job)) job.paused = 'Safety limit reached. Turn Autopilot off and on to renew.';
    } catch {
      if (!signal.aborted) job.paused = 'Planning failed. Your last completed turn is safe.';
    } finally {
      if (!signal.aborted) {
        job.controller = null;
        job.stroke = null;
        try {
          this.checkpoint(job);
        } catch {
          job.paused = 'Storage unavailable. Planning paused.';
        }
        this.schedule(job, this.intervalMs);
        if (job.owner)
          this.push(job.owner, { ...this.snapshot(job), op: 'pilotUpdate', command: 'plan' });
      }
    }
  }
}
