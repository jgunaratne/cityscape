import test from 'node:test';
import assert from 'node:assert/strict';
import { City, TOOLS, TILE, N } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';

const { water, rugged } = terrainFor();

function idxAt(x: number, z: number): number {
  return z * N + x;
}

function findClearLand(
  city: City,
  count = 1,
  excludeFn: ((x: number, z: number, idx: number) => boolean) | null = null,
): number[] {
  const found: number[] = [];
  for (let z = 0; z < N && found.length < count; z++) {
    for (let x = 0; x < N && found.length < count; x++) {
      const idx = idxAt(x, z);
      if (
        city.type[idx] === 0 &&
        !water(x, z) &&
        !rugged(x, z) &&
        (!excludeFn || !excludeFn(x, z, idx))
      ) {
        found.push(idx);
      }
    }
  }
  return found;
}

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

function findWaterTile(city: City): number {
  for (let z = 0; z < N; z++) {
    for (let x = 0; x < N; x++) {
      const idx = idxAt(x, z);
      if (city.type[idx] === 0 && water(x, z) && !rugged(x, z)) {
        return idx;
      }
    }
  }
  throw new Error('No clear water tile found');
}

function findRuggedTile(city: City): number {
  for (let z = 0; z < N; z++) {
    for (let x = 0; x < N; x++) {
      const idx = idxAt(x, z);
      if (city.type[idx] === 0 && rugged(x, z)) {
        return idx;
      }
    }
  }
  return -1;
}

test('TOOLS metadata is indexed 0..46 with valid fields, unlocks, and immediate transit tools', () => {
  assert.equal(TOOLS.length, 47);
  for (let i = 0; i < TOOLS.length; i++) {
    const t = TOOLS[i];
    assert.equal(t.id, i);
    assert.equal(typeof t.name, 'string');
    assert.ok(t.name.length > 0);
    assert.equal(typeof t.cost, 'number');
    assert.equal(typeof t.unlock, 'number');
    assert.equal(typeof t.description, 'string');
    assert.ok(t.description.length > 0);
    if (i >= 12) assert.equal(t.unlock, 0, `Tool ${i} (${t.name}) should be immediately unlocked`);
  }
  assert.equal(TOOLS[TILE.TRANSIT].unlock, 16000);
  for (const type of [TILE.RES, TILE.DENSE_RES, TILE.MIXED, TILE.UNIVERSITY])
    assert.equal(TOOLS[type].unlock, 0);
});

test('Starter city preserves seeded levels, has positive income, utilities, road access, and transport stats', () => {
  const city = new City(true);
  assert.equal(city.name, 'Port Azure');
  assert.equal(city.month, 0);
  assert.equal(city.revision, 0);
  assert.ok(city.money >= 2000);
  assert.equal(city.type.length, N * N);
  assert.equal(city.level.length, N * N);
  assert.equal(city.over.length, N * N);
  assert.equal(city.bus.length, N * N);
  assert.equal(city.under.length, N * N);
  assert.equal(city.dir.length, N * N);
  assert.equal(city.access.length, N * N);

  const spireIdx = idxAt(79, 77);
  assert.equal(city.type[spireIdx], TILE.DENSE_COM);
  assert.equal(city.level[spireIdx], 5);

  assert.ok(city.stats.pop > 1500 && city.stats.pop < 5000, `Starter pop=${city.stats.pop}`);
  assert.ok(city.stats.jobs > 1000, `Starter jobs=${city.stats.jobs}`);
  assert.ok(city.stats.net > 0, `Expected positive starter net, got ${city.stats.net}`);
  assert.ok(city.stats.power >= city.stats.pop, 'Starter power should cover pop');
  assert.ok(city.stats.water >= city.stats.pop, 'Starter water should cover pop');
  assert.ok(city.stats.happy >= 65, `Starter happy=${city.stats.happy}`);
  assert.equal(city.peak, city.stats.pop);
  assert.ok(city.stats.traffic >= 0 && city.stats.traffic <= 100);
  assert.equal(city.stats.riders, 0);
  assert.equal(city.stats.busStops, 0);
  assert.equal(city.stats.trainStations, 0);
  assert.equal(city.stats.subwayStations, 0);
  assert.equal(city.stats.activeStops, 0);
  assert.ok(city.stats.roadCapacity > 0);
  assert.ok(city.stats.bridges > 0, 'Starter bridge across river should exist');
});

