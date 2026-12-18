#include <metal_stdlib>
using namespace metal;

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FullscreenOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

struct MaskParams {
    float4 row0;
    float4 row1;
    float4 row2;
    float edge;
};

fragment float4 maskFragment(FullscreenOut in [[stage_in]],
                             texture2d<float> lyrics [[texture(0)]],
                             sampler linearSampler [[sampler(0)]],
                             constant MaskParams &params [[buffer(0)]]) {
    float3 screen = float3(in.uv, 1.0);
    float3 projected = float3(dot(params.row0.xyz, screen), dot(params.row1.xyz, screen), dot(params.row2.xyz, screen));
    float w = max(projected.z, 0.0001);
    float2 local = projected.xy / w;
    bool inside = projected.z > 0.0 && all(local >= float2(0.0)) && all(local <= float2(1.0));
    float4 texel = lyrics.sample(linearSampler, clamp(local, float2(0.0), float2(1.0)));
    float3 straight = texel.rgb / max(texel.a, 0.0001);
    float luma = dot(straight, float3(0.299, 0.587, 0.114));
    float bright = mix(0.4, 1.0, smoothstep(0.04, 0.8, luma));
    float mask = texel.a * bright * (inside ? 1.0 : 0.0);
    mask = (mask + pow(mask, 3.0) * 0.6) * params.edge;
    return float4(float3(mask), 1.0);
}

struct RimParams {
    float2 light;
    float2 sceneTexel;
    float2 aspect;
    float spotReach;
    float spotStroke;
};

fragment float4 rimFragment(FullscreenOut in [[stage_in]],
                            texture2d<float> scene [[texture(0)]],
                            sampler linearSampler [[sampler(0)]],
                            constant RimParams &params [[buffer(0)]]) {
    float sharp = 0.0;
    float radius = max(0.5, params.spotStroke);
    for (int j = -3; j <= 3; j++) {
        for (int i = -3; i <= 3; i++) {
            float2 offset = float2(float(i), float(j)) * (radius / 3.0);
            if (length(offset) <= radius + 0.001) {
                sharp = max(sharp, scene.sample(linearSampler, in.uv + offset * params.sceneTexel).r);
            }
        }
    }
    float present = smoothstep(0.0015, 0.02, sharp);
    float distanceToLight = length((params.light - in.uv) * params.aspect);
    float falloff = mix(9.0, 0.4, params.spotReach);
    float lit = (sharp * sharp) * present / (1.0 + distanceToLight * distanceToLight * falloff);
    return float4(float3(lit), 1.0);
}

constant float BLUR_CENTER_WEIGHT = 0.0799404796215474;
constant float2 BLUR_TAPS[8] = {
    float2(1.48500449838059, 0.15215191554518462),
    float2(3.4650570548417856, 0.12482060361420404),
    float2(5.445220764892785, 0.08739756064091182),
    float2(7.42555748318834, 0.052228984400379486),
    float2(9.406126897065857, 0.026638884372877224),
    float2(11.386985823860664, 0.011595876612829572),
    float2(13.368187582263898, 0.004307876491458321),
    float2(15.0, 0.0008880585113811997),
};

struct RimBlurParams {
    float2 direction;
    float2 texelSize;
};

static float3 sampleClamped(texture2d<float> source, sampler s, float2 uv, float2 texelSize) {
    float2 halfTexel = texelSize * 0.5;
    return source.sample(s, clamp(uv, halfTexel, float2(1.0) - halfTexel)).rgb;
}

fragment float4 rimBlurFragment(FullscreenOut in [[stage_in]],
                                texture2d<float> source [[texture(0)]],
                                sampler linearSampler [[sampler(0)]],
                                constant RimBlurParams &params [[buffer(0)]]) {
    float3 color = sampleClamped(source, linearSampler, in.uv, params.texelSize) * BLUR_CENTER_WEIGHT;
    for (int index = 0; index < 8; index++) {
        float2 tap = BLUR_TAPS[index];
        color += sampleClamped(source, linearSampler, in.uv + params.direction * tap.x, params.texelSize) * tap.y;
        color += sampleClamped(source, linearSampler, in.uv - params.direction * tap.x, params.texelSize) * tap.y;
    }
    return float4(color, 1.0);
}

