import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Box3, Matrix4, Scene, Vector3 } from 'three';
import type { InstancedMesh } from 'three';
import { City, N, TILE } from '../src/shared/sim.ts';
import { Batches, Recipe, makeChunk } from '../src/render/models.ts';
import { skyscraper, skyscraperStyle } from '../src/render/buildings/skyscrapers.ts';
import { towerShapes } from '../src/render/buildings/towerShapes.ts';

interface TestRecipe {
  data: Record<string, { m: Float32Array; c: Float32Array } | undefined>;
}

interface TestBatches extends Batches {
  meshes: Record<string, InstancedMesh>;
}

const zones: readonly number[] = [TILE.DENSE_RES, TILE.DENSE_COM, TILE.DENSE_MIXED];

test('Only developed high-density lots get skyscrapers; neighboring towers differ across chunk seams', () => {
  for (const kind of Object.values(TILE)) {
    if (zones.includes(kind)) continue;
    for (let x = 72; x < 88; x++) assert.equal(skyscraperStyle('nyc', x, 96, kind, 5), null);
  }
  assert.equal(skyscraperStyle('azure', 79, 77, TILE.DENSE_COM, 5), null);
  for (const kind of zones) {
    const seen = new Set();
    for (let z = 64; z < 96; z++)
      for (let x = 64; x < 96; x++) {
        assert.equal(skyscraperStyle('nyc', x, z, kind, 0), null);
        const design = skyscraperStyle('nyc', x, z, kind, 5);
        if (!design) continue;
        seen.add(design);
        assert.equal(skyscraperStyle('nyc', x, z, kind, 3), design);
        for (const adjacent of zones) {
          assert.notEqual(skyscraperStyle('nyc', x + 1, z, adjacent, 4), design);
          assert.notEqual(skyscraperStyle('nyc', x, z + 1, adjacent, 4), design);
        }
      }
    assert.equal(seen.size, 12);
  }
});

test('Towers fit their plots, grow with development and retain their height on zoom', () => {
  const batches = new Batches(new Scene()) as unknown as TestBatches;
  const shapes = new Set<string>();
  const matrix = new Matrix4();
  const point = new Vector3();
  for (let z = 60; z < 74; z++)
    for (let x = 70; x < 84; x++) {
      const kind = zones[(x + z) % 3];
      const style = skyscraperStyle('sf', x, z, kind, 5);
      if (!style) continue;
      shapes.add(style);
      let previous = 0;
      for (let level = 1; level <= 5; level++) {
        if (skyscraperStyle('sf', x, z, kind, level) !== style) continue;
        let height = 0;
        for (const lod of [0, 1, 2]) {
          const recipe = new Recipe();
          skyscraper(recipe, style, x, z, kind, level, lod);
          batches.upload([recipe.pack()]);
          const bounds = new Box3();
          let count = 0;
          for (const [name, part] of Object.entries((recipe as unknown as TestRecipe).data)) {
            if (!part) continue;
            const mesh = batches.meshes[name];
            assert.equal(mesh.count, part.c.length / 3, name);
            count += mesh.count;
            const pos = mesh.geometry.attributes.position;
            for (let i = 0; i < mesh.count; i++) {
              mesh.getMatrixAt(i, matrix);
              assert.ok(matrix.determinant() > 0, `${style} ${name}`);
              for (let v = 0; v < pos.count; v++)
                bounds.expandByPoint(point.fromBufferAttribute(pos, v).applyMatrix4(matrix));
            }
          }
          assert.ok(bounds.min.x >= x - 0.5 && bounds.max.x <= x + 0.5, style);
          assert.ok(bounds.min.z >= z - 0.5 && bounds.max.z <= z + 0.5, style);
          assert.ok(Math.abs(bounds.min.y) < 0.001 && bounds.max.y < 9, style);
          if (lod === 0) height = bounds.max.y;
          assert.ok(Math.abs(bounds.max.y - height) < 0.38, `${style} lost its crown`);
          if (lod === 2) assert.ok(count <= 5, `${style} distant model has ${count} pieces`);
        }
        assert.ok(height > previous, style);
        previous = height;
      }
    }
  assert.equal(shapes.size, 12);
});

test('The four existing examples get varied skylines without modifying their saves', () => {
  const cities = JSON.parse(
    readFileSync(new URL('../src/shared/atlas.json', import.meta.url), 'utf8'),
  );
  for (const data of Object.values(cities)) {
    const city = City.load(JSON.stringify(data));
    const before = city.save();
    const designs = new Set();
    for (let i = 0; i < city.type.length; i++) {
      const style = skyscraperStyle(
        city.terrainId,
        i % N,
        Math.floor(i / N),
        city.type[i],
        city.level[i],
      );
      if (style) designs.add(style);
    }
    assert.ok(designs.size >= 10, city.name);
    assert.ok(city.center);
    const [x, z] = city.center.map((v) => v - (v % 8));
    const chunk = makeChunk(city, x, z, 0, true);
    assert.deepEqual(chunk.data, makeChunk(City.load(before), x, z, 0, true).data);
    assert.equal(city.save(), before);
  }
});

test('Curved and cut walls retain window coordinates, and distant glass uses cheaper meshes', () => {
  for (const geo of Object.values(towerShapes)) {
    const { uv, normal, position } = geo.attributes;
    assert.equal(uv.count, position.count);
    for (let i = 0; i < uv.count; i++) {
      if (Math.abs(normal.getY(i)) >= 0.5) continue;
      assert.ok(Math.abs(uv.getY(i) - position.getY(i) - 0.5) < 0.0001);
    }
  }
  assert.ok(towerShapes.twistGlassFar.index && towerShapes.twistGlass.index);
  assert.ok(towerShapes.twistGlassFar.index.count < towerShapes.twistGlass.index.count / 4);
  const c = new City(false);
  for (let i = 0; i < c.type.length; i++) {
    c.type[i] = zones[i % 3];
    c.level[i] = 5;
  }
  const chunk = makeChunk(c, 72, 72, 2) as unknown as TestRecipe;
  assert.ok(chunk.data.roundGlassFar && chunk.data.twistGlassFar);
  assert.equal(chunk.data.twistGlass, undefined);
});
