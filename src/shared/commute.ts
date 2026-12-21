import { N } from './world.ts';
import { isHome, isShop, isFactory } from './zoning.ts';
import type { ActiveStop, CompMeta } from './railway.ts';
import type { City } from './sim.ts';

const GRID_LEN = N * N;
const SAT_STRIDE = N + 1;

const BUS_STOP = 16;
const TRAIN_STATION = 18;
const SUBWAY_STATION = 20;

const BUS_RADIUS = 5;
const TRAIN_RADIUS = 9;
const SUBWAY_RADIUS = 8;
const HUB_RADIUS = 10;

const BUS_SHARE = 0.18;
const TRAIN_SHARE = 0.3;
const SUBWAY_SHARE = 0.37;
const MAX_BUS_SHARE = 0.22;
const MAX_RAIL_SHARE = 0.68;

export interface LotCoord {
  x: number;
  z: number;
}

export interface CommuteModel {
  lotCount: number;
  lotCap: number;
  compCount: number;
  compCap: number;
  stopCap: number;
  covCount: number;
  covCap: number;
  totalPop: number;
  totalJobs: number;
  evaluated: boolean;
  lotSlot: Int32Array;
  tileStamp: Int32Array;
  lotCompPos: Int32Array;
  lotPop: Float64Array;
  lotJobs: Float64Array;
  lotRailShare: Float64Array;
  lotBusShare: Float64Array;
  lotRailFit: Float64Array;
  lotRailJobShare: Float64Array;
  lotBusJobShare: Float64Array;
  lotEffBus: Float64Array;
  lotEffTrain: Float64Array;
  lotEffSub: Float64Array;
  lotEffCom: Float64Array;
  lotEffInd: Float64Array;
  compStopHead: Int32Array;
  compActiveStops: Int32Array;
  compPop: Float64Array;
  compJobs: Float64Array;
  compResScale: Float64Array;
  compJobScale: Float64Array;
  stopNext: Int32Array;
  covComp: Int32Array;
  covLot: Int32Array;
  covMode: Uint8Array;
}

export interface CommuteSummary {
  riders: number;
  totalPop: number;
  totalJobs: number;
  effResBusSum: number;
  effResTrainSum: number;
  effResSubSum: number;
  effResRoutable: number;
  effComTransitSum: number;
  effIndTransitSum: number;
}

function boxCovered(sat: Int32Array, x: number, z: number, radius: number): boolean {
  const left = x > radius ? x - radius : 0;
  const right = x + radius + 1 < N ? x + radius + 1 : N;
  const a = (z > radius ? z - radius : 0) * SAT_STRIDE;
  const b = (z + radius + 1 < N ? z + radius + 1 : N) * SAT_STRIDE;
  return sat[b + right] - sat[b + left] - sat[a + right] + sat[a + left] > 0;
}

function lotValueAt(sat: Int32Array, x: number, z: number): number {
  const p = z * SAT_STRIDE + x;
  return sat[p + SAT_STRIDE + 1] - sat[p + 1] - sat[p + SAT_STRIDE] + sat[p];
}

export function stopRadius(kind: number): number {
  if (kind === BUS_STOP) return BUS_RADIUS;
  if (kind === TRAIN_STATION) return TRAIN_RADIUS;
  return SUBWAY_RADIUS;
}

export function createCommuteModel(): CommuteModel {
  return {
    lotCount: 0,
    lotCap: 0,
    compCount: 0,
    compCap: 0,
    stopCap: 0,
    covCount: 0,
    covCap: 0,
    totalPop: 0,
    totalJobs: 0,
    evaluated: false,

    lotSlot: new Int32Array(GRID_LEN).fill(-1),
    tileStamp: new Int32Array(GRID_LEN),
    lotCompPos: new Int32Array(GRID_LEN),

    lotPop: new Float64Array(0),
    lotJobs: new Float64Array(0),
    lotRailShare: new Float64Array(0),
    lotBusShare: new Float64Array(0),
    lotRailFit: new Float64Array(0),
    lotRailJobShare: new Float64Array(0),
    lotBusJobShare: new Float64Array(0),
    lotEffBus: new Float64Array(0),
    lotEffTrain: new Float64Array(0),
    lotEffSub: new Float64Array(0),
    lotEffCom: new Float64Array(0),
    lotEffInd: new Float64Array(0),

    compStopHead: new Int32Array(0),
    compActiveStops: new Int32Array(0),
    compPop: new Float64Array(0),
    compJobs: new Float64Array(0),
    compResScale: new Float64Array(0),
    compJobScale: new Float64Array(0),

    stopNext: new Int32Array(0),

    covComp: new Int32Array(0),
    covLot: new Int32Array(0),
    covMode: new Uint8Array(0),
  };
}

