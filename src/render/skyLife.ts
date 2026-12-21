import * as T from 'three';
import type { City } from '../shared/sim.ts';
import { TILE } from '../shared/catalog.ts';
import { isAnchor, siteSize } from '../shared/sites.ts';
import { N } from '../shared/world.ts';

interface BalloonRig {
  group: T.Group;
  mat: T.MeshPhongMaterial;
  flame: T.Mesh;
  ox: number;
  oz: number;
  rx: number;
  rz: number;
  alt: number;
  speed: number;
  phase: number;
}

interface BlimpRig {
  group: T.Group;
  props: T.Mesh[];
  windowMat: T.MeshBasicMaterial;
  beacon: T.Mesh;
  ox: number;
  oz: number;
  rx: number;
  rz: number;
  alt: number;
  speed: number;
  phase: number;
  dir: number;
}

interface PlaneRig {
  group: T.Group;
  strobe: T.Mesh;
  navMat: T.MeshBasicMaterial;
  livery: number;
}

interface AirportAnchor {
  cx: number;
  cz: number;
  size: number;
}

const BALLOON_SPECS: readonly {
  palette: readonly [number, number, number, number];
  cap: number;
  ox: number;
  oz: number;
  rx: number;
  rz: number;
  alt: number;
  scale: number;
  speed: number;
  phase: number;
}[] = [
  {
    palette: [0x24a87a, 0xfff3d1, 0xff6b52, 0xfff3d1],
    cap: 0x24a87a,
    ox: -22,
    oz: -16,
    rx: 2.4,
    rz: 1.6,
    alt: 6.1,
    scale: 0.92,
    speed: 0.032,
    phase: 1.4,
  },
  {
    palette: [0x7b52d9, 0xffc94d, 0x3bb4e5, 0xffc94d],
    cap: 0x7b52d9,
    ox: 26,
    oz: 12,
    rx: 2.8,
    rz: 1.9,
    alt: 6.8,
    scale: 1.04,
    speed: 0.027,
    phase: 3.1,
  },
  {
    palette: [0xff832b, 0xfcfaf2, 0x1e8f9e, 0xfcfaf2],
    cap: 0xff832b,
    ox: -16,
    oz: 24,
    rx: 2.1,
    rz: 1.5,
    alt: 5.4,
    scale: 0.84,
    speed: 0.036,
    phase: 4.8,
  },
];

const BLIMP_SPECS: readonly {
  hull: number;
  stripe: number;
  fin: number;
  ox: number;
  oz: number;
  rx: number;
  rz: number;
  alt: number;
  speed: number;
  phase: number;
  dir: number;
  scale: number;
}[] = [
  {
    hull: 0x1f4e8c,
    stripe: 0xffc83d,
    fin: 0xffc83d,
    ox: 4,
    oz: -6,
    rx: 28,
    rz: 19,
    alt: 9.2,
    speed: 0.042,
    phase: 0.6,
    dir: 1,
    scale: 1.0,
  },
  {
    hull: 0xf1f3f0,
    stripe: 0xd9483b,
    fin: 0x247b8c,
    ox: -8,
    oz: 10,
    rx: 34,
    rz: 24,
    alt: 10.6,
    speed: 0.031,
    phase: 3.7,
    dir: -1,
    scale: 0.88,
  },
];

const AIRLINE_LIVERIES = [0x1e78c8, 0xe0483e, 0x1f9d78, 0xf0a21a, 0x5c4ec9, 0x168f9c];
const MAX_PLANES = 6;
const _color = new T.Color();
const _up = new T.Vector3(0, 1, 0);

