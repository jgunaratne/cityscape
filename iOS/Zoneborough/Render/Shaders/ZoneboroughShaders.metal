#include <metal_stdlib>
using namespace metal;

// Color-space contract:
// All scene, lighting, shadow, water, sky, overlay, lamp, and contact-AO shaders
// execute and output in linear-sRGB. Offscreen render targets (SceneryCache,
// RiverMirror, and the pre-post scene target) use rgba16Float (linear).
// The 12 material detail textures are loaded as non-sRGB (raw normalized values)
// to match Three.js NoColorSpace and the swatch means in Surfaces.swift.
// The final drawable should use bgra8Unorm_srgb with PostUniforms.outputParams.x
// (encodeSRGB) set to 0 so hardware performs linear-to-sRGB conversion; set
// encodeSRGB to 1 only when presenting into a non-sRGB bgra8Unorm drawable.

constant float kReciprocalPi = 0.3183098861837907f;

// MARK: Material and Projection IDs

// Material 0 is solid color.
constant uint kMatSurface = 1;
constant uint kMatHouse = 2;
constant uint kMatGlass = 3;
constant uint kMatLight = 4;
constant uint kMatLamp = 5;
constant uint kMatTexturedSolid = 6;

constant uint kProjSand = 1;
constant uint kProjShingles = 2;
constant uint kProjMetal = 3;
constant uint kProjLeaves = 4;
constant uint kProjCedar = 5;
constant uint kProjPavers = 6;
constant uint kProjAsphalt = 7;
constant uint kProjMeadow = 8;
constant uint kProjGranite = 9;

// Swatch means matching surfaces.ts for terrain and facade multi-texture lookups.
constant float3 kMeanBrick = float3(0.843f, 0.743f, 0.601f);
constant float3 kMeanConcrete = float3(0.912f, 0.888f, 0.817f);
constant float3 kMeanGlass = float3(0.432f, 0.599f, 0.614f);
constant float3 kMeanMeadow = float3(0.464f, 0.533f, 0.205f);
constant float3 kMeanGranite = float3(0.465f, 0.466f, 0.439f);
constant float3 kMeanSand = float3(0.864f, 0.757f, 0.614f);

// MARK: Shared Samplers

constexpr sampler kSurfaceSampler(
  coord::normalized,
  address::mirrored_repeat,
  filter::linear,
  mip_filter::linear,
  max_anisotropy(8)
);

constexpr sampler kLinearClampSampler(
  coord::normalized,
  address::clamp_to_edge,
  filter::linear,
  mip_filter::linear
);

constexpr sampler kLinearNoMipSampler(
  coord::normalized,
  address::clamp_to_edge,
  filter::linear,
  mip_filter::none
);

constexpr sampler kNearestClampSampler(
  coord::normalized,
  address::clamp_to_edge,
  filter::nearest,
  mip_filter::none
);

constexpr sampler kShadowSampler(
  coord::normalized,
  address::clamp_to_edge,
  filter::linear,
  compare_func::less_equal
);

// MARK: Shared Structs (16-byte aligned, matching Surfaces.swift & Recipe.swift)

struct FrameUniforms {
  float4x4 viewMatrix;
  float4x4 projectionMatrix;
  float4x4 viewProjectionMatrix;
  float4x4 shadowViewProjectionMatrix;
  float4 cameraPositionAndOrtho;       // xyz = camera pos, w = isOrtho (0/1)
  float4 sunDirectionAndPower;         // xyz = normalized dir TO sun, w = power
  float4 sunColorAndShadowIntensity;   // xyz = linear sun color, w = shadow intensity
  float4 skyColorAndAmbient;           // xyz = linear hemi sky color, w = ambient intensity
  float4 groundColorAndFill;           // xyz = linear hemi ground color, w = fill intensity
  float4 fillDirectionAndPad;          // xyz = normalized dir TO fill, w = unused
  float4 fillColorAndSurfaceStrength;  // xyz = linear fill color, w = detailStrength (0..1)
  float4 fogColorAndNear;              // xyz = linear fog/haze color, w = fogNear
  float4 fogFarAndTimeAndSky;          // x = fogFar, y = time, z = night, w = dusk
  float4 shadowParams;                 // x = bias, y = normalBias, z = 1/mapSize, w = enabled
  float4 resolutionAndReflection;      // xy = viewport px, z = reflection (0/1), w = gridSize
};

struct MaterialUniforms {
  uint4 kindAndFlags;            // x = MaterialKind, y = SurfaceProjection, z = receiveShadow, w = 0
  float4 meanAndWeight;          // xyz = primary swatch mean, w = primary detail weight
  float4 secondaryMeanAndWeight; // xyz = secondary swatch mean, w = secondary detail weight
  float4 tintAndOpacity;         // xyz = linear tint, w = opacity
  float4 specularAndShininess;   // xyz = linear specular RGB, w = shininess (0 = Lambert)
  float4 bumpAndPad;             // x = bumpScale, yzw = 0
};

struct OverlayUniforms {
  float4 colorAndOpacity;        // xyz = linear tint, w = opacity
};

struct LampUniforms {
  float4 params;                 // x = isFloor (0/1), y = night, z = dusk, w = 0
};

struct ContactAOUniforms {
  float4x4 inverseProjection;
  float4 resolutionAndRadius;    // xy = resolution px, z = radius, w = 0
  float4 skyParams;              // x = night, y = dusk, z = aoEnabled, w = bloomEnabled
};

struct PostUniforms {
  float4 pixelAndBlur;           // xy = 1/width, 1/height, z = blur (0..1), w = vignette (0..1)
  float4 outputParams;           // x = encodeSRGB (0/1), y = toneMap (0..1), z = exposure, w = 0
};

struct InstanceData {
  float4x4 modelMatrix;
  float4 color;
};

// MARK: Vertex Inputs

struct VertexIn {
  float3 position [[attribute(0)]];
  float3 normal [[attribute(1)]];
  float2 uv [[attribute(2)]];
};

struct TerrainVertexIn {
  float3 position [[attribute(0)]];
  float3 normal [[attribute(1)]];
  float3 color [[attribute(2)]];
};

struct WaterVertexIn {
  float3 position [[attribute(0)]];
  float3 normal [[attribute(1)]];
  float shore [[attribute(2)]];
};

// MARK: Common Math and Shading Helpers

inline float3 safeNormalize(float3 v, float3 fallback) {
  float lenSq = dot(v, v);
  return lenSq > 1e-12f ? v * rsqrt(lenSq) : fallback;
}

inline float2 safeNormalize2(float2 v, float2 fallback) {
  float lenSq = dot(v, v);
  return lenSq > 1e-12f ? v * rsqrt(lenSq) : fallback;
}

inline float3 sampleDetail(
  texture2d<float> tex,
  float2 coords,
  float3 meanColor,
  float weight,
  float surfaceStrength
) {
  if (surfaceStrength <= 0.0f) {
    return float3(1.0f);
  }
  float3 albedo = tex.sample(kSurfaceSampler, coords).rgb;
  float3 shade = albedo / max(meanColor, float3(0.001f)) - 1.0f;
  return clamp(float3(1.0f) + shade * weight * surfaceStrength, float3(0.26f), float3(1.74f));
}

