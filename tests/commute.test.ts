import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TILE, N } from '../src/shared/sim.ts';
import { footprint } from '../src/ui/map.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water, rugged } = terrainFor();

const idxAt = (x: number, z: number): number => z * N + x;

function findFlatPatch(city: City, w: number, h: number): { x: number; z: number } {
  for (let z = 2; z < N - h - 2; z++) {
    for (let x = 2; x < N - w - 2; x++) {
      let ok = true;
      for (let dz = 0; dz < h && ok; dz++) {
        for (let dx = 0; dx < w && ok; dx++) {
          const idx = idxAt(x + dx, z + dz);
          if (city.type[idx] !== 0 || water(x + dx, z + dz) || rugged(x + dx, z + dz)) {
            ok = false;
          }
        }
      }
      if (ok) return { x, z };
    }
  }
  throw new Error(`No flat ${w}x${h} patch found`);
}

function findRiverCrossing(margin = 3): {
  x: number;
  start: number;
  waterStart: number;
  end: number;
} {
  for (let x = 60; x < N - 12; x++) {
    let start = -1;
    let waterStart = -1;
    let waterEnd = -1;
    for (let z = 10; z < N - 10; z++) {
      if (water(x, z)) {
        if (start !== -1 && waterStart === -1) waterStart = z;
        if (waterStart !== -1) waterEnd = z;
      } else if (!rugged(x, z)) {
        if (waterStart !== -1 && z - waterEnd === 1 && z + 3 < N - 10) {
          const okSide = (zBase: number): boolean =>
            [0, 1, 2].every((dz) => {
              for (let dx = -margin; dx <= margin; dx++) {
                if (water(x + dx, zBase + dz) || rugged(x + dx, zBase + dz)) return false;
              }
              return true;
            });
          if (okSide(start) && okSide(z) && waterStart - start >= 3) {
            return { x, start, waterStart, end: z + 2 };
          }
        }
        if (waterStart === -1) {
          if (start === -1) start = z;
        } else {
          start = z;
          waterStart = -1;
          waterEnd = -1;
        }
      } else {
        start = -1;
        waterStart = -1;
        waterEnd = -1;
      }
    }
  }
  throw new Error('No river crossing found');
}

function findUtilityTile(city: City, excludeFn: (x: number, z: number) => boolean): number {
  for (let z = 2; z < N - 2; z++) {
    for (let x = 2; x < N - 2; x++) {
      const idx = idxAt(x, z);
      if (!city.type[idx] && !water(x, z) && !rugged(x, z) && !excludeFn(x, z)) return idx;
    }
  }
  throw new Error('No clear utility tile found');
}

function setupCorridor(
  city: City,
  x: number,
  z: number,
): { resTiles: number[]; comTiles: number[] } {
  city.money = 1_000_000;
  city.peak = 200_000;
  const road = footprint(TILE.ROAD, idxAt(x, z + 3), idxAt(x + 26, z + 3));
  assert.equal(city.build(TILE.ROAD, road).error, '');
  assert.equal(city.build(TILE.NUCLEAR, [idxAt(x + 1, z)]).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x + 5, z)]).error, '');

  const resTiles = [
    idxAt(x + 1, z + 4),
    idxAt(x + 2, z + 4),
    idxAt(x + 3, z + 4),
    idxAt(x + 4, z + 4),
  ];
  const comTiles = [
    idxAt(x + 22, z + 4),
    idxAt(x + 23, z + 4),
    idxAt(x + 24, z + 4),
    idxAt(x + 25, z + 4),
  ];
  assert.equal(city.build(TILE.DENSE_RES, resTiles).error, '');
  assert.equal(city.build(TILE.DENSE_COM, comTiles).error, '');
  for (let m = 0; m < 4; m++) city.tick();
  return { resTiles, comTiles };
}