function makeBalloon(
  palette: readonly [number, number, number, number],
  cap: number,
  scale: number,
): { group: T.Group; mat: T.MeshPhongMaterial; flame: T.Mesh } {
  const group = new T.Group();
  const profile: T.Vector2[] = [];
  const rows = 28;
  const cols = 48;
  for (let i = 0; i <= rows; i++) {
    const a = (i / rows) * Math.PI;
    profile.push(
      new T.Vector2(Math.sin(a) * (0.62 - 0.14 * Math.cos(a)), 0.09 - 0.82 * Math.cos(a)),
    );
  }
  const mat = new T.MeshPhongMaterial({ vertexColors: true, shininess: 14 });
  const envelope = new T.LatheGeometry(profile, cols);
  const rgb: number[] = [];
  for (let i = 0; i <= cols; i++) {
    const gore = Math.floor((i + 0.5) / 3);
    const bulge = 1 - 0.028 * Math.cos((i / 3) * Math.PI * 2);
    for (let j = 0; j <= rows; j++) {
      const k = i * (rows + 1) + j;
      envelope.attributes.position.setX(k, envelope.attributes.position.getX(k) * bulge);
      envelope.attributes.position.setZ(k, envelope.attributes.position.getZ(k) * bulge);
      let hex: number;
      if (j < 3) hex = 0x3b333d;
      else if (j >= 15 && j <= 18 && (gore + j) % 2 === 0) hex = 0xfff8e6;
      else if (j > rows - 3) hex = cap;
      else hex = palette[gore % palette.length];
      _color.set(hex);
      rgb.push(_color.r, _color.g, _color.b);
    }
  }
  envelope.setAttribute('color', new T.Float32BufferAttribute(rgb, 3));
  envelope.computeVertexNormals();
  group.add(new T.Mesh(envelope, mat));

  const skirt = new T.Mesh(
    new T.CylinderGeometry(0.19, 0.21, 0.07, 12, 1, true),
    new T.MeshLambertMaterial({ color: 0x3f3742, side: T.DoubleSide }),
  );
  skirt.position.y = -0.71;
  group.add(skirt);

  const flame = new T.Mesh(
    new T.ConeGeometry(0.055, 0.16, 8),
    new T.MeshBasicMaterial({ color: 0xffb84d }),
  );
  flame.position.y = -0.72;
  group.add(flame);

  const basket = new T.Mesh(
    new T.BoxGeometry(0.25, 0.18, 0.25),
    new T.MeshLambertMaterial({ color: 0x9b5a2d }),
  );
  basket.position.y = -0.99;
  group.add(basket);

  const rim = new T.Mesh(
    new T.BoxGeometry(0.275, 0.035, 0.275),
    new T.MeshLambertMaterial({ color: 0x56311d }),
  );
  rim.position.y = -0.895;
  group.add(rim);

  const ropeMat = new T.MeshLambertMaterial({ color: 0x51372c });
  for (const dx of [-1, 1]) {
    for (const dz of [-1, 1]) {
      const a = new T.Vector3(dx * 0.11, -0.89, dz * 0.11);
      const b = new T.Vector3(dx * 0.18, -0.71, dz * 0.18);
      const dir = new T.Vector3().subVectors(b, a);
      const rope = new T.Mesh(new T.CylinderGeometry(0.008, 0.007, dir.length(), 5), ropeMat);
      rope.position.copy(a).lerp(b, 0.5);
      rope.quaternion.setFromUnitVectors(_up, dir.normalize());
      group.add(rope);
    }
  }
  group.scale.setScalar(scale);
  return { group, mat, flame };
}