test('Empty city initializes cleanly at zero', () => {
  const city = new City(false);
  assert.equal(city.stats.pop, 0);
  assert.equal(city.stats.jobs, 0);
  assert.equal(city.stats.power, 0);
  assert.equal(city.stats.water, 0);
  assert.equal(city.stats.net, 0);
  assert.equal(city.stats.traffic, 0);
  assert.equal(city.stats.riders, 0);
  assert.equal(city.stats.roadCapacity, 0);
  assert.equal(city.peak, 0);
});

test('quote and build enforce water, occupancy, bridges, unlocks, and funds', () => {
  const city = new City(true);
  const rev0 = city.revision;
  const startMoney = city.money;

  const wIdx = findWaterTile(city);
  const bResWater = city.build(TILE.RES, [wIdx]);
  assert.ok(bResWater.error.length > 0);
  assert.equal(city.type[wIdx], 0);
  assert.equal(city.revision, rev0);

  const bBridge = city.build(TILE.ROAD, [wIdx, wIdx]);
  assert.equal(bBridge.error, '');
  assert.deepEqual(bBridge.tiles, [wIdx]);
  assert.equal(city.type[wIdx], TILE.ROAD);
  assert.equal(city.money, startMoney - bBridge.cost);
  assert.equal(city.revision, rev0 + 1);

  const bOverwrite = city.build(TILE.RES, [wIdx]);
  assert.ok(bOverwrite.error.length > 0);
  assert.equal(city.type[wIdx], TILE.ROAD);

  const [landIdx] = findClearLand(city, 1);
  assert.ok(city.quote(TILE.TRANSIT, [landIdx]).error.length > 0);
  assert.equal(city.quote(TILE.DENSE_RES, [landIdx]).error, '');

  city.money = 5;
  const qExpensive = city.quote(TILE.POWER, [landIdx]);
  assert.ok(qExpensive.error.length > 0);
  assert.equal(qExpensive.cost, TOOLS[TILE.POWER].cost);
  assert.ok(city.build(TILE.POWER, [landIdx]).error.length > 0);
  assert.equal(city.type[landIdx], 0);
});

test('One-way road drag sets dir (0=E,1=S,2=W,3=N) and road upgrades convert cleanly', () => {
  const city = new City(false);
  city.money = 50000;
  const { x, z } = findFlatPatch(city, 6, 6);

  // Drag East (0), South (1), West (2), North (3)
  const east = [idxAt(x, z), idxAt(x + 1, z), idxAt(x + 2, z)];
  assert.equal(city.build(TILE.ONE_WAY, east).error, '');
  assert.deepEqual(
    east.map((i) => city.dir[i]),
    [0, 0, 0],
  );

  const south = [idxAt(x + 3, z), idxAt(x + 3, z + 1), idxAt(x + 3, z + 2)];
  assert.equal(city.build(TILE.ONE_WAY, south).error, '');
  assert.deepEqual(
    south.map((i) => city.dir[i]),
    [1, 1, 1],
  );

  const west = [idxAt(x + 2, z + 3), idxAt(x + 1, z + 3), idxAt(x, z + 3)];
  assert.equal(city.build(TILE.ONE_WAY, west).error, '');
  assert.deepEqual(
    west.map((i) => city.dir[i]),
    [2, 2, 2],
  );

  const north = [idxAt(x, z + 2), idxAt(x, z + 1)];
  assert.equal(city.build(TILE.ONE_WAY, north).error, '');
  assert.deepEqual(
    north.map((i) => city.dir[i]),
    [3, 3],
  );

  // Upgrade standard road -> avenue -> freeway -> standard road
  const rIdx = idxAt(x + 5, z + 5);
  assert.equal(city.build(TILE.ROAD, [rIdx]).error, '');
  assert.equal(city.build(TILE.AVENUE, [rIdx]).error, '');
  assert.equal(city.type[rIdx], TILE.AVENUE);
  assert.equal(city.build(TILE.FREEWAY, [rIdx]).error, '');
  assert.equal(city.type[rIdx], TILE.FREEWAY);
  assert.equal(city.build(TILE.ROAD, [rIdx]).error, '');
  assert.equal(city.type[rIdx], TILE.ROAD);

  // Undo restores Freeway
  assert.equal(city.undo(), true);
  assert.equal(city.type[rIdx], TILE.FREEWAY);
});

