import test from 'node:test';
import assert from 'node:assert/strict';
import { City, N, TILE, TOOLS } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';
const { water, rugged } = terrainFor();
import { siteTiles, wholeSite, siteCost, sizesFor } from '../src/shared/sites.ts';
import { densities, housing, employment } from '../src/shared/zoning.ts';
import { makeChunk } from '../src/render/models.ts';
import { footprint } from '../src/ui/map.ts';
import { generateCandidates, planTurn } from '../server/ai/planner.ts';
import { planDistrict } from '../server/ai/district.ts';

const idxAt = (x: number, z: number): number => z * N + x;

function findFlatPatch(city: City, w: number, h: number): { x: number; z: number } {
  for (let z = 4; z < N - h - 4; z++) {
    for (let x = 4; x < N - w - 4; x++) {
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

function findDryTile(city: City): number {
  const { x, z } = findFlatPatch(city, 1, 1);
  return idxAt(x, z);
}

function findWaterTile(city: City): number {
  for (let z = 2; z < N - 2; z++) {
    for (let x = 2; x < N - 2; x++) {
      const idx = idxAt(x, z);
      if (city.type[idx] === 0 && water(x, z) && !rugged(x, z)) return idx;
    }
  }
  throw new Error('No clear water tile found');
}

function developZones(city: City, anchorX: number, anchorZ: number, lots: number[]): void {
  const roadTile = idxAt(anchorX, anchorZ);
  if (city.type[roadTile] === TILE.CLEAR) {
    assert.equal(city.build(TILE.ROAD, [roadTile]).error, '');
  }
  if (city.stats.power < 10000) {
    assert.equal(city.build(TILE.POWER, [idxAt(anchorX + 1, anchorZ)]).error, '');
  }
  if (city.stats.water < 10000) {
    assert.equal(city.build(TILE.WATER, [idxAt(anchorX + 2, anchorZ)]).error, '');
  }
  for (let m = 0; m < 4; m++) city.tick();
  for (const idx of lots) {
    assert.ok(city.level[idx] >= 1, `Expected lot ${idx} to develop`);
  }
}

test('Road auto-clears entire multi-tile sites and developed lots, skips vacant zones, and undo restores all', () => {
  const city = new City(false);
  city.money = 100000;
  const { x, z } = findFlatPatch(city, 14, 14);

  // Build 3x3 coal plant, adjacent vacant COM, and a developed RES lot
  const coalAnchor = idxAt(x + 2, z + 2);
  const coalTiles = siteTiles(coalAnchor, 3);
  assert.equal(city.build(TILE.COAL, coalAnchor, 3).error, '');

  const vacantCom = idxAt(x + 5, z + 3);
  assert.equal(city.build(TILE.COM, [vacantCom]).error, '');

  const matureRes = idxAt(x + 1, z + 7);
  assert.equal(city.build(TILE.RES, [matureRes]).error, '');
  developZones(city, x, z + 8, [matureRes]);

  // Drag road across 2 tiles of the 3x3 coal plant and the vacant COM tile
  const roadPath = [idxAt(x + 3, z + 3), idxAt(x + 4, z + 3), vacantCom];
  const q = city.quote(TILE.ROAD, roadPath);
  assert.equal(q.error, '');
  assert.deepEqual(q.tiles, roadPath);
  assert.equal(q.cleared.length, 9);
  for (const t of coalTiles) assert.ok(q.cleared.includes(t));
  assert.ok(!q.cleared.includes(vacantCom));
  assert.equal(q.cost, 3 * TOOLS[TILE.ROAD].cost + 9 * TOOLS[TILE.CLEAR].cost);

  const moneyBeforeRoad = city.money;
  const res = city.build(TILE.ROAD, roadPath);
  assert.equal(res.error, '');
  assert.equal(res.cost, q.cost);
  assert.equal(city.money, moneyBeforeRoad - q.cost);
  assert.equal(city.stats.coalPlants, 0);
  assert.equal(city.stats.power, 0);
  for (const t of coalTiles) {
    assert.equal(city.site[t], 0);
    if (roadPath.includes(t)) {
      assert.equal(city.type[t], TILE.ROAD);
    } else {
      assert.equal(city.type[t], TILE.CLEAR);
      assert.equal(city.level[t], 0);
    }
  }
  assert.equal(city.type[vacantCom], TILE.ROAD);

  // Save/load validates cleanly after partial-intersection auto-clear
  const reloaded = City.load(city.save());
  assert.equal(reloaded.stats.coalPlants, 0);

  // Undo restores entire 3x3 coal plant, vacant COM, and refunds full cost
  assert.equal(city.undo(), true);
  assert.equal(city.money, moneyBeforeRoad);
  assert.equal(city.stats.coalPlants, 1);
  assert.equal(city.stats.power, 24000);
  assert.deepEqual(wholeSite(city, coalAnchor), coalTiles);
  assert.equal(city.type[vacantCom], TILE.COM);
  assert.equal(city.level[vacantCom], 0);

  // Avenue over mature RES auto-clears and charges clear fee; undo restores level
  const qAve = city.quote(TILE.AVENUE, [matureRes]);
  assert.equal(qAve.error, '');
  assert.deepEqual(qAve.cleared, [matureRes]);
  assert.equal(qAve.cost, TOOLS[TILE.AVENUE].cost + TOOLS[TILE.CLEAR].cost);
  const popBeforeAve = city.stats.pop;
  assert.equal(city.build(TILE.AVENUE, [matureRes]).error, '');
  assert.equal(city.type[matureRes], TILE.AVENUE);
  assert.equal(city.stats.pop, 0);
  assert.equal(city.undo(), true);
  assert.equal(city.type[matureRes], TILE.RES);
  assert.equal(city.stats.pop, popBeforeAve);

  // Elevated freeway passes over a 1x1 park without clearing, but auto-clears a 2x2 civic site
  const parkTile = idxAt(x + 8, z + 2);
  assert.equal(city.build(TILE.PARK, [parkTile]).error, '');
  const qOverPark = city.quote(TILE.ELEVATED_FREEWAY, [parkTile]);
  assert.equal(qOverPark.error, '');
  assert.deepEqual(qOverPark.cleared, []);
  assert.equal(qOverPark.cost, TOOLS[TILE.ELEVATED_FREEWAY].cost);
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [parkTile]).error, '');
  assert.equal(city.stats.parks, 1);
  assert.equal(city.type[parkTile], TILE.PARK);
  assert.equal(city.over[parkTile], TILE.ELEVATED_FREEWAY);

  const hallAnchor = idxAt(x + 8, z + 6);
  const hallTiles = siteTiles(hallAnchor, 2);
  assert.equal(city.build(TILE.PARK, [hallAnchor], 2).error, '');
  assert.equal(city.quote(TILE.ELEVATED_FREEWAY, [hallAnchor]).cleared.length, 4);
  assert.ok(city.undo());
  assert.equal(city.build(TILE.CITY_HALL, hallAnchor, 2).error, '');
  const qOverHall = city.quote(TILE.ELEVATED_FREEWAY, [hallAnchor]);
  assert.equal(qOverHall.error, '');
  assert.equal(qOverHall.cleared.length, 4);
  assert.equal(qOverHall.cost, TOOLS[TILE.ELEVATED_FREEWAY].cost + 4 * TOOLS[TILE.CLEAR].cost);
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [hallAnchor]).error, '');
  assert.equal(city.stats.civicCount, 0);
  assert.equal(city.over[hallAnchor], TILE.ELEVATED_FREEWAY);
  for (const t of hallTiles) {
    assert.equal(city.type[t], TILE.CLEAR);
    assert.equal(city.site[t], 0);
  }
  assert.equal(city.undo(), true);
  assert.equal(city.stats.civicCount, 1);
  assert.equal(city.over[hallAnchor], 0);
  assert.deepEqual(wholeSite(city, hallAnchor), hallTiles);
});