inline float hash21(float2 p) {
  float3 q = fract(p.xyx * 0.1031f);
  q += dot(q, q.yzx + 33.33f);
  return fract((q.x + q.y) * q.z);
}

inline float valueNoise2(float2 p) {
  float2 i = floor(p);
  float2 u = fract(p);
  u = u * u * (3.0f - 2.0f * u);
  float a = hash21(i);
  float b = hash21(i + float2(1.0f, 0.0f));
  float c = hash21(i + float2(0.0f, 1.0f));
  float d = hash21(i + float2(1.0f, 1.0f));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

inline float sampleShadowPCF(
  depth2d<float> shadowMap,
  constant FrameUniforms &frame,
  float3 worldPos,
  float3 worldNormal
) {
  if (frame.shadowParams.w < 0.5f) {
    return 1.0f;
  }
  float3 biasedPos = worldPos + worldNormal * frame.shadowParams.y;
  float4 sc = frame.shadowViewProjectionMatrix * float4(biasedPos, 1.0f);
  float invW = 1.0f / max(abs(sc.w), 1e-6f);
  float3 ndc = sc.xyz * invW;
  float2 uv = float2(ndc.x * 0.5f + 0.5f, 0.5f - ndc.y * 0.5f);
  float refDepth = ndc.z + frame.shadowParams.x;

  if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f ||
      ndc.z < 0.0f || ndc.z > 1.0f) {
    return 1.0f;
  }

  float texel = frame.shadowParams.z;
  float sum = 0.0f;
  // 3x3 hardware-bilinear PCF (approximates Three.js PCFSoftShadowMap).
  for (int dy = -1; dy <= 1; ++dy) {
    for (int dx = -1; dx <= 1; ++dx) {
      float2 offset = float2(float(dx), float(dy)) * texel;
      sum += shadowMap.sample_compare(kShadowSampler, uv + offset, refDepth);
    }
  }
  float lit = sum * (1.0f / 9.0f);
  return mix(1.0f, lit, frame.sunColorAndShadowIntensity.w);
}

inline float3 applySurfaceBump(
  float3 surfPos,
  float3 surfNorm,
  float h,
  float scale,
  float surfaceStrength
) {
  if (surfaceStrength <= 0.0f) {
    return surfNorm;
  }
  float3 dPdx = dfdx(surfPos);
  float3 dPdy = dfdy(surfPos);
  float dHdx = dfdx(h) * scale * surfaceStrength;
  float dHdy = dfdy(h) * scale * surfaceStrength;
  if (scale <= 0.0f) {
    return surfNorm;
  }
  float3 r1 = cross(dPdy, surfNorm);
  float3 r2 = cross(surfNorm, dPdx);
  float det = dot(dPdx, r1);
  if (abs(det) < 1e-8f) {
    return surfNorm;
  }
  float3 grad = sign(det) * (dHdx * r1 + dHdy * r2);
  return safeNormalize(abs(det) * surfNorm - grad, surfNorm);
}

inline float3 computeViewDir(float3 worldPos, constant FrameUniforms &frame) {
  bool isOrtho = frame.cameraPositionAndOrtho.w > 0.5f;
  return isOrtho
    ? safeNormalize(
        float3(frame.viewMatrix[0][2], frame.viewMatrix[1][2], frame.viewMatrix[2][2]),
        float3(0.0f, 0.0f, 1.0f)
      )
    : safeNormalize(frame.cameraPositionAndOrtho.xyz - worldPos, float3(0.0f, 0.0f, 1.0f));
}

inline float3 brdfBlinnPhong(
  float3 lightDir,
  float3 viewDir,
  float3 normal,
  float3 specularColor,
  float shininess
) {
  float3 halfDir = safeNormalize(lightDir + viewDir, normal);
  float dotNH = saturate(dot(normal, halfDir));
  float dotVH = saturate(dot(viewDir, halfDir));
  float fresnel = exp2((-5.55473f * dotVH - 6.98316f) * dotVH);
  float3 f = specularColor * (1.0f - fresnel) + float3(fresnel);
  float g = 0.25f;
  float d = kReciprocalPi * (shininess * 0.5f + 1.0f) *
    (dotNH > 0.0f ? pow(dotNH, shininess) : 0.0f);
  return f * (g * d);
}

// Matches Three.js MeshPhongMaterial (and MeshLambertMaterial when shininess <= 0)
// with physically scaled 1/PI diffuse BRDF, directional sun + PCF shadow,
// directional fill, hemisphere ambient, and smoothstep view-space distance fog.
inline float3 shadePhong(
  float3 diffuseColor,
  float3 emissive,
  float3 specularColor,
  float shininess,
  float3 worldPos,
  float3 shadeNormal,
  float3 geomNormal,
  float fogDepth,
  bool receiveShadow,
  depth2d<float> shadowMap,
  constant FrameUniforms &frame
) {
  float3 n = safeNormalize(shadeNormal, float3(0.0f, 1.0f, 0.0f));
  float3 gn = safeNormalize(geomNormal, n);
  float3 sunDir = safeNormalize(frame.sunDirectionAndPower.xyz, float3(0.0f, 1.0f, 0.0f));
  float sunDot = saturate(dot(n, sunDir));
  float shadow = (receiveShadow && sunDot > 0.0f)
    ? sampleShadowPCF(shadowMap, frame, worldPos, gn)
    : 1.0f;
  float3 sunIrradiance = sunDot * shadow * frame.sunColorAndShadowIntensity.rgb *
    frame.sunDirectionAndPower.w;

  float3 fillDir = safeNormalize(frame.fillDirectionAndPad.xyz, float3(0.6f, 0.4f, -0.7f));
  float fillDot = saturate(dot(n, fillDir));
  float3 fillIrradiance = fillDot * frame.fillColorAndSurfaceStrength.rgb *
    frame.groundColorAndFill.w;

  float hemiWeight = 0.5f * n.y + 0.5f;
  float3 hemiIrradiance = mix(
    frame.groundColorAndFill.rgb,
    frame.skyColorAndAmbient.rgb,
    hemiWeight
  ) * frame.skyColorAndAmbient.w;

  float3 totalIrradiance = sunIrradiance + fillIrradiance + hemiIrradiance;
  float3 color = diffuseColor * (totalIrradiance * kReciprocalPi) + emissive;

  if (shininess > 0.0f && dot(specularColor, specularColor) > 0.0f) {
    float3 viewDir = computeViewDir(worldPos, frame);
    if (sunDot > 0.0f && shadow > 0.0f) {
      color += sunIrradiance * brdfBlinnPhong(sunDir, viewDir, n, specularColor, shininess);
    }
    if (fillDot > 0.0f) {
      color += fillIrradiance * brdfBlinnPhong(fillDir, viewDir, n, specularColor, shininess);
    }
  }

  float fogNear = frame.fogColorAndNear.w;
  float fogFar = frame.fogFarAndTimeAndSky.x;
  if (fogFar > fogNear) {
    float fogFactor = smoothstep(fogNear, fogFar, fogDepth);
    color = mix(color, frame.fogColorAndNear.rgb, fogFactor);
  }
  return color;
}

