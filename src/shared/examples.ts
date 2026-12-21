import { City, N, TILE, WATER_PER_TOWER, isZone, isRoadType } from './sim.ts';
import { geographies } from './geography.ts';
import type { GeographyId, GeographySpec } from './geography.ts';
import { hash } from './world.ts';
import type { Terrain } from './world.ts';
import { siteTiles, shoreDirection } from './sites.ts';

export const EXAMPLE_IDS = Object.freeze(['nyc', 'sf', 'sea', 'la'] as const);
export type ExampleId = (typeof EXAMPLE_IDS)[number];

interface ExampleCore {
  x: number;
  z: number;
  r: number;
  tier: 'high' | 'med';
  cbd: number;
  mix: number;
}

interface ExampleIndustrial {
  x: number;
  z: number;
  rx: number;
  rz: number;
  dense: boolean;
}

interface ElevatedFreewaySpec {
  axis: 'x' | 'z';
  fixed: number;
  start: number;
  end: number;
}

interface ElevatedRailSpec {
  axis: 'x' | 'z';
  fixed: number;
  start: number;
  end: number;
  stations: readonly number[];
}

interface ExampleProfile {
  targetMoney: number;
  cleanAir: boolean;
  downtownZoom?: number;
  cores: readonly ExampleCore[];
  industrial: readonly ExampleIndustrial[];
  freeways: readonly [number, number, number, number][];
  elevatedFreeway: ElevatedFreewaySpec;
  avenues: readonly [number, number, number, number][];
  oneWayBoxes: readonly [number, number, number, number][];
  expressRails: readonly [number, number, number, number][];
  elevatedRails: readonly ElevatedRailSpec[];
  subways: readonly [number, number, number, number][];
  densityScale: { highR: number; medR: number };
  targets: {
    seaport: readonly [number, number, number?];
    shipping: readonly [number, number, number?];
    beach: readonly [number, number, number?];
    airport: readonly [number, number, number?];
    nuclear: readonly (readonly [number, number, number?])[];
    cityHall: readonly [number, number, number?];
    university: readonly [number, number, number?];
    museum: readonly [number, number, number?];
    stadium: readonly [number, number, number?];
    zoo: readonly [number, number, number?];
    hospitals: readonly (readonly [number, number, number?])[];
    highSchools: readonly (readonly [number, number, number?])[];
    libraries: readonly (readonly [number, number, number?])[];
    civicSafety: readonly (readonly [number, number])[];
    transitHubs: readonly (readonly [number, number])[];
  };
}

interface PlannedSite {
  tool: number;
  anchor: number;
  size: number;
}

const GRID_LEN = N * N;
const idx = (x: number, z: number): number => z * N + x;
const inBounds = (x: number, z: number): boolean => x >= 0 && x < N && z >= 0 && z < N;

const ROAD_RANK = new Uint8Array(20);
ROAD_RANK[TILE.ROAD] = 1;
ROAD_RANK[TILE.ONE_WAY] = 2;
ROAD_RANK[TILE.AVENUE] = 3;
ROAD_RANK[TILE.FREEWAY] = 4;