test('Cost preview quotes bridges, overpasses, site sizes, rezoning, and auto-clear fees accurately', () => {
  const city = new City(false);
  city.money = 100000;
  const { x, z } = findFlatPatch(city, 12, 12);
  const wIdx = findWaterTile(city);

  // Water bridge quotes
  assert.equal(city.quote(TILE.ROAD, [wIdx]).cost, 25);
  assert.equal(city.quote(TILE.ONE_WAY, [wIdx]).cost, 25);
  assert.equal(city.quote(TILE.AVENUE, [wIdx]).cost, 50);
  assert.equal(city.quote(TILE.FREEWAY, [wIdx]).cost, 100);
  assert.equal(city.quote(TILE.RAIL, [wIdx]).cost, 40);
  assert.equal(city.quote(TILE.HIGH_SPEED, [wIdx]).cost, 170);

  // Road/rail overpass crossing quote (60 overpass + tool cost)
  const railLine = footprint(TILE.RAIL, idxAt(x + 2, z), idxAt(x + 2, z + 4));
  assert.equal(city.build(TILE.RAIL, railLine).error, '');
  const roadCross = footprint(TILE.ROAD, idxAt(x, z + 2), idxAt(x + 4, z + 2));
  const qCross = city.quote(TILE.ROAD, roadCross);
  assert.equal(qCross.error, '');
  assert.equal(qCross.cost, 4 * 10 + (60 + 10));
  assert.equal(city.build(TILE.ROAD, roadCross).cost, qCross.cost);

  // Site size quotes
  const anchor = idxAt(x + 6, z + 4);
  assert.equal(city.quote(TILE.COAL, anchor, 3).cost, 750);
  assert.equal(city.quote(TILE.COAL, anchor, 4).cost, 1000);
  assert.equal(city.quote(TILE.NUCLEAR, anchor, 3).cost, 3500);
  assert.equal(city.quote(TILE.NUCLEAR, anchor, 4).cost, 4667);
  assert.equal(city.quote(TILE.PARK, anchor, 1).cost, 30);
  assert.equal(city.quote(TILE.PARK, anchor, 2).cost, 60);
  assert.equal(city.quote(TILE.PARK, anchor, 3).cost, 90);

  // Rezoning quote charges only target zone cost with zero clear fee
  const lot = idxAt(x + 1, z + 1);
  assert.equal(city.build(TILE.RES, [lot]).error, '');
  const qRezone = city.quote(TILE.MED_RES, [lot]);
  assert.equal(qRezone.error, '');
  assert.deepEqual(qRezone.cleared, []);
  assert.equal(qRezone.cost, TOOLS[TILE.MED_RES].cost);

  // Auto-clear quote includes demolition cost even when unaffordable
  const stadiumAnchor = idxAt(x + 6, z + 6);
  assert.equal(city.build(TILE.STADIUM, stadiumAnchor, 4).error, '');
  city.money = 89; // Road (10) + 16*5 clear (80) = 90
  const qTooExpensive = city.quote(TILE.ROAD, [stadiumAnchor]);
  assert.equal(qTooExpensive.cost, 90);
  assert.match(qTooExpensive.error, /Insufficient funds/);
});