inline float3 shadeLambert(
  float3 diffuseColor,
  float3 emissive,
  float3 worldPos,
  float3 worldNormal,
  float fogDepth,
  bool receiveShadow,
  depth2d<float> shadowMap,
  constant FrameUniforms &frame
) {
  return shadePhong(
    diffuseColor,
    emissive,
    float3(0.0f),
    0.0f,
    worldPos,
    worldNormal,
    worldNormal,
    fogDepth,
    receiveShadow,
    shadowMap,
    frame
  );
}

inline float3 reflectCity(
  texture2d<float> skylineTex,
  float3 origin,
  float3 ray,
  float nightFactor,
  float evening,
  float gridSize
) {
  float3 zenith = mix(float3(0.085f, 0.38f, 0.74f), float3(0.31f, 0.21f, 0.51f), evening);
  float3 horizon = mix(float3(0.79f, 0.92f, 0.99f), float3(1.0f, 0.56f, 0.23f), evening);
  float3 color = mix(horizon, zenith, smoothstep(0.0f, 0.85f, abs(ray.y)));
  float cloud = sin(7.8f * ray.x + 2.4f * ray.z + origin.z * 0.2f) * 0.65f +
    0.35f * sin(24.0f * ray.y + ray.x * 12.0f + origin.y * 0.46f);
  color += smoothstep(0.37f, 0.87f, cloud) * 0.18f;
  color = mix(color, float3(0.014f, 0.055f, 0.135f), nightFactor);

  float2 originCell = floor(origin.xz + 0.5f);
  float invGrid = 1.0f / max(gridSize, 1.0f);
  for (int i = 1; i <= 15; ++i) {
    float dist = float(i) * 0.46f;
    float3 q = origin + ray * dist;
    float2 cell = floor(q.xz + 0.5f);
    if (cell.x == originCell.x && cell.y == originCell.y) {
      continue;
    }
    float4 sampleAt = skylineTex.sample(kNearestClampSampler, (cell + 0.5f) * invGrid, level(0.0f));
    float height = sampleAt.a * 15.94f;
    if (q.y > height) {
      continue;
    }
    float3 albedo = sampleAt.rgb;
    if (height > 0.82f && q.y > 0.02f) {
      float2 panel = fract(float2((q.x + q.z) * 5.0f, q.y * 5.5f));
      float windowMask = step(0.22f, panel.x) * step(0.27f, panel.y);
      albedo *= 1.0f - 0.45f * windowMask;
      albedo += windowMask * float3(0.59f, 0.3f, 0.12f) * nightFactor;
    }
    if (height < 0.1f) {
      albedo = mix(albedo, float3(0.11f, 0.29f, 0.46f), 0.42f);
    }
    color = mix(color, albedo * (1.0f - 0.59f * nightFactor), 0.58f - 0.04f * dist);
    break;
  }
  return color;
}

inline float3 acesFilm(float3 x) {
  const float a = 2.51f;
  const float b = 0.03f;
  const float c = 2.43f;
  const float d = 0.59f;
  const float e = 0.14f;
  return saturate((x * (a * x + b)) / (x * (c * x + d) + e));
}

inline float3 linearToSRGB(float3 c) {
  float3 v = max(c, float3(0.0f));
  float3 lo = v * 12.92f;
  float3 hi = 1.055f * pow(v, float3(1.0f / 2.4f)) - 0.055f;
  return select(hi, lo, v <= float3(0.0031308f));
}

// MARK: Shadow-Map Depth Pass

vertex float4 shadow_vertex(
  VertexIn in [[stage_in]],
  device const InstanceData *instances [[buffer(1)]],
  constant FrameUniforms &frame [[buffer(2)]],
  uint instanceId [[instance_id]]
) {
  float4 worldPos = instances[instanceId].modelMatrix * float4(in.position, 1.0f);
  return frame.shadowViewProjectionMatrix * worldPos;
}

vertex float4 terrain_shadow_vertex(
  TerrainVertexIn in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]]
) {
  return frame.shadowViewProjectionMatrix * float4(in.position, 1.0f);
}

// MARK: Instanced Scene Shader

struct InstancedVaryings {
  float4 position [[position]];
  float3 worldPos;
  float3 worldNormal;
  float3 size;
  float3 side;
  float2 uv;
  float2 materialUV;
  float4 color;
  float fogDepth;
  float localY;
};

inline float2 computeSurfaceUV(
  uint proj,
  float3 site,
  float2 triUV,
  float2 ground,
  float2 uv,
  float2 instanceOriginXZ
) {
  switch (proj) {
    case kProjSand:
      return site.xz * 0.74f;
    case kProjShingles:
      return float2(ground.x, -0.9f * abs(ground.y)) * 1.12f;
    case kProjMetal:
      return triUV * 0.93f;
    case kProjLeaves:
      return uv * float2(1.12f, 0.66f) + instanceOriginXZ * 0.37f;
    case kProjCedar:
      return triUV * 0.84f;
    case kProjPavers:
      return site.xz + 0.5f;
    case kProjAsphalt:
      return site.xz * 0.52f;
    case kProjMeadow:
      return site.xz * 0.48f;
    case kProjGranite:
      return triUV * 0.72f;
    default:
      return uv;
  }
}

vertex InstancedVaryings instanced_vertex(
  VertexIn in [[stage_in]],
  device const InstanceData *instances [[buffer(1)]],
  constant FrameUniforms &frame [[buffer(2)]],
  constant MaterialUniforms &material [[buffer(3)]],
  uint instanceId [[instance_id]]
) {
  InstanceData inst = instances[instanceId];
  float4x4 m = inst.modelMatrix;
  float4 worldPos4 = m * float4(in.position, 1.0f);
  float3 worldPos = worldPos4.xyz;
  float4 viewPos = frame.viewMatrix * worldPos4;

  float3 c0 = m[0].xyz;
  float3 c1 = m[1].xyz;
  float3 c2 = m[2].xyz;
  float sx = length(c0);
  float sy = length(c1);
  float sz = length(c2);

  // Inverse-transpose of R * diag(sx, sy, sz) for non-uniformly scaled instances.
  float3 n0 = c0 / max(dot(c0, c0), 1e-12f);
  float3 n1 = c1 / max(dot(c1, c1), 1e-12f);
  float3 n2 = c2 / max(dot(c2, c2), 1e-12f);
  float3 worldNormal = safeNormalize(
    n0 * in.normal.x + n1 * in.normal.y + n2 * in.normal.z,
    float3(0.0f, 1.0f, 0.0f)
  );

  float3 wn = abs(worldNormal);
  float2 triUV = (wn.y > wn.x && wn.y > wn.z)
    ? worldPos.xz
    : (wn.x > wn.z ? worldPos.zy : worldPos.xy);
  float2 ground = in.position.xz * float2(sx, sz);

  InstancedVaryings out;
  out.position = frame.projectionMatrix * viewPos;
  out.worldPos = worldPos;
  out.worldNormal = worldNormal;
  out.size = float3(sx, sy, sz);
  out.side = abs(in.normal);
  out.uv = in.uv;
  out.materialUV = computeSurfaceUV(
    material.kindAndFlags.y,
    worldPos,
    triUV,
    ground,
    in.uv,
    m[3].xz
  );
  out.color = inst.color;
  out.fogDepth = -viewPos.z;
  out.localY = in.position.y;
  return out;
}

