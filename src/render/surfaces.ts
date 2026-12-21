import * as T from 'three';

// Each Nano Banana map modulates an existing material, rather than replacing
// the city's palette. Normalize by the swatch mean so the average color holds
// steady when mipmaps reduce a street or a tree to a few pixels.
const means = {
  brick: [0.843, 0.743, 0.601],
  shingles: [0.785, 0.542, 0.414],
  glass: [0.432, 0.599, 0.614],
  concrete: [0.912, 0.888, 0.817],
  meadow: [0.464, 0.533, 0.205],
  leaves: [0.278, 0.376, 0.147],
  granite: [0.465, 0.466, 0.439],
  cedar: [0.718, 0.532, 0.327],
  asphalt: [0.368, 0.386, 0.403],
  pavers: [0.656, 0.631, 0.581],
  sand: [0.864, 0.757, 0.614],
  metal: [0.605, 0.646, 0.674],
};
export type SurfaceName = keyof typeof means;
export type ProjectedSurfaceName = keyof typeof projection;

const maps = new Map<SurfaceName, { value: T.Texture | null }>(
  (Object.keys(means) as SurfaceName[]).map((name) => [name, { value: null }]),
);
export const detailStrength = { value: 0 };
let loading: Promise<void[]> | undefined;
export function loadSurfaces(): Promise<void[]> {
  if (loading) return loading;
  const loader = new T.TextureLoader();
  // Delay DOM work until a real browser view exists. Simulation and geometry
  // tests also import these modules in Node.
  loading = Promise.all(
    [...maps].map(async ([name, uniform]) => {
      const texture = await loader.loadAsync(`/materials/${name}.webp`);
      texture.wrapS = texture.wrapT = T.MirroredRepeatWrapping;
      texture.anisotropy = 8;
      texture.colorSpace = T.NoColorSpace;
      uniform.value = texture;
    }),
  );
  return loading;
}

export function bindSurfaces(
  shader: T.WebGLProgramParametersWithUniforms,
  ...names: SurfaceName[]
): void {
  shader.uniforms.surfaceStrength = detailStrength;
  let source = 'uniform float surfaceStrength;\n';
  for (const name of names) {
    shader.uniforms[`map_${name}`] = maps.get(name)!;
    source += `uniform sampler2D map_${name};
    vec3 detail_${name}(vec2 coords, float weight){
      if(surfaceStrength<=0.)return vec3(1.);
      vec3 albedo=texture2D(map_${name},coords).rgb;
      vec3 shade=albedo/vec3(${means[name].join(',')})-1.;
      return clamp(vec3(1.)+shade*weight*surfaceStrength,vec3(.26),vec3(1.74));
    }\n`;
  }
  shader.fragmentShader = source + shader.fragmentShader;
}

const BUMP_GLSL = `
vec3 applySurfaceBump(vec3 surfPos, vec3 surfNorm, float h, float scale) {
  if (surfaceStrength <= 0. || scale <= 0.) return surfNorm;
  vec3 dPdx = dFdx(surfPos);
  vec3 dPdy = dFdy(surfPos);
  float dHdx = dFdx(h) * scale * surfaceStrength;
  float dHdy = dFdy(h) * scale * surfaceStrength;
  vec3 r1 = cross(dPdy, surfNorm);
  vec3 r2 = cross(surfNorm, dPdx);
  float det = dot(dPdx, r1);
  if (abs(det) < 1e-8) return surfNorm;
  vec3 grad = sign(det) * (dHdx * r1 + dHdy * r2);
  return normalize(abs(det) * surfNorm - grad);
}
`;

// Coordinate systems are local to an instance for roofs and timber (even
// when rotated), world aligned for streets, spherical for tree canopies.
const projection = {
  sand: `site.xz*.74`,
  shingles: `vec2(ground.x, -.9*abs(ground.y)) * 1.12`,
  metal: `triUV * .93`,
  leaves: `uv*vec2(1.12,.66)+instanceMatrix[3].xz*.37`,
  cedar: `triUV * .84`,
  pavers: `site.xz + .5`,
  asphalt: `site.xz * .52`,
  meadow: `site.xz * .48`,
  granite: `triUV * .72`,
};
const strength = {
  sand: 1.65,
  shingles: 1.62,
  metal: 1.45,
  leaves: 0.92,
  cedar: 1.55,
  pavers: 1.78,
  asphalt: 0.72,
  meadow: 0.9,
  granite: 1.05,
};
const bumpScale: Record<ProjectedSurfaceName, number> = {
  sand: 0.012,
  shingles: 0.028,
  metal: 0.016,
  leaves: 0.022,
  cedar: 0.022,
  pavers: 0.026,
  asphalt: 0.007,
  meadow: 0.014,
  granite: 0.028,
};
const specProfile: Record<ProjectedSurfaceName, [number, number]> = {
  sand: [0x141410, 8],
  shingles: [0x1a1816, 12],
  metal: [0x4c5866, 46],
  leaves: [0x152014, 10],
  cedar: [0x221b14, 14],
  pavers: [0x222528, 16],
  asphalt: [0x1f252e, 14],
  meadow: [0x10180e, 6],
  granite: [0x282c30, 20],
};