test('Funds protection and undo handle exact funds, deficits, auto-clear shortages, cap, and district reserves', () => {
  const city = new City(false);
  const { x, z } = findFlatPatch(city, 10, 10);

  // 1. Exact funds vs 1 dollar short
  const t0 = idxAt(x, z);
  city.money = TOOLS[TILE.PARK].cost - 1;
  const revBeforeFail = city.revision;
  assert.match(city.build(TILE.PARK, [t0]).error, /Insufficient funds/);
  assert.equal(city.type[t0], TILE.CLEAR);
  assert.equal(city.revision, revBeforeFail);
  assert.equal(city.undo(), false);

  city.money = TOOLS[TILE.PARK].cost;
  assert.equal(city.build(TILE.PARK, [t0]).error, '');
  assert.equal(city.money, 0);
  assert.equal(city.undo(), true);
  assert.equal(city.money, TOOLS[TILE.PARK].cost);

  // 2. Enough for road ($10) but not enough for road + 4x4 site auto-clear ($90)
  city.money = 5000;
  const stadiumAnchor = idxAt(x + 2, z + 2);
  assert.equal(city.build(TILE.STADIUM, stadiumAnchor, 4).error, '');
  city.money = 89;
  const failClear = city.build(TILE.ROAD, [stadiumAnchor]);
  assert.match(failClear.error, /Insufficient funds/);
  assert.equal(city.money, 89);
  assert.equal(city.type[stadiumAnchor], TILE.STADIUM);
  assert.equal(city.stats.civicCount, 1);

  // 3. Negative treasury blocks builds
  city.money = -25;
  assert.match(city.build(TILE.ROAD, [t0]).error, /Insufficient funds/);
  assert.equal(city.type[t0], TILE.CLEAR);

  // 4. Undo stack cap (MAX_UNDO = 50)
  const capCity = new City(false);
  capCity.money = 100000;
  const { x: cx, z: cz } = findFlatPatch(capCity, 10, 10);
  for (let k = 0; k < 52; k++) {
    const tile = idxAt(cx + (k % 8), cz + Math.floor(k / 8));
    assert.equal(capCity.build(TILE.ROAD, [tile]).error, '');
  }
  let undone = 0;
  while (capCity.undo()) undone++;
  assert.equal(undone, 50);

  // 5. buildDistrict reserve protection and atomic undo
  const dCity = new City(true);
  dCity.money = 10000;
  const { x: dx, z: dz } = findFlatPatch(dCity, 4, 4);
  const anchorRoad = idxAt(dx, dz);
  assert.equal(dCity.build(TILE.ROAD, [anchorRoad]).error, '');
  const plan = {
    name: 'Test Reserve District',
    anchors: [anchorRoad],
    actions: [{ tool: TILE.PARK, indices: [idxAt(dx + 1, dz)] }],
    cost: TOOLS[TILE.PARK].cost,
    reserve: 500,
    blocks: 1,
  };
  dCity.money = plan.cost + plan.reserve - 1;
  assert.match(dCity.buildDistrict(plan).error, /reserve/);
  assert.equal(dCity.type[plan.actions[0].indices[0]], TILE.CLEAR);
});