test('railCommuters starts at 0 and requires connected rail/metro reaching jobs on the same network', () => {
  const empty = new City(false);
  assert.equal(empty.stats.railCommuters, 0);

  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 12);
  setupCorridor(city, x, z);

  const baseTraffic = city.stats.traffic;
  const basePeakTrips = city.stats.peakTrips;
  const baseHappy = city.stats.happy;
  const baseDemand = [...city.stats.demand];
  assert.equal(city.stats.railCommuters, 0);
  assert.equal(city.stats.riders, 0);

  // Two connected Train Stations ONLY in the residential zone (0 jobs on this rail network)
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 1, z + 5), idxAt(x + 4, z + 5))).error,
    '',
  );
  assert.equal(
    city.build(TILE.TRAIN_STATION, [idxAt(x + 1, z + 5), idxAt(x + 4, z + 5)]).error,
    '',
  );
  assert.equal(city.stats.activeStops, 2);
  assert.equal(city.stats.riders, 0, 'Residential-only line with 0 jobs carries no riders');
  assert.equal(city.stats.railCommuters, 0, 'Residential-only line avoids 0 car trips');
  assert.equal(city.stats.traffic, baseTraffic, 'No phantom traffic relief without job connection');
  assert.equal(city.stats.happy, baseHappy, 'No phantom happiness without job connection');
  assert.deepEqual(city.stats.demand, baseDemand, 'No phantom demand boost without job connection');

  // Extend the SAME rail line to a station at the commercial job center
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 5, z + 5), idxAt(x + 24, z + 5))).error,
    '',
  );
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x + 24, z + 5)]).error, '');
  assert.equal(city.stats.activeStops, 3);
  assert.ok(city.stats.riders > 0, 'Connected rail to jobs carries riders');
  assert.ok(city.stats.railCommuters > 0, 'Connected rail to jobs avoids peak-hour car trips');
  assert.ok(city.stats.traffic < baseTraffic, 'Connected rail reduces road congestion');
  assert.ok(city.stats.peakTrips < basePeakTrips, 'Connected rail reduces peak car trips');
  assert.equal(
    city.stats.railCommuters,
    basePeakTrips - city.stats.peakTrips,
    'railCommuters equals peak car trips avoided when rail is the only transit mode',
  );
  assert.ok(city.stats.happy >= baseHappy, 'Connected rail improves or sustains happiness');
  assert.ok(
    city.stats.demand[0] > baseDemand[0] || city.stats.demand[1] > baseDemand[1],
    'Connected rail boosts R/C demand',
  );

  // Save/load preserves railCommuters identically
  const reloaded = City.load(city.save());
  assert.deepEqual(reloaded.stats, city.stats);
});

test('A line with one station in town and a second station in empty land gives no ghost relief', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 12);
  city.money = 500_000;
  city.build(TILE.ROAD, [idxAt(x + 2, z + 3), idxAt(x + 3, z + 3)]);
  city.build(TILE.POWER, [idxAt(x + 2, z + 1)]);
  city.build(TILE.WATER, [idxAt(x + 3, z + 1)]);
  city.build(TILE.MIXED, [idxAt(x + 2, z + 4), idxAt(x + 3, z + 4)]);
  for (let m = 0; m < 4; m++) city.tick();

  const beforeTraffic = city.stats.traffic;
  const beforeTrips = city.stats.peakTrips;
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 2, z + 5), idxAt(x + 22, z + 5))).error,
    '',
  );
  assert.equal(
    city.build(TILE.TRAIN_STATION, [idxAt(x + 2, z + 5), idxAt(x + 22, z + 5)]).error,
    '',
  );

  assert.equal(city.stats.activeStops, 2);
  assert.equal(city.stats.riders, 0);
  assert.equal(city.stats.railCommuters, 0);
  assert.equal(city.stats.traffic, beforeTraffic);
  assert.equal(city.stats.peakTrips, beforeTrips);
});

test('Overlapping stations on the same line do not double count riders or railCommuters', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 12);
  setupCorridor(city, x, z);

  // Two stations connecting homes and jobs
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 2, z + 5), idxAt(x + 24, z + 5))).error,
    '',
  );
  assert.equal(
    city.build(TILE.TRAIN_STATION, [idxAt(x + 2, z + 5), idxAt(x + 24, z + 5)]).error,
    '',
  );
  const ridersTwo = city.stats.riders;
  const commutersTwo = city.stats.railCommuters;
  const tripsTwo = city.stats.peakTrips;

  // Add redundant overlapping stations right next to the existing stations on the same line
  assert.equal(
    city.build(TILE.TRAIN_STATION, [idxAt(x + 3, z + 5), idxAt(x + 23, z + 5)]).error,
    '',
  );
  assert.equal(city.stats.activeStops, 4);
  assert.equal(
    city.stats.riders,
    ridersTwo,
    'Overlapping stops on same component do not inflate riders',
  );
  assert.equal(
    city.stats.railCommuters,
    commutersTwo,
    'Overlapping stops on same component do not double count railCommuters',
  );
  assert.equal(city.stats.peakTrips, tripsTwo);
});