export function surface(name: ProjectedSurfaceName): T.MeshPhongMaterial {
  const [specular, shininess] = specProfile[name];
  const material = new T.MeshPhongMaterial({ specular, shininess });
  material.customProgramCacheKey = () => `port-surface-v2-${name}`;
  material.onBeforeCompile = (shader) => {
    const varying = 'varying vec2 vMaterialUV;\n';
    shader.vertexShader =
      varying +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      vec3 site=(instanceMatrix*vec4(position,1.)).xyz;
      vec3 wn=abs(normalize(mat3(instanceMatrix)*normal));
      vec2 triUV = wn.y > wn.x && wn.y > wn.z ? site.xz : (wn.x > wn.z ? site.zy : site.xy);
      vec2 ground=position.xz*vec2(length(instanceMatrix[0].xyz),length(instanceMatrix[2].xyz));
      vMaterialUV=${projection[name]};`,
      );
    shader.fragmentShader =
      varying +
      BUMP_GLSL +
      shader.fragmentShader
        .replace(
          '#include <color_fragment>',
          `
      #include <color_fragment>
      vec3 surfTint = detail_${name}(vMaterialUV,${strength[name]});
      diffuseColor.rgb *= surfTint;`,
        )
        .replace(
          '#include <normal_fragment_maps>',
          `
      #include <normal_fragment_maps>
      float surfH = dot(surfTint, vec3(0.299, 0.587, 0.114));
      normal = applySurfaceBump(-vViewPosition, normal, surfH, ${bumpScale[name]});`,
        );
    bindSurfaces(shader, name);
  };
  return material;
}

/**
 * Triplanar-textured, subtly bump-mapped Phong material for general instanced
 * architectural & prop geometry (bridges, piers, retaining walls, portals,
 * barriers, silos, domes, civic trim, vehicles) so nothing looks like flat plastic.
 */
export function texturedSolid(): T.MeshPhongMaterial {
  const material = new T.MeshPhongMaterial({ specular: 0x262d36, shininess: 22 });
  material.customProgramCacheKey = () => 'port-solid-triplanar-v1';
  material.onBeforeCompile = (shader) => {
    const varying = 'varying vec3 vSolidSite; varying vec3 vSolidNorm; varying vec3 vSolidLocal;\n';
    shader.vertexShader =
      varying +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      vSolidSite = (instanceMatrix * vec4(position, 1.)).xyz;
      vSolidNorm = abs(normalize(mat3(instanceMatrix) * normal));
      vSolidLocal = position;`,
      );
    shader.fragmentShader =
      varying +
      BUMP_GLSL +
      shader.fragmentShader
        .replace(
          '#include <color_fragment>',
          `
      #include <color_fragment>
      vec2 sUV = vSolidNorm.y > vSolidNorm.x && vSolidNorm.y > vSolidNorm.z
        ? vSolidSite.xz
        : (vSolidNorm.x > vSolidNorm.z ? vSolidSite.zy : vSolidSite.xy);
      // Keep very bright lane markings and pure white trim crisp while giving
      // concrete, stone, metal, and painted surfaces rich micro-texture.
      float lum = dot(diffuseColor.rgb, vec3(0.299, 0.587, 0.114));
      float texMask = mix(1.0, 0.35, smoothstep(0.78, 0.96, lum));
      vec3 grain = mix(detail_concrete(sUV * 1.15, 1.05), detail_granite(sUV * 0.62, 0.55), 0.35);
      diffuseColor.rgb *= mix(vec3(1.0), grain, texMask);
      // Subtle vertical grounding gradient (soft contact AO near base of each object).
      diffuseColor.rgb *= 0.90 + 0.10 * smoothstep(-0.5, 0.35, vSolidLocal.y);`,
        )
        .replace(
          '#include <normal_fragment_maps>',
          `
      #include <normal_fragment_maps>
      float solidH = dot(grain, vec3(0.299, 0.587, 0.114));
      normal = applySurfaceBump(-vViewPosition, normal, solidH, 0.014 * texMask);`,
        );
    bindSurfaces(shader, 'concrete', 'granite');
  };
  return material;
}
