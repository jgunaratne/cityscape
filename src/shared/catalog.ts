import { civicTools, specialTools } from './sites.ts';
import { isZone, zoneGroup, zoningTools } from './zoning.ts';
import { N } from './world.ts';

export interface ToolDef {
  readonly id: number;
  readonly name: string;
  readonly cost: number;
  readonly unlock: number;
  readonly description: string;
  readonly upkeep?: number;
  readonly jobs?: number;
}

export const TILE = Object.freeze({
  CLEAR: 0,
  ROAD: 1,
  RES: 2,
  COM: 3,
  IND: 4,
  PARK: 5,
  POWER: 6,
  WATER: 7,
  SCHOOL: 8,
  TRANSIT: 9,
  DENSE_RES: 10,
  DENSE_COM: 11,
  ONE_WAY: 12,
  AVENUE: 13,
  FREEWAY: 14,
  ELEVATED_FREEWAY: 15,
  BUS_STOP: 16,
  RAIL: 17,
  TRAIN_STATION: 18,
  SUBWAY_TUNNEL: 19,
  SUBWAY_STATION: 20,
  COAL: 21,
  NUCLEAR: 22,
  SEAPORT: 23,
  AIRPORT: 24,
  SHIPPING: 25,
  BEACH: 26,
  HIGH_SCHOOL: 27,
  UNIVERSITY: 28,
  MED_RES: 29,
  MED_COM: 30,
  MED_IND: 31,
  DENSE_IND: 32,
  MIXED: 33,
  MED_MIXED: 34,
  DENSE_MIXED: 35,
  HIGH_SPEED: 36,
  PORTAL: 37,
  ELEVATED_RAIL: 46,
  CITY_HALL: 38,
  HOSPITAL: 39,
  FIRE: 40,
  POLICE: 41,
  LIBRARY: 42,
  MUSEUM: 43,
  STADIUM: 44,
  ZOO: 45,
  MEGA_HIGHWAY: 47,
  PIER: 48,
  TREES: 49,
  WATER_PUMP: 50,
  WATER_PIPE: 51,
  OPERA_HOUSE: 52,
  SPACEPORT: 53,
  BOTANICAL_DOME: 54,
  CONVENTION_CENTER: 55,
  SOLAR: 56,
  OBSERVATORY: 57,
  TRIUMPHAL_ARCH: 58,
  OBELISK: 59,
  CLOCK_TOWER: 60,
  SKY_NEEDLE: 61,
  MAGLEV: 62,
} as const);

export type TileId = (typeof TILE)[keyof typeof TILE];