const PROFILES: Record<GeographyId, ExampleProfile> = {
  nyc: {
    targetMoney: 48000,
    cleanAir: true,
    downtownZoom: 1,
    cores: [
      { x: 80, z: 96, r: 10, tier: 'high', cbd: 0.42, mix: 0.34 }, // Midtown
      { x: 78, z: 106, r: 8, tier: 'high', cbd: 0.46, mix: 0.32 }, // Lower Manhattan
      { x: 80, z: 78, r: 7, tier: 'high', cbd: 0.25, mix: 0.4 }, // Upper Midtown
      { x: 106, z: 98, r: 9, tier: 'med', cbd: 0.22, mix: 0.38 }, // Downtown Brooklyn
      { x: 108, z: 72, r: 8, tier: 'med', cbd: 0.2, mix: 0.38 }, // Long Island City
      { x: 52, z: 86, r: 8, tier: 'med', cbd: 0.22, mix: 0.36 }, // Jersey City
    ],
    industrial: [
      { x: 103, z: 112, rx: 8, rz: 8, dense: true }, // Red Hook / Brooklyn Navy Yard
      { x: 40, z: 98, rx: 10, rz: 10, dense: true }, // Port Newark / NJ waterfront
      { x: 118, z: 54, rx: 8, rz: 6, dense: false }, // Newtown Creek / Queens
    ],
    freeways: [
      [52, 34, 86, 34], // George Washington Bridge / Cross Bronx
      [52, 132, 104, 132], // Verrazzano-Narrows Expressway
      [34, 52, 34, 112], // NJ Turnpike
      [112, 48, 112, 128], // BQE
    ],
    elevatedFreeway: { axis: 'x', fixed: 132, start: 56, end: 64 },
    avenues: [
      [74, 34, 74, 108],
      [86, 24, 86, 108],
      [50, 86, 88, 86],
      [50, 104, 88, 104],
      [80, 74, 112, 74],
      [80, 96, 112, 96],
      [78, 106, 112, 106],
      [82, 10, 82, 34],
      [72, 38, 72, 108],
      [80, 74, 80, 108],
      [88, 38, 88, 108],
      [102, 68, 142, 68],
      [102, 98, 142, 98],
    ],
    oneWayBoxes: [[72, 74, 88, 108]],
    expressRails: [
      // Long Island / Jersey commuter rail trunk (high-speed rail outside dense grid)
      [26, 75, 56, 75],
      [114, 75, 142, 75],
    ],
    elevatedRails: [{ axis: 'z', fixed: 123, start: 54, end: 88, stations: [58, 72, 86] }],
    subways: [
      [32, 92, 80, 92],
      [80, 20, 80, 108],
      [80, 80, 128, 80],
      [80, 102, 124, 102],
      [74, 42, 74, 106],
      [86, 40, 86, 106],
      [108, 52, 108, 124],
    ],
    densityScale: { highR: 13, medR: 28 },
    targets: {
      seaport: [100, 112, 4],
      shipping: [106, 112, 3],
      beach: [120, 130, 3],
      airport: [134, 106, 8],
      nuclear: [
        [26, 60, 4],
        [136, 56, 4],
        [136, 74, 4],
      ],
      cityHall: [79, 102],
      university: [73, 44],
      museum: [84, 62],
      stadium: [96, 18],
      zoo: [118, 28],
      hospitals: [
        [77, 84],
        [78, 100],
        [108, 96],
        [124, 62],
        [124, 114],
        [44, 84],
        [36, 62],
        [104, 10],
      ],
      highSchools: [
        [73, 62],
        [78, 88],
        [82, 102],
        [108, 98],
        [124, 106],
        [124, 72],
        [42, 70],
        [42, 98],
        [98, 10],
      ],
      libraries: [
        [79, 90],
        [114, 82],
        [46, 94],
      ],
      civicSafety: [
        [75, 92],
        [82, 80],
        [78, 102],
        [75, 42],
        [108, 92],
        [112, 106],
        [126, 74],
        [126, 114],
        [126, 56],
        [46, 78],
        [46, 104],
        [32, 62],
        [32, 98],
        [102, 10],
      ],
      transitHubs: [
        [79, 94],
        [79, 80],
        [107, 97],
      ],
    },
  },
  sf: {
    targetMoney: 38000,
    cleanAir: true,
    cores: [
      { x: 76, z: 70, r: 10, tier: 'high', cbd: 0.44, mix: 0.34 }, // Downtown SF / FiDi
      { x: 72, z: 82, r: 8, tier: 'med', cbd: 0.28, mix: 0.4 }, // SoMa / Civic Center
      { x: 132, z: 72, r: 8, tier: 'med', cbd: 0.3, mix: 0.38 }, // Downtown Oakland
      { x: 130, z: 54, r: 6, tier: 'med', cbd: 0.22, mix: 0.38 }, // Berkeley
    ],
    industrial: [
      { x: 124, z: 82, rx: 6, rz: 8, dense: false }, // Port of Oakland
      { x: 78, z: 102, rx: 6, rz: 6, dense: true }, // Dogpatch / Hunters Point
      { x: 128, z: 118, rx: 6, rz: 8, dense: false }, // San Leandro / East Bay industrial
    ],
    freeways: [
      [47, 36, 47, 66], // Golden Gate Bridge + US-101
      [80, 69, 126, 69], // Bay Bridge
      [84, 116, 126, 116], // San Mateo Bridge
      [128, 44, 128, 138], // I-880 East Bay
      [76, 84, 76, 114], // US-101 South SF
    ],
    elevatedFreeway: { axis: 'z', fixed: 128, start: 54, end: 64 },
    avenues: [
      [47, 66, 78, 66], // Geary / Presidio corridor
      [76, 60, 76, 84], // Market / Van Ness
      [46, 64, 46, 112], // 19th Ave / Sunset Blvd
      [65, 72, 81, 72], // Market St axis
      [125, 70, 142, 70], // Oakland Broadway / 14th
      [125, 50, 142, 50], // University Ave
    ],
    oneWayBoxes: [[65, 60, 81, 82]],
    expressRails: [
      [79, 86, 79, 144], // Caltrain Peninsula line
      [133, 86, 133, 136], // East Bay Amtrak / Capitol Corridor
    ],
    elevatedRails: [{ axis: 'z', fixed: 136, start: 48, end: 82, stations: [52, 66, 80] }],
    subways: [
      [76, 68, 128, 68], // BART Transbay Tube
      [76, 62, 76, 108], // BART SF spine
      [48, 70, 76, 70], // Muni Metro West
      [130, 44, 130, 134], // BART East Bay
    ],
    densityScale: { highR: 13, medR: 25 },
    targets: {
      seaport: [122, 82, 4],
      shipping: [125, 86, 3],
      beach: [39, 86, 3],
      airport: [134, 108, 8],
      nuclear: [
        [136, 122, 4],
        [60, 18, 4],
      ],
      cityHall: [71, 75],
      university: [137, 46],
      museum: [49, 73],
      stadium: [79, 86],
      zoo: [42, 108],
      hospitals: [
        [69, 69],
        [69, 96],
        [136, 76],
        [136, 114],
        [43, 88],
        [60, 26],
      ],
      highSchools: [
        [69, 92],
        [135, 56],
        [135, 104],
        [43, 68],
        [58, 22],
      ],
      libraries: [
        [73, 73],
        [134, 72],
        [58, 26],
      ],
      civicSafety: [
        [68, 65],
        [78, 78],
        [68, 98],
        [134, 65],
        [134, 86],
        [134, 112],
        [43, 70],
        [43, 98],
        [58, 22],
      ],
      transitHubs: [
        [75, 70],
        [131, 70],
      ],
    },
  },
  sea: {
    targetMoney: 36000,
    cleanAir: true,
    cores: [
      { x: 76, z: 80, r: 10, tier: 'high', cbd: 0.42, mix: 0.36 }, // Downtown Seattle
      { x: 80, z: 68, r: 7, tier: 'med', cbd: 0.25, mix: 0.4 }, // South Lake Union
      { x: 141, z: 84, r: 7, tier: 'med', cbd: 0.28, mix: 0.38 }, // Downtown Bellevue
      { x: 84, z: 42, r: 6, tier: 'med', cbd: 0.2, mix: 0.4 }, // U-District / Northgate
    ],
    industrial: [
      { x: 75, z: 108, rx: 6, rz: 12, dense: true }, // SODO / Duwamish industrial
      { x: 54, z: 102, rx: 5, rz: 5, dense: false }, // West Seattle terminal
      { x: 144, z: 112, rx: 5, rz: 6, dense: false }, // Eastside industrial
    ],
    freeways: [
      [78, 70, 78, 130], // I-5 South / Downtown
      [90, 94, 144, 94], // I-90 Floating Bridge
      [92, 62, 144, 62], // SR-520 Bridge
      [48, 104, 84, 104], // West Seattle Bridge
    ],
    elevatedFreeway: { axis: 'z', fixed: 78, start: 74, end: 86 },
    avenues: [
      [76, 44, 76, 72], // Aurora Ave / SR-99
      [88, 46, 88, 70], // Eastlake / University Bridge
      [73, 78, 89, 78], // Downtown Pike/Pine
      [73, 86, 89, 86], // Downtown Yesler
      [137, 62, 148, 62],
      [137, 94, 148, 94],
      [141, 46, 141, 120], // Bellevue Way
    ],
    oneWayBoxes: [[73, 69, 89, 91]],
    expressRails: [
      [75, 97, 75, 130], // Sounder South line
    ],
    elevatedRails: [{ axis: 'z', fixed: 82, start: 30, end: 50, stations: [32, 40, 48] }],
    subways: [
      [78, 28, 78, 136], // Link Light Rail Spine
      [80, 92, 144, 92], // Link Eastside (I-90)
      [52, 106, 80, 106], // Link West Seattle
    ],
    densityScale: { highR: 12, medR: 24 },
    targets: {
      seaport: [69, 97, 4],
      shipping: [73, 106, 3],
      beach: [46, 98, 2],
      airport: [74, 124, 8],
      nuclear: [
        [96, 30, 4],
        [142, 114, 4],
      ],
      cityHall: [81, 82],
      university: [92, 44],
      museum: [73, 72],
      stadium: [79, 96],
      zoo: [74, 38],
      hospitals: [
        [84, 76],
        [140, 82],
        [72, 34],
        [94, 34],
        [52, 104],
        [142, 106],
      ],
      highSchools: [
        [84, 42],
        [52, 102],
        [142, 68],
        [142, 102],
        [76, 106],
      ],
      libraries: [
        [77, 81],
        [140, 88],
        [88, 32],
      ],
      civicSafety: [
        [75, 76],
        [84, 86],
        [72, 44],
        [96, 40],
        [52, 106],
        [142, 54],
        [142, 84],
        [142, 108],
        [76, 114],
        [18, 55],
      ],
      transitHubs: [
        [77, 81],
        [141, 88],
      ],
    },
  },
  la: {
    targetMoney: 44000,
    cleanAir: true,
    cores: [
      { x: 82, z: 66, r: 9, tier: 'high', cbd: 0.44, mix: 0.34 }, // Downtown LA
      { x: 70, z: 48, r: 7, tier: 'med', cbd: 0.28, mix: 0.38 }, // Hollywood / Koreatown
      { x: 48, z: 62, r: 7, tier: 'high', cbd: 0.34, mix: 0.36 }, // Century City / Westwood
      { x: 98, z: 96, r: 7, tier: 'med', cbd: 0.22, mix: 0.38 }, // Downey / Gateway
    ],
    industrial: [
      { x: 72, z: 124, rx: 10, rz: 8, dense: true }, // San Pedro / Long Beach Port
      { x: 94, z: 72, rx: 8, rz: 10, dense: true }, // Vernon / Commerce
      { x: 56, z: 96, rx: 8, rz: 7, dense: false }, // El Segundo / Aerospace
    ],
    freeways: [
      [34, 62, 124, 62], // I-10 Santa Monica Freeway
      [38, 96, 124, 96], // I-105 Century Freeway
      [76, 10, 76, 126], // US-101 / I-110 Harbor Freeway
      [56, 133, 92, 133], // Vincent Thomas / Terminal Island
      [48, 52, 48, 114], // I-405 San Diego Freeway
      [104, 46, 104, 118], // I-710 / I-605
    ],
    elevatedFreeway: { axis: 'x', fixed: 62, start: 66, end: 82 },
    avenues: [
      [72, 50, 108, 50], // Wilshire / Sunset
      [72, 74, 108, 74], // Olympic / Venice
      [38, 58, 72, 58], // Santa Monica Blvd
      [38, 74, 72, 74], // Venice Blvd
      [60, 52, 60, 114], // La Brea / Crenshaw
      [116, 46, 116, 118], // Rosemead / Azusa
      [24, 9, 76, 9], // Valley Foothill connector
    ],
    oneWayBoxes: [[72, 58, 84, 78]],
    expressRails: [
      [94, 60, 136, 60], // Metrolink San Bernardino line
      [54, 108, 126, 108], // South LA freight/commuter rail
    ],
    elevatedRails: [{ axis: 'x', fixed: 88, start: 46, end: 84, stations: [48, 66, 82] }],
    subways: [
      [32, 64, 122, 64], // Metro E / D Line
      [74, 10, 74, 126], // Metro A / B Line
      [44, 94, 118, 94], // Metro C Line
    ],
    densityScale: { highR: 11, medR: 28 },
    targets: {
      seaport: [72, 130, 4],
      shipping: [88, 124, 3],
      beach: [26, 62, 3],
      airport: [48, 98, 8],
      nuclear: [
        [128, 106, 4],
        [128, 52, 4],
        [34, 10, 4],
      ],
      cityHall: [81, 64],
      university: [50, 56],
      museum: [69, 68],
      stadium: [79, 54],
      zoo: [70, 40],
      hospitals: [
        [80, 70],
        [52, 64],
        [54, 92],
        [108, 66],
        [108, 100],
        [124, 84],
        [98, 124],
      ],
      highSchools: [
        [62, 62],
        [98, 56],
        [64, 100],
        [114, 88],
        [126, 62],
        [102, 124],
      ],
      libraries: [
        [77, 68],
        [56, 70],
        [102, 78],
      ],
      civicSafety: [
        [75, 62],
        [81, 73],
        [54, 58],
        [56, 88],
        [56, 108],
        [100, 62],
        [100, 92],
        [120, 62],
        [120, 102],
        [126, 82],
        [102, 124],
        [44, 12],
      ],
      transitHubs: [
        [79, 65],
        [52, 65],
        [102, 65],
      ],
    },
  },
};