struct CompositeParams {
    float4 flareColor;
    float4 tailColor;
    float4 paintA;
    float4 paintB;
    float4 paintC;
    float4 paintD;
    float4 baseColor;
    float2 light;
    float2 aspect;
    float2 center;
    float rimIntensity;
    float spread;
    float beamIntensity;
    float filmGrain;
    float smoothness;
    float spotFocus;
    float scatter;
    float rimFill;
    float edgeFade;
    float maskReach;
    float time;
    float flicker;
    float hdrBoost;
    float halo;
    float backdrop;
    float coverMix;
    uint frameIndex;
};

static float3 resolveDarkColor(float3 radiance) {
    return max(float3(0.0), float3(1.0) - exp(-radiance * 1.3));
}

static float hash1(float n) {
    return fract(sin(n * 12.9898) * 43758.5453);
}

static float noise1(float x) {
    float i = floor(x);
    float f = fract(x);
    float u = f * f * (3.0 - 2.0 * f);
    return mix(hash1(i), hash1(i + 1.0), u);
}

static float streakFlicker(float2 direction, constant CompositeParams &p) {
    float angle = atan2(direction.y * p.aspect.y, direction.x * p.aspect.x);
    float fine = noise1(angle * 46.0 + p.time * 2.3);
    float broad = noise1(angle * 11.0 - p.time * 0.9);
    float shimmer = noise1(angle * 90.0 + p.time * 9.0);
    float streaks = fine * 0.5 + broad * 0.35 + shimmer * 0.15;
    return mix(1.0, 0.35 + streaks * 1.3, p.flicker);
}

static float3 paint(float t, constant CompositeParams &p) {
    float3 colors[4] = { p.paintA.rgb, p.paintB.rgb, p.paintC.rgb, p.paintD.rgb };
    float x = fract(t) * 4.0;
    uint i = uint(floor(x)) % 4u;
    float f = smoothstep(0.0, 1.0, fract(x));
    return mix(colors[i], colors[(i + 1u) % 4u], f);
}

static float3 painterly(float2 direction, float reach, constant CompositeParams &p) {
    float angle = atan2(direction.y * p.aspect.y, direction.x * p.aspect.x);
    float broad = noise1(angle * 5.0 + p.time * 0.04);
    float strokes = noise1(angle * 17.0 + reach * 2.2 - p.time * 0.07);
    float wash = noise1(reach * 3.5 + angle * 3.0 + 7.0);
    float3 color = paint(broad * 0.8 + strokes * 0.45 + wash * 0.25, p);
    float depth = smoothstep(0.35, 1.4, reach);
    return mix(color, p.tailColor.rgb, depth * 0.45);
}

static float3 srgbToLinear(float3 c) {
    return select(pow((c + 0.055) / 1.055, float3(2.4)), c / 12.92, c <= 0.04045);
}