export const TOOLS: readonly ToolDef[] = Object.freeze([
  Object.freeze({
    id: 0,
    name: 'Demolish',
    cost: 5,
    unlock: 0,
    description: 'Clear top layer first (freeways, stops, tunnels, then surface)',
  }),
  Object.freeze({
    id: 1,
    name: 'Road',
    cost: 10,
    unlock: 0,
    description: 'Connects zones within 2 cells; auto-bridges over water ($25)',
  }),
  Object.freeze({
    id: 2,
    name: 'Residential',
    cost: 20,
    unlock: 0,
    description: 'Single-family home · 2–6 residents per lot',
  }),
  Object.freeze({
    id: 3,
    name: 'Commercial',
    cost: 25,
    unlock: 0,
    description: 'Shops and offices (14–100 jobs per lot)',
  }),
  Object.freeze({
    id: 4,
    name: 'Industrial',
    cost: 25,
    unlock: 0,
    description: 'Workshops and factories (22–140 jobs; slight nearby smog)',
  }),
  Object.freeze({
    id: 5,
    name: 'Park',
    cost: 30,
    unlock: 0,
    description: 'Green space boosting nearby happiness and growth',
  }),
  Object.freeze({
    id: 6,
    name: 'Wind Turbine',
    cost: 200,
    unlock: 0,
    description: 'Clean power capacity for 4,000 residents ($20/mo upkeep)',
  }),
  Object.freeze({
    id: 7,
    name: 'Water Tower',
    cost: 180,
    unlock: 0,
    description: 'Fresh water capacity for 7,000 residents ($20/mo upkeep)',
  }),
  Object.freeze({
    id: 8,
    name: 'School',
    cost: 450,
    unlock: 0,
    description: 'Boosts nearby happiness and zone upgrade speed ($80/mo upkeep)',
  }),
  Object.freeze({
    id: 9,
    name: 'Transit Hub',
    cost: 400,
    unlock: 16000,
    description: 'Eases crowding and boosts nearby commercial & housing ($70/mo upkeep)',
  }),
  Object.freeze({
    id: 10,
    name: 'Dense Residential',
    cost: 140,
    unlock: 0,
    description: 'High-rise housing (140–880/lot); upgrades existing Residential',
  }),
  Object.freeze({
    id: 11,
    name: 'Dense Commercial',
    cost: 160,
    unlock: 0,
    description: 'Downtown towers (110–720 jobs/lot); upgrades existing Commercial',
  }),
  Object.freeze({
    id: 12,
    name: 'One-way Road',
    cost: 12,
    unlock: 0,
    description: 'Directional street with higher flow; drag to set direction ($25 bridge)',
  }),
  Object.freeze({
    id: 13,
    name: 'Avenue',
    cost: 28,
    unlock: 0,
    description: 'High-capacity boulevard easing neighborhood traffic ($50 bridge)',
  }),
  Object.freeze({
    id: 14,
    name: 'Freeway',
    cost: 60,
    unlock: 0,
    description: 'Express highway moving heavy cross-city traffic ($100 bridge)',
  }),
  Object.freeze({
    id: 15,
    name: 'Elevated Freeway',
    cost: 90,
    unlock: 0,
    description: 'Elevated expressway crossing over roads, rails, and water',
  }),
  Object.freeze({
    id: 16,
    name: 'Bus Stop',
    cost: 40,
    unlock: 0,
    description: 'Roadside bus stop; connect 2+ stops on roads to carry riders',
  }),
  Object.freeze({
    id: 17,
    name: 'Rail Track',
    cost: 20,
    unlock: 0,
    description: 'Surface rail line connecting Train Stations; auto-bridges over water ($40)',
  }),
  Object.freeze({
    id: 18,
    name: 'Train Station',
    cost: 300,
    unlock: 0,
    description: 'Passenger rail hub; replaces track and needs 2+ connected stations',
  }),
  Object.freeze({
    id: 19,
    name: 'Subway Tunnel',
    cost: 70,
    unlock: 0,
    description: 'Underground metro passing beneath buildings, water, and hills',
  }),
  Object.freeze({
    id: 20,
    name: 'Subway Station',
    cost: 420,
    unlock: 0,
    description: 'Underground metro stop; replaces tunnel and needs 2+ connected stations',
  }),
  Object.freeze({
    id: 21,
    name: 'Coal plant',
    cost: 750,
    unlock: 0,
    description: 'Powers 24,000 residents · $120/month. Causes smog near homes.',
  }),
  Object.freeze({
    id: 22,
    name: 'Nuclear plant',
    cost: 3500,
    unlock: 0,
    description: 'Powers 100,000 residents · $350/month. No local smog.',
  }),
  ...specialTools,
  ...zoningTools,
  Object.freeze({
    id: 36,
    name: 'High-speed rail',
    cost: 85,
    unlock: 0,
    description: 'Express trains · $170 on water. Draw over existing track to upgrade.',
  }),
  Object.freeze({
    id: 37,
    name: 'Rail portal',
    cost: 240,
    unlock: 0,
    description: 'Link a surface line to a subway tunnel on the same dry tile.',
  }),
  ...civicTools,
  Object.freeze({
    id: 46,
    name: 'Elevated rail',
    cost: 95,
    unlock: 0,
    description: 'Cross roads or water. End on clear land in line with surface tracks for a ramp.',
  }),
  Object.freeze({
    id: 47,
    name: 'Mega highway',
    cost: 85,
    unlock: 0,
    description: '8-lane express highway moving massive cross-city traffic ($150 bridge)',
  }),
  Object.freeze({
    id: 48,
    name: 'Pier',
    cost: 45,
    unlock: 0,
    description: 'Timber boardwalk pier over water · Drag out from shore for waterfront charm.',
  }),
  Object.freeze({
    id: 49,
    name: 'Trees',
    cost: 15,
    unlock: 0,
    description: 'Plant a natural grove of trees on open land · Drag to forest an area.',
  }),
  Object.freeze({
    id: 50,
    name: 'Water pump',
    cost: 480,
    unlock: 0,
    description: 'Shoreline pumping station · Supplies 28,000 residents · $28/mo. Build next to water.',
  }),
  Object.freeze({
    id: 51,
    name: 'Water pipe',
    cost: 5,
    unlock: 0,
    description: 'Underground water main · Connect to towers or pumps to hydrate zones within 6 tiles.',
  }),
  Object.freeze({
    id: 52,
    name: 'Opera house',
    cost: 1900,
    jobs: 140,
    unlock: 0,
    description: 'Sculpted sail-roof performing arts hall · Boosts culture, parks & jobs. $140/mo',
  }),
  Object.freeze({
    id: 53,
    name: 'Spaceport',
    cost: 4200,
    jobs: 380,
    unlock: 0,
    description: 'Orbital launch complex & mission control · High-tech jobs & education. $260/mo',
  }),
  Object.freeze({
    id: 54,
    name: 'Botanical dome',
    cost: 1350,
    jobs: 75,
    unlock: 0,
    description: 'Triple glass conservatory & gardens · Lush green-space happiness boost. $95/mo',
  }),
  Object.freeze({
    id: 55,
    name: 'Convention center',
    cost: 2400,
    jobs: 310,
    unlock: 0,
    description: 'Vaulted glass exhibition hall · Attracts visitors and commercial jobs. $185/mo',
  }),
  Object.freeze({
    id: 56,
    name: 'Solar plant',
    cost: 1600,
    unlock: 0,
    description: 'Powers 18,000 residents · $65/month. Clean solar energy, zero smog.',
  }),
  Object.freeze({
    id: 57,
    name: 'Observatory',
    cost: 1100,
    jobs: 55,
    unlock: 0,
    description: 'Domed astronomical observatory · Great on hills, boosts education. $75/mo',
  }),
  Object.freeze({
    id: 58,
    name: 'Triumphal arch',
    cost: 1250,
    jobs: 20,
    unlock: 0,
    description: 'Grand carved limestone civic monument · Lifts nearby land value & pride. $45/mo',
  }),
  Object.freeze({
    id: 59,
    name: 'Grand obelisk',
    cost: 1050,
    jobs: 15,
    unlock: 0,
    description: 'Soaring marble obelisk with gilded tip & reflecting pools. $35/mo',
  }),
  Object.freeze({
    id: 60,
    name: 'Clock tower',
    cost: 850,
    jobs: 12,
    unlock: 0,
    description: 'Historic bell tower with four glowing clock faces & copper spire. $30/mo',
  }),
  Object.freeze({
    id: 61,
    name: 'Sky needle',
    cost: 2800,
    jobs: 165,
    unlock: 0,
    description: 'Iconic soaring observation tower with panoramic saucer deck. $150/mo',
  }),
  Object.freeze({
    id: 62,
    name: 'Maglev rail',
    cost: 160,
    unlock: 0,
    description: 'Ultra-fast magnetic levitation guideway · Upgrades rail/HSR ($260 bridge).',
  }),
]);