function isDryFlat(terrain: Terrain, x: number, z: number): boolean {
  return inBounds(x, z) && !terrain.water(x, z) && terrain.terrainName(x, z) === 'Plain';
}

function setRoadTile(city: City, x: number, z: number, tool: number, dir = 0): void {
  const i = idx(x, z);
  const cur = city.type[i];
  if (cur && ROAD_RANK[cur] > ROAD_RANK[tool]) return;
  city.type[i] = tool;
  city.level[i] = 1;
  city.dir[i] = tool === TILE.ONE_WAY ? dir : 0;
}

function traceLinePoints(x1: number, z1: number, x2: number, z2: number): [number, number][] {
  const pts: [number, number][] = [];
  const dx = Math.sign(x2 - x1);
  const dz = Math.sign(z2 - z1);
  let x = x1;
  let z = z1;
  while (true) {
    pts.push([x, z]);
    if (x === x2 && z === z2) break;
    if (x !== x2) x += dx;
    else z += dz;
  }
  return pts;
}

// Lay a straight or L-shaped road while bridging ONLY contiguous water spans
// that have dry-flat road landings on both ends, never spilling onto rugged terrain.
function layRoadSegment(
  city: City,
  x1: number,
  z1: number,
  x2: number,
  z2: number,
  tool: number,
): void {
  const { terrain } = city;
  const pts = traceLinePoints(x1, z1, x2, z2);
  let k = 0;
  while (k < pts.length) {
    const [x, z] = pts[k];
    if (!inBounds(x, z) || terrain.terrainName(x, z) !== 'Plain') {
      if (!inBounds(x, z) || !terrain.water(x, z)) {
        k++;
        continue;
      }
    }
    if (!terrain.water(x, z)) {
      setRoadTile(city, x, z, tool);
      k++;
      continue;
    }
    // Contiguous water span: only place a bridge if straight along one axis
    // and bounded on both ends by dry-flat tiles in this segment.
    let end = k;
    while (end + 1 < pts.length && terrain.water(pts[end + 1][0], pts[end + 1][1])) {
      end++;
    }
    if (k > 0 && end + 1 < pts.length) {
      const [bx, bz] = pts[k - 1];
      const [ax, az] = pts[end + 1];
      const straight = bx === ax || bz === az;
      if (straight && isDryFlat(terrain, bx, bz) && isDryFlat(terrain, ax, az)) {
        for (let m = k; m <= end; m++) {
          setRoadTile(city, pts[m][0], pts[m][1], tool);
        }
      }
    }
    k = end + 1;
  }
}