function ensureLotCap(model: CommuteModel, needed: number): void {
  if (needed <= model.lotCap) return;
  const cap = Math.max(needed, model.lotCap * 2, 256);
  model.lotCap = cap;
  model.lotPop = new Float64Array(cap);
  model.lotJobs = new Float64Array(cap);
  model.lotRailShare = new Float64Array(cap);
  model.lotBusShare = new Float64Array(cap);
  model.lotRailFit = new Float64Array(cap);
  model.lotRailJobShare = new Float64Array(cap);
  model.lotBusJobShare = new Float64Array(cap);
  model.lotEffBus = new Float64Array(cap);
  model.lotEffTrain = new Float64Array(cap);
  model.lotEffSub = new Float64Array(cap);
  model.lotEffCom = new Float64Array(cap);
  model.lotEffInd = new Float64Array(cap);
}

function ensureCompCap(model: CommuteModel, needed: number): void {
  if (needed <= model.compCap) return;
  const cap = Math.max(needed, model.compCap * 2, 64);
  model.compCap = cap;
  model.compStopHead = new Int32Array(cap);
  model.compActiveStops = new Int32Array(cap);
  model.compPop = new Float64Array(cap);
  model.compJobs = new Float64Array(cap);
  model.compResScale = new Float64Array(cap);
  model.compJobScale = new Float64Array(cap);
}

function ensureStopCap(model: CommuteModel, needed: number): void {
  if (needed <= model.stopCap) return;
  const cap = Math.max(needed, model.stopCap * 2, 128);
  model.stopCap = cap;
  model.stopNext = new Int32Array(cap);
}

function growCovCap(model: CommuteModel): void {
  const cap = Math.max(model.covCap * 2, 512);
  const nextComp = new Int32Array(cap);
  const nextLot = new Int32Array(cap);
  const nextMode = new Uint8Array(cap);
  if (model.covCount > 0) {
    nextComp.set(model.covComp.subarray(0, model.covCount));
    nextLot.set(model.covLot.subarray(0, model.covCount));
    nextMode.set(model.covMode.subarray(0, model.covCount));
  }
  model.covCap = cap;
  model.covComp = nextComp;
  model.covLot = nextLot;
  model.covMode = nextMode;
}

/**
 * Indexes which occupied lots fall within each connected transit component's
 * stop catchment without double counting overlapping stops on the same network.
 */
export function buildCommuteIndex(
  model: CommuteModel,
  addresses: readonly LotCoord[],
  activeStops: readonly ActiveStop[],
  compMeta: readonly CompMeta[],
): void {
  const lotCount = addresses.length;
  const compCount = compMeta.length;
  const stopCount = activeStops.length;

  model.lotCount = lotCount;
  model.compCount = compCount;
  model.covCount = 0;
  model.evaluated = false;

  ensureLotCap(model, lotCount);
  ensureCompCap(model, compCount);
  ensureStopCap(model, stopCount);

  model.lotSlot.fill(-1);
  for (let s = 0; s < lotCount; s++) {
    const { x, z } = addresses[s];
    model.lotSlot[z * N + x] = s;
  }

  if (compCount === 0 || stopCount === 0 || lotCount === 0) {
    if (compCount > 0) model.compActiveStops.fill(0, 0, compCount);
    return;
  }

  model.compStopHead.fill(-1, 0, compCount);
  model.compActiveStops.fill(0, 0, compCount);
  for (let s = stopCount - 1; s >= 0; s--) {
    const c = activeStops[s].compIdx;
    model.stopNext[s] = model.compStopHead[c];
    model.compStopHead[c] = s;
  }

  model.tileStamp.fill(0);
  let covCount = 0;

  for (let c = 0; c < compCount; c++) {
    const stamp = c + 1;
    let activeCount = 0;
    for (let s = model.compStopHead[c]; s !== -1; s = model.stopNext[s]) {
      const st = activeStops[s];
      const sx = st.idx % N;
      const sz = (st.idx / N) | 0;
      const r = stopRadius(st.kind);
      const x0 = sx > r ? sx - r : 0;
      const x1 = sx + r < N ? sx + r : N - 1;
      const z0 = sz > r ? sz - r : 0;
      const z1 = sz + r < N ? sz + r : N - 1;

      let touchedLot = false;
      for (let z = z0; z <= z1; z++) {
        const row = z * N;
        for (let x = x0; x <= x1; x++) {
          const tile = row + x;
          const slot = model.lotSlot[tile];
          if (slot < 0) continue;
          touchedLot = true;
          if (model.tileStamp[tile] !== stamp) {
            model.tileStamp[tile] = stamp;
            if (covCount >= model.covCap) {
              model.covCount = covCount;
              growCovCap(model);
            }
            model.lotCompPos[tile] = covCount;
            model.covComp[covCount] = c;
            model.covLot[covCount] = slot;
            model.covMode[covCount] = st.kind;
            covCount++;
          } else if (st.kind === SUBWAY_STATION) {
            model.covMode[model.lotCompPos[tile]] = SUBWAY_STATION;
          }
        }
      }
      if (touchedLot) activeCount++;
    }
    model.compActiveStops[c] = activeCount;
  }
  model.covCount = covCount;
}