function makeBlimp(
  hullColor: number,
  stripeColor: number,
  finColor: number,
  scale: number,
): { group: T.Group; props: T.Mesh[]; windowMat: T.MeshBasicMaterial; beacon: T.Mesh } {
  const group = new T.Group();
  // Forward is +X.
  const hullGeo = new T.SphereGeometry(0.55, 28, 18);
  hullGeo.scale(3.1, 1.0, 1.0);
  const hullMat = new T.MeshPhongMaterial({ color: hullColor, shininess: 28 });
  const hull = new T.Mesh(hullGeo, hullMat);
  hull.castShadow = true;
  group.add(hull);

  // Equatorial accent stripe band around the envelope.
  const stripeGeo = new T.SphereGeometry(0.558, 28, 10, 0, Math.PI * 2, Math.PI * 0.42, Math.PI * 0.16);
  stripeGeo.scale(3.04, 1.0, 1.0);
  const stripe = new T.Mesh(stripeGeo, new T.MeshPhongMaterial({ color: stripeColor, shininess: 24 }));
  group.add(stripe);

  // Nose mooring cap.
  const nose = new T.Mesh(
    new T.SphereGeometry(0.18, 12, 10),
    new T.MeshLambertMaterial({ color: 0xd6dce2 }),
  );
  nose.scale.set(0.9, 1, 1);
  nose.position.x = 1.62;
  group.add(nose);

  // 4 cruciform tail stabilizer fins.
  const finMat = new T.MeshLambertMaterial({ color: finColor });
  const vFinGeo = new T.BoxGeometry(0.72, 0.48, 0.045);
  for (const s of [-1, 1]) {
    const vf = new T.Mesh(vFinGeo, finMat);
    vf.position.set(-1.26, s * 0.42, 0);
    vf.rotation.z = s * -0.22;
    group.add(vf);

    const hf = new T.Mesh(new T.BoxGeometry(0.72, 0.045, 0.48), finMat);
    hf.position.set(-1.26, 0, s * 0.42);
    hf.rotation.y = s * 0.22;
    group.add(hf);
  }

  // Underslung passenger gondola with glowing window strip.
  const gondola = new T.Mesh(
    new T.BoxGeometry(0.86, 0.24, 0.28),
    new T.MeshLambertMaterial({ color: 0x2b3644 }),
  );
  gondola.position.set(0.08, -0.62, 0);
  group.add(gondola);

  const windowMat = new T.MeshBasicMaterial({ color: 0x9cd6f5 });
  const windows = new T.Mesh(new T.BoxGeometry(0.66, 0.08, 0.295), windowMat);
  windows.position.set(0.1, -0.59, 0);
  group.add(windows);

  // Twin side propeller pods.
  const props: T.Mesh[] = [];
  const podMat = new T.MeshLambertMaterial({ color: 0x9aa4ae });
  const bladeMat = new T.MeshLambertMaterial({ color: 0x1d232b });
  for (const s of [-1, 1]) {
    const strut = new T.Mesh(new T.BoxGeometry(0.08, 0.04, 0.14), podMat);
    strut.position.set(-0.14, -0.62, s * 0.19);
    group.add(strut);
    const blade = new T.Mesh(new T.BoxGeometry(0.02, 0.22, 0.035), bladeMat);
    blade.position.set(-0.2, -0.62, s * 0.26);
    group.add(blade);
    props.push(blade);
  }

  // Top blinking red navigation beacon.
  const beacon = new T.Mesh(
    new T.SphereGeometry(0.055, 8, 8),
    new T.MeshBasicMaterial({ color: 0xff3b30 }),
  );
  beacon.position.set(-0.2, 0.58, 0);
  group.add(beacon);

  group.scale.setScalar(scale);
  return { group, props, windowMat, beacon };
}

function makeSweptFin(
  rootChord: number,
  tipChord: number,
  span: number,
  sweep: number,
  thickness: number,
): T.ExtrudeGeometry {
  const shape = new T.Shape();
  shape.moveTo(rootChord * 0.5, 0);
  shape.lineTo(-rootChord * 0.5, 0);
  shape.lineTo(-sweep - tipChord * 0.5, span);
  shape.lineTo(-sweep + tipChord * 0.5, span);
  shape.closePath();
  const geo = new T.ExtrudeGeometry(shape, {
    depth: thickness,
    bevelEnabled: true,
    bevelThickness: thickness * 0.42,
    bevelSize: thickness * 0.45,
    bevelSegments: 2,
  });
  geo.translate(0, 0, -thickness * 0.5);
  return geo;
}