test('Overlays, track-to-station upgrades, layered demolish, and undo work cleanly', () => {
  const city = new City(false);
  city.money = 50000;
  const { x, z } = findFlatPatch(city, 4, 4);
  const idx = idxAt(x, z);

  // Bus stop rejected on empty land, allowed on road
  assert.ok(city.build(TILE.BUS_STOP, [idx]).error.length > 0);
  assert.equal(city.build(TILE.ROAD, [idx]).error, '');
  assert.equal(city.build(TILE.BUS_STOP, [idx]).error, '');
  assert.equal(city.bus[idx], TILE.BUS_STOP);

  // Elevated freeway and subway station can overlay on the same road cell!
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [idx]).error, '');
  assert.equal(city.over[idx], TILE.ELEVATED_FREEWAY);
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, [idx]).error, '');
  assert.equal(city.under[idx], TILE.SUBWAY_TUNNEL);
  assert.equal(city.build(TILE.SUBWAY_STATION, [idx]).error, '');
  assert.equal(city.under[idx], TILE.SUBWAY_STATION);

  // Layered demolish order: over -> bus -> under -> surface type
  assert.equal(city.build(TILE.CLEAR, [idx]).error, '');
  assert.equal(city.over[idx], 0);
  assert.equal(city.bus[idx], TILE.BUS_STOP);

  assert.equal(city.build(TILE.CLEAR, [idx]).error, '');
  assert.equal(city.bus[idx], 0);
  assert.equal(city.under[idx], TILE.SUBWAY_STATION);

  assert.equal(city.build(TILE.CLEAR, [idx]).error, '');
  assert.equal(city.under[idx], 0);
  assert.equal(city.type[idx], TILE.ROAD);

  // Undo restores subway station under road
  assert.equal(city.undo(), true);
  assert.equal(city.under[idx], TILE.SUBWAY_STATION);

  // Elevated freeway prevents incompatible zones/buildings underneath, allows roads/rail/park/subway
  const elevOnly = idxAt(x + 3, z);
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [elevOnly]).error, '');
  for (const blocked of [
    TILE.RES,
    TILE.COM,
    TILE.IND,
    TILE.POWER,
    TILE.WATER,
    TILE.SCHOOL,
    TILE.TRANSIT,
    TILE.DENSE_RES,
    TILE.DENSE_COM,
    TILE.TRAIN_STATION,
  ]) {
    city.peak = 100000;
    assert.ok(
      city.build(blocked, [elevOnly]).error.length > 0,
      `Tool ${blocked} must not build under elevated freeway`,
    );
  }
  assert.equal(city.build(TILE.ROAD, [elevOnly]).error, '');
  assert.equal(city.build(TILE.BUS_STOP, [elevOnly]).error, '');
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, [elevOnly]).error, '');

  // Rail -> Train station replacement and undo
  const railIdx = idxAt(x + 2, z);
  assert.equal(city.build(TILE.RAIL, [railIdx]).error, '');
  assert.equal(city.build(TILE.TRAIN_STATION, [railIdx]).error, '');
  assert.equal(city.type[railIdx], TILE.TRAIN_STATION);
  assert.equal(city.undo(), true);
  assert.equal(city.type[railIdx], TILE.RAIL);

  // Subway tunnel works under water and rugged terrain (if present)
  const wIdx = findWaterTile(city);
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, [wIdx]).error, '');
  assert.equal(city.under[wIdx], TILE.SUBWAY_TUNNEL);
  assert.ok(city.build(TILE.SUBWAY_STATION, [wIdx]).error.length > 0);

  const rugIdx = findRuggedTile(city);
  if (rugIdx !== -1) {
    assert.ok(city.build(TILE.ROAD, [rugIdx]).error.length > 0);
    assert.ok(city.build(TILE.ELEVATED_FREEWAY, [rugIdx]).error.length > 0);
    assert.equal(city.build(TILE.SUBWAY_TUNNEL, [rugIdx]).error, '');
    assert.equal(city.under[rugIdx], TILE.SUBWAY_TUNNEL);
  }
});

