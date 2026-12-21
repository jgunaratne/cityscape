import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');

function walkJs(dir: string): string[] {
  const out: string[] = [];
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walkJs(full));
    else if (entry.name.endsWith('.ts') && !entry.name.endsWith('.d.ts')) out.push(full);
  }
  return out.sort();
}

const IMPORT_RE =
  /(?:^|\n)\s*(?:import|export)\s+(?!type\b)(?:[^'"]*?\s+from\s+)?['"]([^'"]+)['"]|\bimport\(\s*['"]([^'"]+)['"]\s*\)/g;

function importsOf(file: string): string[] {
  const src = readFileSync(file, 'utf8');
  const specs: string[] = [];
  for (const m of src.matchAll(IMPORT_RE)) specs.push(m[1] || m[2]);
  return specs;
}

function resolveLocal(fromFile: string, spec: string): string | null {
  if (!spec.startsWith('.')) return null;
  const target = resolve(dirname(fromFile), spec);
  return target.endsWith('.ts') && existsSync(target) ? target : null;
}

function transitive(entryFiles: string[]): {
  seen: Set<string>;
  externals: Map<string, string[]>;
} {
  const seen = new Set<string>();
  const stack: string[] = [...entryFiles];
  const externals = new Map<string, string[]>();
  while (stack.length) {
    const file = stack.pop()!;
    if (seen.has(file)) continue;
    seen.add(file);
    for (const spec of importsOf(file)) {
      const local = resolveLocal(file, spec);
      if (local) {
        stack.push(local);
      } else if (!spec.startsWith('.')) {
        let list = externals.get(spec);
        if (!list) {
          list = [];
          externals.set(spec, list);
        }
        list.push(relative(ROOT, file));
      }
    }
  }
  return { seen, externals };
}

test('src/ and server/ have no circular imports', () => {
  const files = [...walkJs(join(ROOT, 'src')), ...walkJs(join(ROOT, 'server'))];
  const state = new Map<string, number>(); // 1 = visiting, 2 = done
  const stack: string[] = [];
  const cycles: string[] = [];

  function visit(file: string): void {
    state.set(file, 1);
    stack.push(file);
    for (const spec of importsOf(file)) {
      const next = resolveLocal(file, spec);
      if (!next) continue;
      const s = state.get(next);
      if (s === 1) {
        const idx = stack.indexOf(next);
        cycles.push([...stack.slice(idx), next].map((f) => relative(ROOT, f)).join(' -> '));
      } else if (!s) {
        visit(next);
      }
    }
    stack.pop();
    state.set(file, 2);
  }

  for (const f of files) if (!state.get(f)) visit(f);
  assert.deepEqual(cycles, []);
});

test('client and shared modules never import from server/', () => {
  const violations: string[] = [];
  const serverDir = join(ROOT, 'server') + '/';
  for (const file of walkJs(join(ROOT, 'src'))) {
    for (const spec of importsOf(file)) {
      const target = resolveLocal(file, spec);
      if (target && target.startsWith(serverDir)) {
        violations.push(`${relative(ROOT, file)} -> ${spec}`);
      }
    }
  }
  assert.deepEqual(violations, []);
});

test('simulation, shared layer, and server never depend on three or DOM globals', () => {
  const sharedDir = join(ROOT, 'src', 'shared');
  const simEntry = existsSync(join(sharedDir, 'sim.ts'))
    ? walkJs(sharedDir)
    : [join(ROOT, 'src', 'sim.ts')];
  const serverFiles = walkJs(join(ROOT, 'server'));
  const { seen, externals } = transitive([...simEntry, ...serverFiles]);
  assert.deepEqual(externals.get('three') || [], [], 'three leaked into sim/shared/server');
  assert.deepEqual(externals.get('lucide') || [], [], 'lucide leaked into sim/shared/server');

  const domViolations: string[] = [];
  for (const file of seen) {
    const src = readFileSync(file, 'utf8');
    if (/\b(?:document|window)\./.test(src)) {
      domViolations.push(relative(ROOT, file));
    }
  }
  assert.deepEqual(domViolations, []);
});

test('world.ts exposes no mutable live terrain bindings', () => {
  const candidate = existsSync(join(ROOT, 'src', 'shared', 'world.ts'))
    ? join(ROOT, 'src', 'shared', 'world.ts')
    : join(ROOT, 'src', 'world.ts');
  const src = readFileSync(candidate, 'utf8');
  assert.doesNotMatch(src, /\bexport\s+let\b/);
  assert.doesNotMatch(src, /\bselectRenderTerrain\b/);
});

test('production code outside sim.ts does not reach into city._* private fields', () => {
  const files = [...walkJs(join(ROOT, 'src')), ...walkJs(join(ROOT, 'server'))];
  const violations: string[] = [];
  for (const file of files) {
    const rel = relative(ROOT, file);
    if (rel === 'src/sim.ts' || rel === 'src/shared/sim.ts') continue;
    const lines = readFileSync(file, 'utf8').split('\n');
    lines.forEach((line, idx) => {
      if (/\bcity\._\w+/.test(line)) violations.push(`${rel}:${idx + 1}: ${line.trim()}`);
    });
  }
  assert.deepEqual(violations, []);
});