fragment float4 instanced_fragment(
  InstancedVaryings in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]],
  constant MaterialUniforms &material [[buffer(3)]],
  texture2d<float> primaryTex [[texture(0)]],
  texture2d<float> secondaryTex [[texture(1)]],
  texture2d<float> skylineTex [[texture(2)]],
  depth2d<float> shadowMap [[texture(3)]]
) {
  uint kind = material.kindAndFlags.x;
  float3 diffuse = in.color.rgb * material.tintAndOpacity.rgb;
  float alpha = in.color.a * material.tintAndOpacity.a;
  float3 emissive = float3(0.0f);
  float surfaceStrength = frame.fillColorAndSurfaceStrength.w;

  // Unlit emissive materials (light, lamp) match Three.js MeshBasicMaterial with fog.
  if (kind == kMatLight || kind == kMatLamp) {
    float3 color = diffuse;
    float fogNear = frame.fogColorAndNear.w;
    float fogFar = frame.fogFarAndTimeAndSky.x;
    if (fogFar > fogNear) {
      color = mix(color, frame.fogColorAndNear.rgb, smoothstep(fogNear, fogFar, in.fogDepth));
    }
    return float4(color, alpha);
  }

  float3 geomNormal = safeNormalize(in.worldNormal, float3(0.0f, 1.0f, 0.0f));
  float3 shadeNormal = geomNormal;

  if (kind == kMatSurface) {
    float3 surfTint = sampleDetail(
      primaryTex,
      in.materialUV,
      material.meanAndWeight.rgb,
      material.meanAndWeight.w,
      surfaceStrength
    );
    diffuse *= surfTint;
    float surfH = dot(surfTint, float3(0.299f, 0.587f, 0.114f));
    shadeNormal = applySurfaceBump(
      in.worldPos,
      geomNormal,
      surfH,
      material.bumpAndPad.x,
      surfaceStrength
    );
  } else if (kind == kMatTexturedSolid) {
    float3 sn = abs(geomNormal);
    float2 sUV = (sn.y > sn.x && sn.y > sn.z)
      ? in.worldPos.xz
      : (sn.x > sn.z ? in.worldPos.zy : in.worldPos.xy);
    // Keep very bright lane markings and pure white trim crisp while giving
    // concrete, stone, metal, and painted surfaces rich micro-texture.
    float lum = dot(diffuse, float3(0.299f, 0.587f, 0.114f));
    float texMask = mix(1.0f, 0.35f, smoothstep(0.78f, 0.96f, lum));
    float3 concreteGrain = sampleDetail(
      primaryTex,
      sUV * 1.15f,
      material.meanAndWeight.rgb,
      material.meanAndWeight.w,
      surfaceStrength
    );
    float3 graniteGrain = sampleDetail(
      secondaryTex,
      sUV * 0.62f,
      material.secondaryMeanAndWeight.rgb,
      material.secondaryMeanAndWeight.w,
      surfaceStrength
    );
    float3 grain = mix(concreteGrain, graniteGrain, 0.35f);
    diffuse *= mix(float3(1.0f), grain, texMask);
    // Subtle vertical grounding gradient (soft contact AO near base of each object).
    diffuse *= 0.90f + 0.10f * smoothstep(-0.5f, 0.35f, in.localY);
    float solidH = dot(grain, float3(0.299f, 0.587f, 0.114f));
    shadeNormal = applySurfaceBump(
      in.worldPos,
      geomNormal,
      solidH,
      material.bumpAndPad.x * texMask,
      surfaceStrength
    );
  } else if ((kind == kMatHouse || kind == kMatGlass) && in.side.y < 0.5f) {
    bool isGlass = (kind == kMatGlass);
    float night = frame.fogFarAndTimeAndSky.z;
    float dusk = frame.fogFarAndTimeAndSky.w;

    float2 density = isGlass ? float2(8.0f, 6.7f) : float2(5.7f, 5.4f);
    float faceWidth = mix(in.size.x, in.size.z, in.side.x);
    float2 grid = max(float2(1.0f), floor(float2(faceWidth, in.size.y) * density + 0.45f));
    float2 p = in.uv * grid;
    float2 cell = abs(fract(p) - 0.5f);
    float2 aa = min(fwidth(p) * 0.42f, float2(0.31f)) + 0.001f;
    float2 lot = floor(in.worldPos.xz + 0.5f);
    float roomHash = dot(floor(p), float2(23.187f, 7.32f)) + dot(lot, float2(3.61f, 9.53f));
    float variation = fract(sin(roomHash) * 138.387f);
    float blinds = fract(sin(roomHash * 4.2f) * 433.21f);
    float lightMask = smoothstep(0.5f, 0.52f, variation + blinds * 0.12f);
    float frameBand = 1.0f - smoothstep(0.02f, 0.093f, min(fract(p.y), 1.0f - fract(p.y)));
    float2 edges = isGlass ? float2(0.465f, 0.433f) : float2(0.285f, 0.29f);
    float2 masks = 1.0f - smoothstep(edges - aa, edges + aa, cell);
    float pane = masks.x * masks.y;
    float3 wall = diffuse;

    float3 eye = computeViewDir(in.worldPos, frame);
    float3 n = geomNormal;

    if (isGlass) {
      float3 reflected = mix(wall * 0.37f, wall * 1.24f + float3(0.08f, 0.16f, 0.19f), in.uv.y);
      reflected *= sampleDetail(primaryTex, p / 8.0f, kMeanGlass, 1.26f, surfaceStrength);
      float rim = pow(1.0f - saturate(dot(eye, n)), 4.0f);
      float3 ray = reflect(-eye, n);
      if (surfaceStrength > 0.5f) {
        float3 viewColor = reflectCity(
          skylineTex,
          in.worldPos,
          ray,
          night,
          dusk,
          frame.resolutionAndReflection.w
        );
        reflected = mix(reflected, viewColor * float3(0.57f, 0.88f, 1.02f), 0.46f + 0.30f * rim);
        emissive += viewColor * (0.08f + 0.23f * rim + night * 0.12f) * pane;
        float3 sunVec = frame.sunDirectionAndPower.xyz;
        float3 lightDir = safeNormalize(
          float3(sunVec.x, sunVec.y * 0.26f, sunVec.z),
          float3(0.0f, 1.0f, 0.0f)
        );
        float sunSpec = saturate(dot(ray, lightDir));
        float stripe = saturate(dot(
          safeNormalize2(ray.xz, float2(1.0f, 0.0f)),
          safeNormalize2(sunVec.xz, float2(1.0f, 0.0f))
        ));
        float sparkle = pow(sunSpec, 38.0f) +
          0.43f * pow(stripe, 96.0f) * smoothstep(0.14f, 0.99f, in.uv.y);
        emissive += mix(float3(1.0f, 0.94f, 0.74f), float3(1.0f, 0.48f, 0.17f), dusk) *
          sparkle * pane * (1.0f - night);
      }
      reflected += float3(0.12f, 0.2f, 0.27f) * rim;
      reflected = mix(reflected, float3(0.91f, 0.49f, 0.18f), dusk * in.uv.y * 0.48f);
      diffuse = mix(wall * 0.35f + 0.045f, reflected * (0.78f + variation * 0.34f), pane);
    } else {
      float2 wallUV = float2(in.uv.x * faceWidth, in.worldPos.y);
      float3 brickwork = sampleDetail(primaryTex, wallUV * 1.18f, kMeanBrick, 1.78f, surfaceStrength);
      float3 panels = sampleDetail(secondaryTex, wallUV * 1.55f, kMeanConcrete, 1.92f, surfaceStrength);
      wall *= mix(brickwork, panels, smoothstep(1.2f, 2.2f, in.size.y));
      // Subtle horizontal stone course / cornice band between stories.
      float course = 1.0f - smoothstep(0.0f, 0.055f, abs(fract(p.y) - 0.04f));
      wall *= 1.0f - course * 0.11f;
      // Crisp sky-reflecting tint on masonry windows with subtle Fresnel rim.
      float wOneMinus = 1.0f - saturate(dot(eye, n));
      float wRim = wOneMinus * wOneMinus * wOneMinus;
      float3 windowCol = mix(float3(0.035f, 0.089f, 0.14f), float3(0.18f, 0.36f, 0.46f), variation);
      windowCol += float3(0.09f, 0.15f, 0.22f) * wRim * (1.0f - night * 0.7f);
      if (variation > 0.93f) {
        windowCol = float3(1.0f, 0.69f, 0.26f);
      }
      diffuse = mix(wall, windowCol, pane);
    }

    diffuse *= 0.73f + 0.27f * smoothstep(0.0f, 0.48f, in.worldPos.y);
    diffuse *= 1.0f - frameBand * 0.08f;

    // Recessed parallax rooms slide behind exterior frames and fade before shimmering.
    float detail = (1.0f - smoothstep(0.041f, 0.104f, max(aa.x, aa.y))) * surfaceStrength;
    float aperture = 1.0f;
    if (detail > 0.01f) {
      float2 localUV = (fract(p) - 0.5f) / edges;
      float2 offset = float2(dot(eye, float3(n.z, 0.0f, -n.x)), eye.y) *
        0.20f / max(0.37f, dot(eye, n));
      float2 room = localUV - offset;
      float recess = smoothstep(0.87f, 1.05f, max(abs(room.x), abs(room.y)));
      float shade = step(0.48f, blinds) *
        smoothstep(1.48f - 1.61f * blinds, 1.60f - 1.61f * blinds, room.y);
      float bar = 1.0f - smoothstep(0.018f, 0.045f + aa.x * 2.0f, abs(localUV.x));
      float slat = 0.87f + 0.13f * cos(room.y * 28.0f) * (1.0f - smoothstep(0.014f, 0.04f, aa.y));
      float3 inner = mix(diffuse, float3(0.49f, 0.47f, 0.39f) * slat, 0.46f * shade);
      inner *= 1.0f - 0.44f * recess;
      inner = mix(inner, wall * 0.36f + 0.04f, 0.73f * bar);
      diffuse = mix(diffuse, inner, pane * detail);
      aperture -= detail * max(0.8f * bar, max(0.42f * recess, 0.55f * shade));
    }

    float lit = pane * aperture * lightMask * (night + dusk * 0.47f);
    float3 tungsten = float3(0.99f, 0.52f, 0.16f);
    float3 skyLight = float3(0.22f, 0.53f, 0.81f);
    float3 warmth = mix(
      tungsten,
      skyLight,
      step(0.75f, fract(lot.x * 0.3f + lot.y * 0.16f + variation * 0.25f))
    );
    emissive += warmth * lit * (0.33f + 0.68f * blinds);
    emissive += night * pane * float3(0.003f, 0.016f, 0.033f);
  } else if (kind == kMatHouse || kind == kMatGlass) {
    // Textured flat rooftops with concrete/membrane grain and subtle parapet-edge AO.
    float2 roofUV = in.worldPos.xz * 1.15f;
    diffuse *= sampleDetail(secondaryTex, roofUV, kMeanConcrete, 1.35f, surfaceStrength);
    float edgeDist = min(min(in.uv.x, 1.0f - in.uv.x), min(in.uv.y, 1.0f - in.uv.y));
    float parapetAO = 0.78f + 0.22f * smoothstep(0.0f, 0.11f, edgeDist);
    float2 seam = abs(fract(in.worldPos.xz * 2.4f) - 0.5f);
    float seamLine = 1.0f - 0.06f * (1.0f - smoothstep(0.46f, 0.495f, max(seam.x, seam.y)));
    diffuse *= parapetAO * seamLine;
  }

  bool receiveShadow = material.kindAndFlags.z != 0;
  float3 outColor = shadePhong(
    diffuse,
    emissive,
    material.specularAndShininess.rgb,
    material.specularAndShininess.w,
    in.worldPos,
    shadeNormal,
    geomNormal,
    in.fogDepth,
    receiveShadow,
    shadowMap,
    frame
  );
  return float4(outColor, alpha);
}