test('Small job pool limits transit relief proportionally instead of granting full relief', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 12);
  city.money = 1_000_000;
  city.peak = 200_000;
  city.build(TILE.ROAD, footprint(TILE.ROAD, idxAt(x, z + 3), idxAt(x + 24, z + 3)));
  city.build(TILE.NUCLEAR, [idxAt(x + 1, z)]);
  city.build(TILE.WATER, [idxAt(x + 5, z)]);
  // ~560 residents on the west end, only 14 jobs (one level-1 COM) on the east end
  city.build(TILE.DENSE_RES, [
    idxAt(x + 1, z + 4),
    idxAt(x + 2, z + 4),
    idxAt(x + 3, z + 4),
    idxAt(x + 4, z + 4),
  ]);
  city.build(TILE.COM, [idxAt(x + 22, z + 4)]);
  for (let m = 0; m < 4; m++) city.tick();

  const baseTrips = city.stats.peakTrips;
  city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 2, z + 5), idxAt(x + 22, z + 5)));
  city.build(TILE.TRAIN_STATION, [idxAt(x + 2, z + 5), idxAt(x + 22, z + 5)]);

  const tinyJobCommuters = city.stats.railCommuters;
  assert.ok(
    tinyJobCommuters > 0 && tinyJobCommuters < 10,
    `Expected modest relief for 14 jobs, got ${tinyJobCommuters}`,
  );
  assert.ok(
    city.stats.peakTrips > baseTrips * 0.9,
    '14 jobs cannot shift 30% of 560 residents off roads',
  );

  // Now grow/add substantial jobs at the commercial station -> railCommuters scales up markedly
  city.build(TILE.DENSE_COM, [idxAt(x + 21, z + 4), idxAt(x + 23, z + 4), idxAt(x + 24, z + 4)]);
  for (let m = 0; m < 4; m++) city.tick();
  assert.ok(
    city.stats.railCommuters > tinyJobCommuters * 5,
    `Expected major increase in railCommuters (${city.stats.railCommuters}) once jobs exist`,
  );
});

test('Portal-connected surface rail and subway, high-speed rail, and bus+rail avoid double counting', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 14);
  setupCorridor(city, x, z);

  const basePeakTrips = city.stats.peakTrips;
  // Crossing surface rail and underground subway stay separate until a Portal connects them
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x + 2, z + 5), idxAt(x + 15, z + 5))).error,
    '',
  );
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x + 2, z + 5)]).error, '');
  assert.equal(
    city.build(
      TILE.SUBWAY_TUNNEL,
      footprint(TILE.SUBWAY_TUNNEL, idxAt(x + 12, z + 3), idxAt(x + 12, z + 7)),
    ).error,
    '',
  );
  assert.equal(
    city.build(
      TILE.SUBWAY_TUNNEL,
      footprint(TILE.SUBWAY_TUNNEL, idxAt(x + 12, z + 7), idxAt(x + 23, z + 7)),
    ).error,
    '',
  );
  assert.equal(city.build(TILE.SUBWAY_STATION, [idxAt(x + 23, z + 7)]).error, '');
  assert.equal(city.stats.activeStops, 0);
  assert.equal(city.stats.railCommuters, 0);

  // Connect via Portal -> single connected rail+metro network links homes to jobs
  assert.equal(city.build(TILE.PORTAL, [idxAt(x + 12, z + 5)]).error, '');
  assert.equal(city.stats.activeStops, 2);
  const standardCommuters = city.stats.railCommuters;
  const standardRiders = city.stats.riders;
  assert.ok(standardCommuters > 0);
  assert.equal(standardCommuters, basePeakTrips - city.stats.peakTrips);

  // Upgrade surface track to High-Speed Rail -> further increases riders and railCommuters
  assert.equal(
    city.build(
      TILE.HIGH_SPEED,
      footprint(TILE.HIGH_SPEED, idxAt(x + 3, z + 5), idxAt(x + 11, z + 5)),
    ).error,
    '',
  );
  assert.ok(city.stats.riders > standardRiders, 'High-speed rail increases ridership');
  assert.ok(city.stats.railCommuters > standardCommuters, 'High-speed rail shifts more car trips');
  const expressCommuters = city.stats.railCommuters;
  const expressTrips = city.stats.peakTrips;

  // Add connected Bus Stops alongside rail -> peakTrips drops further, railCommuters never double counts bus
  assert.equal(city.build(TILE.BUS_STOP, [idxAt(x + 2, z + 3), idxAt(x + 24, z + 3)]).error, '');
  assert.ok(city.stats.peakTrips < expressTrips, 'Bus adds complementary relief');
  assert.ok(city.stats.railCommuters <= expressCommuters);
  assert.ok(
    city.stats.railCommuters <= basePeakTrips - city.stats.peakTrips,
    'railCommuters must never exceed total peak car trips avoided',
  );
});