function insideRect(
  x: number,
  z: number,
  rect: readonly [number, number, number, number],
): boolean {
  return x >= rect[0] && x <= rect[2] && z >= rect[1] && z <= rect[3];
}

function layGrids(city: City, geo: GeographySpec): void {
  const { terrain } = city;
  const parkRect = geo.park;
  for (const [x0, z0, x1, z1, stepX, stepZ] of geo.grids) {
    for (let z = z0; z <= z1; z++) {
      const isRowStreet = (z - z0) % stepZ === 0;
      for (let x = x0; x <= x1; x++) {
        const isColStreet = (x - x0) % stepX === 0;
        if (!isRowStreet && !isColStreet) continue;
        if (!isDryFlat(terrain, x, z)) continue;
        // Preserve contiguous central park interior
        if (parkRect && x > parkRect[0] && x < parkRect[2] && z > parkRect[1] && z < parkRect[3]) {
          continue;
        }
        setRoadTile(city, x, z, TILE.ROAD);
      }
    }
  }
}

function applyOneWayCouplets(city: City, boxes: readonly [number, number, number, number][]): void {
  const { type, terrain } = city;
  for (const [x0, z0, x1, z1] of boxes) {
    let rowParity = 0;
    for (let z = z0 + 1; z < z1; z++) {
      // Find contiguous horizontal ROAD runs strictly inside [x0..x1]
      let hasRow = false;
      let x = x0 + 1;
      while (x < x1) {
        const i = idx(x, z);
        if (type[i] !== TILE.ROAD || terrain.water(x, z)) {
          x++;
          continue;
        }
        // Only convert pure horizontal mid-block segments without N-S intersections
        const hasNS = (j: number): boolean =>
          (z > 0 && isRoadType(type[j - N])) || (z < N - 1 && isRoadType(type[j + N]));
        if (hasNS(i)) {
          x++;
          continue;
        }
        let end = x;
        while (
          end + 1 < x1 &&
          type[idx(end + 1, z)] === TILE.ROAD &&
          !terrain.water(end + 1, z) &&
          !hasNS(idx(end + 1, z))
        ) {
          end++;
        }
        // Must be bounded by connected two-way roads on both ends
        const leftType = type[idx(x - 1, z)];
        const rightType = type[idx(end + 1, z)];
        if (
          end >= x &&
          (leftType === TILE.ROAD || leftType === TILE.AVENUE) &&
          (rightType === TILE.ROAD || rightType === TILE.AVENUE)
        ) {
          const dir = rowParity % 2 === 0 ? 0 : 2;
          for (let tx = x; tx <= end; tx++) {
            const ti = idx(tx, z);
            type[ti] = TILE.ONE_WAY;
            city.dir[ti] = dir;
          }
          hasRow = true;
        }
        x = end + 1;
      }
      if (hasRow) rowParity++;
    }
  }
}

function pruneAbruptWaterRoads(city: City): void {
  const { type, terrain } = city;
  for (let pass = 0; pass < 3; pass++) {
    let changed = false;
    for (let z = 0; z < N; z++) {
      for (let x = 0; x < N; x++) {
        const i = idx(x, z);
        if (!isRoadType(type[i]) || !terrain.water(x, z)) continue;
        const ew = x > 0 && x < N - 1 && isRoadType(type[i - 1]) && isRoadType(type[i + 1]);
        const ns = z > 0 && z < N - 1 && isRoadType(type[i - N]) && isRoadType(type[i + N]);
        if (!ew && !ns) {
          type[i] = 0;
          city.level[i] = 0;
          city.dir[i] = 0;
          changed = true;
        }
      }
    }
    if (!changed) break;
  }
}