// MARK: Terrain Shader

struct TerrainVaryings {
  float4 position [[position]];
  float3 field;
  float3 worldNormal;
  float3 color;
  float fogDepth;
};

vertex TerrainVaryings terrain_vertex(
  TerrainVertexIn in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]]
) {
  float4 viewPos = frame.viewMatrix * float4(in.position, 1.0f);
  TerrainVaryings out;
  out.position = frame.projectionMatrix * viewPos;
  out.field = in.position;
  out.worldNormal = in.normal;
  out.color = in.color;
  out.fogDepth = -viewPos.z;
  return out;
}

fragment float4 terrain_fragment(
  TerrainVaryings in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]],
  texture2d<float> meadowTex [[texture(0)]],
  texture2d<float> graniteTex [[texture(1)]],
  texture2d<float> sandTex [[texture(2)]],
  texture2d<float> shoreMaskTex [[texture(3)]],
  depth2d<float> shadowMap [[texture(4)]]
) {
  float surfaceStrength = frame.fillColorAndSurfaceStrength.w;
  float gridSize = max(frame.resolutionAndReflection.w, 1.0f);
  float3 field = in.field;
  float2 bed = field.xz + float2(field.y * 0.27f, field.y * 0.6f);

  float3 turf = sampleDetail(meadowTex, bed * 0.48f, kMeanMeadow, 0.94f, surfaceStrength);
  float3 crag = sampleDetail(graniteTex, bed * 0.28f, kMeanGranite, 1.45f, surfaceStrength);
  float3 dune = sampleDetail(sandTex, bed * 0.74f, kMeanSand, 1.62f, surfaceStrength);

  float beach = 1.0f - smoothstep(-0.15f, 0.01f, field.y);
  float apron = shoreMaskTex.sample(kLinearNoMipSampler, (field.xz + 0.5f) / gridSize).r;
  float sandCoverage = smoothstep(
    0.02f,
    0.83f,
    apron + 0.19f * (valueNoise2(bed * 3.0f) - 0.5f) * apron
  );
  float3 sandColor = mix(
    float3(0.62f, 0.382f, 0.166f),
    float3(0.97f, 0.775f, 0.435f),
    smoothstep(-0.19f, -0.025f, field.y)
  );
  float3 diffuse = mix(in.color, sandColor, sandCoverage);
  beach = max(beach, sandCoverage);

  float graniteWeight = smoothstep(1.6f, 4.8f, field.y) * (1.0f - smoothstep(6.9f, 8.4f, field.y));
  diffuse *= mix(mix(turf, dune, beach), crag, graniteWeight);

  float clumps = valueNoise2(bed * 1.9f) * 0.45f +
    valueNoise2(bed * 7.3f) * 0.35f +
    valueNoise2(bed * 25.0f) * 0.2f;
  float grit = hash21(floor(bed * 65.0f));
  float slope = smoothstep(0.4f, 3.0f, field.y);
  diffuse *= 0.99f + 0.26f * (clumps - 0.5f) + 0.054f * (grit - 0.5f);
  diffuse += float3(0.014f, 0.013f, 0.002f) * smoothstep(0.7f, 0.8f, clumps);
  diffuse *= 1.0f + slope * (0.32f * (valueNoise2(bed * 5.3f) - 0.5f) +
    0.085f * sin(22.0f * field.y + clumps * 4.0f));

  float3 outColor = shadeLambert(
    diffuse,
    float3(0.0f),
    field,
    in.worldNormal,
    in.fogDepth,
    true,
    shadowMap,
    frame
  );
  return float4(outColor, 1.0f);
}