function makeAirplane(livery: number): PlaneRig {
  const group = new T.Group();
  // Forward is +X.
  const bodyMat = new T.MeshPhongMaterial({ color: 0xf8fafc, shininess: 65, specular: 0x5c6e80 });
  const bellyMat = new T.MeshPhongMaterial({ color: 0xdce3ea, shininess: 42 });
  const accentMat = new T.MeshPhongMaterial({ color: livery, shininess: 52, specular: 0x455566 });
  const wingMat = new T.MeshPhongMaterial({ color: 0xd6dde5, shininess: 48, specular: 0x566472 });
  const chromeMat = new T.MeshPhongMaterial({ color: 0xe6ecf2, shininess: 90, specular: 0xffffff });
  const darkMat = new T.MeshPhongMaterial({ color: 0x1b2735, shininess: 70 });

  // Continuous, seamless streamlined fuselage (radome nose -> cabin -> upswept tail cone).
  const fusePts: T.Vector2[] = [
    new T.Vector2(0.0, -1.48),
    new T.Vector2(0.022, -1.42),
    new T.Vector2(0.055, -1.24),
    new T.Vector2(0.098, -0.98),
    new T.Vector2(0.134, -0.72),
    new T.Vector2(0.15, -0.45),
    new T.Vector2(0.152, 0.72),
    new T.Vector2(0.146, 0.9),
    new T.Vector2(0.126, 1.04),
    new T.Vector2(0.092, 1.16),
    new T.Vector2(0.05, 1.25),
    new T.Vector2(0.018, 1.3),
    new T.Vector2(0.0, 1.32),
  ];
  const fuseGeo = new T.LatheGeometry(fusePts, 28);
  // Rotate so Lathe +Y axis becomes +X (nose forward), then gently upsweep the tail cone.
  fuseGeo.rotateZ(-Math.PI / 2);
  const fPos = fuseGeo.attributes.position;
  for (let i = 0; i < fPos.count; i++) {
    const fx = fPos.getX(i);
    if (fx < -0.55) {
      const t = (-0.55 - fx) / 0.93;
      fPos.setY(i, fPos.getY(i) + t * t * 0.085);
    } else if (fx > 0.95) {
      const t = (fx - 0.95) / 0.37;
      fPos.setY(i, fPos.getY(i) - t * t * 0.025);
    }
  }
  fuseGeo.computeVertexNormals();
  const fuse = new T.Mesh(fuseGeo, bodyMat);
  fuse.castShadow = true;
  group.add(fuse);

  // Subtle wing-to-body belly fairing.
  const fairing = new T.Mesh(new T.SphereGeometry(0.16, 16, 10), bellyMat);
  fairing.scale.set(2.8, 0.52, 1.08);
  fairing.position.set(0.04, -0.1, 0);
  group.add(fairing);

  // Curved wrap-around cockpit windshield visor.
  const visor = new T.Mesh(
    new T.CylinderGeometry(0.118, 0.138, 0.13, 14, 1, true, -Math.PI * 0.36, Math.PI * 0.72),
    darkMat,
  );
  visor.rotation.set(0, Math.PI / 2, -0.58);
  visor.position.set(1.01, 0.048, 0);
  group.add(visor);

  // Smooth livery cheatline & row of recessed-look cabin windows along both sides.
  const stripe = new T.Mesh(
    new T.CylinderGeometry(0.1545, 0.1545, 1.32, 24, 1, true).rotateZ(Math.PI / 2),
    accentMat,
  );
  stripe.scale.set(1, 0.22, 1);
  stripe.position.set(0.14, 0.005, 0);
  group.add(stripe);

  const winGeo = new T.BoxGeometry(0.036, 0.028, 0.308);
  for (let k = 0; k < 10; k++) {
    const win = new T.Mesh(winGeo, darkMat);
    win.position.set(-0.42 + k * 0.125, 0.042, 0);
    group.add(win);
  }

  // Tapered, beveled, swept airfoil wings with dihedral, blended winglets & sculpted turbofans.
  const wingGeo = makeSweptFin(0.54, 0.16, 1.34, 0.52, 0.022);
  const hStabGeo = makeSweptFin(0.28, 0.1, 0.48, 0.26, 0.014);
  const wingletGeo = makeSweptFin(0.15, 0.055, 0.19, 0.09, 0.01);
  const navMat = new T.MeshBasicMaterial({ color: 0xffffff });

  for (const s of [-1, 1]) {
    const wing = new T.Mesh(wingGeo, wingMat);
    wing.rotation.x = s > 0 ? Math.PI / 2 - 0.065 : -Math.PI / 2 + 0.065;
    wing.position.set(0.2, -0.045, s * 0.11);
    wing.castShadow = true;
    group.add(wing);

    // Blended upturned winglet at the swept wingtip.
    const winglet = new T.Mesh(wingletGeo, accentMat);
    winglet.position.set(-0.32, 0.04, s * 1.44);
    winglet.rotation.x = s * 0.24;
    group.add(winglet);

    // Engine pylon + sculpted turbofan nacelle + chrome intake lip + dark fan + exhaust cone.
    const ex = 0.22;
    const ey = -0.145;
    const ez = s * 0.52;
    const pylon = new T.Mesh(new T.BoxGeometry(0.28, 0.09, 0.032), wingMat);
    pylon.position.set(ex - 0.04, ey + 0.075, ez);
    pylon.rotation.z = -0.18;
    group.add(pylon);

    const nacelle = new T.Mesh(
      new T.CylinderGeometry(0.082, 0.072, 0.34, 18).rotateZ(Math.PI / 2),
      accentMat,
    );
    nacelle.position.set(ex, ey, ez);
    nacelle.castShadow = true;
    group.add(nacelle);

    const lip = new T.Mesh(
      new T.TorusGeometry(0.076, 0.011, 8, 18).rotateY(Math.PI / 2),
      chromeMat,
    );
    lip.position.set(ex + 0.168, ey, ez);
    group.add(lip);

    const fan = new T.Mesh(
      new T.CylinderGeometry(0.068, 0.068, 0.025, 14).rotateZ(Math.PI / 2),
      darkMat,
    );
    fan.position.set(ex + 0.155, ey, ez);
    group.add(fan);

    const exhaust = new T.Mesh(
      new T.ConeGeometry(0.052, 0.12, 12).rotateZ(Math.PI / 2),
      chromeMat,
    );
    exhaust.position.set(ex - 0.22, ey, ez);
    group.add(exhaust);

    // Wingtip navigation light (port red, starboard green).
    const tip = new T.Mesh(
      new T.SphereGeometry(0.03, 8, 8),
      new T.MeshBasicMaterial({ color: s < 0 ? 0xff3b30 : 0x30e87a }),
    );
    tip.position.set(-0.3, 0.045, s * 1.45);
    group.add(tip);

    // Tapered swept horizontal stabilizer.
    const hStab = new T.Mesh(hStabGeo, wingMat);
    hStab.rotation.x = s > 0 ? Math.PI / 2 - 0.05 : -Math.PI / 2 + 0.05;
    hStab.position.set(-1.14, 0.075, s * 0.04);
    group.add(hStab);
  }

  // Tapered, beveled, swept vertical tail fin with dorsal fillet.
  const vFin = new T.Mesh(makeSweptFin(0.56, 0.2, 0.56, 0.34, 0.018), accentMat);
  vFin.position.set(-1.02, 0.09, 0);
  vFin.castShadow = true;
  group.add(vFin);

  // Blinking anti-collision strobe on top of tail fin.
  const strobe = new T.Mesh(new T.SphereGeometry(0.034, 8, 8), navMat);
  strobe.position.set(-1.35, 0.66, 0);
  group.add(strobe);

  group.visible = false;
  return { group, strobe, navMat, livery };
}