fragment float4 compositeFragment(FullscreenOut in [[stage_in]],
                                  texture2d<float> sceneTexture [[texture(0)]],
                                  texture2d<float> rimTexture [[texture(1)]],
                                  texture2d<float> rimBlurTexture [[texture(2)]],
                                  texture2d<float> blueNoise [[texture(3)]],
                                  texture2d<float> coverTexture [[texture(4)]],
                                  sampler linearSampler [[sampler(0)]],
                                  constant CompositeParams &params [[buffer(0)]]) {
    float2 uv = in.uv;
    float scene = sceneTexture.sample(linearSampler, uv).r;
    float rimSample = rimTexture.sample(linearSampler, uv).r;
    float rimBlur = rimBlurTexture.sample(linearSampler, uv).r;
    float2 direction = uv - params.light;
    float decay = mix(0.85, 0.975, params.spread);
    float density = mix(0.35, 1.15, params.spread);
    float2 delta = direction * (density / 48.0);
    float2 dimensions = float2(rimTexture.get_width(), rimTexture.get_height());
    uint2 pixel = uint2(clamp(uv * dimensions, float2(0.0), dimensions - float2(1.0)));
    uint2 offset = uint2(params.frameIndex * 73u, params.frameIndex * 23u);
    uint2 noisePixel = (pixel + offset) & uint2(127u);
    float noiseValue = blueNoise.read(noisePixel).r;
    float jitter = fract(noiseValue + float(params.frameIndex) * 0.61803398875);
    float2 coordinate = uv - delta * jitter * params.smoothness;
    float illumination = 1.0;
    float illuminationSum = 0.0;
    float rimRays = 0.0;
    for (int i = 0; i < 48; i++) {
        coordinate -= delta;
        float sharpRay = rimTexture.sample(linearSampler, coordinate).r;
        float blurredRay = rimBlurTexture.sample(linearSampler, coordinate).r;
        rimRays += mix(sharpRay, blurredRay, params.smoothness) * illumination;
        illuminationSum += illumination;
        illumination *= decay;
    }
    rimRays = rimRays / max(illuminationSum, 0.001) * 4.102966;

    float2 haloDelta = (uv - params.light) * params.aspect;
    float haloRadius = mix(0.05, 0.6, params.spotFocus);
    float halo = exp(-dot(haloDelta, haloDelta) / (haloRadius * haloRadius));
    float lineCoverage = max(scene, rimBlur * 0.65);
    float haloLine = halo * lineCoverage * params.rimIntensity * 1.1 * params.halo;
    float spot = max(rimSample, rimBlur * 0.85 * params.rimFill) * (1.0 + halo * 1.5 * params.halo);
    float scatterSignal = rimRays * params.beamIntensity * params.scatter * streakFlicker(direction, params);

    float reach = length(direction * params.aspect);
    float3 flare = params.flareColor.rgb;
    float3 rayColor = mix(flare, painterly(direction, reach, params), smoothstep(0.08, 0.5, reach));
    float3 radiance = flare * haloLine;
    radiance += mix(float3(1.0), flare, 0.5) * spot * params.rimIntensity;
    radiance += flare * spot * 0.4 * params.rimIntensity;
    radiance += rayColor * scatterSignal;

    float radialMask = smoothstep(1.35 * params.maskReach, 0.25 * params.maskReach, length((uv - params.center) * params.aspect));
    float3 color = resolveDarkColor(radiance * radialMask);
    float beamSignal = scatterSignal * radialMask;
    float verticalFadeWidth = max(params.edgeFade, 0.0001);
    float horizontalFadeWidth = verticalFadeWidth * params.aspect.y / max(params.aspect.x, 0.0001);
    float verticalEdgeMask = smoothstep(0.0, verticalFadeWidth, uv.y) * smoothstep(0.0, verticalFadeWidth, 1.0 - uv.y);
    float horizontalEdgeMask = smoothstep(0.0, horizontalFadeWidth, uv.x) * smoothstep(0.0, horizontalFadeWidth, 1.0 - uv.x);
    float edgeMask = verticalEdgeMask * horizontalEdgeMask;
    float shade = mix(1.25, 0.6, uv.y) * mix(1.0, 0.7, smoothstep(0.3, 0.9, length((uv - float2(0.5)) * params.aspect)));
    float2 coverUV = 0.5 + (uv - 0.5) * params.aspect / max(params.aspect.x, params.aspect.y);
    float3 cover = coverTexture.sample(linearSampler, coverUV).rgb * params.backdrop;
    float3 base = mix(params.baseColor.rgb, cover, params.coverMix) * shade;
    float3 light = color * edgeMask;
    float3 composed = float3(1.0) - (float3(1.0) - base) * (float3(1.0) - light);

    uint2 grainOffset = uint2(params.frameIndex * 37u + 53u, params.frameIndex * 109u + 17u);
    uint2 grainPixel = (pixel * uint2(3u, 5u) + grainOffset) & uint2(127u);
    float grainSample = blueNoise.read(grainPixel).r;
    float grain = (fract(grainSample + float(params.frameIndex) * 0.61803398875 + 0.38196601125) - 0.5) * 2.0;
    float beamGate = smoothstep(0.003, 0.05, beamSignal) * (1.0 - smoothstep(0.4, 1.0, beamSignal));
    float logoCoverage = max(scene, max(rimSample, rimBlur));
    float grainMask = beamGate * (1.0 - smoothstep(0.02, 0.3, logoCoverage)) * edgeMask;
    float3 grained = clamp(composed + float3(grain * params.filmGrain * grainMask), float3(0.0), float3(1.0));

    float3 linearColor = srgbToLinear(grained);
    float brightness = max(light.r, max(light.g, light.b));
    linearColor *= 1.0 + params.hdrBoost * smoothstep(0.3, 1.0, brightness);
    return float4(linearColor, 1.0);
}