// MARK: Animated Water Shader

struct WaterVaryings {
  float4 position [[position]];
  float3 worldPos;
  float3 worldNormal;
  float3 wet; // xy = world xz, z = shore (bank distance)
  float fogDepth;
};

vertex WaterVaryings water_vertex(
  WaterVertexIn in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]]
) {
  float4 viewPos = frame.viewMatrix * float4(in.position, 1.0f);
  WaterVaryings out;
  out.position = frame.projectionMatrix * viewPos;
  out.worldPos = in.position;
  out.worldNormal = in.normal;
  out.wet = float3(in.position.xz, in.shore);
  out.fogDepth = -viewPos.z;
  return out;
}

fragment float4 water_fragment(
  WaterVaryings in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]],
  texture2d<float> shoreMaskTex [[texture(0)]],
  texture2d<float> mirrorTex [[texture(1)]],
  depth2d<float> shadowMap [[texture(2)]]
) {
  float now = frame.fogFarAndTimeAndSky.y;
  float night = frame.fogFarAndTimeAndSky.z;
  float dusk = frame.fogFarAndTimeAndSky.w;
  float2 resolution = max(frame.resolutionAndReflection.xy, float2(1.0f));
  float reflection = frame.resolutionAndReflection.z;
  float gridSize = max(frame.resolutionAndReflection.w, 1.0f);

  float2x2 rot = float2x2(float2(0.81f, 0.586f), float2(-0.586f, 0.81f));
  float2 p = rot * in.wet.xy;
  float t = now * 0.36f;
  float wave = valueNoise2(p * float2(3.8f, 16.0f) + float2(t, -t * 1.5f));
  float swell = valueNoise2(p * float2(1.4f, 4.0f) + float2(t * 0.6f, t));
  float edge = -in.wet.z + 0.09f * wave + 0.085f * sin(p.y * 7.0f + t);

  float3 sea = mix(
    float3(0.014f, 0.64f, 0.68f),
    float3(0.008f, 0.251f, 0.58f),
    smoothstep(0.0f, 1.9f, edge + 0.38f * swell)
  );
  sea = mix(sea, float3(0.005f, 0.165f, 0.44f), smoothstep(2.4f, 11.0f, edge + 0.5f * swell));
  sea += float3(0.018f, 0.061f, 0.078f) * (swell + wave - 0.8f);
  sea += float3(0.42f, 0.56f, 0.59f) * smoothstep(0.86f, 0.99f, wave + 0.063f * swell);

  float surf = pow(0.5f + 0.5f * sin(edge * 12.0f - now * 1.35f + 2.0f * swell), 6.0f);
  sea += float3(0.14f, 0.19f, 0.18f) * surf *
    (1.0f - smoothstep(0.08f, 1.3f, edge)) * smoothstep(0.04f, 0.22f, edge);
  sea += float3(0.37f, 0.36f, 0.25f) * (1.0f - smoothstep(0.045f, 0.18f, edge));

  float ripples = valueNoise2(p * float2(6.1f, 43.0f) - float2(t * 0.36f, t));
  float streak = smoothstep(0.87f, 0.97f, ripples * 0.6f + wave * 0.4f);
  float3 rippleSun = mix(float3(1.0f, 0.98f, 0.8f), float3(1.0f, 0.41f, 0.11f), dusk);
  sea = mix(sea, float3(0.12f, 0.29f, 0.42f), dusk * 0.46f);
  sea += rippleSun * streak * 0.55f;

  float3 emissive = float3(0.0f);
  if (reflection > 0.5f) {
    // Both Metal fragment [[position]] and MTLTexture UVs have origin at top-left.
    float2 coords = in.position.xy / resolution;
    float2 delta = float2(swell + wave - 1.0f, ripples + wave - 1.0f);
    float2 projected = float2(1.0f - coords.x, coords.y) + delta * float2(0.007f, 0.019f);
    float4 mirrored = mirrorTex.sample(
      kLinearClampSampler,
      clamp(projected, float2(0.001f), float2(0.999f)),
      level(0.46f)
    );
    float strength = smoothstep(-0.12f, 0.54f, edge) * (0.38f + 0.32f * swell + 0.28f * night);
    sea *= 1.0f - mirrored.a * strength * 0.78f;
    emissive += mirrored.rgb * strength * (0.55f + night * 0.52f);
    float glow = exp(-abs(coords.x - 0.23f + 0.11f * delta.x) * 6.0f);
    emissive += dusk * glow * (0.07f + 0.59f * wave * wave + 0.55f * streak) *
      float3(0.99f, 0.41f, 0.105f);
  }
  emissive += night * float3(0.003f, 0.012f, 0.036f) * (0.45f + swell);

  // Subtle grazing-angle Fresnel sky sheen on open water.
  if (frame.cameraPositionAndOrtho.w < 0.5f) {
    float3 viewDir = safeNormalize(
      frame.cameraPositionAndOrtho.xyz - in.worldPos,
      float3(0.0f, 1.0f, 0.0f)
    );
    float fresnel = pow(1.0f - saturate(viewDir.y), 4.0f) * smoothstep(0.0f, 0.8f, edge);
    sea = mix(sea, frame.fogColorAndNear.rgb, fresnel * 0.28f);
  }

  float coast = shoreMaskTex.sample(kLinearNoMipSampler, (in.wet.xy + 0.5f) / gridSize).r;
  float swash = edge + 0.066f * sin(now * 1.12f + p.x * 2.3f) + 0.042f * (wave - 0.5f);
  float3 lagoon = mix(
    float3(0.65f, 0.79f, 0.56f),
    float3(0.048f, 0.66f, 0.71f),
    smoothstep(0.03f, 0.58f, swash)
  );
  sea = mix(sea, lagoon, coast * (1.0f - smoothstep(0.3f, 1.36f, swash)) * 0.86f);
  sea += coast * float3(0.68f, 0.63f, 0.53f) * (0.54f + 0.46f * wave) *
    (1.0f - smoothstep(0.024f, 0.11f, abs(swash - 0.085f)));

  float3 outColor = shadeLambert(
    sea,
    emissive,
    in.worldPos,
    in.worldNormal,
    in.fogDepth,
    true,
    shadowMap,
    frame
  );
  return float4(outColor, 1.0f);
}

