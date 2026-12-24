import { BRIDGE_STYLES, isBridgeTool } from './bridgeStyles.ts';
import { growthNeeds } from './capacity.ts';
import {
  GRID_LEN,
  MAX_UNDO,
  OVERPASS_COST,
  POWER_PER_COAL,
  POWER_PER_NUCLEAR,
  POWER_PER_TURBINE,
  POWER_PER_SOLAR,
  RAIL_BRIDGE_COST,
  ROAD_CAP,
  SAT_STRIDE,
  TILE,
  TOOLS,
  UPKEEP,
  WATER_PER_TOWER,
  WATER_PER_PUMP,
  PIPE_RADIUS,
  bridgeCostForRoad,
  canRezone,
  isRoadType,
  milestonesPassed,
} from './catalog.ts';
export {
  POWER_PER_COAL,
  POWER_PER_NUCLEAR,
  POWER_PER_TURBINE,
  POWER_PER_SOLAR,
  TILE,
  TOOLS,
  WATER_PER_TOWER,
  WATER_PER_PUMP,
  PIPE_RADIUS,
  isRoadType,
};
import { decodeCity, encodeCity } from './codec.ts';
import { intercity } from './intercity.ts';
import type { NeighborLink, RegionalSummary } from './intercity.ts';
import { captureTile, createTileLayers, gridSignature, restoreTile } from './layers.ts';
import type { TileSnapshot } from './layers.ts';
import { assessCity, bond, newPolicies, recordMonth, validPolicy } from './municipal.ts';
import type {
  CivicCache,
  CivicConditions,
  MonthlyRecord,
  Policies,
  PolicyKey,
} from './municipal.ts';
import { collectRailService } from './railway.ts';
import type { ActiveStop, CompMeta } from './railway.ts';
import { createTrafficNetwork, assignTraffic } from './traffic.ts';
import type { TrafficNetwork } from './traffic.ts';
import type { CommuteModel } from './commute.ts';
import { evaluateCommuteService } from './commute.ts';
import { freewayLink } from './roadTopology.ts';
import {
  siteCode,
  siteSize,
  isAnchor,
  siteQuote,
  sizesFor,
  wholeSite,
  shoreDirection,
} from './sites.ts';
import type { DetailedQuoteResult } from './sites.ts';
import { clamp } from './util.ts';
import { isZone, isHome, isShop, isFactory, zoneDemand, housing, employment } from './zoning.ts';
export { isZone };
import { N, terrainFor, seedCity } from './world.ts';
import type { Terrain } from './world.ts';
export { N };
import type { DistrictBuildPlan } from './protocol.ts';

export type { ActiveStop, CompMeta };

export type TileIndices =
  | number
  | readonly number[]
  | Int32Array
  | Uint32Array
  | Uint16Array
  | Uint8Array;

export interface UndoEntry {
  cost: number;
  changes: TileSnapshot[];
}

export interface QuoteResult {
  cost: number;
  tiles: number[];
  error: string;
  cleared: number[];
}

export interface BuildResult {
  cost: number;
  tiles: number[];
  error: string;
}

export interface CityStats {
  conditions: CivicConditions;
  regional: RegionalSummary;
  debtPayment: number;
  pop: number;
  jobs: number;
  happy: number;
  net: number;
  income: number;
  expenses: number;
  demand: [number, number, number];
  power: number;
  water: number;
  cJobs: number;
  iJobs: number;
  roads: number;
  bridges: number;
  parks: number;
  turbines: number;
  seaports: number;
  airports: number;
  shippingYards: number;
  beaches: number;
  highSchools: number;
  universities: number;
  fastTrack: number;
  civicCount: number;
  elevatedRails: number;
  coalPlants: number;
  nuclearPlants: number;
  overpasses: number;
  waterTowers: number;
  waterPumps: number;
  pipes: number;
  borderRoads: number;
  schools: number;
  transit: number;
  traffic: number;
  peakTrips: number;
  hotspots: number;
  worst: number;
  riders: number;
  railCommuters: number;
  busStops: number;
  trainStations: number;
  subwayStations: number;
  activeStops: number;
  roadCapacity: number;
}

interface FacilityCounts {
  seaports: number;
  airports: number;
  shippingYards: number;
  beaches: number;
  highSchools: number;
  universities: number;
}

interface CachedCounts {
  facilities: FacilityCounts;
  fastTrack: number;
  civicCount: number;
  extraPower: number;
  elevatedRails: number;
  roads: number;
  bridges: number;
  parks: number;
  turbines: number;
  coalPlants: number;
  nuclearPlants: number;
  overpasses: number;
  waterTowers: number;
  waterPumps: number;
  pipes: number;
  borderRoads: number;
  schools: number;
  transit: number;
  busStops: number;
  trainStations: number;
  subwayStations: number;
  activeStops: number;
  roadCapacity: number;
  rawBaseExpenses: number;
  badOneWay: number;
  oneWayCount: number;
  resTiles: number;
  resWithAccess: number;
  resNearPark: number;
  resNearSchool: number;
  resNearTransit: number;
  resNearBus: number;
  resNearTrain: number;
  resNearSubway: number;
  resNearInd: number;
  resRoutable: number;
  comTiles: number;
  comNearTransit: number;
  indTiles: number;
}

const DX = [1, 0, -1, 0] as const;
const DZ = [0, 1, 0, -1] as const;

// An overpass keeps the surface road class/direction. A separate rail axis
// (1 = east-west, 2 = north-south) lets the two networks run independently.
function crossingAxis(
  city: City,
  input: ArrayLike<number>,
  k: number,
  addingTrack: boolean,
): number {
  const i = input[k],
    x = i % N;
  const existing = (j: number): number | boolean =>
    addingTrack
      ? isRoadType(city.type[j])
      : city.type[j] === TILE.RAIL || city.type[j] === TILE.TRAIN_STATION || city.crossing[j];
  const eastWest = (x > 0 && existing(i - 1)) || (x < N - 1 && existing(i + 1));
  const northSouth = existing(i - N) || existing(i + N);
  const axis = (j: number | undefined): number => {
    if (j === undefined) return 0;
    return Math.abs(j - i) === N
      ? 2
      : Math.abs(j - i) === 1 && Math.floor(i / N) === Math.floor(j / N)
        ? 1
        : 0;
  };
  const from = axis(input[k - 1]),
    to = axis(input[k + 1]);
  if (from && to && from !== to) return 0;
  const incoming = from || to || (eastWest ? 2 : 1);
  if (incoming === 1 ? eastWest : northSouth) return 0;
  return addingTrack ? incoming : 3 - incoming;
}

function queryBox(sat: Int32Array, x: number, z: number, r: number): number {
  const x0 = x - r < 0 ? 0 : x - r;
  const x1 = x + r >= N ? N : x + r + 1;
  const z0 = z - r < 0 ? 0 : z - r;
  const z1 = z + r >= N ? N : z + r + 1;
  return (
    sat[z1 * SAT_STRIDE + x1] -
    sat[z0 * SAT_STRIDE + x1] -
    sat[z1 * SAT_STRIDE + x0] +
    sat[z0 * SAT_STRIDE + x0]
  );
}

function buildSatPrefix(sat: Int32Array): void {
  for (let z = 1; z <= N; z++) {
    const row = z * SAT_STRIDE;
    const prev = (z - 1) * SAT_STRIDE;
    let run = 0;
    for (let x = 1; x <= N; x++) {
      const idx = row + x;
      run += sat[idx];
      sat[idx] = run + sat[prev + x];
    }
  }
}

function isShorelineWater(terrain: Terrain, x: number, z: number): boolean {
  if (!terrain.water(x, z) || terrain.bank(x, z) < -0.55) return false;
  for (let d = 0; d < 4; d++) {
    const nx = x + DX[d];
    const nz = z + DZ[d];
    if (
      nx >= 0 &&
      nx < N &&
      nz >= 0 &&
      nz < N &&
      !terrain.water(nx, nz) &&
      !terrain.rugged(nx, nz)
    ) {
      return true;
    }
  }
  return false;
}

export class City {
  type!: Uint8Array;
  level!: Uint8Array;
  buildMonths!: Uint8Array;
  site!: Uint8Array;
  viaduct!: Uint8Array;
  fast!: Uint8Array;
  crossing!: Uint8Array;
  over!: Uint8Array;
  bus!: Uint8Array;
  under!: Uint8Array;
  pipe!: Uint8Array;
  dir!: Uint8Array;
  bridgeStyle!: Uint8Array;
  upperBridgeStyle!: Uint8Array;

  neighbors: NeighborLink[];
  terrainId: string;
  terrain: Terrain;
  center: [number, number] | null;
  traffic: Uint8Array;
  localTraffic: Uint8Array;
  elevatedTraffic: Uint8Array;
  trips: Float32Array;
  railRamps: Int16Array;
  portals: Uint8Array;
  access: Uint8Array;
  pipeWet: Uint8Array;
  watered: Uint8Array;

  name: string;
  month: number;
  money: number;
  _tax: number;
  funding: Policies;
  bondMonths: number;
  history: MonthlyRecord[];
  peak: number;
  revision: number;
  _rng: number;
  _undoStack: UndoEntry[];
  civic: CivicCache | null = null;
  railGraph?: Map<number, number[]>;

  _tempRow: Uint8Array;
  _satPark: Int32Array;
  _satSchool: Int32Array;
  _satTransit: Int32Array;
  _satInd: Int32Array;
  _satBus: Int32Array;
  _satTrain: Int32Array;
  _satSubway: Int32Array;
  _satPop: Int32Array;
  _satJobs: Int32Array;

  _sccIndex: Int32Array;
  _sccLow: Int32Array;
  _sccId: Int32Array;
  _sccOnStack: Uint8Array;
  _sccStack: Int32Array;
  _callNode: Int32Array;
  _callEdge: Int8Array;

  _compId: Int32Array;
  _queue: Int32Array;
  _reachMask: Uint8Array;
  _routableRoad: Uint8Array;
  _routableRes: Uint8Array;