test('Transit requires connected networks (bus via roads, train via rail, subway via tunnels)', () => {
  const city = new City(false);
  city.money = 200000;
  const { x, z } = findFlatPatch(city, 14, 8);

  // Build residential at left (x..x+2) and commercial at right (x+10..x+12), connected by road along z+3
  const roadTiles = [];
  for (let dx = 0; dx <= 12; dx++) roadTiles.push(idxAt(x + dx, z + 3));
  assert.equal(city.build(TILE.ROAD, roadTiles).error, '');
  assert.equal(city.build(TILE.POWER, [idxAt(x, z)]).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x + 1, z)]).error, '');
  assert.equal(city.build(TILE.RES, [idxAt(x + 1, z + 2), idxAt(x + 2, z + 2)]).error, '');
  assert.equal(city.build(TILE.COM, [idxAt(x + 10, z + 2), idxAt(x + 11, z + 2)]).error, '');

  for (let month = 0; month < 4; month++) city.tick();
  // Single disconnected bus stop -> 0 activeStops, 0 riders
  assert.equal(city.build(TILE.BUS_STOP, [idxAt(x + 1, z + 3)]).error, '');
  assert.equal(city.stats.busStops, 1);
  assert.equal(city.stats.activeStops, 0);
  assert.equal(city.stats.riders, 0);

  // Add second connected bus stop -> activeStops=2, riders>0
  assert.equal(city.build(TILE.BUS_STOP, [idxAt(x + 11, z + 3)]).error, '');
  assert.equal(city.stats.busStops, 2);
  assert.equal(city.stats.activeStops, 2);
  const busRiders = city.stats.riders;
  assert.ok(busRiders > 0, `Expected positive bus riders, got ${busRiders}`);

  // Single train station -> trainStations=1, activeStops stays 2
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x + 1, z + 5)]).error, '');
  assert.equal(city.stats.trainStations, 1);
  assert.equal(city.stats.activeStops, 2);
  assert.equal(city.stats.riders, busRiders);

  // Connect second train station via rail tracks -> activeStops=4, riders increases
  const rail = [];
  for (let dx = 2; dx <= 10; dx++) rail.push(idxAt(x + dx, z + 5));
  assert.equal(city.build(TILE.RAIL, rail).error, '');
  assert.equal(city.build(TILE.TRAIN_STATION, [idxAt(x + 11, z + 5)]).error, '');
  assert.equal(city.stats.trainStations, 2);
  assert.equal(city.stats.activeStops, 4);
  const railRiders = city.stats.riders;
  assert.ok(
    railRiders > busRiders,
    `Expected rail riders to add to bus: ${railRiders} > ${busRiders}`,
  );

  // Single subway station -> activeStops stays 4; connect second via subway tunnel -> activeStops=6
  assert.equal(city.build(TILE.SUBWAY_STATION, [idxAt(x + 2, z + 3)]).error, '');
  assert.equal(city.stats.subwayStations, 1);
  assert.equal(city.stats.activeStops, 4);

  const subTunnels = [];
  for (let dx = 3; dx <= 9; dx++) subTunnels.push(idxAt(x + dx, z + 3));
  assert.equal(city.build(TILE.SUBWAY_TUNNEL, subTunnels).error, '');
  assert.equal(city.build(TILE.SUBWAY_STATION, [idxAt(x + 10, z + 3)]).error, '');
  assert.equal(city.stats.subwayStations, 2);
  assert.equal(city.stats.activeStops, 6);
  assert.ok(city.stats.riders > railRiders, 'Connected subway should further increase riders');
});

