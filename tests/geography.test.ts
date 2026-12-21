import test from 'node:test';
import assert from 'node:assert/strict';
import { geography, geographies } from '../src/shared/geography.ts';

const N = 160;
const GRID_SIDE = N * 2 + 1;
const RUGGED_THRESHOLD = 0.04;
const IDS = ['nyc', 'sf', 'sea', 'la'];

const clamp = (v: number, min: number, max: number): number => Math.min(max, Math.max(min, v));
const smoothstep = (e0: number, e1: number, x: number): number => {
  const t = clamp((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
};

function buildWorldGrid(id: string) {
  const bankGrid = new Float32Array(GRID_SIDE * GRID_SIDE);
  const elevGrid = new Float32Array(GRID_SIDE * GRID_SIDE);
  const kindGrid = new Uint8Array(GRID_SIDE * GRID_SIDE);
  for (let iz = 0; iz < GRID_SIDE; iz++) {
    const z = iz * 0.5 - 0.5;
    for (let ix = 0; ix < GRID_SIDE; ix++) {
      const x = ix * 0.5 - 0.5;
      const { d, kind, h } = geography(id, x, z);
      const idx = iz * GRID_SIDE + ix;
      bankGrid[idx] = d;
      kindGrid[idx] = kind;
      if (d < 0.49) {
        const deep = kind === 2 ? -1.15 : -0.55;
        elevGrid[idx] = Math.max(deep, (d - 0.49) * 0.49);
      } else {
        elevGrid[idx] = h * smoothstep(0.4, 2.5, d);
      }
    }
  }
  const water = (x: number, z: number): boolean =>
    bankGrid[(z * 2 + 1) * GRID_SIDE + (x * 2 + 1)] < 0.39;
  const kindAt = (x: number, z: number): number => kindGrid[(z * 2 + 1) * GRID_SIDE + (x * 2 + 1)];
  const elevAt = (x: number, z: number): number => elevGrid[(z * 2 + 1) * GRID_SIDE + (x * 2 + 1)];
  const rugged = (x: number, z: number): boolean => {
    if (water(x, z)) return false;
    for (let dz = 0; dz <= 2; dz++) {
      for (let dx = 0; dx <= 2; dx++) {
        if (elevGrid[(z * 2 + dz) * GRID_SIDE + (x * 2 + dx)] > RUGGED_THRESHOLD) return true;
      }
    }
    return false;
  };
  return { water, kindAt, elevAt, rugged };
}

function segmentTiles(x1: number, z1: number, x2: number, z2: number): [number, number][] {
  const pts: [number, number][] = [];
  const dx = Math.sign(x2 - x1);
  const dz = Math.sign(z2 - z1);
  for (let x = x1, z = z1; ; ) {
    pts.push([x, z]);
    if (x === x2 && z === z2) break;
    if (x !== x2) x += dx;
    else if (z !== z2) z += dz;
  }
  return pts;
}

test('exports all four geographies with complete metadata schema', () => {
  assert.deepEqual(Object.keys(geographies).sort(), [...IDS].sort());
  for (const id of IDS) {
    const g = geographies[id];
    assert.equal(typeof g.name, 'string');
    assert.ok(g.name.length > 0);
    assert.equal(typeof g.description, 'string');
    assert.ok(g.description.length > 20);
    assert.equal(g.center.length, 2);
    assert.ok(Array.isArray(g.places) && g.places.length >= 4);
    for (const [label, px, pz, zoom] of g.places) {
      assert.equal(typeof label, 'string');
      assert.ok(px >= 0 && px < N && pz >= 0 && pz < N);
      assert.ok(zoom >= 0.28 && zoom <= 4.8);
    }
    assert.ok(Array.isArray(g.grids) && g.grids.length >= 4);
    for (const [x0, z0, x1, z1, sx, sz] of g.grids) {
      assert.ok(x0 >= 0 && x0 < x1 && x1 < N);
      assert.ok(z0 >= 0 && z0 < z1 && z1 < N);
      assert.ok(sx > 0 && sz > 0);
    }
    assert.ok(Array.isArray(g.roads) && g.roads.length >= 4);
    assert.ok(Array.isArray(g.rails) && g.rails.length >= 3);
    assert.equal(g.park.length, 4);
  }
  assert.throws(() => geography('unknown', 80, 80));
});

test('geography(id, x, z) contract, flat buildable terrain, safe margins, parks, and bridges', () => {
  for (const id of IDS) {
    const g = geographies[id];
    const grid = buildWorldGrid(id);

    // Sample half-tile invariants & count terrain categories
    let flatCount = 0;
    let safeMarginFlat = 0;
    let hillCount = 0;
    let waterCount = 0;
    let maxElev = 0;
    for (let z = 0; z < N; z++) {
      for (let x = 0; x < N; x++) {
        const res = geography(id, x, z);
        assert.ok(Number.isFinite(res.d) && Number.isFinite(res.h));
        assert.ok(res.kind === 1 || res.kind === 2 || res.kind === 3);
        assert.ok(res.h >= 0);
        if (res.d < 0.39) assert.equal(res.h, 0);

        if (grid.water(x, z)) {
          waterCount++;
        } else if (grid.rugged(x, z)) {
          hillCount++;
          maxElev = Math.max(maxElev, grid.elevAt(x, z));
        } else {
          flatCount++;
          if (x >= 10 && x <= 149 && z >= 10 && z <= 149) safeMarginFlat++;
        }
      }
    }

    assert.ok(flatCount >= 10000, `${id} needs ample flat land, got ${flatCount}`);
    assert.ok(safeMarginFlat >= 8000, `${id} needs safe-margin flat land, got ${safeMarginFlat}`);
    assert.ok(hillCount >= 800, `${id} needs distinct hill relief, got ${hillCount}`);
    assert.ok(waterCount >= 4000, `${id} needs substantial water, got ${waterCount}`);
    assert.ok(maxElev >= 2.5, `${id} needs recognizable elevation, got ${maxElev}`);

    // Center must be on flat land inside safe margin and near waterfront
    const [cx, cz] = g.center;
    assert.ok(cx >= 16 && cx <= 143 && cz >= 16 && cz <= 143);
    assert.equal(grid.water(cx, cz), false, `${id} center must be on land`);
    assert.equal(grid.rugged(cx, cz), false, `${id} center must be flat`);
    let nearWater = false;
    for (let dz = -12; dz <= 12; dz++) {
      for (let dx = -12; dx <= 12; dx++) {
        if (Math.hypot(dx, dz) <= 12 && grid.water(cx + dx, cz + dz)) nearWater = true;
      }
    }
    assert.ok(nearWater, `${id} center must be near waterfront`);

    // Park must be 100% flat buildable land
    const [px0, pz0, px1, pz1] = g.park;
    for (let z = pz0; z <= pz1; z++) {
      for (let x = px0; x <= px1; x++) {
        assert.equal(grid.water(x, z), false, `${id} park (${x},${z}) must not be water`);
        assert.equal(grid.rugged(x, z), false, `${id} park (${x},${z}) must be flat`);
      }
    }

    // All roads and rails must be flat/bridgeable with flat land endpoints, and include bridges
    let hasRoadBridge = false;
    let hasRailBridge = false;
    for (const [isRail, list] of [
      [false, g.roads],
      [true, g.rails],
    ] as const) {
      for (const [x1, z1, x2, z2] of list) {
        assert.ok(x1 === x2 || z1 === z2, `${id} route [${x1},${z1},${x2},${z2}] must be straight`);
        assert.equal(grid.water(x1, z1), false, `${id} endpoint (${x1},${z1}) on land`);
        assert.equal(grid.water(x2, z2), false, `${id} endpoint (${x2},${z2}) on land`);
        assert.equal(grid.rugged(x1, z1), false, `${id} endpoint (${x1},${z1}) flat`);
        assert.equal(grid.rugged(x2, z2), false, `${id} endpoint (${x2},${z2}) flat`);
        let sawWater = false;
        for (const [x, z] of segmentTiles(x1, z1, x2, z2)) {
          assert.equal(grid.rugged(x, z), false, `${id} route tile (${x},${z}) must not be rugged`);
          if (grid.water(x, z)) sawWater = true;
        }
        if (sawWater) {
          if (isRail) hasRailBridge = true;
          else hasRoadBridge = true;
        }
      }
    }
    assert.ok(hasRoadBridge, `${id} must have navigable cross-water road bridge`);
    assert.ok(hasRailBridge, `${id} must have navigable cross-water rail route`);

    // Grids should have plenty of flat buildable tiles
    for (const [x0, z0, x1, z1] of g.grids) {
      let flat = 0;
      let total = 0;
      for (let z = z0; z <= z1; z++) {
        for (let x = x0; x <= x1; x++) {
          total++;
          if (!grid.water(x, z) && !grid.rugged(x, z)) flat++;
        }
      }
      assert.ok(flat / total >= 0.55, `${id} grid [${x0},${z0},${x1},${z1}] too obstructed`);
    }
  }
});

test('distinctive geographical features of nyc, sf, sea, la', () => {
  // NYC: Manhattan surrounded by Hudson (west), East River (east), Harlem River (north), Harbor (south)
  const nyc = buildWorldGrid('nyc');
  assert.equal(nyc.water(65, 70), true);
  assert.equal(nyc.kindAt(65, 70), 1);
  assert.equal(nyc.water(95, 70), true);
  assert.equal(nyc.kindAt(95, 70), 1);
  assert.equal(nyc.water(78, 16), true);
  assert.equal(nyc.kindAt(78, 16), 1);
  assert.equal(nyc.water(70, 125), true);
  assert.equal(nyc.kindAt(70, 125), 2);
  assert.equal(nyc.water(80, 96), false); // Manhattan flat land
  assert.equal(nyc.water(40, 80), false); // New Jersey
  assert.equal(nyc.water(118, 110), false); // Brooklyn
  assert.equal(nyc.water(38, 132), false); // Staten Island

  // SF: Pacific west, Golden Gate strait with flat bridge corridor at x=47, SF Bay + Treasure Island, Marin north
  const sf = buildWorldGrid('sf');
  assert.equal(sf.water(15, 80), true);
  assert.equal(sf.kindAt(15, 80), 2);
  assert.equal(sf.water(47, 51), true); // Golden Gate Strait
  assert.equal(sf.water(47, 40), false); // Marin side of bridge
  assert.equal(sf.rugged(47, 40), false);
  assert.equal(sf.water(47, 62), false); // SF side of bridge
  assert.equal(sf.rugged(47, 62), false);
  assert.equal(sf.water(101, 69), false); // Treasure Island
  assert.equal(sf.water(132, 70), false); // Oakland / East Bay
  assert.equal(sf.rugged(55, 92), true); // Twin Peaks

  // SEA: Puget Sound, Elliott Bay, Ship Canal, Lake Union, Lake Washington + Mercer Island, West Seattle, Duwamish
  const sea = buildWorldGrid('sea');
  assert.equal(sea.water(38, 70), true);
  assert.equal(sea.kindAt(38, 70), 2); // Puget Sound
  assert.equal(sea.water(62, 86), true); // Elliott Bay
  assert.equal(sea.water(62, 56), true);
  assert.equal(sea.kindAt(62, 56), 1); // Salmon Bay / Ship Canal
  assert.equal(sea.water(80, 59), true);
  assert.equal(sea.kindAt(80, 59), 3); // Lake Union
  assert.equal(sea.water(120, 40), true);
  assert.equal(sea.kindAt(120, 40), 3); // Lake Washington
  assert.equal(sea.water(121, 94), false); // Mercer Island
  assert.equal(sea.water(52, 108), false); // West Seattle
  assert.equal(sea.water(68, 114), true);
  assert.equal(sea.kindAt(68, 114), 1); // Duwamish Waterway

  // LA: Santa Monica Bay, San Pedro Harbor + Terminal Island, LA River, northern mountains, flat basin
  const la = buildWorldGrid('la');
  assert.equal(la.water(12, 80), true);
  assert.equal(la.kindAt(12, 80), 2); // Santa Monica Bay
  assert.equal(la.water(68, 144), true);
  assert.equal(la.kindAt(68, 144), 2); // San Pedro Bay
  assert.equal(la.water(73, 134), false); // Terminal Island
  assert.equal(la.water(88, 66), true);
  assert.equal(la.kindAt(88, 66), 1); // LA River
  assert.equal(la.rugged(120, 16), true); // San Gabriel Mountains
  assert.equal(la.water(60, 70), false);
  assert.equal(la.rugged(60, 70), false); // Flat LA Basin
});