  _topoHash: number;
  _gridHash: number;

  _cachedCounts: CachedCounts;
  _activeStopList: ActiveStop[];
  _compMeta: CompMeta[];
  _compPop: Float64Array;
  _compJobs: Float64Array;
  _trafficGraph!: TrafficNetwork;
  declare _commuteModel: CommuteModel;

  stats: CityStats;

  constructor(starter = true, terrainId = 'azure') {
    this.neighbors = [];
    this.terrainId = terrainId;
    this.terrain = terrainFor(terrainId);
    this.center = this.terrain.center ?? (starter ? [79, 78] : null);
    // A zone has a land use immediately, but no occupants until level one.
    createTileLayers(this);
    this.traffic = new Uint8Array(GRID_LEN);
    this.localTraffic = new Uint8Array(GRID_LEN);
    this.elevatedTraffic = new Uint8Array(GRID_LEN);
    this.trips = new Float32Array(GRID_LEN);
    this.railRamps = new Int16Array(GRID_LEN);
    this.portals = new Uint8Array(GRID_LEN);
    this.access = new Uint8Array(GRID_LEN);
    this.pipeWet = new Uint8Array(GRID_LEN);
    this.watered = new Uint8Array(GRID_LEN);

    this.name = 'Port Azure';
    this.month = 0;
    this.money = 4500;
    this._tax = 9;
    this.funding = newPolicies();
    this.bondMonths = 0;
    this.history = [];
    this.peak = 0;
    this.revision = 0;
    this._rng = 0x51a7c0de;
    this._undoStack = [];

    // Reusable work buffers (zero per-tick allocation)
    this._tempRow = new Uint8Array(GRID_LEN);
    this._satPark = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satSchool = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satTransit = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satInd = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satBus = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satTrain = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satSubway = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satPop = new Int32Array(SAT_STRIDE * SAT_STRIDE);
    this._satJobs = new Int32Array(SAT_STRIDE * SAT_STRIDE);

    this._sccIndex = new Int32Array(GRID_LEN);
    this._sccLow = new Int32Array(GRID_LEN);
    this._sccId = new Int32Array(GRID_LEN);
    this._sccOnStack = new Uint8Array(GRID_LEN);
    this._sccStack = new Int32Array(GRID_LEN);
    this._callNode = new Int32Array(GRID_LEN);
    this._callEdge = new Int8Array(GRID_LEN);

    this._compId = new Int32Array(GRID_LEN);
    this._queue = new Int32Array(GRID_LEN);
    this._reachMask = new Uint8Array(GRID_LEN);
    this._routableRoad = new Uint8Array(GRID_LEN);
    this._routableRes = new Uint8Array(GRID_LEN);

    this._topoHash = -1;
    this._gridHash = -1;

    // Cached topology outputs
    this._cachedCounts = {
      facilities: {
        seaports: 0,
        airports: 0,
        shippingYards: 0,
        beaches: 0,
        highSchools: 0,
        universities: 0,
      },
      fastTrack: 0,
      civicCount: 0,
      extraPower: 0,
      elevatedRails: 0,
      roads: 0,
      bridges: 0,
      parks: 0,
      turbines: 0,
      coalPlants: 0,
      nuclearPlants: 0,
      overpasses: 0,
      waterTowers: 0,
      waterPumps: 0,
      pipes: 0,
      borderRoads: 0,
      schools: 0,
      transit: 0,
      busStops: 0,
      trainStations: 0,
      subwayStations: 0,
      activeStops: 0,
      roadCapacity: 0,
      rawBaseExpenses: 0,
      badOneWay: 0,
      oneWayCount: 0,
      resTiles: 0,
      resWithAccess: 0,
      resNearPark: 0,
      resNearSchool: 0,
      resNearTransit: 0,
      resNearBus: 0,
      resNearTrain: 0,
      resNearSubway: 0,
      resNearInd: 0,
      resRoutable: 0,
      comTiles: 0,
      comNearTransit: 0,
      indTiles: 0,
    };
    this._activeStopList = []; // { idx, kind, compIdx }
    this._compMeta = []; // { kind, stopCount }
    this._compPop = new Float64Array(256);
    this._compJobs = new Float64Array(256);

    this.stats = {
      pop: 0,
      jobs: 0,
      happy: 0,
      net: 0,
      income: 0,
      expenses: 0,
      demand: [50, 50, 50],
      power: 0,
      water: 0,
      cJobs: 0,
      iJobs: 0,
      roads: 0,
      bridges: 0,
      parks: 0,
      turbines: 0,
      coalPlants: 0,
      nuclearPlants: 0,
      overpasses: 0,
      waterTowers: 0,
      waterPumps: 0,
      pipes: 0,
      borderRoads: 0,
      schools: 0,
      transit: 0,
      traffic: 0,
      riders: 0,
      // Peak-hour car trips avoided via connected rail (surface, elevated, express, and metro).
      railCommuters: 0,
      busStops: 0,
      trainStations: 0,
      subwayStations: 0,
      activeStops: 0,
      roadCapacity: 0,
    } as unknown as CityStats;

    if (starter && terrainId === 'azure') {
      seedCity(this.type, this.level);
    }

    this._gridHash = gridSignature(this, false);
    this._recompute();
  }

  get tax(): number {
    return this._tax;
  }

  set tax(value: number) {
    const num = Number(value);
    if (Number.isFinite(num)) {
      this._tax = clamp(num, 0, 20);
    }
  }

  get activeStops(): ActiveStop[] {
    return this._activeStopList;
  }

  get topoHash(): number {
    return this._topoHash;
  }

  get satPop(): Int32Array {
    return this._satPop;
  }

  get satJobs(): Int32Array {
    return this._satJobs;
  }

  get satBus(): Int32Array {
    return this._satBus;
  }

  get satTrain(): Int32Array {
    return this._satTrain;
  }

  get satSubway(): Int32Array {
    return this._satSubway;
  }

  get satTransit(): Int32Array {
    return this._satTransit;
  }

  get compMeta(): CompMeta[] {
    return this._compMeta;
  }

  get routableRes(): Uint8Array {
    return this._routableRes;
  }

  get commuteModel(): CommuteModel {
    return this._commuteModel;
  }

  set commuteModel(value: CommuteModel) {
    this._commuteModel = value;
  }

  popUndo(): UndoEntry | undefined {
    return this._undoStack.pop();
  }

  pushUndo(entry: UndoEntry): void {
    this._undoStack.push(entry);
    if (this._undoStack.length > MAX_UNDO) this._undoStack.shift();
  }

  clearUndo(): void {
    this._undoStack = [];
  }

  pruneUndoTouching(touched: Set<number>): void {
    this._undoStack = this._undoStack.filter(
      (move) => !move.changes.some((change) => touched.has(change.idx)),
    );
  }

  // Same command for local play, Autopilot, and the room host.
  setPolicy(key: string, value: unknown): boolean {
    if (key === 'bond') {
      if (value !== true || this.bondMonths) return false;
      this.money += bond.principal;
      this.bondMonths = bond.months;
    } else {
      if (!validPolicy(key, value)) return false;
      if (this.funding[key as PolicyKey] === value) return true;
      if (key === 'cleanAir') this.funding.cleanAir = value as boolean;
      else this.funding[key as Exclude<PolicyKey, 'cleanAir'>] = value as number;
      this.civic = null;
    }
    this.revision++;
    this._recompute();
    return true;
  }

  _nextRand(): number {
    let t = (this._rng += 0x6d2b79f5);
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  }