test('One-way directional commuting and road capacity affect traffic and happiness', () => {
  const city = new City(false);
  city.money = 200000;
  const { x, z } = findFlatPatch(city, 14, 8);

  assert.equal(city.build(TILE.POWER, [idxAt(x, z)]).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x + 1, z)]).error, '');
  assert.equal(city.build(TILE.RES, [idxAt(x + 1, z + 2), idxAt(x + 1, z + 3)]).error, '');
  assert.equal(city.build(TILE.COM, [idxAt(x + 10, z + 2), idxAt(x + 10, z + 3)]).error, '');

  // Broken single one-way pointing ONLY West (jobs -> homes, no way from homes to jobs)
  const westOnly = [];
  for (let dx = 10; dx >= 1; dx--) westOnly.push(idxAt(x + dx, z + 4));
  assert.equal(city.build(TILE.ONE_WAY, westOnly).error, '');
  for (let month = 0; month < 4; month++) city.tick();
  const brokenTraffic = city.stats.traffic;
  const brokenHappy = city.stats.happy;
  const brokenCap = city.stats.roadCapacity;

  // Add return Eastbound one-way couplet (homes -> jobs)
  const eastReturn = [];
  for (let dx = 1; dx <= 10; dx++) eastReturn.push(idxAt(x + dx, z + 5));
  assert.equal(city.build(TILE.ONE_WAY, eastReturn).error, '');
  // Connect ends with short road stubs at x+1 and x+10
  assert.equal(
    city.build(TILE.ROAD, [
      idxAt(x, z + 4),
      idxAt(x, z + 5),
      idxAt(x + 11, z + 4),
      idxAt(x + 11, z + 5),
    ]).error,
    '',
  );

  assert.ok(city.stats.roadCapacity > brokenCap, 'Couplet should raise roadCapacity');
  assert.ok(
    city.stats.traffic < brokenTraffic,
    `Expected lower traffic with valid couplet (${city.stats.traffic} < ${brokenTraffic})`,
  );
  assert.ok(
    city.stats.happy > brokenHappy,
    `Expected higher happy with valid couplet (${city.stats.happy} > ${brokenHappy})`,
  );
});

test('Dense R/C upgrades preserve undoability and cannot overwrite other types', () => {
  const city = new City(true);
  city.peak = 100000;
  city.money = 50000;

  const lot = city.type.indexOf(TILE.MED_COM);
  const priorLevel = city.level[lot];
  const turbineIdx = idxAt(89, 80);

  const q = city.quote(TILE.DENSE_COM, [lot, turbineIdx]);
  assert.equal(q.error, '');
  assert.deepEqual(q.tiles, [lot]);

  assert.equal(city.build(TILE.DENSE_COM, [lot]).error, '');
  assert.equal(city.type[lot], TILE.DENSE_COM);
  assert.equal(city.level[lot], 0);

  assert.equal(city.undo(), true);
  assert.equal(city.type[lot], TILE.MED_COM);
  assert.equal(city.level[lot], priorLevel);
  assert.equal(city.money, 50000);
  assert.equal(city.undo(), false);
});

test('Starter city grows legibly on its own over 24 months without shrinking towers', () => {
  const city = new City(true);
  const initialPop = city.stats.pop;
  const initialMoney = city.money;
  const initialLevels = new Uint8Array(city.level);

  for (let m = 0; m < 24; m++) {
    city.tick();
  }

  for (let i = 0; i < N * N; i++) {
    assert.ok(
      city.level[i] >= initialLevels[i],
      `Tile ${i} shrank from ${initialLevels[i]} to ${city.level[i]}`,
    );
  }
  assert.equal(city.month, 24);
  assert.ok(
    city.stats.pop > initialPop,
    `Expected starter pop growth: ${initialPop} -> ${city.stats.pop}`,
  );
  assert.ok(
    city.money > initialMoney,
    `Expected positive treasury growth: ${initialMoney} -> ${city.money}`,
  );
  assert.ok(city.revision > 0);
});