test('Rail bridge across river relieves stranded residential commuters without a road bridge', () => {
  const city = new City(false);
  city.money = 1_000_000;
  city.peak = 200_000;
  const { x, start, end } = findRiverCrossing(4);

  // Isolated road on North bank with homes, isolated road on South bank with jobs
  const powerIdx = findUtilityTile(
    city,
    (ux, uz) => Math.abs(ux - x) < 7 && uz >= start - 2 && uz <= end + 2,
  );
  const waterIdx = findUtilityTile(
    city,
    (ux, uz) =>
      idxAt(ux, uz) === powerIdx || (Math.abs(ux - x) < 7 && uz >= start - 2 && uz <= end + 2),
  );
  assert.equal(
    city.build(TILE.ROAD, footprint(TILE.ROAD, idxAt(x - 3, start), idxAt(x - 1, start))).error,
    '',
  );
  assert.equal(
    city.build(TILE.ROAD, footprint(TILE.ROAD, idxAt(x - 3, end), idxAt(x - 1, end))).error,
    '',
  );
  assert.equal(city.build(TILE.POWER, [powerIdx]).error, '');
  assert.equal(city.build(TILE.WATER, [waterIdx]).error, '');
  assert.equal(
    city.build(TILE.DENSE_RES, [idxAt(x - 3, start + 1), idxAt(x - 2, start + 1)]).error,
    '',
  );
  assert.equal(
    city.build(TILE.DENSE_COM, [idxAt(x - 3, end - 1), idxAt(x - 2, end - 1)]).error,
    '',
  );
  for (let m = 0; m < 4; m++) city.tick();
  assert.ok(city.stats.pop > 0 && city.stats.jobs > 0);

  const strandedTraffic = city.stats.traffic;
  const strandedHappy = city.stats.happy;
  assert.ok(
    strandedTraffic >= 70,
    `Expected high stranded traffic without crossing, got ${strandedTraffic}`,
  );
  assert.equal(city.stats.railCommuters, 0);

  // Connect the two banks with a rail bridge + stations (still NO road bridge)
  assert.equal(
    city.build(TILE.RAIL, footprint(TILE.RAIL, idxAt(x, start), idxAt(x, end))).error,
    '',
  );
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x, start), idxAt(x, end)]).error, '');

  assert.equal(city.stats.activeStops, 2);
  assert.ok(city.stats.riders > 0);
  assert.ok(city.stats.railCommuters > 0);
  assert.ok(
    city.stats.traffic < strandedTraffic - 30,
    `Expected rail bridge to resolve stranded commute (${city.stats.traffic} vs ${strandedTraffic})`,
  );
  assert.ok(city.stats.happy > strandedHappy, 'Rail bridge improves happiness');
});

test('Elevated rail stations carry railCommuters and relieve traffic when reaching jobs', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 30, 12);
  setupCorridor(city, x, z);

  const baseTrips = city.stats.peakTrips;
  assert.equal(
    city.build(
      TILE.ELEVATED_RAIL,
      footprint(TILE.ELEVATED_RAIL, idxAt(x + 2, z + 5), idxAt(x + 24, z + 5)),
    ).error,
    '',
  );
  assert.equal(
    city.build(TILE.TRAIN_STATION, [idxAt(x + 2, z + 5), idxAt(x + 24, z + 5)]).error,
    '',
  );

  assert.equal(city.stats.activeStops, 2);
  assert.ok(city.stats.riders > 0);
  assert.ok(city.stats.railCommuters > 0);
  assert.ok(city.stats.peakTrips < baseTrips);
});