  _computeTopology(): void {
    const topoHash = gridSignature(this, true);
    if (topoHash === this._topoHash) return;
    this._topoHash = topoHash;

    const { type, over, bus, under, dir, access } = this;
    const temp = this._tempRow;
    const satPark = this._satPark;
    const satSchool = this._satSchool;
    const satTransit = this._satTransit;
    const satInd = this._satInd;
    const satBus = this._satBus;
    const satTrain = this._satTrain;
    const satSubway = this._satSubway;

    satPark.fill(0);
    satSchool.fill(0);
    satTransit.fill(0);
    satInd.fill(0);
    satBus.fill(0);
    satTrain.fill(0);
    satSubway.fill(0);

    const facilities: FacilityCounts = {
      seaports: 0,
      airports: 0,
      shippingYards: 0,
      beaches: 0,
      highSchools: 0,
      universities: 0,
    };
    let elevatedRails = 0,
      civicCount = 0,
      extraPower = 0,
      fastTrack = 0;
    let roads = 0;
    let bridges = 0;
    let parks = 0;
    let turbines = 0,
      coalPlants = 0,
      nuclearPlants = 0,
      overpasses = 0;
    let waterTowers = 0;
    let waterPumps = 0;
    let pipes = 0;
    let borderRoads = 0;
    let schools = 0;
    let transit = 0;
    let busStops = 0;
    let trainStations = 0;
    let subwayStations = 0;
    let rawBaseExpenses = 0;
    let roadCapacity = 0;
    let oneWayCount = 0;
    let badOneWay = 0;

    for (let z = 0; z < N; z++) {
      const row = z * N;
      const sRow = (z + 1) * SAT_STRIDE + 1;
      for (let x = 0; x < N; x++) {
        const idx = row + x;
        const t = type[idx];
        const ov = over[idx];
        const bs = bus[idx];
        const un = under[idx];

        if (this.viaduct[idx]) {
          elevatedRails++;
          if (this.viaduct[idx] === TILE.MAGLEV) fastTrack++;
          rawBaseExpenses += UPKEEP[this.viaduct[idx]];
          if (this.terrain.water(x, z)) bridges++;
          if (this.viaduct[idx] === 18) trainStations++;
        }
        if (this.fast[idx]) {
          fastTrack++;
          rawBaseExpenses += this.fast[idx] === 2 ? 2.8 : 1.5;
        }
        if (
          (x === 0 || x === N - 1 || z === 0 || z === N - 1) &&
          (isRoadType(t) || ov === TILE.ELEVATED_FREEWAY)
        ) {
          borderRoads++;
        }
        if (this.pipe[idx]) {
          pipes++;
          rawBaseExpenses += UPKEEP[TILE.WATER_PIPE];
        }
        if (t !== 0) {
          const anchor = isAnchor(this.site[idx]);
          const size = siteSize(this.site[idx]);
          if (anchor) rawBaseExpenses += UPKEEP[t] * Math.max(1, size / sizesFor(t)[0]);
          if (this.crossing[idx]) {
            overpasses++;
            bridges++;
            rawBaseExpenses += UPKEEP[TILE.RAIL];
          }
          if (isRoadType(t)) {
            roads++;
            if (this.terrain.water(x, z)) bridges++;
            if (t === TILE.ONE_WAY) oneWayCount++;
          } else if (t === TILE.PARK || t === TILE.PIER || t === TILE.TREES) {
            if (anchor) parks++;
            satPark[sRow + x] = 1;
          } else if (t === TILE.POWER) {
            turbines++;
          } else if (t === TILE.COAL) {
            if (anchor) {
              coalPlants++;
              if (size === 4) extraPower += 8000;
            }
            satInd[sRow + x] = 1;
          } else if (t === TILE.NUCLEAR) {
            if (anchor) {
              nuclearPlants++;
              if (size === 4) extraPower += 35000;
            }
          } else if (t === TILE.WATER_PUMP) {
            waterPumps++;
          } else if (t === TILE.SOLAR) {
            if (anchor) extraPower += POWER_PER_SOLAR;
          } else if (t >= 38) {
            if (anchor) civicCount++;
            if (t === 42 || t === 43 || t === 53 || t === 57) satSchool[sRow + x] = 1;
            else if (t === 38) satTransit[sRow + x] = 1;
            else satPark[sRow + x] = 1;
          } else if (t >= 23 && t <= 28) {
            if (anchor)
              facilities[
                (
                  [
                    'seaports',
                    'airports',
                    'shippingYards',
                    'beaches',
                    'highSchools',
                    'universities',
                  ] as const
                )[t - 23]
              ]++;
            if (t === TILE.BEACH) satPark[sRow + x] = 1;
            if (t === TILE.HIGH_SCHOOL || t === TILE.UNIVERSITY) satSchool[sRow + x] = 1;
          } else if (t === TILE.WATER) {
            waterTowers++;
          } else if (t === TILE.SCHOOL) {
            if (anchor) schools++;
            satSchool[sRow + x] = 1;
          } else if (t === TILE.TRANSIT) {
            if (anchor) transit++;
            satTransit[sRow + x] = 1;
          } else if (isFactory(t) && this.level[idx] > 0) {
            satInd[sRow + x] = 1;
          } else if (t === TILE.RAIL) {
            if (this.terrain.water(x, z)) bridges++;
          } else if (t === TILE.TRAIN_STATION) {
            trainStations++;
          }
        }

        if (ov === TILE.ELEVATED_FREEWAY) {
          rawBaseExpenses += UPKEEP[TILE.ELEVATED_FREEWAY];
          roadCapacity += ROAD_CAP[TILE.ELEVATED_FREEWAY];
        }
        if (bs === TILE.BUS_STOP) {
          rawBaseExpenses += UPKEEP[TILE.BUS_STOP];
          busStops++;
        }
        if (un !== 0) {
          rawBaseExpenses += UPKEEP[un];
          if (un === TILE.SUBWAY_STATION) subwayStations++;
        }

        // Horizontal 2-cell road dilation
        const x0 = x < 2 ? 0 : x - 2;
        const x1 = x + 2 >= N ? N - 1 : x + 2;
        let hit = 0;
        for (let k = x0; k <= x1; k++) {
          if (isRoadType(type[row + k])) {
            hit = 1;
            break;
          }
        }
        temp[idx] = hit;
      }
    }

    // Vertical 2-cell road dilation -> access
    for (let z = 0; z < N; z++) {
      const row = z * N;
      const z0 = z < 2 ? 0 : z - 2;
      const z1 = z + 2 >= N ? N - 1 : z + 2;
      for (let x = 0; x < N; x++) {
        let hit = 0;
        for (let k = z0; k <= z1; k++) {
          if (temp[k * N + x]) {
            hit = 1;
            break;
          }
        }
        access[row + x] = hit;
      }
    }

    buildSatPrefix(satPark);
    buildSatPrefix(satSchool);
    buildSatPrefix(satTransit);
    buildSatPrefix(satInd);

    // 1. Road Tarjan SCC (ground road graph with one-way edge semantics)
    const sccIndex = this._sccIndex;
    const sccLow = this._sccLow;
    const sccId = this._sccId;
    const sccOnStack = this._sccOnStack;
    const sccStack = this._sccStack;
    const callNode = this._callNode;
    const callEdge = this._callEdge;

    sccIndex.fill(-1);
    sccId.fill(-1);
    sccOnStack.fill(0);

    let timer = 0;
    let sccCount = 0;
    let sp = 0;

    for (let start = 0; start < GRID_LEN; start++) {
      if (!isRoadType(type[start]) || sccIndex[start] !== -1) continue;

      let callLen = 0;
      sccIndex[start] = sccLow[start] = timer++;
      sccStack[sp++] = start;
      sccOnStack[start] = 1;
      callNode[callLen] = start;
      callEdge[callLen] = 0;
      callLen++;

      while (callLen > 0) {
        const top = callLen - 1;
        const u = callNode[top];
        const d = callEdge[top];

        if (d < 4) {
          callEdge[top] = d + 1;
          if (type[u] === TILE.ONE_WAY && dir[u] !== d) continue;
          const ux = u % N;
          const uz = (u / N) | 0;
          const vx = ux + DX[d];
          const vz = uz + DZ[d];
          if (vx < 0 || vx >= N || vz < 0 || vz >= N) continue;
          const v = vz * N + vx;
          if (!isRoadType(type[v])) continue;
          if (type[v] === TILE.ONE_WAY && dir[v] === ((d + 2) & 3)) continue;

          if (sccIndex[v] === -1) {
            sccIndex[v] = sccLow[v] = timer++;
            sccStack[sp++] = v;
            sccOnStack[v] = 1;
            callNode[callLen] = v;
            callEdge[callLen] = 0;
            callLen++;
          } else if (sccOnStack[v]) {
            if (sccIndex[v] < sccLow[u]) sccLow[u] = sccIndex[v];
          }
        } else {
          callLen--;
          if (callLen > 0) {
            const parent = callNode[callLen - 1];
            if (sccLow[u] < sccLow[parent]) sccLow[parent] = sccLow[u];
          }
          if (sccLow[u] === sccIndex[u]) {
            while (true) {
              const w = sccStack[--sp];
              sccOnStack[w] = 0;
              sccId[w] = sccCount;
              if (w === u) break;
            }
            sccCount++;
          }
        }
      }
    }

    // Count bus stops per SCC & one-way in/out degree check
    const sccBusCounts = new Int32Array(sccCount);
    const sccSize = new Int32Array(sccCount);
    for (let i = 0; i < GRID_LEN; i++) {
      const t = type[i];
      if (!isRoadType(t)) continue;
      const cid = sccId[i];
      if (cid >= 0) {
        sccSize[cid]++;
        if (bus[i] === TILE.BUS_STOP) {
          sccBusCounts[cid]++;
        }
      }
    }

    for (let i = 0; i < GRID_LEN; i++) {
      const t = type[i];
      if (!isRoadType(t)) continue;

      if (t === TILE.ONE_WAY) {
        const x = i % N;
        const z = (i / N) | 0;
        const d = dir[i];
        const opp = (d + 2) & 3;
        // Outgoing check along d
        let hasOut = false;
        const ox = x + DX[d];
        const oz = z + DZ[d];
        if (ox >= 0 && ox < N && oz >= 0 && oz < N) {
          const ov = oz * N + ox;
          if (isRoadType(type[ov]) && (type[ov] !== TILE.ONE_WAY || dir[ov] !== opp)) {
            hasOut = true;
          }
        }
        // Incoming check from any neighbor k != d (not facing away)
        let hasIn = false;
        for (let k = 0; k < 4; k++) {
          if (k === d) continue; // coming from front would be wrong-way
          const ix = x + DX[k];
          const iz = z + DZ[k];
          if (ix < 0 || ix >= N || iz < 0 || iz >= N) continue;
          const iv = iz * N + ix;
          if (!isRoadType(type[iv])) continue;
          const intoDir = (k + 2) & 3;
          if (type[iv] !== TILE.ONE_WAY || dir[iv] === intoDir) {
            hasIn = true;
            break;
          }
        }
        const cid = sccId[i];
        if (!hasIn || !hasOut || (cid >= 0 && sccSize[cid] <= 1)) {
          badOneWay++;
          roadCapacity += ROAD_CAP[t] * 0.4;
        } else {
          roadCapacity += ROAD_CAP[t];
        }
      } else {
        roadCapacity += ROAD_CAP[t];
      }
    }

    const activeStopList: ActiveStop[] = [];
    const compMeta: CompMeta[] = [];
    const sccToCompIdx = new Int32Array(sccCount).fill(-1);
    let activeStops = 0;

    for (let i = 0; i < GRID_LEN; i++) {
      if (bus[i] === TILE.BUS_STOP && isRoadType(type[i])) {
        const cid = sccId[i];
        if (cid >= 0 && sccBusCounts[cid] >= 2) {
          let cIdx = sccToCompIdx[cid];
          if (cIdx === -1) {
            cIdx = compMeta.length;
            sccToCompIdx[cid] = cIdx;
            compMeta.push({ kind: TILE.BUS_STOP, stopCount: sccBusCounts[cid] });
          }
          activeStopList.push({ idx: i, kind: TILE.BUS_STOP, compIdx: cIdx });
          const x = i % N;
          const z = (i / N) | 0;
          satBus[(z + 1) * SAT_STRIDE + (x + 1)] = 1;
          activeStops++;
        }
      }
    }

    const queue = this._queue;
    activeStops += collectRailService(this, compMeta, activeStopList, satTrain, satSubway);

    buildSatPrefix(satBus);
    buildSatPrefix(satTrain);
    buildSatPrefix(satSubway);

    // 4. Directional commute reachability (round-trip to job-adjacent roads)
    // Mark job-adjacent drivable cells
    const reachMask = this._reachMask; // bit 1 = reaches job, bit 2 = reached from job
    reachMask.fill(0);
    temp.fill(0); // reuse temp to mark job tiles -> dilate 2 cells

    for (let z = 0; z < N; z++) {
      const row = z * N;
      for (let x = 0; x < N; x++) {
        const x0 = x < 2 ? 0 : x - 2;
        const x1 = x + 2 >= N ? N - 1 : x + 2;
        let hasJob = 0;
        for (let k = x0; k <= x1; k++) {
          const t = type[row + k];
          if (
            this.level[row + k] > 0 &&
            (isShop(t) || isFactory(t) || t === 23 || t === 24 || t === 25 || t === 28 || t >= 38)
          ) {
            hasJob = 1;
            break;
          }
        }
        temp[row + x] = hasJob;
      }
    }

    let qHead = 0;
    let qTail = 0;
    for (let z = 0; z < N; z++) {
      const row = z * N;
      const z0 = z < 2 ? 0 : z - 2;
      const z1 = z + 2 >= N ? N - 1 : z + 2;
      for (let x = 0; x < N; x++) {
        const idx = row + x;
        if (!isRoadType(type[idx]) && over[idx] !== TILE.ELEVATED_FREEWAY) continue;
        let jobNear = 0;
        for (let k = z0; k <= z1; k++) {
          if (temp[k * N + x]) {
            jobNear = 1;
            break;
          }
        }
        if (jobNear) {
          reachMask[idx] = 3; // bit 1 & bit 2
          queue[qTail++] = idx;
        }
      }
    }

    // Backward BFS (find all drivable cells that can drive TO a job)
    const backTailStart = qTail;
    while (qHead < qTail) {
      const v = queue[qHead++];
      const vx = v % N;
      const vz = (v / N) | 0;
      const vt = type[v];
      const vRoad = isRoadType(vt);
      const vElev = over[v] === TILE.ELEVATED_FREEWAY;

      for (let d = 0; d < 4; d++) {
        // u -> v is in direction d, so u is at v - (DX[d], DZ[d]) = v + opposite
        const opp = (d + 2) & 3;
        const ux = vx + DX[opp];
        const uz = vz + DZ[opp];
        if (ux < 0 || ux >= N || uz < 0 || uz >= N) continue;
        const u = uz * N + ux;
        if ((reachMask[u] & 1) !== 0) continue;

        const ut = type[u];
        const uRoad = isRoadType(ut);
        const uElev = over[u] === TILE.ELEVATED_FREEWAY;
        if (!uRoad && !uElev) continue;

        let canEdge = false;
        if (uElev && vElev) canEdge = true;
        else if (uRoad && vRoad) {
          if ((ut !== TILE.ONE_WAY || dir[u] === d) && (vt !== TILE.ONE_WAY || dir[v] !== opp)) {
            canEdge = true;
          }
        } else if (uElev && (vt === TILE.FREEWAY || vt === TILE.MEGA_HIGHWAY)) {
          canEdge = freewayLink(this, u)?.target === v;
        } else if (vElev && (ut === TILE.FREEWAY || ut === TILE.MEGA_HIGHWAY)) {
          canEdge = freewayLink(this, v)?.target === u;
        }

        if (canEdge) {
          reachMask[u] |= 1;
          queue[qTail++] = u;
        }
      }
    }

    // Forward BFS from job-adjacent roads (find all drivable cells reachable FROM jobs)
    qHead = 0;
    qTail = backTailStart;
    while (qHead < qTail) {
      const u = queue[qHead++];
      const ux = u % N;
      const uz = (u / N) | 0;
      const ut = type[u];
      const uRoad = isRoadType(ut);
      const uElev = over[u] === TILE.ELEVATED_FREEWAY;

      for (let d = 0; d < 4; d++) {
        const vx = ux + DX[d];
        const vz = uz + DZ[d];
        if (vx < 0 || vx >= N || vz < 0 || vz >= N) continue;
        const v = vz * N + vx;
        if ((reachMask[v] & 2) !== 0) continue;

        const vt = type[v];
        const vRoad = isRoadType(vt);
        const vElev = over[v] === TILE.ELEVATED_FREEWAY;
        if (!vRoad && !vElev) continue;

        const opp = (d + 2) & 3;
        let canEdge = false;
        if (uElev && vElev) canEdge = true;
        else if (uRoad && vRoad) {
          if ((ut !== TILE.ONE_WAY || dir[u] === d) && (vt !== TILE.ONE_WAY || dir[v] !== opp)) {
            canEdge = true;
          }
        } else if (uElev && (vt === TILE.FREEWAY || vt === TILE.MEGA_HIGHWAY)) {
          canEdge = freewayLink(this, u)?.target === v;
        } else if (vElev && (ut === TILE.FREEWAY || ut === TILE.MEGA_HIGHWAY)) {
          canEdge = freewayLink(this, v)?.target === u;
        }

        if (canEdge) {
          reachMask[v] |= 2;
          queue[qTail++] = v;
        }
      }
    }

    // Mark road cells with round-trip job commute (both bits 1 & 2), then dilate 2 cells to residential
    const routableRoad = this._routableRoad;
    for (let i = 0; i < GRID_LEN; i++) {
      routableRoad[i] = (reachMask[i] & 3) === 3 ? 1 : 0;
    }
    for (let z = 0; z < N; z++) {
      const row = z * N;
      for (let x = 0; x < N; x++) {
        const x0 = x < 2 ? 0 : x - 2;
        const x1 = x + 2 >= N ? N - 1 : x + 2;
        let hit = 0;
        for (let k = x0; k <= x1; k++) {
          if (routableRoad[row + k]) {
            hit = 1;
            break;
          }
        }
        temp[row + x] = hit;
      }
    }
    const routableRes = this._routableRes;
    for (let z = 0; z < N; z++) {
      const row = z * N;
      const z0 = z < 2 ? 0 : z - 2;
      const z1 = z + 2 >= N ? N - 1 : z + 2;
      for (let x = 0; x < N; x++) {
        let hit = 0;
        for (let k = z0; k <= z1; k++) {
          if (temp[k * N + x]) {
            hit = 1;
            break;
          }
        }
        routableRes[row + x] = hit;
      }
    }

    // 5. Tally zone coverage counts (also topology-dependent only!)
    let resTiles = 0;
    let resWithAccess = 0;
    let resNearPark = 0;
    let resNearSchool = 0;
    let resNearTransit = 0;
    let resNearBus = 0;
    let resNearTrain = 0;
    let resNearSubway = 0;
    let resNearInd = 0;
    let resRoutable = 0;
    let comTiles = 0;
    let comNearTransit = 0;
    let indTiles = 0;

    for (let z = 0; z < N; z++) {
      const row = z * N;
      for (let x = 0; x < N; x++) {
        const idx = row + x;
        const t = type[idx];
        if (!this.level[idx]) continue;
        if (isHome(t)) {
          resTiles++;
          if (access[idx]) resWithAccess++;
          if (queryBox(satPark, x, z, 6) > 0) resNearPark++;
          if (queryBox(satSchool, x, z, 12) > 0) resNearSchool++;
          if (queryBox(satTransit, x, z, 10) > 0) resNearTransit++;
          const hasBus = queryBox(satBus, x, z, 5) > 0;
          const hasTrain = queryBox(satTrain, x, z, 9) > 0;
          const hasSub = queryBox(satSubway, x, z, 8) > 0;
          if (hasBus) resNearBus++;
          if (hasTrain) resNearTrain++;
          if (hasSub) resNearSubway++;
          if (queryBox(satInd, x, z, 4) > 0) resNearInd++;
          if (routableRes[idx] || hasTrain || hasSub) resRoutable++;
        }
        if (isShop(t)) {
          comTiles++;
          if (
            queryBox(satTransit, x, z, 10) > 0 ||
            queryBox(satBus, x, z, 5) > 0 ||
            queryBox(satTrain, x, z, 9) > 0 ||
            queryBox(satSubway, x, z, 8) > 0
          ) {
            comNearTransit++;
          }
        }
        if (isFactory(t)) {
          indTiles++;
        }
      }
    }

    this._activeStopList = activeStopList;
    this._compMeta = compMeta;
    if (this._compPop.length < compMeta.length) {
      this._compPop = new Float64Array(compMeta.length * 2);
      this._compJobs = new Float64Array(compMeta.length * 2);
    }

    // Compute pressurized underground water pipe network (BFS from towers & pumps)
    // and mark every tile within PIPE_RADIUS of a source or pressurized pipe.
    this.pipeWet.fill(0);
    this.watered.fill(0);
    if (waterTowers > 0 || waterPumps > 0) {
      const q = this._queue;
      let head = 0;
      let tail = 0;
      const markHydrated = (cx: number, cz: number): void => {
        const z0 = Math.max(0, cz - PIPE_RADIUS);
        const z1 = Math.min(N - 1, cz + PIPE_RADIUS);
        const x0 = Math.max(0, cx - PIPE_RADIUS);
        const x1 = Math.min(N - 1, cx + PIPE_RADIUS);
        for (let wz = z0; wz <= z1; wz++) {
          const r = wz * N;
          for (let wx = x0; wx <= x1; wx++) this.watered[r + wx] = 1;
        }
      };
      const tryPushPipe = (ni: number): void => {
        if (this.pipe[ni] && !this.pipeWet[ni]) {
          this.pipeWet[ni] = 1;
          q[tail++] = ni;
        }
      };
      for (let i = 0; i < GRID_LEN; i++) {
        const st = type[i];
        if (st !== TILE.WATER && st !== TILE.WATER_PUMP) continue;
        const sx = i % N;
        const sz = (i / N) | 0;
        markHydrated(sx, sz);
        tryPushPipe(i);
        if (sx > 0) tryPushPipe(i - 1);
        if (sx + 1 < N) tryPushPipe(i + 1);
        if (sz > 0) tryPushPipe(i - N);
        if (sz + 1 < N) tryPushPipe(i + N);
      }
      while (head < tail) {
        const cur = q[head++];
        const px = cur % N;
        const pz = (cur / N) | 0;
        markHydrated(px, pz);
        if (px > 0) tryPushPipe(cur - 1);
        if (px + 1 < N) tryPushPipe(cur + 1);
        if (pz > 0) tryPushPipe(cur - N);
        if (pz + 1 < N) tryPushPipe(cur + N);
      }
    }

    this._trafficGraph = createTrafficNetwork(this, ROAD_CAP);
    this._cachedCounts = {
      facilities,
      fastTrack,
      civicCount,
      extraPower,
      elevatedRails,
      roads,
      bridges,
      parks,
      turbines,
      coalPlants,
      nuclearPlants,
      overpasses,
      waterTowers,
      waterPumps,
      pipes,
      borderRoads,
      schools,
      transit,
      busStops,
      trainStations,
      subwayStations,
      activeStops,
      roadCapacity: Math.round(roadCapacity),
      rawBaseExpenses,
      badOneWay,
      oneWayCount,
      resTiles,
      resWithAccess,
      resNearPark,
      resNearSchool,
      resNearTransit,
      resNearBus,
      resNearTrain,
      resNearSubway,
      resNearInd,
      resRoutable,
      comTiles,
      comNearTransit,
      indTiles,
    };
  }