/**
 * Evaluates per-component ridership and service-to-jobs adequacy, then populates
 * per-lot effective transit shares and coverage metrics for traffic, happiness,
 * RCI demand, and building growth.
 */
export function evaluateCommuteService(
  model: CommuteModel,
  city: City,
  addresses: readonly LotCoord[],
  compMeta: readonly CompMeta[],
  routableRes: Uint8Array | null = null,
): CommuteSummary {
  const nLots = addresses.length;
  const nComp = compMeta.length;

  let totalPop = 0;
  let totalJobs = 0;
  const satPop = city.satPop;
  const satJobs = city.satJobs;

  for (let s = 0; s < nLots; s++) {
    const { x, z } = addresses[s];
    const p = lotValueAt(satPop, x, z);
    const j = lotValueAt(satJobs, x, z);
    model.lotPop[s] = p;
    model.lotJobs[s] = j;
    totalPop += p;
    totalJobs += j;
  }

  if (nLots > 0) {
    model.lotRailShare.fill(0, 0, nLots);
    model.lotBusShare.fill(0, 0, nLots);
    model.lotRailFit.fill(0, 0, nLots);
    model.lotRailJobShare.fill(0, 0, nLots);
    model.lotBusJobShare.fill(0, 0, nLots);
    model.lotEffBus.fill(0, 0, nLots);
    model.lotEffTrain.fill(0, 0, nLots);
    model.lotEffSub.fill(0, 0, nLots);
    model.lotEffCom.fill(0, 0, nLots);
    model.lotEffInd.fill(0, 0, nLots);
  }

  let riders = 0;
  if (nComp > 0 && model.covCount > 0 && totalPop > 0 && totalJobs > 0) {
    model.compPop.fill(0, 0, nComp);
    model.compJobs.fill(0, 0, nComp);
    model.compResScale.fill(0, 0, nComp);
    model.compJobScale.fill(0, 0, nComp);

    for (let k = 0; k < model.covCount; k++) {
      const c = model.covComp[k];
      const slot = model.covLot[k];
      model.compPop[c] += model.lotPop[slot];
      model.compJobs[c] += model.lotJobs[slot];
    }

    for (let c = 0; c < nComp; c++) {
      if (model.compActiveStops[c] < 2) continue;
      const cPop = model.compPop[c];
      const cJob = model.compJobs[c];
      if (cPop <= 0 || cJob <= 0) continue;

      const meta = compMeta[c];
      let capPerStop = 1800;
      let flowFactor = 0.35;
      let localFactor = 0.04;
      if (meta.kind === TRAIN_STATION) {
        capPerStop = 9000;
        flowFactor = 0.55;
        localFactor = 0.06;
      } else if (meta.kind === SUBWAY_STATION) {
        capPerStop = 16000;
        flowFactor = 0.65;
        localFactor = 0.07;
      }
      if (meta.express) {
        capPerStop *= 1 + meta.express;
        flowFactor *= 1 + 0.36 * meta.express;
        localFactor *= 1 + 0.22 * meta.express;
      }

      const matchedPop = Math.min(cPop, cJob * 1.65);
      const matchedJob = Math.min(cJob, cPop * 1.35);
      const rawRiders =
        Math.min(cPop, cJob * 1.35) * flowFactor + (matchedPop + matchedJob) * localFactor;
      const compCap = capPerStop * meta.stopCount;
      riders += Math.min(compCap, rawRiders);

      const capFit = rawRiders > compCap ? compCap / rawRiders : 1;
      const jobFit = Math.min(1, cJob / Math.max(1, cPop * 0.5));
      const popFit = Math.min(1, cPop / Math.max(1, cJob * 1.2));
      model.compResScale[c] = jobFit * capFit;
      model.compJobScale[c] = popFit * capFit;
    }

    for (let k = 0; k < model.covCount; k++) {
      const c = model.covComp[k];
      const resScale = model.compResScale[c];
      const jobScale = model.compJobScale[c];
      if (resScale <= 0 && jobScale <= 0) continue;

      const slot = model.covLot[k];
      const mode = model.covMode[k];
      const express = compMeta[c].express || 0;
      const modeShare =
        mode === BUS_STOP
          ? BUS_SHARE
          : mode === TRAIN_STATION
            ? TRAIN_SHARE * (1 + 0.25 * express)
            : SUBWAY_SHARE * (1 + 0.2 * express);

      if (resScale > 0 && model.lotPop[slot] > 0) {
        if (mode === BUS_STOP) {
          model.lotBusShare[slot] = Math.min(
            MAX_BUS_SHARE,
            model.lotBusShare[slot] + modeShare * resScale,
          );
          model.lotEffBus[slot] = Math.min(1, model.lotEffBus[slot] + resScale);
        } else {
          model.lotRailShare[slot] = Math.min(
            MAX_RAIL_SHARE,
            model.lotRailShare[slot] + modeShare * resScale,
          );
          model.lotRailFit[slot] = Math.min(1, model.lotRailFit[slot] + resScale);
          if (mode === TRAIN_STATION) {
            model.lotEffTrain[slot] = Math.min(1, model.lotEffTrain[slot] + resScale);
          } else {
            model.lotEffSub[slot] = Math.min(1, model.lotEffSub[slot] + resScale);
          }
        }
      }

      if (jobScale > 0 && model.lotJobs[slot] > 0) {
        if (mode === BUS_STOP) {
          model.lotBusJobShare[slot] = Math.min(
            MAX_BUS_SHARE,
            model.lotBusJobShare[slot] + modeShare * jobScale,
          );
        } else {
          model.lotRailJobShare[slot] = Math.min(
            MAX_RAIL_SHARE,
            model.lotRailJobShare[slot] + modeShare * jobScale,
          );
        }
        const weight =
          mode === BUS_STOP
            ? 0.65
            : mode === TRAIN_STATION
              ? 0.85 * (1 + 0.15 * express)
              : 1.0 * (1 + 0.1 * express);
        const contrib = weight * jobScale;
        model.lotEffCom[slot] = Math.min(1, model.lotEffCom[slot] + contrib);
        model.lotEffInd[slot] = Math.min(1, model.lotEffInd[slot] + contrib);
      }
    }
  }

  let effResBusSum = 0;
  let effResTrainSum = 0;
  let effResSubSum = 0;
  let effResRoutable = 0;
  let effComTransitSum = 0;
  let effIndTransitSum = 0;

  for (let s = 0; s < nLots; s++) {
    const { x, z } = addresses[s];
    const idx = z * N + x;
    const t = city.type[idx];
    if (isHome(t)) {
      effResBusSum += model.lotEffBus[s];
      effResTrainSum += model.lotEffTrain[s];
      effResSubSum += model.lotEffSub[s];
      if ((routableRes && routableRes[idx]) || model.lotRailFit[s] > 0) {
        effResRoutable++;
      }
    }
    if (isShop(t)) {
      const hub = totalPop > 0 && boxCovered(city.satTransit, x, z, HUB_RADIUS) ? 0.85 : 0;
      effComTransitSum += Math.min(1, model.lotEffCom[s] + hub);
    } else if (isFactory(t)) {
      effIndTransitSum += model.lotEffInd[s];
    }
  }

  model.totalPop = totalPop;
  model.totalJobs = totalJobs;
  model.evaluated = true;

  return {
    riders: Math.round(riders),
    totalPop,
    totalJobs,
    effResBusSum,
    effResTrainSum,
    effResSubSum,
    effResRoutable,
    effComTransitSum,
    effIndTransitSum,
  };
}