// MARK: Sky Dome Shader

struct SkyVaryings {
  float4 position [[position]];
  float3 dir;
};

vertex SkyVaryings sky_vertex(
  VertexIn in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]]
) {
  SkyVaryings out;
  float3 dir = safeNormalize(in.position, float3(0.0f, 1.0f, 0.0f));
  float3x3 rotView = float3x3(
    frame.viewMatrix[0].xyz,
    frame.viewMatrix[1].xyz,
    frame.viewMatrix[2].xyz
  );
  float4 clip = frame.projectionMatrix * float4(rotView * dir, 1.0f);
  // Keep the dome clamped to the far plane so it never occludes scenery.
  out.position = float4(clip.xy, clip.w * 0.9999f, clip.w);
  out.dir = dir;
  return out;
}

fragment float4 sky_fragment(
  SkyVaryings in [[stage_in]],
  constant FrameUniforms &frame [[buffer(2)]]
) {
  float3 haze = frame.fogColorAndNear.rgb;
  if (frame.cameraPositionAndOrtho.w > 0.5f) {
    return float4(haze, 1.0f);
  }
  float night = frame.fogFarAndTimeAndSky.z;
  float dusk = frame.fogFarAndTimeAndSky.w;
  float3 d = safeNormalize(in.dir, float3(0.0f, 1.0f, 0.0f));

  float3 dayZenith = float3(0.16f, 0.48f, 0.84f);
  float3 duskZenith = float3(0.24f, 0.16f, 0.44f);
  float3 nightZenith = float3(0.012f, 0.032f, 0.095f);
  float3 zenith = mix(mix(dayZenith, duskZenith, dusk), nightZenith, night);

  float up = smoothstep(0.0f, 0.72f, max(d.y, 0.0f));
  float3 color = mix(haze, zenith, up);

  // Soft sun halo (day/sunset) or crisp moon glow (night) aligned with sunDir.
  float3 sunDir = safeNormalize(frame.sunDirectionAndPower.xyz, float3(0.0f, 1.0f, 0.0f));
  float align = saturate(dot(d, sunDir));
  float aboveHorizon = smoothstep(-0.02f, 0.08f, d.y);
  if (night > 0.5f) {
    float moonDisc = smoothstep(0.9992f, 0.9997f, align);
    float moonHalo = pow(align, 48.0f) * 0.18f;
    color += float3(0.55f, 0.70f, 1.0f) * (moonDisc * 0.9f + moonHalo) * aboveHorizon * night;
  } else {
    float sunHalo = pow(align, 12.0f) * (0.14f + 0.28f * dusk) +
      pow(align, 160.0f) * (0.55f + 0.45f * dusk);
    float3 sunTint = mix(float3(1.0f, 0.95f, 0.82f), float3(1.0f, 0.50f, 0.18f), dusk);
    color += sunTint * sunHalo * aboveHorizon * (1.0f - night);
  }

  return float4(color, 1.0f);
}

// MARK: Overlay and Grid Shaders

struct OverlayVaryings {
  float4 position [[position]];
  float4 color;
};

vertex OverlayVaryings overlay_vertex(
  VertexIn in [[stage_in]],
  device const InstanceData *instances [[buffer(1)]],
  constant FrameUniforms &frame [[buffer(2)]],
  uint instanceId [[instance_id]]
) {
  InstanceData inst = instances[instanceId];
  float4 worldPos = inst.modelMatrix * float4(in.position, 1.0f);
  OverlayVaryings out;
  out.position = frame.viewProjectionMatrix * worldPos;
  out.color = inst.color;
  return out;
}

fragment float4 overlay_fragment(
  OverlayVaryings in [[stage_in]],
  constant OverlayUniforms &overlay [[buffer(3)]]
) {
  return float4(
    in.color.rgb * overlay.colorAndOpacity.rgb,
    in.color.a * overlay.colorAndOpacity.a
  );
}

vertex float4 grid_vertex(
  device const float4 *positions [[buffer(0)]],
  constant FrameUniforms &frame [[buffer(2)]],
  uint vertexId [[vertex_id]]
) {
  return frame.viewProjectionMatrix * float4(positions[vertexId].xyz, 1.0f);
}

fragment float4 grid_fragment(
  constant OverlayUniforms &overlay [[buffer(3)]]
) {
  return overlay.colorAndOpacity;
}

// MARK: Streetlight Additive Impostor Shader

struct LampVaryings {
  float4 position [[position]];
  float2 p;
  float3 tint;
};

vertex LampVaryings lamp_vertex(
  VertexIn in [[stage_in]],
  device const InstanceData *instances [[buffer(1)]],
  constant FrameUniforms &frame [[buffer(2)]],
  constant LampUniforms &lamp [[buffer(3)]],
  uint instanceId [[instance_id]]
) {
  InstanceData inst = instances[instanceId];
  float4 viewPos;
  if (lamp.params.x > 0.5f) {
    viewPos = frame.viewMatrix * (inst.modelMatrix * float4(in.position.x, 0.0f, in.position.y, 1.0f));
  } else {
    viewPos = frame.viewMatrix * (inst.modelMatrix * float4(0.0f, 0.0f, 0.0f, 1.0f));
    viewPos.xy += in.position.xy * length(inst.modelMatrix[0].xyz);
  }

  LampVaryings out;
  out.position = frame.projectionMatrix * viewPos;
  out.p = in.position.xy * 2.0f;
  out.tint = inst.color.rgb;
  return out;
}

fragment float4 lamp_fragment(
  LampVaryings in [[stage_in]],
  constant LampUniforms &lamp [[buffer(3)]]
) {
  float d = dot(in.p, in.p);
  float falloff = max(0.0f, 1.0f - d);
  float intensity = (lamp.params.x > 0.5f)
    ? (falloff * falloff * 0.181f)
    : ((0.048f / (d + 0.018f)) * falloff);
  float weight = lamp.params.y + 0.34f * lamp.params.z;
  return float4(in.tint * intensity * weight, 1.0f);
}

// MARK: Full-Screen Post-Process, Contact AO, and Scenery Copy Shaders

