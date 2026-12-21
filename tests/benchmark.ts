import { performance } from 'node:perf_hooks';
import { pathToFileURL } from 'node:url';
import { City, TILE, N } from '../src/shared/sim.ts';
import { terrainFor } from '../src/shared/world.ts';

const { water, rugged } = terrainFor();

export function buildMegacity() {
  const city = new City(false);
  city.money = 10_000_000;
  city.peak = 2_000_000;

  let dr = 0;
  let dc = 0;
  let ind = 0;

  for (let z = 10; z <= 64; z++) {
    for (let x = 8; x <= 150; x++) {
      if (water(x, z) || rugged(x, z)) continue;
      const idx = z * N + x;
      if (z % 5 === 0 || x % 5 === 0) {
        city.type[idx] = z % 20 === 0 ? TILE.AVENUE : TILE.ROAD;
        city.level[idx] = 1;
        if (z % 20 === 0 && x % 15 === 0) city.bus[idx] = TILE.BUS_STOP;
        if (x === 50 || x === 100) city.over[idx] = TILE.ELEVATED_FREEWAY;
      } else if (x % 15 === 2 && z % 15 === 2) {
        city.type[idx] = TILE.PARK;
        city.level[idx] = 1;
      } else if (x % 20 === 7 && z % 20 === 7) {
        city.type[idx] = TILE.SCHOOL;
        city.level[idx] = 1;
      } else if (x % 20 === 12 && z % 20 === 12) {
        city.type[idx] = TILE.TRANSIT;
        city.level[idx] = 1;
      } else if (x < 98 && dr < 1550) {
        city.type[idx] = TILE.DENSE_RES;
        city.level[idx] = 4 + (dr % 2);
        dr++;
      } else if (x < 138 && dc < 950) {
        city.type[idx] = TILE.DENSE_COM;
        city.level[idx] = 4 + (dc % 2);
        dc++;
      } else if (ind < 250) {
        city.type[idx] = TILE.IND;
        city.level[idx] = 3 + (ind % 3);
        ind++;
      }
    }
  }

  // East-West subway lines across map (including under water/rugged)
  for (const sz of [25, 45]) {
    for (let x = 10; x <= 145; x++) {
      const idx = sz * N + x;
      if (x % 15 === 0 && !water(x, sz) && !rugged(x, sz)) {
        city.under[idx] = TILE.SUBWAY_STATION;
      } else {
        city.under[idx] = TILE.SUBWAY_TUNNEL;
      }
    }
  }

  // Rail line along z=67
  for (let x = 12; x <= 140; x++) {
    if (water(x, 67) || rugged(x, 67)) continue;
    city.type[67 * N + x] = x % 20 === 0 ? TILE.TRAIN_STATION : TILE.RAIL;
    city.level[67 * N + x] = 1;
  }

  let turbines = 0;
  let towers = 0;
  for (let z = 2; z <= 7; z++) {
    for (let x = 4; x <= 155; x++) {
      if (water(x, z) || rugged(x, z)) continue;
      const idx = z * N + x;
      if (turbines < 420) {
        city.type[idx] = TILE.POWER;
        city.level[idx] = 1;
        turbines++;
      } else if (towers < 240) {
        city.type[idx] = TILE.WATER;
        city.level[idx] = 1;
        towers++;
      }
    }
  }

  city.refresh();
  return city;
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const city = buildMegacity();
  console.log(
    `Megacity initialized: pop=${city.stats.pop.toLocaleString()}, jobs=${city.stats.jobs.toLocaleString()}, ` +
      `happy=${city.stats.happy}%, traffic=${city.stats.traffic}%, riders=${city.stats.riders.toLocaleString()}, ` +
      `activeStops=${city.stats.activeStops}, net=$${city.stats.net.toLocaleString()}/mo`,
  );

  if (city.stats.pop < 1_000_000) {
    throw new Error(`Expected >= 1,000,000 pop for benchmark, got ${city.stats.pop}`);
  }

  for (let i = 0; i < 20; i++) {
    city.tick();
  }

  const TICKS = 200;
  const t0 = performance.now();
  for (let i = 0; i < TICKS; i++) {
    city.tick();
  }
  const elapsedMs = performance.now() - t0;
  const perTickMs = elapsedMs / TICKS;
  const ticksPerSec = (1000 / perTickMs).toFixed(1);

  city._topoHash = -1;
  const r0 = performance.now();
  city.refresh();
  const topoRecomputeMs = performance.now() - r0;

  const s0 = performance.now();
  const saved = city.save();
  const loaded = City.load(saved);
  const saveLoadMs = performance.now() - s0;

  console.log(
    `Benchmark (${TICKS} ticks on ${loaded.stats.pop.toLocaleString()} pop): ` +
      `total=${elapsedMs.toFixed(2)} ms, avg=${perTickMs.toFixed(3)} ms/tick (${ticksPerSec} ticks/s), ` +
      `topoRecompute=${topoRecomputeMs.toFixed(2)} ms, save+load=${saveLoadMs.toFixed(2)} ms (${saved.length} bytes)`,
  );
}