function placeElevatedFreeway(city: City, spec: ElevatedFreewaySpec | null | undefined): void {
  if (!spec) return;
  const { terrain, type, over } = city;
  const { axis, fixed, start, end } = spec;
  // Ensure clean ground freeway approaches at both ends (start-2, start-1, end+1, end+2)
  const at = (p: number): [number, number] => (axis === 'x' ? [p, fixed] : [fixed, p]);
  const approachCoords = [start - 2, start - 1, end + 1, end + 2];
  for (const p of approachCoords) {
    const [x, z] = at(p);
    if (!isDryFlat(terrain, x, z)) return;
  }
  for (let p = start; p <= end; p++) {
    const [x, z] = at(p);
    if (!terrain.water(x, z) && terrain.terrainName(x, z) !== 'Plain') return;
  }
  // Clear perpendicular street connections on ramp endpoints & targets so freewayLink attaches
  for (const p of [start - 1, start, start + 1, end - 1, end, end + 1]) {
    const [x, z] = at(p);
    const i = idx(x, z);
    if (!isDryFlat(terrain, x, z)) return;
    if (p === start - 1 || p === end + 1) {
      type[i] = TILE.FREEWAY;
      city.level[i] = 1;
      city.dir[i] = 0;
    } else {
      type[i] = 0;
      city.level[i] = 0;
      city.dir[i] = 0;
    }
    // Remove perpendicular road tiles touching ramp tip and target
    for (const side of [-1, 1]) {
      const sx = axis === 'x' ? x : x + side;
      const sz = axis === 'x' ? z + side : z;
      if (inBounds(sx, sz) && isRoadType(type[idx(sx, sz)])) {
        type[idx(sx, sz)] = 0;
        city.level[idx(sx, sz)] = 0;
        city.dir[idx(sx, sz)] = 0;
      }
    }
  }
  for (const p of [start - 2, end + 2]) {
    const [x, z] = at(p);
    setRoadTile(city, x, z, TILE.FREEWAY);
  }
  for (let p = start; p <= end; p++) {
    const [x, z] = at(p);
    const i = idx(x, z);
    over[i] = TILE.ELEVATED_FREEWAY;
    if (isZone(type[i])) {
      type[i] = 0;
      city.level[i] = 0;
    }
  }
}

function laySubwayLine(
  city: City,
  x1: number,
  z1: number,
  x2: number,
  z2: number,
  stationStep = 14,
): void {
  const { under, terrain } = city;
  const pts = traceLinePoints(x1, z1, x2, z2);
  let lastStation = -stationStep;
  const candidates: [number, number][] = [];
  for (let k = 0; k < pts.length; k++) {
    const [x, z] = pts[k];
    if (!inBounds(x, z)) continue;
    const i = idx(x, z);
    if (under[i] === 0) under[i] = TILE.SUBWAY_TUNNEL;
    if (isDryFlat(terrain, x, z) && !city.portals[i]) {
      candidates.push([k, i]);
    }
  }
  for (let idxC = 0; idxC < candidates.length; idxC++) {
    const [k, i] = candidates[idxC];
    const isEndpoint = idxC === 0 || idxC === candidates.length - 1;
    if (isEndpoint || k - lastStation >= stationStep) {
      under[i] = TILE.SUBWAY_STATION;
      lastStation = k;
    }
  }
}

function canPlaceCrossing(city: City, x: number, z: number, railAxis: number): boolean {
  const { type, crossing, bus, over, viaduct, terrain } = city;
  const i = idx(x, z);
  if (!isDryFlat(terrain, x, z)) return false;
  if (!isRoadType(type[i]) || crossing[i] || bus[i] || over[i] || viaduct[i]) return false;
  if (railAxis === 1) {
    // E-W rail across N-S road
    if (x <= 1 || x >= N - 2 || z <= 1 || z >= N - 2) return false;
    if (isRoadType(type[i - 1]) || isRoadType(type[i + 1])) return false;
    if (!isRoadType(type[i - N]) || !isRoadType(type[i + N])) return false;
    if (crossing[i - N] || crossing[i + N] || bus[i - N] || bus[i + N]) return false;
    if (isRoadType(type[i - N - 1]) || isRoadType(type[i - N + 1])) return false;
    if (isRoadType(type[i + N - 1]) || isRoadType(type[i + N + 1])) return false;
    if (crossing[i - 1] || crossing[i + 1]) return false;
    return true;
  }
  // N-S rail across E-W road
  if (x <= 1 || x >= N - 2 || z <= 1 || z >= N - 2) return false;
  if (isRoadType(type[i - N]) || isRoadType(type[i + N])) return false;
  if (!isRoadType(type[i - 1]) || !isRoadType(type[i + 1])) return false;
  if (crossing[i - 1] || crossing[i + 1] || bus[i - 1] || bus[i + 1]) return false;
  if (isRoadType(type[i - 1 - N]) || isRoadType(type[i - 1 + N])) return false;
  if (isRoadType(type[i + 1 - N]) || isRoadType(type[i + 1 + N])) return false;
  if (crossing[i - N] || crossing[i + N]) return false;
  return true;
}

function layExpressRail(city: City, x1: number, z1: number, x2: number, z2: number): void {
  const { type, fast, crossing, over, viaduct, terrain } = city;
  const pts = traceLinePoints(x1, z1, x2, z2);
  const placed: [number, number, boolean][] = [];
  const axis = z1 === z2 ? 1 : 2;
  let k = 0;
  while (k < pts.length) {
    const [x, z] = pts[k];
    if (!inBounds(x, z) || terrain.terrainName(x, z) !== 'Plain') {
      if (!inBounds(x, z) || !terrain.water(x, z)) {
        k++;
        continue;
      }
    }
    const i = idx(x, z);
    if (terrain.water(x, z)) {
      let end = k;
      while (end + 1 < pts.length && terrain.water(pts[end + 1][0], pts[end + 1][1])) end++;
      if (k > 0 && end + 1 < pts.length) {
        const [bx, bz] = pts[k - 1];
        const [ax, az] = pts[end + 1];
        if (isDryFlat(terrain, bx, bz) && isDryFlat(terrain, ax, az)) {
          for (let m = k; m <= end; m++) {
            const mi = idx(pts[m][0], pts[m][1]);
            if (type[mi] === 0) {
              type[mi] = TILE.RAIL;
              levelOne(city, mi);
              fast[mi] = 1;
              placed.push([m, mi, false]);
            }
          }
        }
      }
      k = end + 1;
      continue;
    }
    if (type[i] === 0 && !over[i] && !viaduct[i]) {
      type[i] = TILE.RAIL;
      levelOne(city, i);
      fast[i] = 1;
      placed.push([k, i, true]);
    } else if (isRoadType(type[i]) && canPlaceCrossing(city, x, z, axis)) {
      crossing[i] = axis;
      fast[i] = 1;
      placed.push([k, i, false]);
    }
    k++;
  }
  const stationIdx = placed.filter(([, , dryClear]) => dryClear);
  if (stationIdx.length >= 2) {
    const first = stationIdx[0][1];
    const last = stationIdx[stationIdx.length - 1][1];
    type[first] = TILE.TRAIN_STATION;
    type[last] = TILE.TRAIN_STATION;
    if (stationIdx.length >= 10) {
      const mid = stationIdx[Math.floor(stationIdx.length / 2)][1];
      type[mid] = TILE.TRAIN_STATION;
    }
  }
}

