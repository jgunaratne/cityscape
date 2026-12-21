import { N, terrainOf } from '../../shared/world.ts';
import type { Terrain } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';

export interface PierCity {
  type: ArrayLike<number>;
  terrain?: Terrain;
  terrainId?: string;
}

const DECK = 0xa88255;
const RAIL = 0x8a643d;
const PILING = 0x5c3e25;
const BOLLARD = 0x3b4856;
const PAVILION_ROOF = 0x2c6e78;
const CREAM = 0xf6edd9;

export function pier(
  b: RecipeBuilder,
  city: PierCity,
  x: number,
  z: number,
  lod: number,
): void {
  const { water } = terrainOf(city);
  const links = (nx: number, nz: number): boolean => {
    if (nx < 0 || nx >= N || nz < 0 || nz >= N) return false;
    return city.type[nz * N + nx] === 48 || !water(nx, nz);
  };
  const east = links(x + 1, z);
  const west = links(x - 1, z);
  const south = links(x, z + 1);
  const north = links(x, z - 1);
  const linkCount = Number(east) + Number(west) + Number(south) + Number(north);

  // Heavy timber boardwalk deck spanning full tile at y = 0.08.
  b.add('wood', x, 0.08, z, 1.0, 0.055, 1.0, DECK);

  // Four corner timber pilings descending below the water surface.
  if (lod < 2) {
    for (const dx of [-0.4, 0.4]) {
      for (const dz of [-0.4, 0.4]) {
        b.add('cylinder', x + dx, -0.14, z + dz, 0.065, 0.46, 0.065, PILING);
      }
    }
    // Perimeter wooden railings on open-water sides only.
    if (!north) {
      b.box(x, 0.175, z - 0.47, 0.98, 0.03, 0.032, RAIL);
      for (const dx of [-0.44, 0, 0.44]) b.box(x + dx, 0.135, z - 0.47, 0.03, 0.09, 0.03, PILING);
    }
    if (!south) {
      b.box(x, 0.175, z + 0.47, 0.98, 0.03, 0.032, RAIL);
      for (const dx of [-0.44, 0, 0.44]) b.box(x + dx, 0.135, z + 0.47, 0.03, 0.09, 0.03, PILING);
    }
    if (!west) {
      b.box(x - 0.47, 0.175, z, 0.032, 0.03, 0.98, RAIL);
      for (const dz of [-0.44, 0, 0.44]) b.box(x - 0.47, 0.135, z + dz, 0.03, 0.09, 0.03, PILING);
    }
    if (!east) {
      b.box(x + 0.47, 0.175, z, 0.032, 0.03, 0.98, RAIL);
      for (const dz of [-0.44, 0, 0.44]) b.box(x + 0.47, 0.135, z + dz, 0.03, 0.09, 0.03, PILING);
    }

    // Harbor lamp post every other tile along the pier.
    if ((x + z) % 2 === 0) {
      const lx = !west ? x - 0.38 : !east ? x + 0.38 : x - 0.34;
      const lz = !north ? z - 0.38 : !south ? z + 0.38 : z - 0.34;
      b.add('cylinder', lx, 0.25, lz, 0.028, 0.32, 0.028, BOLLARD);
      b.add('lamp', lx, 0.43, lz, 0.055, 0.055, 0.055, 0xffd57a);
    }
  }

  // Outer pier tip gets a charming coastal gazebo pavilion.
  if (linkCount <= 1 && lod < 2) {
    for (const dx of [-0.26, 0.26]) {
      for (const dz of [-0.26, 0.26]) {
        b.box(x + dx, 0.26, z + dz, 0.045, 0.32, 0.045, CREAM);
      }
    }
    b.add('roof', x, 0.49, z, 0.72, 0.18, 0.72, PAVILION_ROOF);
    b.add('lamp', x, 0.39, z, 0.05, 0.05, 0.05, 0xffe49c);
  } else if (lod === 0 && (x + z) % 3 === 1) {
    // Timber bench + mooring cleat.
    b.box(x, 0.135, z, 0.24, 0.04, 0.1, RAIL);
    b.add('cylinder', x + 0.32, 0.13, z + 0.32, 0.045, 0.08, 0.045, BOLLARD);
  }
}
