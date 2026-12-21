import { hash } from '../../shared/world.ts';

// Most of the skyline is a mix of shorter towers. Only mature sites in the
// top tail can become landmarks, and only the highest draw in a 5x5 area wins.
export function towerHeight(x: number, z: number, level: number, area = 1): number {
  const rank = hash(x, z, 879);
  if (level === 5 && rank > 0.972 && localPeak(x, z, rank)) {
    const bonus = hash(x, z, 880);
    if (area === 4) return 10.4 + bonus * 1.3;
    if (area === 2) return 8.4 + bonus * 1.2;
    return 6.62 + bonus * 0.56;
  }
  const base = [0, 1.28, 1.93, 2.59, 3.26, 3.92][level];
  const size = area === 4 ? 1.26 : area === 2 ? 1.16 : 1;
  return base * size * (0.74 + 0.31 * rank + 0.28 * rank ** 5);
}
function localPeak(x: number, z: number, rank: number): boolean {
  for (let dz = -2; dz <= 2; dz++)
    for (let dx = -2; dx <= 2; dx++) {
      if (hash(x + dx, z + dz, 879) > rank) return false;
    }
  return true;
}