function layElevatedRail(city: City, spec: ElevatedRailSpec | null | undefined): void {
  if (!spec) return;
  const { terrain, type, over, crossing, viaduct } = city;
  const { axis, fixed, start, end, stations } = spec;
  const stationSet = new Set(stations);
  for (let p = start; p <= end; p++) {
    const x = axis === 'x' ? p : fixed;
    const z = axis === 'x' ? fixed : p;
    if (!inBounds(x, z) || (!terrain.water(x, z) && terrain.terrainName(x, z) !== 'Plain'))
      continue;
    const i = idx(x, z);
    if (over[i] || crossing[i]) continue;
    if (type[i] && !isRoadType(type[i]) && type[i] !== TILE.RAIL) continue;
    if (stationSet.has(p) && isDryFlat(terrain, x, z)) {
      viaduct[i] = TILE.TRAIN_STATION;
    } else {
      viaduct[i] = TILE.ELEVATED_RAIL;
    }
  }
}

function levelOne(city: City, i: number): void {
  city.level[i] = 1;
}

function placeBusStops(city: City): void {
  const { type, bus, crossing, terrain } = city;
  for (let z = 6; z < N - 6; z += 10) {
    for (let x = 6; x < N - 6; x += 10) {
      let placed = false;
      for (let dz = -2; dz <= 2 && !placed; dz++) {
        for (let dx = -2; dx <= 2 && !placed; dx++) {
          const tx = x + dx;
          const tz = z + dz;
          if (!isDryFlat(terrain, tx, tz)) continue;
          const i = idx(tx, tz);
          if ((type[i] === TILE.ROAD || type[i] === TILE.AVENUE) && !crossing[i] && !bus[i]) {
            bus[i] = TILE.BUS_STOP;
            placed = true;
          }
        }
      }
    }
  }
}

function placePark(city: City, geo: GeographySpec, reserved: Uint8Array): void {
  const { terrain, type, level, over } = city;
  if (!geo.park) return;
  const [x0, z0, x1, z1] = geo.park;
  for (let z = z0; z <= z1; z++) {
    for (let x = x0; x <= x1; x++) {
      if (!isDryFlat(terrain, x, z)) continue;
      const i = idx(x, z);
      if (type[i] === 0 && over[i] === 0 && !city.viaduct[i] && !reserved[i]) {
        type[i] = TILE.PARK;
        level[i] = 1;
      }
    }
  }
}

interface FootprintOptions {
  needShore?: boolean;
  allowWater?: boolean;
  parkRect?: readonly [number, number, number, number] | null;
  maxR?: number;
}

function footprintFits(
  city: City,
  reserved: Uint8Array,
  x: number,
  z: number,
  size: number,
  { needShore = false, allowWater = false, parkRect = null }: FootprintOptions = {},
): boolean {
  const { terrain, type, over, viaduct, under } = city;
  if (x < 1 || z < 1 || x + size > N - 1 || z + size > N - 1) return false;
  let nearRoad = false;
  for (let dz = 0; dz < size; dz++) {
    for (let dx = 0; dx < size; dx++) {
      const tx = x + dx;
      const tz = z + dz;
      if (allowWater ? terrain.rugged(tx, tz) : !isDryFlat(terrain, tx, tz)) return false;
      if (parkRect && insideRect(tx, tz, parkRect)) return false;
      const ti = idx(tx, tz);
      if (type[ti] || over[ti] || viaduct[ti] || under[ti] === 20 || reserved[ti]) return false;
    }
  }
  for (let dz = -2; dz <= size + 1 && !nearRoad; dz++) {
    for (let dx = -2; dx <= size + 1 && !nearRoad; dx++) {
      const tx = x + dx;
      const tz = z + dz;
      if (!inBounds(tx, tz)) continue;
      if (isRoadType(type[idx(tx, tz)])) nearRoad = true;
    }
  }
  if (!nearRoad) return false;
  if (needShore && shoreDirection(idx(x, z), size, terrain.water) < 0) return false;
  return true;
}

function findAndReserveSite(
  city: City,
  reserved: Uint8Array,
  tool: number,
  targetX: number,
  targetZ: number,
  size: number,
  options: FootprintOptions = {},
): PlannedSite | null {
  const maxR = options.maxR ?? 18;
  let best: [number, number] | null = null;
  let bestDist = Infinity;
  for (let dz = -maxR; dz <= maxR; dz++) {
    for (let dx = -maxR; dx <= maxR; dx++) {
      const d = dx * dx + dz * dz;
      if (d >= bestDist) continue;
      const x = targetX + dx;
      const z = targetZ + dz;
      if (footprintFits(city, reserved, x, z, size, options)) {
        best = [x, z];
        bestDist = d;
      }
    }
  }
  if (!best) return null;
  const anchor = idx(best[0], best[1]);
  for (const ti of siteTiles(anchor, size)) reserved[ti] = 1;
  return { tool, anchor, size };
}

