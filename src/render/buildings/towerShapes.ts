import { BoxGeometry, CylinderGeometry } from 'three';

export const TWIST = Math.PI / 3;
export const TAPER = 0.32;
export const CUT = 0.28;

// A single instanced curtain wall per building. Keep the original box's UV
// seams and hard edges, so the window grid follows the four faces separately.
type SculptShape = 'twist' | 'taper' | 'slope';

function sculpt(shape: SculptShape, segments = 1): BoxGeometry {
  const width = segments > 10 ? 4 : 1;
  const mesh = new BoxGeometry(1, 1, 1, width, segments, width);
  const { position, uv, normal } = mesh.attributes;
  for (let i = 0; i < position.count; i++) {
    const x = position.getX(i);
    const z = position.getZ(i);
    const t = position.getY(i) + 0.5;
    if (shape === 'twist') {
      const cos = Math.cos(t * TWIST);
      const sin = Math.sin(t * TWIST);
      position.setXYZ(i, x * cos + z * sin, t - 0.5, z * cos - x * sin);
    } else if (shape === 'taper') {
      const scale = 1 - t * (1 - TAPER);
      position.setXYZ(i, x * scale, t - 0.5, z * scale);
    } else {
      // Clip the last floors instead of stretching the windows up the slope.
      const y = t * (1 - CUT * (0.5 - x));
      position.setY(i, y - 0.5);
      if (!normal.getY(i)) uv.setY(i, y);
    }
  }
  mesh.computeVertexNormals();
  return mesh;
}

export function roundFacade(segments: number): CylinderGeometry {
  const mesh = new CylinderGeometry(0.5, 0.5, 1, segments);
  const { uv, normal } = mesh.attributes;
  for (let i = 0; i < uv.count; i++) {
    if (Math.abs(normal.getY(i)) < 0.5) uv.setX(i, uv.getX(i) * 3);
  }
  return mesh;
}

export const towerShapes = {
  twistGlass: sculpt('twist', 28),
  twistGlassFar: sculpt('twist', 8),
  roundGlassFar: roundFacade(16),
  taperGlass: sculpt('taper', 4),
  slopeGlass: sculpt('slope', 4),
};