export class SkyLife {
  balloons: BalloonRig[] = [];
  blimps: BlimpRig[] = [];
  planes: PlaneRig[] = [];
  airports: AirportAnchor[] = [];
  private lastRev = -1;
  private lastCity: City | null = null;

  constructor(scene: T.Object3D) {
    for (const spec of BALLOON_SPECS) {
      const { group, mat, flame } = makeBalloon(spec.palette, spec.cap, spec.scale);
      scene.add(group);
      this.balloons.push({
        group,
        mat,
        flame,
        ox: spec.ox,
        oz: spec.oz,
        rx: spec.rx,
        rz: spec.rz,
        alt: spec.alt,
        speed: spec.speed,
        phase: spec.phase,
      });
    }
    for (const spec of BLIMP_SPECS) {
      const { group, props, windowMat, beacon } = makeBlimp(
        spec.hull,
        spec.stripe,
        spec.fin,
        spec.scale,
      );
      scene.add(group);
      this.blimps.push({
        group,
        props,
        windowMat,
        beacon,
        ox: spec.ox,
        oz: spec.oz,
        rx: spec.rx,
        rz: spec.rz,
        alt: spec.alt,
        speed: spec.speed,
        phase: spec.phase,
        dir: spec.dir,
      });
    }
    for (let i = 0; i < MAX_PLANES; i++) {
      const plane = makeAirplane(AIRLINE_LIVERIES[i % AIRLINE_LIVERIES.length]);
      scene.add(plane.group);
      this.planes.push(plane);
    }
  }