function planInstitutions(
  city: City,
  geo: GeographySpec,
  profile: ExampleProfile,
  reserved: Uint8Array,
): PlannedSite[] {
  const planned: PlannedSite[] = [];
  const t = profile.targets;
  const parkRect = geo.park;
  const add = (
    tool: number,
    [x, z, sizeOverride]: readonly [number, number, number?],
    sizeDefault: number,
    opts: FootprintOptions = {},
  ): PlannedSite | null => {
    const size = sizeOverride ?? sizeDefault;
    const hit = findAndReserveSite(city, reserved, tool, x, z, size, opts);
    if (hit) planned.push(hit);
    return hit;
  };

  add(TILE.SEAPORT, t.seaport, 4, { needShore: true, allowWater: true, parkRect, maxR: 28 });
  add(TILE.SHIPPING, t.shipping, 3, { parkRect, maxR: 16 });
  add(TILE.BEACH, t.beach, 3, { needShore: true, parkRect, maxR: 24 });
  add(TILE.AIRPORT, t.airport, 8, { parkRect, maxR: 34 });
  for (const nuc of t.nuclear) add(TILE.NUCLEAR, nuc, 4, { parkRect, maxR: 26 });

  add(TILE.CITY_HALL, t.cityHall, 2, { parkRect });
  add(TILE.UNIVERSITY, t.university, 3, { parkRect });
  add(TILE.MUSEUM, t.museum, 3, {});
  add(TILE.STADIUM, t.stadium, 4, { parkRect });
  add(TILE.ZOO, t.zoo, 5, { maxR: 28 });

  for (const pt of t.hospitals) add(TILE.HOSPITAL, pt, 2, { parkRect });
  for (const pt of t.highSchools) add(TILE.HIGH_SCHOOL, pt, 2, { parkRect });
  for (const pt of t.libraries) add(TILE.LIBRARY, pt, 2, { parkRect });

  for (let k = 0; k < t.civicSafety.length; k++) {
    const [x, z] = t.civicSafety[k];
    add(TILE.FIRE, [x, z], 2, { parkRect });
    add(TILE.POLICE, [x + 2, z], 2, { parkRect });
    if (k % 2 === 0) add(TILE.SCHOOL, [x, z + 2], 2, { parkRect });
  }

  for (const pt of t.transitHubs) add(TILE.TRANSIT, pt, 2, { parkRect });

  return planned;
}

function hasRoadWithin2(type: Uint8Array, x: number, z: number): boolean {
  const x0 = Math.max(0, x - 2);
  const x1 = Math.min(N - 1, x + 2);
  const z0 = Math.max(0, z - 2);
  const z1 = Math.min(N - 1, z + 2);
  for (let tz = z0; tz <= z1; tz++) {
    const row = tz * N;
    for (let tx = x0; tx <= x1; tx++) {
      if (isRoadType(type[row + tx])) return true;
    }
  }
  return false;
}

function inGridBounds(
  x: number,
  z: number,
  grids: readonly [number, number, number, number, number, number][],
): boolean {
  for (const [x0, z0, x1, z1] of grids) {
    if (x >= x0 - 1 && x <= x1 + 1 && z >= z0 - 1 && z <= z1 + 1) return true;
  }
  return false;
}

function pickZoneAndLevel(
  x: number,
  z: number,
  profile: ExampleProfile,
  geo: GeographySpec,
): [number, number] {
  const r = hash(x, z, 913);
  const r2 = hash(x, z, 409);

  // Check waterfront / freight industrial districts first
  for (const ind of profile.industrial) {
    const d = Math.hypot((x - ind.x) / ind.rx, (z - ind.z) / ind.rz);
    if (d <= 1) {
      if (r < 0.1) return [TILE.PARK, 1];
      if (ind.dense && d < 0.55) return [TILE.DENSE_IND, 3 + Math.floor(r2 * 3)];
      if (d < 0.85) return [TILE.MED_IND, 2 + Math.floor(r2 * 3)];
      return [TILE.IND, 2 + Math.floor(r2 * 3)];
    }
  }

  // Distance to urban cores determines high -> medium -> detached low gradient
  let bestScore = 0;
  let bestCore: ExampleCore | null = null;
  for (const core of profile.cores) {
    const dist = Math.hypot(x - core.x, z - core.z);
    const radius = core.tier === 'high' ? profile.densityScale.highR : profile.densityScale.medR;
    const score = Math.max(0, 1 - dist / Math.max(core.r, radius));
    if (score > bestScore) {
      bestScore = score;
      bestCore = core;
    }
  }

  const distCenter = Math.hypot(x - geo.center[0], z - geo.center[1]);

  if (bestCore && bestCore.tier === 'high' && bestScore > 0.32) {
    const lv = bestScore > 0.72 ? 4 + Math.floor(r2 * 2) : 3 + Math.floor(r2 * 3);
    if (r < bestCore.cbd * bestScore) return [TILE.DENSE_COM, Math.min(5, lv)];
    if (r < (bestCore.cbd + bestCore.mix) * bestScore + 0.15)
      return [TILE.DENSE_MIXED, Math.min(5, lv)];
    if (r < 0.94) return [TILE.DENSE_RES, Math.min(5, lv)];
    return [TILE.PARK, 1];
  }

  if (bestScore > 0.1 || distCenter < profile.densityScale.medR) {
    const lv = 2 + Math.floor(r2 * 3);
    if (r < 0.08) return [TILE.PARK, 1];
    if (r < 0.24) return [TILE.MED_COM, lv];
    if (r < 0.5) return [TILE.MED_MIXED, lv];
    return [TILE.MED_RES, Math.min(5, lv + (bestScore > 0.2 ? 1 : 0))];
  }

  // Outer edges: detached single-family homes with neighborhood shops and pocket parks
  if (r < 0.07) return [TILE.PARK, 1];
  if (r < 0.16) return [TILE.COM, 2 + Math.floor(r2 * 3)];
  if (r < 0.28) return [TILE.MIXED, 2 + Math.floor(r2 * 3)];
  if (r < 0.33 && distCenter > profile.densityScale.medR + 6)
    return [TILE.IND, 2 + Math.floor(r2 * 2)];
  return [TILE.RES, 2 + Math.floor(r2 * 4)];
}