export const POWER_PER_TURBINE = 4000;
export const POWER_PER_SOLAR = 18000;
export const WATER_PER_TOWER = 7000;
export const WATER_PER_PUMP = 28000;
export const PIPE_RADIUS = 6;
export const POWER_PER_COAL = 24000;
export const POWER_PER_NUCLEAR = 100000;
export const MAX_UNDO = 50;
export const MAX_SAVE_CHARS = 5_000_000;
export const GRID_LEN = N * N;
export const SAT_STRIDE = N + 1;

export const UPKEEP = new Float64Array([
  0, // 0 CLEAR
  0.25, // 1 ROAD
  0, // 2 RES
  0, // 3 COM
  0, // 4 IND
  3, // 5 PARK
  20, // 6 POWER
  20, // 7 WATER
  80, // 8 SCHOOL
  70, // 9 TRANSIT
  0, // 10 DENSE_RES
  0, // 11 DENSE_COM
  0.25, // 12 ONE_WAY
  0.6, // 13 AVENUE
  1.5, // 14 FREEWAY
  2.0, // 15 ELEVATED_FREEWAY
  4, // 16 BUS_STOP
  0.5, // 17 RAIL
  35, // 18 TRAIN_STATION
  1.5, // 19 SUBWAY_TUNNEL
  45, // 20 SUBWAY_STATION
  120, // 21 COAL
  350, // 22 NUCLEAR
  95,
  180,
  40,
  10,
  90,
  230, // Port, airport, cargo, beach and schools
  0,
  0,
  0,
  0,
  0,
  0,
  0, // Medium, high and mixed-use zoning
  0,
  8,
  ...civicTools.map((t) => t.upkeep),
  2.5,
  3.0, // 47 MEGA_HIGHWAY
  1.5, // 48 PIER
  0.2, // 49 TREES
  28, // 50 WATER_PUMP
  0.1, // 51 WATER_PIPE
  140, // 52 OPERA_HOUSE
  260, // 53 SPACEPORT
  95, // 54 BOTANICAL_DOME
  185, // 55 CONVENTION_CENTER
  65, // 56 SOLAR
  75, // 57 OBSERVATORY
  45, // 58 TRIUMPHAL_ARCH
  35, // 59 OBELISK
  30, // 60 CLOCK_TOWER
  150, // 61 SKY_NEEDLE
  0, // 62 MAGLEV (charged via city.fast[idx] === 2)
]);