test('Road access is within 2 cells and unserved zones do not grow', () => {
  const city = new City(false);
  city.money = 100000;
  const { x, z } = findFlatPatch(city, 12, 12);
  city.build(TILE.ROAD, [idxAt(x + 6, z + 6)]);
  assert.equal(city.access[idxAt(x + 6, z + 6)], 1);
  assert.equal(city.access[idxAt(x + 8, z + 8)], 1);
  assert.equal(city.access[idxAt(x + 9, z + 6)], 0);

  city.build(TILE.POWER, [idxAt(x + 6, z + 7)]);
  city.build(TILE.WATER, [idxAt(x + 6, z + 8)]);
  city.build(TILE.COM, [idxAt(x + 7, z + 6)]);
  city.build(TILE.RES, [idxAt(x, z)]);

  for (let m = 0; m < 30; m++) city.tick();
  assert.equal(city.level[idxAt(x, z)], 0, 'Zone without road access must stay empty');
});

test('Utilities gate growth without hard-locking and tax affects happiness', () => {
  const city = new City(true);
  const towerIdx = idxAt(72, 74);
  assert.equal(city.type[towerIdx], TILE.WATER);
  city.build(TILE.CLEAR, [towerIdx]);
  assert.equal(city.stats.water, 0);

  const popAfterClear = city.stats.pop;
  for (let m = 0; m < 10; m++) city.tick();
  assert.ok(city.stats.pop <= popAfterClear, 'Pop should not grow with 0 water');

  city.build(TILE.WATER, [towerIdx]);
  for (let m = 0; m < 15; m++) city.tick();
  assert.ok(city.stats.pop > popAfterClear, 'Pop should resume growing after restoring water');

  const happyNormal = city.stats.happy;
  city.tax = 20;
  city.refresh();
  assert.ok(city.stats.happy < happyNormal, '20% tax should reduce happiness');
});

test('refresh detects external layer edits, save/load v2 & v1 work, and malformed saves throw safely', () => {
  const city = new City(true);
  city.money = 100000;
  const { x, z } = findFlatPatch(city, 6, 4);
  const idx = idxAt(x, z);
  const ow = [idxAt(x + 2, z), idxAt(x + 3, z)];
  city.build(TILE.ROAD, [idx]);
  city.build(TILE.BUS_STOP, [idx]);
  city.build(TILE.ELEVATED_FREEWAY, [idx]);
  city.build(TILE.SUBWAY_STATION, [idx]);
  city.build(TILE.SUBWAY_TUNNEL, [idxAt(x + 1, z)]);
  city.build(TILE.ONE_WAY, ow);
  city.build(TILE.AVENUE, [idxAt(x + 4, z)]);
  city.build(TILE.FREEWAY, [idxAt(x + 5, z)]);
  city.build(TILE.RAIL, [idxAt(x, z + 2)]);
  city.build(TILE.TRAIN_STATION, [idxAt(x + 1, z + 2)]);

  const rev1 = city.revision;
  city.over[idxAt(x + 1, z)] = TILE.ELEVATED_FREEWAY;
  city.refresh();
  assert.equal(city.revision, rev1 + 1);

  const saved = city.save();
  const loaded = City.load(saved);
  assert.equal(loaded.revision, city.revision);
  assert.deepEqual(loaded.stats, city.stats);
  assert.deepEqual(Array.from(loaded.type), Array.from(city.type));
  assert.deepEqual(Array.from(loaded.level), Array.from(city.level));
  assert.deepEqual(Array.from(loaded.over), Array.from(city.over));
  assert.deepEqual(Array.from(loaded.bus), Array.from(city.bus));
  assert.deepEqual(Array.from(loaded.under), Array.from(city.under));
  assert.deepEqual(Array.from(loaded.dir), Array.from(city.dir));
  assert.deepEqual(
    ow.map((i) => loaded.dir[i]),
    [0, 0],
  );

  // v1 backwards compatibility
  const v1Payload = JSON.stringify({
    v: 1,
    name: 'Legacy Port',
    month: 12,
    money: 9000,
    tax: 8,
    peak: 3000,
    revision: 7,
    rng: 12345,
    rle: [0, N * N - 1, TILE.RES | (2 << 4), 1],
  });
  const legacy = City.load(v1Payload);
  assert.equal(legacy.name, 'Legacy Port');
  assert.equal(legacy.month, 12);
  assert.equal(legacy.stats.pop, 3);
  assert.equal(legacy.over[0], 0);

  // Malformed saves must throw safely
  const badSaves = [
    '',
    null,
    '{bad json',
    '[]',
    JSON.stringify({ v: 99, rle: [0, N * N] }),
    JSON.stringify({
      v: 2,
      rle: [15, N * N],
      over: [0, N * N],
      bus: [0, N * N],
      under: [0, N * N],
      dir: [0, N * N],
    }),
    JSON.stringify({
      v: 2,
      rle: [0, 10],
      over: [0, N * N],
      bus: [0, N * N],
      under: [0, N * N],
      dir: [0, N * N],
    }),
    JSON.stringify({
      v: 2,
      rle: [0, N * N],
      over: [99, N * N],
      bus: [0, N * N],
      under: [0, N * N],
      dir: [0, N * N],
    }),
    JSON.stringify({ v: 1, rle: [0, -5] }),
    JSON.stringify({ v: 1, rle: [0, N * N], month: 'nope' }),
  ];
  for (const bad of badSaves) {
    assert.throws(() => City.load(bad));
  }
});