  refresh(city: City | null): void {
    if (!city) {
      this.airports = [];
      this.lastCity = null;
      this.lastRev = -1;
      return;
    }
    if (city === this.lastCity && city.revision === this.lastRev) return;
    this.lastCity = city;
    this.lastRev = city.revision;

    const found: AirportAnchor[] = [];
    if ((city.stats?.airports ?? 0) > 0) {
      for (let i = 0; i < N * N; i++) {
        if (city.type[i] === TILE.AIRPORT && isAnchor(city.site[i])) {
          const size = siteSize(city.site[i]);
          found.push({
            cx: (i % N) + (size - 1) * 0.5,
            cz: ((i / N) | 0) + (size - 1) * 0.5,
            size,
          });
          if (found.length >= 3) break;
        }
      }
    }
    this.airports = found;
  }

  update(
    t: number,
    nightAmt: number,
    flat2D: boolean,
    cx: number,
    cz: number,
    elevFn: (x: number, z: number) => number,
  ): void {
    // 1. Extra hot air balloons floating over other neighborhoods.
    for (const b of this.balloons) {
      b.group.visible = !flat2D;
      if (flat2D) continue;
      const a = t * b.speed + b.phase;
      const bx = cx + b.ox + Math.sin(a) * b.rx;
      const bz = cz + b.oz + Math.cos(a * 1.35) * b.rz;
      const gy = Math.max(0, elevFn(bx, bz));
      b.group.position.set(bx, gy + b.alt + Math.sin(t * 0.29 + b.phase) * 0.26, bz);
      b.group.rotation.set(
        Math.sin(t * 0.38 + b.phase) * 0.035,
        t * 0.05 + b.phase,
        Math.cos(t * 0.33 + b.phase) * 0.04,
      );
      const burst = Math.pow(Math.max(0, Math.sin(t * 0.78 + b.phase * 1.7)), 8);
      const glow = Math.max(nightAmt * 0.45, burst * (0.45 + 0.55 * nightAmt));
      b.flame.visible = burst > 0.12 || nightAmt > 0.15;
      const fs = 0.65 + burst * 0.95 + nightAmt * 0.25;
      b.flame.scale.set(fs, fs, fs);
      b.mat.emissive.setRGB(glow * 0.75, glow * 0.34, glow * 0.08);
    }

    // 2. Sightseeing blimps cruising lazily across the skyline.
    for (const bl of this.blimps) {
      bl.group.visible = !flat2D;
      if (flat2D) continue;
      const a = t * bl.speed * bl.dir + bl.phase;
      const x = cx + bl.ox + Math.cos(a) * bl.rx;
      const z = cz + bl.oz + Math.sin(a) * bl.rz;
      const vx = -Math.sin(a) * bl.rx * bl.dir;
      const vz = Math.cos(a) * bl.rz * bl.dir;
      const gy = Math.max(0, elevFn(x, z));
      const y = gy + bl.alt + Math.sin(t * 0.22 + bl.phase) * 0.3;
      bl.group.position.set(x, y, z);
      const yaw = Math.atan2(-vz, vx);
      bl.group.rotation.order = 'YXZ';
      bl.group.rotation.set(
        bl.dir * 0.04,
        yaw,
        Math.cos(t * 0.22 + bl.phase) * 0.025,
      );
      for (const prop of bl.props) prop.rotation.x = t * 14;
      bl.windowMat.color.setHex(nightAmt > 0.25 ? 0xffe49e : 0x9cd6f5);
      bl.beacon.visible = Math.sin(t * 3.2 + bl.phase) > 0.2;
    }

    // 3. Airplanes flying circuits & approaches when the city has an airport.
    if (flat2D || this.airports.length === 0) {
      for (const p of this.planes) p.group.visible = false;
      return;
    }

    let slot = 0;
    for (let ai = 0; ai < this.airports.length && slot < this.planes.length; ai++) {
      const ap = this.airports[ai];
      const count = ap.size >= 8 ? 3 : 2;
      const apGround = Math.max(0, elevFn(ap.cx, ap.cz));
      for (let k = 0; k < count && slot < this.planes.length; k++) {
        const plane = this.planes[slot++];
        plane.group.visible = true;
        const dir = (ai + k) % 2 === 0 ? 1 : -1;
        const rx = 30 + k * 11 + ai * 5;
        const rz = 18 + k * 7 + ai * 4;
        const speed = 0.14 - k * 0.018;
        const phase = t * speed * dir + k * ((Math.PI * 2) / count) + ai * 1.9;

        // Offset the oval so the southern tangent passes right over the airport runway.
        const loopZ = ap.cz - rz;
        const x = ap.cx + Math.cos(phase) * rx;
        const z = loopZ + Math.sin(phase) * rz;
        const vx = -Math.sin(phase) * rx * dir * speed;
        const vz = Math.cos(phase) * rz * dir * speed;

        // Smooth descent near phase = +PI/2 (right over the airport) and climb to cruise.
        const nearRunway = 0.5 + 0.5 * Math.sin(phase); // 1 directly over airport, 0 opposite side
        const cruiseAlt = 11.2 + k * 2.1 + ai * 1.2;
        const minAlt = k === 0 ? 0.85 : 3.2 + k * 1.4;
        const dip = Math.pow(nearRunway, 3.2);
        const terrainY = Math.max(apGround, Math.max(0, elevFn(x, z)));
        const y = Math.max(terrainY + 0.7, apGround + cruiseAlt - (cruiseAlt - minAlt) * dip);

        // Derivative of altitude for realistic climb/descent pitch.
        const dNear = 0.5 * Math.cos(phase) * dir * speed;
        const vy = -(cruiseAlt - minAlt) * 3.2 * Math.pow(Math.max(nearRunway, 1e-4), 2.2) * dNear;
        const horizSpeed = Math.max(0.01, Math.hypot(vx, vz));
        const yaw = Math.atan2(-vz, vx);
        const pitch = Math.max(-0.28, Math.min(0.32, Math.atan2(vy, horizSpeed)));
        // Bank gracefully into the curved ends of the oval, level wings over the runway.
        const bank = dir * 0.24 * Math.abs(Math.cos(phase));

        plane.group.position.set(x, y, z);
        plane.group.rotation.order = 'YXZ';
        plane.group.rotation.set(bank, yaw, pitch);
        plane.strobe.visible = Math.sin(t * 6.5 + slot * 2.1) > 0.72;
        plane.navMat.color.setHex(nightAmt > 0.3 ? 0xfff5d6 : 0xffffff);
      }
    }
    for (let i = slot; i < this.planes.length; i++) {
      this.planes[i].group.visible = false;
    }
  }
}