  _recompute(): void {
    this._computeTopology();

    const { type, level } = this;
    const c = this._cachedCounts;
    const satPop = this._satPop;
    const satJobs = this._satJobs;
    satPop.fill(0);
    satJobs.fill(0);

    let pop = 0;
    let cJobs = 0;
    let iJobs = 0;

    for (let z = 0; z < N; z++) {
      const row = z * N;
      const sRow = (z + 1) * SAT_STRIDE + 1;
      for (let x = 0; x < N; x++) {
        const idx = row + x;
        const t = type[idx];
        if (t === 0) continue;

        const lv = clamp(level[idx], 0, 5);
        if (isHome(t)) {
          const cap = housing[t][lv];
          pop += cap;
          satPop[sRow + x] = cap;
        }
        if (isShop(t) || isFactory(t)) {
          const jobs = employment[t][lv];
          if (isShop(t)) cJobs += jobs;
          else iJobs += jobs;
          satJobs[sRow + x] = jobs;
        } else if (t >= 38 && isAnchor(this.site[idx])) {
          const jobs = TOOLS[t].jobs ?? 0;
          cJobs += jobs;
          satJobs[sRow + x] = jobs;
        } else if (t >= 23 && t <= 28 && isAnchor(this.site[idx])) {
          const base = [600, 1450, c.facilities.seaports ? 430 : 260, 30, 65, 270][t - 23];
          const jobs = Math.round((base * siteSize(this.site[idx])) / sizesFor(t)[0]);
          if (t === 23 || t === 25) iJobs += jobs;
          else cJobs += jobs;
          satJobs[sRow + x] = jobs;
        }
      }
    }

    buildSatPrefix(satPop);
    buildSatPrefix(satJobs);

    const commuteSummary = evaluateCommuteService(
      this._commuteModel,
      this,
      this._trafficGraph.addresses,
      this._compMeta,
      this._routableRes,
    );
    const riders = commuteSummary.riders;

    const jobs = cJobs + iJobs;
    const power =
      c.extraPower +
      c.turbines * POWER_PER_TURBINE +
      c.coalPlants * POWER_PER_COAL +
      c.nuclearPlants * POWER_PER_NUCLEAR;
    const waterCap = c.waterTowers * WATER_PER_TOWER + c.waterPumps * WATER_PER_PUMP;

    if (pop > this.peak) {
      this.peak = pop;
    }

    const { traffic, peakTrips, hotspots, worst, railCommuters } = assignTraffic(
      this,
      this._trafficGraph,
    );
    const unroutableRatio =
      c.resTiles > 0 && jobs > 0 ? 1 - commuteSummary.effResRoutable / c.resTiles : 0;

    const regional = intercity(
      {
        pop,
        jobs,
        cJobs,
        iJobs,
        roads: c.roads,
        traffic,
        rail: this._activeStopList.filter((stop) => stop.kind === 18 || stop.kind === 20).length,
      },
      this.neighbors,
    );
    const tax = this._tax;
    const borderTrade =
      c.borderRoads > 0
        ? Math.min(8, c.borderRoads) * Math.round(35 + Math.min(400, (pop + jobs) * 0.012))
        : 0;
    const income =
      regional.revenue +
      borderTrade +
      Math.round(pop * (tax / 100) * 0.9 + jobs * (tax / 100) * 1.2);
    const conditions = assessCity(this, UPKEEP);
    const debtPayment = this.bondMonths ? bond.payment : 0;
    const expenses =
      Math.round(c.rawBaseExpenses + conditions.adjustment) + debtPayment + regional.upkeep;
    const net = income - expenses;

    // Happiness (0..100%)
    let happy = 66 + conditions.wellbeing;
    happy += (9 - tax) * 2.2;

    if (pop === 0) {
      happy += 10;
    } else {
      if (power >= pop) {
        happy += power >= pop * 1.15 ? 6 : 4;
      } else {
        happy -= 35 * (1 - power / pop);
      }

      if (waterCap >= pop) {
        happy += waterCap >= pop * 1.15 ? 6 : 4;
      } else {
        happy -= 35 * (1 - waterCap / pop);
      }

      const workers = pop * 0.58;
      if (jobs >= workers * 0.9) {
        happy += 4;
      } else {
        happy -= 18 * (1 - jobs / Math.max(1, workers * 0.9));
      }

      if (c.resTiles > 0) {
        const accessCov = c.resWithAccess / c.resTiles;
        const parkCov = c.resNearPark / c.resTiles;
        const schoolCov = c.resNearSchool / c.resTiles;
        const hubCov = c.resNearTransit / c.resTiles;
        const busCov = commuteSummary.effResBusSum / c.resTiles;
        const trainCov = commuteSummary.effResTrainSum / c.resTiles;
        const subCov = commuteSummary.effResSubSum / c.resTiles;
        const networkCov = Math.min(1, busCov * 0.65 + trainCov * 0.85 + subCov * 1.0);
        const smogCov = c.resNearInd / c.resTiles;

        happy -= (1 - accessCov) * 20;
        happy -= unroutableRatio * 12;
        happy += parkCov * 10;
        happy += schoolCov * 8;

        const crowding = clamp(pop / 150000, 0, 1) * 10;
        happy -= crowding;
        happy += Math.min(1, hubCov + networkCov * 0.7) * (6 + crowding);

        // Parks mitigate industrial smog
        happy -= Math.max(0, smogCov * 10 - parkCov * 4);
      }

      if (traffic <= 20) happy += 2;
      else if (traffic > 35) happy -= ((traffic - 35) / 65) * 16;
    }

    happy +=
      Math.min(5, c.civicCount) +
      Math.min(4, c.facilities.beaches) +
      Math.min(5, c.facilities.highSchools * 2 + c.facilities.universities * 3);
    happy = Math.round(clamp(happy, 0, 100));

    // RCI Demand (0..100)
    const workers = pop * 0.58;
    const jobBalance = (jobs - workers) / Math.max(200, pop * 0.25);
    const resTransitBonus =
      c.resTiles > 0
        ? Math.min(
            8,
            (commuteSummary.effResBusSum * 3 +
              commuteSummary.effResTrainSum * 5 +
              commuteSummary.effResSubSum * 6) /
              c.resTiles,
          )
        : 0;
    let demandR =
      55 +
      jobBalance * 35 +
      (happy - 68) * 0.45 +
      resTransitBonus +
      (9 - tax) * 2.4 -
      Math.max(0, traffic - 60) * 0.12;
    if (pop > 0 && (power < pop || waterCap < pop)) {
      demandR -= 35;
    }

    const targetC = pop * 0.38;
    const cBalance = (targetC - cJobs) / Math.max(150, targetC * 0.3);
    const comTransitBonus =
      c.comTiles > 0 ? (commuteSummary.effComTransitSum / c.comTiles) * 10 : 0;
    const demandC =
      52 +
      Math.min(15, c.facilities.airports * 5 + c.facilities.universities * 3) +
      cBalance * 35 +
      comTransitBonus +
      (9 - tax) * 2.0;

    const targetI = pop * 0.22 + cJobs * 0.12;
    const iBalance = (targetI - iJobs) / Math.max(150, targetI * 0.3);
    const indTransitBonus = c.indTiles > 0 ? (commuteSummary.effIndTransitSum / c.indTiles) * 5 : 0;
    const demandI = 52 + iBalance * 35 + indTransitBonus + (9 - tax) * 2.2;

    const demand: [number, number, number] = [
      Math.round(
        clamp(demandR + Math.min(12, (regional.outbound * 100) / Math.max(1, pop)), 0, 100),
      ),
      Math.round(
        clamp(demandC + Math.min(14, (regional.inbound * 100) / Math.max(1, jobs)), 0, 100),
      ),
      Math.round(
        clamp(demandI + Math.min(12, (regional.freight * 100) / Math.max(1, iJobs)), 0, 100),
      ),
    ];

    this.stats = {
      conditions,
      regional,
      debtPayment,
      pop,
      jobs,
      happy,
      net,
      income,
      expenses,
      demand,
      power,
      water: waterCap,
      cJobs,
      iJobs,
      roads: c.roads,
      bridges: c.bridges,
      parks: c.parks,
      turbines: c.turbines,
      ...c.facilities,
      fastTrack: c.fastTrack,
      civicCount: c.civicCount,
      elevatedRails: c.elevatedRails,
      coalPlants: c.coalPlants,
      nuclearPlants: c.nuclearPlants,
      overpasses: c.overpasses,
      waterTowers: c.waterTowers,
      waterPumps: c.waterPumps,
      pipes: c.pipes,
      borderRoads: c.borderRoads,
      schools: c.schools,
      transit: c.transit,
      traffic,
      peakTrips,
      hotspots,
      worst,
      riders,
      railCommuters,
      busStops: c.busStops,
      trainStations: c.trainStations,
      subwayStations: c.subwayStations,
      activeStops: c.activeStops,
      roadCapacity: c.roadCapacity,
    };
  }

