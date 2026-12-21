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
      texture.anisotropy = 4;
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

// Coordinate systems are local to an instance for roofs and timber (even
// when rotated), world aligned for streets, spherical for tree canopies.
const projection = {
  sand: `site.xz*.74`,
  shingles: `vec2(ground.x, -.9*abs(ground.y)) * 1.12`,
  metal: `ground * .93`,
  leaves: `uv*vec2(1.12,.66)+instanceMatrix[3].xz*.37`,
  cedar: `ground*.84`,
  pavers: `site.xz + .5`,
  asphalt: `site.xz * .52`,
  meadow: `site.xz * .48`,
  granite: `uv*vec2(.75,.6)`,
};
const strength = {
  sand: 1.65,
  shingles: 1.58,
  metal: 1.4,
  leaves: 0.81,
  cedar: 1.5,
  pavers: 1.75,
  asphalt: 1.27,
  meadow: 0.85,
  granite: 0.95,
};
export function surface(name: ProjectedSurfaceName): T.MeshLambertMaterial {
  const material = new T.MeshLambertMaterial();
  material.customProgramCacheKey = () => `port-surface-${name}`;
  material.onBeforeCompile = (shader) => {
    const varying = 'varying vec2 vMaterialUV;\n';
    shader.vertexShader =
      varying +
      shader.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      vec3 site=(instanceMatrix*vec4(position,1.)).xyz;
      vec2 ground=position.xz*vec2(length(instanceMatrix[0].xyz),length(instanceMatrix[2].xyz));
      vMaterialUV=${projection[name]};`,
      );
    shader.fragmentShader =
      varying +
      shader.fragmentShader.replace(
        '#include <color_fragment>',
        `
      #include <color_fragment>
      diffuseColor.rgb*=detail_${name}(vMaterialUV,${strength[name]});`,
      );
    bindSurfaces(shader, name);
  };
  return material;
}