test('Up/down rezoning and mixed-use zoning rules, capacities, and blockers work accurately', () => {
  const city = new City(false);
  city.money = 200000;
  const { x, z } = findFlatPatch(city, 12, 10);
  const roadTile = idxAt(x, z);
  assert.equal(city.build(TILE.ROAD, [roadTile]).error, '');
  assert.equal(city.build(TILE.NUCLEAR, [idxAt(x + 4, z)], 3).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x + 1, z)]).error, '');

  // Same-group up/down rezoning works across all 4 groups
  const lot = idxAt(x, z + 1);
  for (const uses of Object.values(densities)) {
    assert.equal(city.build(uses[0], [lot]).error, '');
    assert.equal(city.build(uses[1], [lot]).error, '');
    assert.equal(city.type[lot], uses[1]);
    assert.equal(city.build(uses[2], [lot]).error, '');
    assert.equal(city.type[lot], uses[2]);
    assert.equal(city.build(uses[1], [lot]).error, '');
    assert.equal(city.type[lot], uses[1]);
    assert.equal(city.build(uses[0], [lot]).error, '');
    assert.equal(city.type[lot], uses[0]);
    assert.equal(city.build(TILE.CLEAR, [lot]).error, '');
  }

  // RES and COM can rezone into any MIXED density, but IND cannot and MIXED cannot revert to R/C/I
  for (const src of [
    TILE.RES,
    TILE.MED_RES,
    TILE.DENSE_RES,
    TILE.COM,
    TILE.MED_COM,
    TILE.DENSE_COM,
  ]) {
    assert.equal(city.build(src, [lot]).error, '');
    assert.equal(city.build(TILE.MED_MIXED, [lot]).error, '');
    assert.equal(city.type[lot], TILE.MED_MIXED);
    for (const blocked of [TILE.RES, TILE.COM, TILE.IND]) {
      assert.match(city.build(blocked, [lot]).error, /occupied/);
    }
    assert.equal(city.build(TILE.CLEAR, [lot]).error, '');
  }

  for (const ind of [TILE.IND, TILE.MED_IND, TILE.DENSE_IND]) {
    assert.equal(city.build(ind, [lot]).error, '');
    for (const mix of densities[TILE.MIXED]) {
      assert.match(city.build(mix, [lot]).error, /occupied/);
    }
    assert.equal(city.build(TILE.CLEAR, [lot]).error, '');
  }

  // Same-type rezone, cross-R/C/I rezone, and elevated-freeway-covered rezone are rejected
  assert.equal(city.build(TILE.RES, [lot]).error, '');
  assert.match(city.build(TILE.RES, [lot]).error, /occupied/);
  assert.match(city.build(TILE.COM, [lot]).error, /occupied/);
  assert.match(city.build(TILE.IND, [lot]).error, /occupied/);
  assert.equal(city.build(TILE.ELEVATED_FREEWAY, [lot]).error, '');
  assert.equal(city.type[lot], TILE.CLEAR);
  assert.match(city.build(TILE.MED_RES, [lot]).error, /occupied/);
  assert.equal(city.build(TILE.CLEAR, [lot]).error, ''); // clears elevated freeway

  // Down-zoning a mature DENSE_RES resets development and caps future population at single-family
  assert.equal(city.build(TILE.DENSE_RES, [lot]).error, '');
  for (let m = 0; m < 4; m++) city.tick();
  assert.ok(city.stats.pop >= 140);
  const denseLevel = city.level[lot];
  assert.equal(city.build(TILE.RES, [lot]).error, '');
  assert.equal(city.level[lot], 0);
  assert.equal(city.stats.pop, 0);
  assert.equal(city.undo(), true);
  assert.equal(city.type[lot], TILE.DENSE_RES);
  assert.equal(city.level[lot], denseLevel);
  assert.equal(city.build(TILE.RES, [lot]).error, '');
  for (let m = 0; m < 4; m++) city.tick();
  assert.ok(city.level[lot] >= 1);
  assert.ok(city.stats.pop > 0 && city.stats.pop <= 6);
  assert.equal(city.build(TILE.CLEAR, [lot]).error, '');

  // Mixed-use densities yield both residents and commercial jobs with zero industrial jobs
  let prevTotal = 0;
  for (const mix of densities[TILE.MIXED]) {
    assert.equal(city.build(mix, [lot]).error, '');
    for (let m = 0; m < 4; m++) city.tick();
    const lv: number = city.level[lot];
    assert.ok(lv >= 1);
    assert.equal(city.stats.pop, housing[mix][lv]);
    assert.equal(city.stats.cJobs, employment[mix][lv]);
    assert.equal(city.stats.iJobs, 0);
    assert.ok(city.stats.pop + city.stats.cJobs > prevTotal);
    prevTotal = city.stats.pop + city.stats.cJobs;
    assert.equal(city.build(TILE.CLEAR, [lot]).error, '');
  }
});