function seedZones(
  city: City,
  geo: GeographySpec,
  profile: ExampleProfile,
  reserved: Uint8Array,
): void {
  const { terrain, type, level, over, viaduct } = city;
  for (let z = 2; z < N - 2; z++) {
    for (let x = 2; x < N - 2; x++) {
      if (!isDryFlat(terrain, x, z)) continue;
      const i = idx(x, z);
      if (type[i] || over[i] || viaduct[i] || reserved[i]) continue;
      if (geo.park && insideRect(x, z, geo.park)) continue;
      if (!inGridBounds(x, z, geo.grids) && !hasRoadWithin2(type, x, z)) continue;
      if (!hasRoadWithin2(type, x, z)) continue;

      const r = hash(x, z, 77);
      // Leave slight breathing room on outer suburbs while keeping downtown dense
      const distCenter = Math.hypot(x - geo.center[0], z - geo.center[1]);
      if (distCenter > profile.densityScale.medR + 10 && r < 0.16) continue;
      if (r < 0.04) continue;

      const [zoneType, zoneLv] = pickZoneAndLevel(x, z, profile, geo);
      type[i] = zoneType;
      level[i] = zoneLv;
    }
  }
}

function pruneInactiveBusStops(city: City): void {
  const activeBus = new Set<number>();
  for (const stop of city.activeStops) {
    if (stop.kind === TILE.BUS_STOP) activeBus.add(stop.idx);
  }
  for (let i = 0; i < GRID_LEN; i++) {
    if (city.bus[i] === TILE.BUS_STOP && !activeBus.has(i)) {
      city.bus[i] = 0;
    }
  }
}

function placeWaterTowers(city: City, reserved: Uint8Array): void {
  const { terrain, type, level, over, viaduct, under } = city;
  const needed = Math.ceil((city.stats.pop * 1.25) / WATER_PER_TOWER) + 2;
  let placed = 0;

  // Prefer placing utility water towers along industrial / outer road-adjacent flat lots
  const candidates: [number, number][] = [];
  for (let z = 4; z < N - 4; z++) {
    for (let x = 4; x < N - 4; x++) {
      if (!isDryFlat(terrain, x, z)) continue;
      const i = idx(x, z);
      if (over[i] || viaduct[i] || under[i] === 20 || reserved[i]) continue;
      const t = type[i];
      if (t !== 0 && !isZone(t)) continue;
      if (!hasRoadWithin2(type, x, z)) continue;
      if (t === TILE.IND || t === TILE.MED_IND || t === TILE.DENSE_IND) {
        candidates.push([0, i]);
      } else if (t === 0) {
        candidates.push([1, i]);
      } else if (t === TILE.RES || t === TILE.MED_RES) {
        candidates.push([2, i]);
      }
    }
  }
  candidates.sort((a, b) => a[0] - b[0]);

  for (let k = 0; k < candidates.length && placed < needed; k++) {
    const i = candidates[k][1];
    type[i] = TILE.WATER;
    level[i] = 1;
    city.site[i] = 0;
    placed++;
  }
}

export function buildExample(id: string): City {
  if (!Object.hasOwn(PROFILES, id) || !Object.hasOwn(geographies, id)) {
    throw new Error(`Unknown example city: ${String(id)}`);
  }
  const geo = geographies[id];
  const profile = PROFILES[id as GeographyId];
  const city = new City(false, id);
  city.name = geo.name;
  city.center = [...geo.center];

  // 1. Lay street grids, then avenues, freeways, and intentional bridges
  layGrids(city, geo);
  for (const [x1, z1, x2, z2] of geo.roads) {
    layRoadSegment(city, x1, z1, x2, z2, TILE.AVENUE);
  }
  for (const [x1, z1, x2, z2] of profile.avenues) {
    layRoadSegment(city, x1, z1, x2, z2, TILE.AVENUE);
  }
  for (const [x1, z1, x2, z2] of profile.freeways) {
    layRoadSegment(city, x1, z1, x2, z2, TILE.FREEWAY);
  }
  pruneAbruptWaterRoads(city);
  applyOneWayCouplets(city, profile.oneWayBoxes);
  placeElevatedFreeway(city, profile.elevatedFreeway);

  // 2. Lay transit: subways, express surface rail, elevated rail, bus stops
  for (const [x1, z1, x2, z2] of profile.subways) {
    laySubwayLine(city, x1, z1, x2, z2);
  }
  for (const [x1, z1, x2, z2] of profile.expressRails) {
    layExpressRail(city, x1, z1, x2, z2);
  }
  for (const elev of profile.elevatedRails) {
    layElevatedRail(city, elev);
  }
  placeBusStops(city);

  // 3. Reserve footprints for multi-tile civic/utility/waterfront sites & place parks
  const reserved = new Uint8Array(GRID_LEN);
  const plannedSites = planInstitutions(city, geo, profile, reserved);
  placePark(city, geo, reserved);

  // 4. Bulk deterministic zoning with high->medium->low density gradient
  seedZones(city, geo, profile, reserved);

  // 5. Refresh so city.peak unlocks TRANSIT, then build multi-tile institutions via city.build
  city.refresh();
  pruneInactiveBusStops(city);
  placeWaterTowers(city, reserved);
  city.refresh();

  city.money = 1_000_000;
  for (const { tool, anchor, size } of plannedSites) {
    const res = city.build(tool, anchor, size);
    if (res.error) {
      throw new Error(`Failed placing ${tool} at ${anchor} (size ${size}) in ${id}: ${res.error}`);
    }
  }

  // Ensure utilities comfortably exceed population after final site placement
  if (city.stats.water < city.stats.pop * 1.15) {
    placeWaterTowers(city, reserved);
  }
  if (profile.cleanAir) {
    city.setPolicy('cleanAir', true);
  }

  city.clearUndo();
  city.money = profile.targetMoney;
  city.month = 0;
  city.refresh();
  return city;
}