export const ROAD_CAP = new Float64Array(TOOLS.length);
ROAD_CAP[TILE.ROAD] = 50;
ROAD_CAP[TILE.ONE_WAY] = 80;
ROAD_CAP[TILE.AVENUE] = 160;
ROAD_CAP[TILE.FREEWAY] = 320;
ROAD_CAP[TILE.ELEVATED_FREEWAY] = 380;
ROAD_CAP[TILE.MEGA_HIGHWAY] = 640;

export const VALID_SURFACE_TYPES = new Set([
  0,
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  12,
  13,
  14,
  17,
  18,
  21,
  22,
  23,
  24,
  25,
  26,
  27,
  28,
  29,
  30,
  31,
  32,
  33,
  34,
  35,
  ...civicTools.map((t) => t.id),
  47,
  48,
  49,
  50,
  52,
  53,
  54,
  55,
  56,
  57,
  58,
  59,
  60,
  61,
]);

export function isRoadType(t: number): boolean {
  return (
    t === TILE.ROAD ||
    t === TILE.ONE_WAY ||
    t === TILE.AVENUE ||
    t === TILE.FREEWAY ||
    t === TILE.MEGA_HIGHWAY
  );
}

export function canRezone(old: number, next: number): boolean {
  return old !== next && isZone(old) && isZone(next);
}
export function bridgeCostForRoad(tool: number): number {
  if (tool === TILE.MEGA_HIGHWAY) return 150;
  if (tool === TILE.FREEWAY) return 100;
  if (tool === TILE.AVENUE) return 50;
  return 25;
}

export const RAIL_BRIDGE_COST = 40;
export const OVERPASS_COST = 60;