struct FullScreenVaryings {
  float4 position [[position]];
  float2 uv; // (0, 0) at top-left, (1, 1) at bottom-right (Metal texture space)
};

constant float2 kFullScreenPositions[3] = {
  float2(-1.0f, -1.0f),
  float2( 3.0f, -1.0f),
  float2(-1.0f,  3.0f),
};

constant float2 kFullScreenUVs[3] = {
  float2(0.0f,  1.0f),
  float2(2.0f,  1.0f),
  float2(0.0f, -1.0f),
};

vertex FullScreenVaryings post_vertex(uint vertexId [[vertex_id]]) {
  FullScreenVaryings out;
  out.position = float4(kFullScreenPositions[vertexId], 0.0f, 1.0f);
  out.uv = kFullScreenUVs[vertexId];
  return out;
}

inline float linearizeDepth(
  depth2d<float> depthTex,
  float2 uv,
  float4x4 inverseProj
) {
  // Metal NDC depth is already in [0, 1] (unlike OpenGL's [-1, 1]).
  float d = depthTex.sample(kNearestClampSampler, clamp(uv, float2(0.0f), float2(1.0f)));
  float denom = inverseProj[2][3] * d + inverseProj[3][3];
  return (inverseProj[2][2] * d + inverseProj[3][2]) /
    (abs(denom) > 1e-6f ? denom : 1e-6f);
}

inline float horizonTerm(float dz, float r) {
  return dz * rsqrt(max(r * r + dz * dz, 1e-8f)) *
    (1.0f - smoothstep(r * 2.0f, r * 7.0f, abs(dz)));
}

// Matches contactShader in cache.ts: opposing-sample horizon AO plus a
// mipmap light pyramid for subtle bloom and dusk/night atmospheric glow.
fragment float4 contact_ao_fragment(
  FullScreenVaryings in [[stage_in]],
  constant ContactAOUniforms &u [[buffer(0)]],
  texture2d<float> imageTex [[texture(0)]],
  depth2d<float> depthTex [[texture(1)]]
) {
  float2 v = in.uv;
  float2 resolution = max(u.resolutionAndRadius.xy, float2(1.0f));
  float radius = max(u.resolutionAndRadius.z, 1.0f);
  float night = u.skyParams.x;
  float dusk = u.skyParams.y;

  float3 c = imageTex.sample(kLinearClampSampler, v, level(0.0f)).rgb;

  if (u.skyParams.z > 0.5f) {
    float range = linearizeDepth(depthTex, v, u.inverseProjection);
    float occlusion = 0.0f;
    for (int k = 0; k < 8; ++k) {
      float a = float(k) * 2.39996f;
      float px = 1.75f + radius * float(k) / 7.0f;
      float2 d = float2(cos(a), sin(a)) * px / resolution;
      float r = 0.25f * px / radius;
      float cavity = horizonTerm(linearizeDepth(depthTex, v + d, u.inverseProjection) - range, r) +
        horizonTerm(linearizeDepth(depthTex, v - d, u.inverseProjection) - range, r);
      occlusion += max(0.0f, cavity - 0.11f);
    }
    c *= mix(float3(1.0f), float3(0.48f, 0.54f, 0.64f), saturate(occlusion * 0.135f));
  }

  if (u.skyParams.w > 0.5f) {
    float3 small = imageTex.sample(kLinearClampSampler, v, level(2.1f)).rgb;
    float3 halo = imageTex.sample(kLinearClampSampler, v, level(4.1f)).rgb;
    c += max(small - 0.7f, 0.0f) * 0.14f + max(halo - 0.6f, 0.0f) * 0.1f;
    c += night * (max(small - 0.11f, 0.0f) * 0.52f + max(halo - 0.075f, 0.0f) * 0.68f);
    float3 soft = imageTex.sample(kLinearClampSampler, v, level(5.65f)).rgb;
    c += max(soft - 0.48f, 0.0f) * 0.092f;
    // Flip v.y so the warm dusk gradient sits at the top-left like WebGL.
    float topY = 1.0f - v.y;
    c += dusk * float3(0.105f, 0.046f, 0.01f) * smoothstep(0.4f, 1.0f, topY - 0.42f * v.x);
    c += night * float3(1.0f, 0.74f, 0.51f) * max(soft.r - 0.071f, 0.0f) * 0.22f;
    c += dusk * float3(1.0f, 0.56f, 0.25f) * max(small.r - 0.49f, 0.0f) * 0.2f;
  }

  c *= mix(
    float3(1.0f),
    float3(0.97f, 1.015f, 1.06f),
    1.0f - smoothstep(0.03f, 0.36f, dot(c, float3(0.2f, 0.7f, 0.1f)))
  );
  return float4(c, 1.0f);
}

struct SceneryCopyOut {
  float4 color [[color(0)]];
  float depth [[depth(any)]];
};

// Restores the cached static scenery color and depth into the dynamic pass.
fragment SceneryCopyOut scenery_copy_fragment(
  FullScreenVaryings in [[stage_in]],
  texture2d<float> imageTex [[texture(0)]],
  depth2d<float> depthTex [[texture(1)]]
) {
  SceneryCopyOut out;
  out.color = imageTex.sample(kLinearNoMipSampler, in.uv);
  out.depth = depthTex.sample(kNearestClampSampler, in.uv);
  return out;
}

// Subtle miniature tilt-shift lens blur + vignette + optional ACES / sRGB encode.
fragment float4 post_fragment(
  FullScreenVaryings in [[stage_in]],
  constant PostUniforms &u [[buffer(0)]],
  texture2d<float> imageTex [[texture(0)]]
) {
  float2 v = in.uv;
  float2 pixel = u.pixelAndBlur.xy;
  float blur = u.pixelAndBlur.z;
  float vignette = u.pixelAndBlur.w;

  // Match WebGL abs(v.y - 0.48) with bottom-left origin.
  float k = smoothstep(0.235f, 0.545f, abs((1.0f - v.y) - 0.48f)) * blur;
  float3 c = imageTex.sample(kLinearNoMipSampler, v).rgb;
  if (k > 0.05f) {
    float2 r = k * pixel * 2.6f;
    float3 b = float3(0.0f);
    for (int i = 1; i <= 12; ++i) {
      float a = float(i) * 2.39996f;
      float2 offset = r * sqrt(float(i) / 12.0f) * float2(cos(a), sin(a));
      b += imageTex.sample(kLinearNoMipSampler, clamp(v + offset, float2(0.0f), float2(1.0f))).rgb;
    }
    c = (c + b) * (1.0f / 13.0f);
  }

  float2 centered = v - 0.5f;
  c *= mix(1.0f, 1.035f - 0.25f * dot(centered, centered), vignette);

  float exposure = u.outputParams.z > 0.0f ? u.outputParams.z : 1.0f;
  c = max(c * exposure, float3(0.0f));
  if (u.outputParams.y > 0.0f) {
    c = mix(c, acesFilm(c), saturate(u.outputParams.y));
  }
  if (u.outputParams.x > 0.5f) {
    c = linearToSRGB(c);
  }
  return float4(c, 1.0f);
}