fragment float4 copyFragment(FullscreenOut in [[stage_in]],
                             texture2d<float> source [[texture(0)]],
                             sampler linearSampler [[sampler(0)]]) {
    return float4(source.sample(linearSampler, in.uv).rgb, 1.0);
}

struct QuadVertex {
    float4 position;
    float2 uv;
};

struct QuadOut {
    float4 position [[position]];
    float2 uv;
};

vertex QuadOut lyricVertex(uint vid [[vertex_id]], constant QuadVertex *vertices [[buffer(0)]]) {
    QuadOut out;
    out.position = vertices[vid].position;
    out.uv = vertices[vid].uv;
    return out;
}

fragment float4 lyricFragment(QuadOut in [[stage_in]],
                              texture2d<float> lyrics [[texture(0)]],
                              sampler linearSampler [[sampler(0)]]) {
    float4 texel = lyrics.sample(linearSampler, in.uv);
    if (texel.a <= 0.0) {
        return float4(0.0);
    }
    return float4(srgbToLinear(texel.rgb / texel.a) * texel.a, texel.a);
}

struct ProgressiveBlurParams {
    float2 direction;
    float topHeight;
    float bottomHeight;
    float maxSigma;
    float curve;
};

static float blurAmount(float y, constant ProgressiveBlurParams &p) {
    float bottom = clamp((y - (1.0 - p.bottomHeight)) / max(p.bottomHeight, 0.0001), 0.0, 1.0);
    float top = clamp((p.topHeight - y) / max(p.topHeight, 0.0001), 0.0, 1.0);
    return pow(max(bottom, top), p.curve);
}

fragment float4 progressiveBlurFragment(FullscreenOut in [[stage_in]],
                                        texture2d<float> source [[texture(0)]],
                                        sampler linearSampler [[sampler(0)]],
                                        constant ProgressiveBlurParams &params [[buffer(0)]]) {
    float sigma = params.maxSigma * blurAmount(in.uv.y, params);
    float3 center = source.sample(linearSampler, in.uv).rgb;
    if (sigma < 0.35) {
        return float4(center, 1.0);
    }
    const int taps = 24;
    float stepSize = max(1.0, sigma * 3.0 / float(taps));
    float3 color = center;
    float total = 1.0;
    for (int i = 1; i <= taps; i++) {
        float distance = float(i) * stepSize;
        float weight = exp(-0.5 * (distance * distance) / (sigma * sigma));
        float2 offset = params.direction * distance;
        color += source.sample(linearSampler, in.uv + offset).rgb * weight;
        color += source.sample(linearSampler, in.uv - offset).rgb * weight;
        total += weight * 2.0;
    }
    return float4(color / total, 1.0);
}