test('New 4x4 power plants and all 8 civic buildings enforce sizes, output, upkeep, jobs, and happiness', () => {
  // 4x4 Coal vs 4x4 Nuclear plants
  for (const [plant, expectedCost, expectedPower, expectedUpkeep] of [
    [TILE.COAL, 1000, 32000, 160],
    [TILE.NUCLEAR, 4667, 135000, 467],
  ]) {
    const city = new City(false);
    city.money = 20000;
    const { x, z } = findFlatPatch(city, 10, 10);
    const anchor = idxAt(x + 2, z + 2);

    assert.deepEqual(sizesFor(plant), [3, 4]);
    assert.match(city.quote(plant, anchor, 1).error, /valid site size/);
    assert.match(city.quote(plant, anchor, 2).error, /valid site size/);
    assert.equal(siteCost(TOOLS[plant], 4), expectedCost);

    const built = city.build(plant, anchor, 4);
    assert.equal(built.error, '');
    assert.equal(built.tiles.length, 16);
    assert.equal(built.cost, expectedCost);
    assert.equal(city.stats.power, expectedPower);
    assert.equal(city.stats.expenses, expectedUpkeep);
    assert.equal(plant === TILE.COAL ? city.stats.coalPlants : city.stats.nuclearPlants, 1);
    assert.deepEqual(wholeSite(city, built.tiles[15]), built.tiles);

    // Chunks render without errors
    const chunk = makeChunk(city, Math.floor((x + 2) / 8) * 8, Math.floor((z + 2) / 8) * 8, 0);
    assert.ok(chunk.data);

    // Demolition of any tile clears all 16 tiles; undo restores
    assert.equal(city.build(TILE.CLEAR, [built.tiles[15]]).tiles.length, 16);
    assert.equal(city.stats.power, 0);
    assert.equal(city.undo(), true);
    assert.equal(city.stats.power, expectedPower);
  }

  // Coal 4x4 causes local smog near housing while Nuclear 4x4 does not
  const smogCity = new City(false);
  smogCity.money = 50000;
  const { x: sx, z: sz } = findFlatPatch(smogCity, 12, 12);
  smogCity.build(TILE.ROAD, [idxAt(sx, sz + 2)]);
  smogCity.build(TILE.WATER, [idxAt(sx + 1, sz + 2)]);
  smogCity.build(TILE.NUCLEAR, idxAt(sx + 4, sz + 2), 4);
  smogCity.build(TILE.RES, [idxAt(sx, sz + 1)]);
  for (let m = 0; m < 4; m++) smogCity.tick();
  const happyClean = smogCity.stats.happy;
  smogCity.build(TILE.CLEAR, [idxAt(sx + 4, sz + 2)]);
  smogCity.build(TILE.COAL, idxAt(sx + 4, sz + 2), 4);
  assert.ok(smogCity.stats.happy < happyClean);

  // All 8 civic buildings: exact sizes, wrong-size rejection, jobs, upkeep, happiness cap
  const expectedCivic = [
    [TILE.CITY_HALL, 2, 950, 80, 65],
    [TILE.HOSPITAL, 2, 1150, 190, 180],
    [TILE.FIRE, 2, 550, 80, 28],
    [TILE.POLICE, 2, 600, 85, 38],
    [TILE.LIBRARY, 2, 475, 55, 20],
    [TILE.MUSEUM, 3, 1200, 100, 95],
    [TILE.STADIUM, 4, 2100, 175, 330],
    [TILE.ZOO, 3, 1400, 130, 110],
  ];

  const c = new City(false);
  c.money = 50000;
  const { x: cx, z: cz } = findFlatPatch(c, 8, 8);
  const cAnchor = idxAt(cx, cz);
  const baseHappy = c.stats.happy;

  for (const [tool, size, cost, upkeep, jobs] of expectedCivic) {
    assert.deepEqual(sizesFor(tool), [size]);
    const wrongSize = size === 2 ? 3 : 2;
    assert.match(c.quote(tool, cAnchor, wrongSize).error, /valid site size/);

    const placed = c.build(tool, cAnchor, size);
    assert.equal(placed.error, '');
    assert.equal(placed.tiles.length, size * size);
    assert.equal(placed.cost, cost);
    assert.equal(c.stats.civicCount, 1);
    assert.equal(c.stats.cJobs, jobs);
    assert.equal(c.stats.expenses, upkeep);
    assert.equal(c.stats.happy, baseHappy + 1);

    const chunk = makeChunk(c, Math.floor(cx / 8) * 8, Math.floor(cz / 8) * 8, 0);
    assert.ok(chunk.data);

    // Clear from last tile removes whole footprint
    const lastTile = placed.tiles.at(-1);
    assert.ok(lastTile !== undefined);
    assert.equal(c.build(TILE.CLEAR, [lastTile]).tiles.length, size * size);
    assert.equal(c.stats.civicCount, 0);
    assert.equal(c.stats.cJobs, 0);
  }

  // Civic happiness bonus caps at +5 even with 6 civic buildings
  const { x: mx, z: mz } = findFlatPatch(c, 16, 12);
  for (let k = 0; k < 6; k++) {
    assert.equal(
      c.build(TILE.FIRE, idxAt(mx + (k % 3) * 3, mz + Math.floor(k / 3) * 3), 2).error,
      '',
    );
  }
  assert.equal(c.stats.civicCount, 6);
  assert.equal(c.stats.happy, baseHappy + 5);
});