  refresh(): void {
    const newHash = gridSignature(this, false);
    if (newHash !== this._gridHash) {
      this._gridHash = newHash;
      this.revision++;
    }
    this._recompute();
  }

  _quoteDetailed(
    tool: number,
    indices: TileIndices | null | undefined,
    size = sizesFor(tool)[0],
    bridgeStyle = 0,
  ): DetailedQuoteResult {
    if (!Number.isInteger(tool) || tool < 0 || tool >= TOOLS.length) {
      return { cost: 0, tiles: [], dirs: [], error: 'Unknown tool' };
    }
    if (!Number.isInteger(bridgeStyle) || bridgeStyle < 0 || bridgeStyle >= BRIDGE_STYLES.length) {
      return { cost: 0, tiles: [], dirs: [], error: 'Invalid bridge style' };
    }
    const spec = TOOLS[tool];
    const railTier = tool === TILE.HIGH_SPEED ? 1 : 0;
    const railBridgeCost = railTier === 1 ? 170 : RAIL_BRIDGE_COST;
    if (railTier > 0) tool = TILE.RAIL;
    if (this.peak < spec.unlock) {
      return {
        cost: 0,
        tiles: [],
        dirs: [],
        error: `Opens at ${spec.unlock.toLocaleString('en-US')} residents`,
      };
    }

    let input: ArrayLike<number> =
      indices == null
        ? []
        : Array.isArray(indices) || ArrayBuffer.isView(indices)
          ? (indices as ArrayLike<number>)
          : [indices as number];

    if (size !== 1 || sizesFor(tool)[0] > 1 || (tool >= 21 && tool <= 28))
      return siteQuote(this, spec, input[0], size);
    let hasSiteInput = false;
    if (tool === TILE.CLEAR) {
      for (let k = 0; k < input.length; k++) {
        if (this.site[input[k]]) {
          hasSiteInput = true;
          break;
        }
      }
    }
    if (hasSiteInput) {
      const all = new Set<number>();
      for (let k = 0; k < input.length; k++) {
        const i = input[k];
        if (Number.isInteger(i) && i >= 0 && i < GRID_LEN)
          for (const j of wholeSite(this, i)) all.add(j);
      }
      input = [...all];
    }
    // Precompute drag directions for one-way road from ordered input
    let dragDirs: Uint8Array | null = null;
    if (tool === TILE.ONE_WAY) {
      dragDirs = new Uint8Array(input.length);
      let lastDir = 0;
      for (let k = 0; k < input.length; k++) {
        const curIdx = input[k];
        if (!Number.isInteger(curIdx) || curIdx < 0 || curIdx >= GRID_LEN) {
          dragDirs[k] = lastDir;
          continue;
        }
        let nextIdx = -1;
        for (let m = k + 1; m < input.length; m++) {
          const cand = input[m];
          if (Number.isInteger(cand) && cand >= 0 && cand < GRID_LEN && cand !== curIdx) {
            nextIdx = cand;
            break;
          }
        }
        if (nextIdx !== -1) {
          const dx = (nextIdx % N) - (curIdx % N);
          const dz = ((nextIdx / N) | 0) - ((curIdx / N) | 0);
          lastDir = Math.abs(dx) >= Math.abs(dz) ? (dx >= 0 ? 0 : 2) : dz >= 0 ? 1 : 3;
        }
        dragDirs[k] = lastDir;
      }
    }

    const seen = new Set<number>();
    const tiles: number[] = [];
    const dirs: number[] = [];
    const spans = new Map<number, number>();
    const cleared = new Set<number>();
    const restyleSurface = new Set<number>();
    const restyleUpper = new Set<number>();
    let cost = 0;
    let sawWater = false;
    let sawRugged = false;
    let sawOccupied = false;
    let sawEmptyDemolish = false;
    let sawNeedRoad = false;
    let sawNeedWater = false;
    let sawNeedShore = false;

    for (let k = 0; k < input.length; k++) {
      const idx = input[k];
      if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN) continue;
      if (seen.has(idx)) continue;
      seen.add(idx);

      const x = idx % N;
      const z = (idx / N) | 0;
      const cur = this.type[idx];
      const isWater = this.terrain.water(x, z);
      const isRugged = this.terrain.rugged(x, z);
      const vacant = isZone(cur) && this.level[idx] === 0;

      if (tool === TILE.CLEAR) {
        if (
          this.viaduct[idx] !== 0 ||
          this.over[idx] !== 0 ||
          this.bus[idx] !== 0 ||
          this.under[idx] !== 0 ||
          cur !== TILE.CLEAR ||
          this.pipe[idx] !== 0
        ) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawEmptyDemolish = true;
        }
      } else if (tool === TILE.WATER_PIPE) {
        if (this.pipe[idx] === 0) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (tool === TILE.SUBWAY_TUNNEL) {
        if (this.under[idx] === 0) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (isRugged) {
        sawRugged = true;
      } else if (tool === TILE.ELEVATED_RAIL || tool === TILE.MAGLEV) {
        const isMaglev = tool === TILE.MAGLEV;
        const canUpgradeToMaglev = isMaglev && this.viaduct[idx] === TILE.ELEVATED_RAIL;
        if (
          (!this.viaduct[idx] || canUpgradeToMaglev) &&
          !this.over[idx] &&
          !this.crossing[idx] &&
          !this.site[idx] &&
          (!cur || isRoadType(cur) || cur === 17 || vacant)
        ) {
          tiles.push(idx);
          dirs.push(0);
          cost += isMaglev && isWater ? 260 : spec.cost;
        } else if (
          this.viaduct[idx] === tool &&
          isWater &&
          bridgeStyle > 0 &&
          this.upperBridgeStyle[idx] !== bridgeStyle
        ) {
          restyleUpper.add(idx);
          tiles.push(idx);
          dirs.push(0);
        } else sawOccupied = true;
      } else if (this.viaduct[idx] && tool === TILE.TRAIN_STATION) {
        if (isWater) sawWater = true;
        else if ((this.viaduct[idx] === 46 || this.viaduct[idx] === 62) && !this.railRamps[idx]) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else sawOccupied = true;
      } else if (
        this.viaduct[idx] &&
        !isRoadType(tool) &&
        !([TILE.RAIL, TILE.BUS_STOP, TILE.SUBWAY_STATION] as readonly number[]).includes(tool)
      ) {
        sawOccupied = true;
      } else if (tool === TILE.PORTAL) {
        if (isWater) sawWater = true;
        else if (
          (cur === 0 || cur === TILE.RAIL) &&
          !this.over[idx] &&
          (!this.under[idx] || this.under[idx] === TILE.SUBWAY_TUNNEL)
        ) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else sawOccupied = true;
      } else if (
        tool === TILE.RAIL &&
        (cur === TILE.RAIL || cur === TILE.TRAIN_STATION || this.crossing[idx])
      ) {
        // Extending slower tracks from an express/maglev line must not downgrade it.
        if (railTier > this.fast[idx]) {
          tiles.push(idx);
          dirs.push(0);
          cost += isWater ? railBridgeCost : spec.cost;
        } else if (
          cur !== TILE.TRAIN_STATION &&
          isWater &&
          bridgeStyle > 0 &&
          this.bridgeStyle[idx] !== bridgeStyle &&
          railTier === this.fast[idx]
        ) {
          restyleSurface.add(idx);
          tiles.push(idx);
          dirs.push(0);
        } else sawOccupied = true;
      } else if (tool === TILE.SUBWAY_STATION) {
        if (isWater) {
          sawWater = true;
        } else if (
          !this.portals[idx] &&
          (this.under[idx] === 0 || this.under[idx] === TILE.SUBWAY_TUNNEL)
        ) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (
        (tool === TILE.RAIL && isRoadType(cur)) ||
        (isRoadType(tool) && cur === TILE.RAIL)
      ) {
        const railDirection = crossingAxis(this, input, k, tool === TILE.RAIL);
        if (
          !railDirection ||
          this.over[idx] ||
          this.crossing[idx] ||
          this.bus[idx] ||
          this.viaduct[idx] ||
          this.under[idx] === 37
        ) {
          sawOccupied = true;
          continue;
        }
        spans.set(idx, railDirection);
        tiles.push(idx);
        dirs.push(dragDirs?.[k] ?? 0);
        cost +=
          OVERPASS_COST +
          (isWater ? (tool === TILE.RAIL ? railBridgeCost : bridgeCostForRoad(tool)) : spec.cost);
      } else if (
        (isRoadType(tool) || tool === TILE.ELEVATED_FREEWAY) &&
        cur !== 0 &&
        !vacant &&
        !isRoadType(cur) &&
        cur !== TILE.RAIL &&
        !(
          tool === TILE.ELEVATED_FREEWAY &&
          (this.over[idx] || (cur === TILE.PARK && !this.site[idx]))
        )
      ) {
        for (const tile of wholeSite(this, idx)) cleared.add(tile);
        tiles.push(idx);
        dirs.push(dragDirs?.[k] ?? 0);
        cost += spec.cost;
      } else if (tool === TILE.ELEVATED_FREEWAY) {
        if (this.over[idx] === TILE.ELEVATED_FREEWAY && !this.crossing[idx] && !this.site[idx]) {
          if (isWater && bridgeStyle > 0 && this.upperBridgeStyle[idx] !== bridgeStyle) {
            restyleUpper.add(idx);
            tiles.push(idx);
            dirs.push(0);
          } else {
            sawOccupied = true;
          }
        } else if (this.over[idx] !== 0 || this.crossing[idx] || this.site[idx]) {
          sawOccupied = true;
        } else if (
          cur === TILE.CLEAR ||
          vacant ||
          isRoadType(cur) ||
          cur === TILE.RAIL ||
          cur === TILE.PARK
        ) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (tool === TILE.BUS_STOP) {
        if (!isRoadType(cur)) {
          sawNeedRoad = true;
        } else if (this.bus[idx] !== 0 || this.crossing[idx]) {
          sawOccupied = true;
        } else {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        }
      } else if (isRoadType(tool)) {
        const d = tool === TILE.ONE_WAY ? dragDirs![k] : 0;
        const canReorientOneWay =
          tool === TILE.ONE_WAY && cur === TILE.ONE_WAY && input.length >= 2 && d !== this.dir[idx];
        if (
          cur === TILE.CLEAR ||
          vacant ||
          (isRoadType(cur) && cur !== tool) ||
          canReorientOneWay
        ) {
          tiles.push(idx);
          dirs.push(d);
          cost += isWater ? bridgeCostForRoad(tool) : spec.cost;
        } else if (
          cur === tool &&
          isWater &&
          bridgeStyle > 0 &&
          this.bridgeStyle[idx] !== bridgeStyle
        ) {
          restyleSurface.add(idx);
          tiles.push(idx);
          dirs.push(this.dir[idx]);
        } else {
          sawOccupied = true;
        }
      } else if (tool === TILE.TRAIN_STATION) {
        if (isWater) {
          sawWater = true;
        } else if (this.over[idx] !== 0 || this.portals[idx]) {
          sawOccupied = true;
        } else if (cur === TILE.CLEAR || cur === TILE.RAIL) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (isZone(tool)) {
        if (isWater && !(tool === TILE.RES && isShorelineWater(this.terrain, x, z)))
          sawWater = true;
        else if (this.over[idx] || (cur !== TILE.CLEAR && !canRezone(cur, tool)))
          sawOccupied = true;
        else {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        }
      } else if (tool === TILE.RAIL) {
        if (cur === TILE.CLEAR || vacant) {
          tiles.push(idx);
          dirs.push(0);
          cost += isWater ? railBridgeCost : spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (tool === TILE.PARK || tool === TILE.TREES) {
        if (isWater) {
          sawWater = true;
        } else if (cur === TILE.CLEAR) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      } else if (tool === TILE.WATER_PUMP) {
        if (isWater) {
          sawWater = true;
        } else if (shoreDirection(idx, 1, this.terrain.water) < 0) {
          sawNeedShore = true;
        } else if (this.over[idx] !== 0 || cur !== TILE.CLEAR) {
          sawOccupied = true;
        } else {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        }
      } else if (tool === TILE.PIER) {
        if (!isWater) {
          sawNeedWater = true;
        } else if (this.over[idx] !== 0 || this.viaduct[idx] !== 0 || cur !== TILE.CLEAR) {
          sawOccupied = true;
        } else {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        }
      } else {
        // RES, COM, IND, POWER, WATER, SCHOOL, TRANSIT cannot sit under elevated freeway
        if (isWater) {
          sawWater = true;
        } else if (this.over[idx] !== 0) {
          sawOccupied = true;
        } else if (cur === TILE.CLEAR) {
          tiles.push(idx);
          dirs.push(0);
          cost += spec.cost;
        } else {
          sawOccupied = true;
        }
      }
    }

    if (tiles.length === 0) {
      let error = 'You can’t build here';
      if (sawRugged && !sawOccupied && !sawWater) error = 'This land is too steep';
      else if (sawWater && !sawOccupied && !sawRugged) error = 'You can’t build this on water';
      else if (sawNeedRoad && !sawOccupied) error = 'Place bus stops on a road';
      else if (sawNeedWater && !sawOccupied) error = 'Build piers on water';
      else if (sawNeedShore && !sawOccupied) error = 'Build pumps beside water';
      else if (sawOccupied) error = 'Something is already here';
      else if (sawEmptyDemolish) error = 'Nothing to bulldoze here';
      return { cost: 0, tiles: [], dirs: [], error };
    }

    cost += cleared.size * TOOLS[0].cost;
    if (cost > this.money) {
      return {
        cost,
        tiles,
        dirs,
        cleared: [...cleared],
        error: `You need $${cost.toLocaleString('en-US')}`,
      };
    }

    return {
      cost,
      tiles,
      dirs,
      spans,
      cleared: [...cleared],
      restyleSurface,
      restyleUpper,
      error: '',
    };
  }

  quote(tool: number, indices?: TileIndices | null, size?: number, bridgeStyle = 0): QuoteResult {
    const {
      cost,
      tiles,
      error,
      cleared = [],
    } = this._quoteDetailed(tool, indices, size, bridgeStyle);
    return { cost, tiles, error, cleared };
  }

  _placeSurface(idx: number, tool: number): void {
    this.type[idx] = tool;
    this.level[idx] = isZone(tool) ? 0 : 1;
    this.buildMonths[idx] = 0;
    if (isZone(tool)) {
      // Stagger neighbors and guarantee a complete month before occupancy,
      // even for land zoned just before the clock rolls over.
      const x = idx % N,
        z = Math.floor(idx / N);
      this.buildMonths[idx] =
        2 + ((x + z + this.month) % 2) + Number(zoneDemand(tool, this.stats.demand) < 30);
    }
  }

  constructionBlocker(idx: number, population = this.stats.pop): string {
    if (!this.access[idx]) return 'Needs a road within two tiles';
    const type = this.type[idx];
    const residents = housing[type]?.[1] ?? 0;
    const need = Math.max(1, population + residents);
    if (this.stats.power < need) return 'Needs more power';
    if (this.stats.water < need) return 'Needs more water';
    if (this.stats.pipes > 0 && !this.watered[idx]) return 'Needs a water pipe nearby';
    if (this.stats.happy < 38) return 'People need to be happier';
    return '';
  }

  zoneStatus(idx: number): string {
    if (this.level[idx]) return `Level ${this.level[idx]} of 5`;
    const blocker = this.constructionBlocker(idx);
    if (blocker) return blocker;
    const months = this.buildMonths[idx];
    return months > 1 ? `Opens in ${months} months` : 'Opens next month';
  }

  build(
    tool: number,
    indices?: TileIndices | null,
    size = sizesFor(tool)[0],
    bridgeStyle = 0,
  ): BuildResult {
    const res = this._quoteDetailed(tool, indices, size, bridgeStyle);
    if (res.error) {
      return { cost: res.cost, tiles: res.tiles, error: res.error };
    }

    const railTier = tool === TILE.HIGH_SPEED ? 1 : 0;
    const bridgeTool = isBridgeTool(tool);
    if (railTier > 0) tool = TILE.RAIL;
    const cleared = new Set(res.cleared || []);
    const restyleSurface = res.restyleSurface || new Set<number>();
    const restyleUpper = res.restyleUpper || new Set<number>();
    const affected = cleared.size ? [...new Set([...res.tiles, ...cleared])] : res.tiles;
    const changes: TileSnapshot[] = new Array(affected.length);
    for (let i = 0; i < affected.length; i++) {
      const idx = affected[i];
      const isWater = this.terrain.water(idx % N, (idx / N) | 0);
      changes[i] = captureTile(this, idx);

      if (cleared.has(idx)) {
        this.type[idx] =
          this.level[idx] =
          this.site[idx] =
          this.fast[idx] =
          this.buildMonths[idx] =
          this.bridgeStyle[idx] =
            0;
        if (i >= res.tiles.length) continue;
      }
      if (restyleUpper.has(idx)) {
        this.upperBridgeStyle[idx] = bridgeStyle;
        continue;
      }
      if (restyleSurface.has(idx)) {
        this.bridgeStyle[idx] = bridgeStyle;
        continue;
      }
      if (tool === TILE.ELEVATED_RAIL || tool === TILE.MAGLEV) {
        if (isZone(this.type[idx]) && !this.level[idx]) {
          this.type[idx] = 0;
          this.buildMonths[idx] = 0;
        }
        this.viaduct[idx] = tool;
        if (isWater && bridgeStyle > 0) this.upperBridgeStyle[idx] = bridgeStyle;
        continue;
      }
      if (tool === TILE.TRAIN_STATION && this.viaduct[idx]) {
        this.viaduct[idx] = 18;
        continue;
      }
      if (tool === TILE.PORTAL) {
        this.type[idx] = TILE.RAIL;
        this.level[idx] = 1;
        this.under[idx] = TILE.PORTAL;
        continue;
      }
      if (tool === TILE.RAIL) {
        this.fast[idx] = Math.max(this.fast[idx], railTier);
        if (isWater && bridgeStyle > 0) this.bridgeStyle[idx] = bridgeStyle;
        if (
          this.type[idx] === TILE.RAIL ||
          this.type[idx] === TILE.TRAIN_STATION ||
          this.crossing[idx]
        )
          continue;
      }
      if (tool === TILE.CLEAR) {
        // Clear top layer first (over -> bus -> under -> surface)
        if (this.viaduct[idx]) {
          this.viaduct[idx] = 0;
          this.upperBridgeStyle[idx] = 0;
        } else if (this.site[idx]) {
          this.site[idx] = 0;
          this.level[idx] = 0;
          this.type[idx] = 0;
          this.bridgeStyle[idx] = 0;
        } else if (this.over[idx] !== 0) {
          this.over[idx] = 0;
          this.upperBridgeStyle[idx] = 0;
        } else if (this.bus[idx] !== 0) {
          this.bus[idx] = 0;
        } else if (this.crossing[idx]) {
          this.crossing[idx] = 0;
          this.type[idx] = TILE.RAIL;
          this.dir[idx] = 0;
        } else if (this.under[idx] !== 0) {
          this.under[idx] = 0;
        } else if (this.type[idx] !== 0) {
          this.type[idx] = 0;
          this.level[idx] = 0;
          this.buildMonths[idx] = 0;
          this.dir[idx] = 0;
          this.fast[idx] = 0;
          this.bridgeStyle[idx] = 0;
        } else {
          this.pipe[idx] = 0;
        }
      } else if (res.spans?.has(idx)) {
        this.crossing[idx] = res.spans.get(idx)!;
        if (tool !== TILE.RAIL) {
          this.type[idx] = tool;
          this.dir[idx] = res.dirs[i];
        }
        if (isWater && bridgeStyle > 0) this.bridgeStyle[idx] = bridgeStyle;
      } else if (tool === TILE.ELEVATED_FREEWAY) {
        if (isZone(this.type[idx]) && !this.level[idx]) {
          this.type[idx] = 0;
          this.buildMonths[idx] = 0;
        }
        this.over[idx] = TILE.ELEVATED_FREEWAY;
        if (isWater && bridgeStyle > 0) this.upperBridgeStyle[idx] = bridgeStyle;
      } else if (tool === TILE.BUS_STOP) {
        this.bus[idx] = TILE.BUS_STOP;
      } else if (tool === TILE.WATER_PIPE) {
        this.pipe[idx] = 1;
      } else if (tool === TILE.SUBWAY_TUNNEL || tool === TILE.SUBWAY_STATION) {
        this.under[idx] = tool;
      } else {
        this._placeSurface(idx, tool);
        this.site[idx] = siteCode(size, i);
        this.dir[idx] = tool === TILE.ONE_WAY ? res.dirs[i] : 0;
        if (bridgeTool && isWater && bridgeStyle > 0) this.bridgeStyle[idx] = bridgeStyle;
      }
    }

    this.money -= res.cost;
    this._undoStack.push({ cost: res.cost, changes });
    if (this._undoStack.length > MAX_UNDO) {
      this._undoStack.shift();
    }

    this._gridHash = gridSignature(this, false);
    this.revision++;
    this._recompute();
    return { cost: res.cost, tiles: res.tiles, error: '' };
  }

  // An expansion is one purchase, not a series of possibly partial builds.
  // Recheck every lot and the road connection after the preview, since the
  // city may have changed during planning or while another player was building.
  buildDistrict(plan: DistrictBuildPlan): BuildResult {
    const failed: BuildResult = {
      error: plan.recovery
        ? 'Conditions changed. Preview a new fix.'
        : 'This site changed. Preview a new district.',
      tiles: [],
      cost: 0,
    };
    if (
      plan.recovery &&
      (growthNeeds(this)?.issue !== plan.recovery ||
        plan.priorPower !== this.stats.power ||
        plan.priorWater !== this.stats.water)
    )
      return failed;
    const seen = new Set<number>();
    let cost = 0;
    if (plan.anchors.length && !plan.anchors.some((i) => isRoadType(this.type[i]))) return failed;
    for (const { tool, indices } of plan.actions) {
      if (!isZone(tool) && ![1, 5, 6, 7, 8, 9].includes(tool)) return failed;
      const defaultSize = sizesFor(tool)[0];
      const q =
        defaultSize > 1 ? this.quote(tool, [indices[0]], defaultSize) : this.quote(tool, indices);
      if (q.error || q.tiles.length !== indices.length) return failed;
      if (defaultSize > 1 && q.tiles.some((t, k) => indices[k] !== t)) return failed;
      cost += q.cost;
      for (const i of indices) {
        if (
          seen.has(i) ||
          this.type[i] ||
          this.under[i] ||
          this.over[i] ||
          this.bus[i] ||
          this.viaduct[i]
        )
          return failed;
        seen.add(i);
      }
    }
    if (!seen.size || cost !== plan.cost) return failed;
    if (this.money - cost < plan.reserve)
      return { ...failed, error: 'Not enough funds left after the city reserve.' };
    const tiles = [...seen];
    const changes = tiles.map((idx) => captureTile(this, idx));
    for (const { tool, indices } of plan.actions) {
      const defaultSize = sizesFor(tool)[0];
      for (let k = 0; k < indices.length; k++) {
        const i = indices[k];
        this._placeSurface(i, tool);
        if (defaultSize > 1) this.site[i] = siteCode(defaultSize, k);
      }
    }
    this.money -= cost;
    this._undoStack.push({ cost, changes });
    if (this._undoStack.length > MAX_UNDO) this._undoStack.shift();
    this.refresh();
    return { error: '', cost, tiles };
  }

  undo(): boolean {
    if (this._undoStack.length === 0) return false;
    const entry = this._undoStack.pop()!;
    const { changes } = entry;
    for (let i = 0; i < changes.length; i++) restoreTile(this, changes[i]);
    this.money += entry.cost;
    this._gridHash = gridSignature(this, false);
    this.revision++;
    this._recompute();
    return true;
  }

  tick(): void {
    const peakBefore = this.peak;
    this.month++;
    this.money += this.stats.net;
    if (this.bondMonths > 0) this.bondMonths--;

    const { type, level, access, stats } = this;

    const hasPower = stats.power >= stats.pop;
    const hasWater = stats.water >= stats.pop;
    const canGrowGlobal = hasPower && hasWater && stats.happy >= 38;
    const severeDecline = stats.happy < 28 || (!hasPower && !hasWater);

    const satPark = this._satPark;
    const satSchool = this._satSchool;
    const satTransit = this._satTransit;
    const satInd = this._satInd;
    const routableRes = this._routableRes;
    const commuteModel = this._commuteModel;
    const hasAnyJobs = stats.jobs > 0;
    const hasAnyPop = stats.pop > 0;

    let changed = false;
    let openingPop = stats.pop;

    for (let z = 0; z < N; z++) {
      const row = z * N;
      for (let x = 0; x < N; x++) {
        const idx = row + x;
        const t = type[idx];
        if (!isZone(t)) continue;
        const lv = level[idx];
        if (!lv) {
          if (this.constructionBlocker(idx, openingPop)) continue;
          if (this.buildMonths[idx] > 0) this.buildMonths[idx]--;
          if (!this.buildMonths[idx]) {
            level[idx] = 1;
            openingPop += housing[t]?.[1] ?? 0;
          }
          changed = true;
          continue;
        }

        const hasAccess = access[idx] === 1;
        if (!hasAccess || severeDecline) {
          if (lv > 1 && this._nextRand() < 0.04) {
            level[idx] = lv - 1;
            changed = true;
          }
          continue;
        }

        if (!canGrowGlobal || lv >= 5) continue;

        const demand = zoneDemand(t, stats.demand);
        if (demand < 25) continue;

        const hasPark = queryBox(satPark, x, z, 6) > 0 ? 1 : 0;
        const hasSchool = queryBox(satSchool, x, z, 12) > 0 ? 1 : 0;
        const hasHub = queryBox(satTransit, x, z, 10) > 0 ? 1 : 0;
        const slot = commuteModel ? commuteModel.lotSlot[idx] : -1;
        const effBus = slot >= 0 ? commuteModel.lotEffBus[slot] : 0;
        const effTrain = slot >= 0 ? commuteModel.lotEffTrain[slot] : 0;
        const effSub = slot >= 0 ? commuteModel.lotEffSub[slot] : 0;
        const effCom = slot >= 0 ? commuteModel.lotEffCom[slot] : 0;
        const hasRailFit = slot >= 0 && commuteModel.lotRailFit[slot] > 0;
        const nearInd = queryBox(satInd, x, z, 4) > 0 ? 1 : 0;
        const hasAnyTransit =
          (hasHub && hasAnyJobs) || effBus > 0 || effTrain > 0 || effSub > 0 || effCom > 0 ? 1 : 0;

        if (lv >= 4 && stats.happy < 65 && !hasPark && !hasSchool && !hasAnyTransit) {
          continue;
        }

        let rate = 0.06 * ((demand - 20) / 80);
        rate *= 0.65 + (stats.happy - 40) / 100;
        // A congested district need not stall an unrelated neighborhood.
        // Transit-served sites are less sensitive to local road delay.
        const congestion = this.localTraffic[idx];
        const transitShield = hasHub
          ? 0.75
          : Math.min(0.75, 0.45 * effBus + 0.65 * effTrain + 0.75 * effSub + 0.45 * effCom);
        rate *= 1 - clamp((congestion - 35) / 130, 0, 0.5) * (1 - transitShield);
        rate *=
          1 +
          0.3 * hasPark +
          0.35 * hasSchool +
          0.25 * (hasHub && (hasAnyJobs || hasAnyPop) ? 1 : 0) +
          0.2 * effBus +
          0.3 * effTrain +
          0.35 * effSub;

        if (isHome(t)) {
          if (nearInd && !hasPark) rate *= 0.65;
          if (hasAnyJobs && !routableRes[idx] && !hasRailFit) rate *= 0.4;
        } else if (isShop(t)) {
          rate *= 1 + 0.25 * (hasHub && hasAnyPop ? 1 : 0) + 0.35 * effCom;
        }

        // Desirable blocks improve faster. An industrial site has little
        // incentive to pay a premium for waterfront or park access.
        if (!isFactory(t) && this.civic) rate *= 0.66 + this.civic.bands.landValue[idx] * 0.0068;
        rate /= lv * 0.55 + 0.45;

        if (this._nextRand() < rate) {
          level[idx] = lv + 1;
          changed = true;
        }
      }
    }

    if (changed) {
      this._gridHash = gridSignature(this, false);
      this.revision++;
    }
    this._recompute();
    for (const m of milestonesPassed(peakBefore, this.peak)) this.money += m.grant;
    recordMonth(this);
  }

  save(): string {
    return encodeCity(this, this._rng);
  }

  static load(jsonString: unknown): City {
    const { city, rng } = decodeCity(City, jsonString);
    city._rng = rng;
    city._gridHash = gridSignature(city, false);
    city._recompute();
    return city;
  }
}