test('Scale headroom supports 1M+ population with healthy economy, transit, and growth', () => {
  const city = new City(false);
  city.money = 10_000_000;
  city.peak = 1_500_000;

  let drCount = 0;
  let dcCount = 0;
  for (let z = 10; z <= 64; z++) {
    for (let x = 10; x <= 145; x++) {
      if (water(x, z) || rugged(x, z)) continue;
      const idx = idxAt(x, z);
      if (z % 5 === 0 || x % 5 === 0) {
        city.type[idx] = TILE.AVENUE;
        city.level[idx] = 1;
        if (z % 20 === 0 && x % 15 === 0) city.bus[idx] = TILE.BUS_STOP;
      } else if (x % 15 === 2 && z % 15 === 2) {
        city.type[idx] = TILE.PARK;
        city.level[idx] = 1;
      } else if (x % 20 === 7 && z % 20 === 7) {
        city.type[idx] = TILE.SCHOOL;
        city.level[idx] = 1;
      } else if (x % 20 === 12 && z % 20 === 12) {
        city.type[idx] = TILE.TRANSIT;
        city.level[idx] = 1;
      } else if (x < 95 && drCount < 1400) {
        city.type[idx] = TILE.DENSE_RES;
        city.level[idx] = 4;
        drCount++;
      } else if (dcCount < 900) {
        city.type[idx] = TILE.DENSE_COM;
        city.level[idx] = 4;
        dcCount++;
      }
    }
  }

  // Add a subway trunk line along z=30 across the city
  for (let x = 15; x <= 135; x++) {
    const idx = idxAt(x, 30);
    city.under[idx] = x % 15 === 0 ? TILE.SUBWAY_STATION : TILE.SUBWAY_TUNNEL;
  }

  let turbines = 0;
  let towers = 0;
  for (let z = 2; z <= 7; z++) {
    for (let x = 5; x <= 154; x++) {
      if (water(x, z) || rugged(x, z)) continue;
      const idx = idxAt(x, z);
      if (turbines < 350) {
        city.type[idx] = TILE.POWER;
        city.level[idx] = 1;
        turbines++;
      } else if (towers < 200) {
        city.type[idx] = TILE.WATER;
        city.level[idx] = 1;
        towers++;
      }
    }
  }

  city.refresh();
  const popBefore = city.stats.pop;
  assert.ok(popBefore > 800_000, `Initial dense pop=${popBefore}`);
  assert.ok(
    city.stats.riders > 10_000,
    `Expected substantial transit riders, got ${city.stats.riders}`,
  );
  assert.ok(city.stats.net > 50_000, `Large city net=${city.stats.net}`);

  for (let m = 0; m < 48; m++) city.tick();

  assert.ok(city.stats.pop > 1_000_000, `Expected >1M pop after growth, got ${city.stats.pop}`);
  assert.ok(city.stats.pop > popBefore, 'Expected functioning growth at megacity scale');
  assert.ok(city.stats.net > 80_000, `Expected lots of money at scale, net=${city.stats.net}`);
});