test('Save and load preserve 4x4 plants, civic sites, mixed/medium zones, and reject corrupted sites', () => {
  const city = new City(false);
  city.money = 100000;
  const { x, z } = findFlatPatch(city, 18, 16);

  const nucAnchor = idxAt(x, z);
  const stadAnchor = idxAt(x + 5, z);
  const hallAnchor = idxAt(x + 10, z);
  const zooAnchor = idxAt(x + 13, z);

  assert.equal(city.build(TILE.NUCLEAR, nucAnchor, 4).error, '');
  assert.equal(city.build(TILE.STADIUM, stadAnchor, 4).error, '');
  assert.equal(city.build(TILE.CITY_HALL, hallAnchor, 2).error, '');
  assert.equal(city.build(TILE.ZOO, zooAnchor, 3).error, '');
  assert.equal(city.build(TILE.WATER, [idxAt(x, z + 5)]).error, '');
  assert.equal(city.build(TILE.ROAD, [idxAt(x + 1, z + 5), idxAt(x + 2, z + 5)]).error, '');

  const mixLot = idxAt(x + 1, z + 6);
  const medResLot = idxAt(x + 2, z + 6);
  const denseIndLot = idxAt(x + 3, z + 6);
  assert.equal(city.build(TILE.DENSE_MIXED, [mixLot]).error, '');
  assert.equal(city.build(TILE.MED_RES, [medResLot]).error, '');
  assert.equal(city.build(TILE.DENSE_IND, [denseIndLot]).error, '');

  // Advance 1 month so zones retain buildMonths > 0 before opening, then 3 more to develop
  city.tick();
  const midSaved = city.save();
  const midLoaded = City.load(midSaved);
  assert.deepEqual(midLoaded.buildMonths, city.buildMonths);
  assert.deepEqual(midLoaded.site, city.site);
  assert.deepEqual(midLoaded.stats, city.stats);

  for (let m = 0; m < 3; m++) city.tick();
  // Auto-clear one corner of City Hall with a road before final save
  assert.equal(city.build(TILE.ROAD, [hallAnchor]).error, '');

  const savedJson = city.save();
  const restored = City.load(savedJson);
  assert.deepEqual(restored.stats, city.stats);
  assert.deepEqual(restored.site, city.site);
  assert.deepEqual(restored.type, city.type);
  assert.deepEqual(restored.level, city.level);
  assert.equal(restored.stats.nuclearPlants, 1);
  assert.equal(restored.stats.power, 135000);
  assert.equal(restored.stats.civicCount, 2); // Stadium + Zoo after City Hall cleared
  assert.equal(wholeSite(restored, stadAnchor + 3 + 3 * N).length, 16);

  // Atomic demolition and undo still work after load
  assert.equal(restored.build(TILE.CLEAR, [stadAnchor + 3 + 3 * N]).tiles.length, 16);
  assert.equal(restored.stats.civicCount, 1);
  assert.equal(restored.undo(), true);
  assert.equal(restored.stats.civicCount, 2);

  // Corrupted site payloads must fail validation on load
  const badSiteCode = JSON.parse(savedJson);
  badSiteCode.site = [130, 1, 0, N * N - 1];
  assert.throws(() => City.load(JSON.stringify(badSiteCode)));

  const brokenStadium = City.load(savedJson);
  brokenStadium.site[stadAnchor + 1] = 0;
  assert.throws(() => City.load(brokenStadium.save()), /Incomplete campus footprint/);

  const missingCivicSite = City.load(savedJson);
  missingCivicSite.site[zooAnchor] = 0;
  assert.throws(() => City.load(missingCivicSite.save()), /Missing campus footprint/);
});

test('Nova planner and district builder never clear existing sites, silently rezone, or breach reserves', async () => {
  // 1. Planner never proposes clearing existing buildings or silently rezoning existing lots
  const city = new City(true);
  city.peak = 100000;
  city.money = 100000;

  const { candidates } = generateCandidates(city, { maxCandidates: 30 });
  assert.ok(candidates.length > 0);
  for (const cand of candidates) {
    assert.notEqual(cand.tool, TILE.CLEAR);
    const q = city.quote(cand.tool, cand.indices);
    assert.equal(q.error, '');
    assert.equal(q.cleared.length, 0, `Candidate ${cand.toolName} would auto-clear existing sites`);
    if (cand.tool === TILE.DENSE_RES || cand.tool === TILE.DENSE_COM) {
      for (const idx of cand.indices) {
        assert.equal(city.type[idx], TILE.CLEAR, 'Nova must not rezone existing occupied lots');
      }
    }
  }

  // 2. Gemini selection recheck rejects a choice that becomes auto-clearing before execution
  let pickCleared = false;
  const geminiRes = await planTurn(city, {
    enabled: true,
    apiKey: 'AIzaTestNovaProtectionKey12345',
    model: 'gemini-4-neon',
    silent: true,
    fetchImpl: async () => {
      const { candidates: cur } = generateCandidates(city, { maxCandidates: 20 });
      const roadCand = cur.find((c) => c.tool === TILE.ROAD);
      assert.ok(roadCand, 'Expected at least one road candidate');
      city.type[roadCand.indices[0]] = TILE.RES;
      city.level[roadCand.indices[0]] = 2;
      city.refresh();
      pickCleared = true;
      return {
        ok: true,
        status: 200,
        async json() {
          return {
            candidates: [
              {
                content: {
                  parts: [{ text: JSON.stringify({ optionId: roadCand.id, reason: 'Extend' }) }],
                },
              },
            ],
          };
        },
      };
    },
  });
  assert.equal(pickCleared, true);
  assert.equal(geminiRes.source, 'fallback');

  // 3. planDistrict rejects execution if site is modified after preview
  const dCity = new City(true);
  dCity.money = 50000;
  const dPlan = await planDistrict(dCity, 1, 'balanced');
  assert.ok('actions' in dPlan);
  assert.equal(dPlan.error, undefined);
  const firstAction = dPlan.actions.find((a) => a.tool !== TILE.ROAD);
  assert.ok(firstAction);
  const firstLot = firstAction.indices[0];
  assert.equal(dCity.build(TILE.PARK, [firstLot]).error, '');
  assert.match(dCity.buildDistrict(dPlan).error, /changed/i);

  // 4. Reserve funds guard blocks Nova when treasury is at or below reserve
  const lowCity = new City(true);
  lowCity.money = 300;
  const guarded = await planTurn(lowCity, { reserve: 300, silent: true });
  assert.equal(guarded.tool, null);
  assert.deepEqual(guarded.indices, []);
});
