#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>

uniform sampler2D InSampler;
uniform sampler2D DepthSampler;

layout(std140) uniform SamplerInfo {
    vec2 OutSize;
    vec2 InSize;
};

layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;

const float SKY_DEPTH_THRESHOLD = 0.9999;
const float MAX_OUTPUT_CHANNEL = 0.92;
const vec3 LUMINANCE_WEIGHTS = vec3(0.2126, 0.7152, 0.0722);

float linearizeDepth(float depth) {
    const float nearPlane = 0.05;
    const float farPlane = 384.0;
    float denom = farPlane + nearPlane - (depth * 2.0 - 1.0) * (farPlane - nearPlane);
    return (2.0 * nearPlane * farPlane) / max(denom, 0.0001);
}

vec3 acesFilmic(vec3 color) {
    color = max(color, vec3(0.0));
    return clamp((color * (2.51 * color + 0.03)) / (color * (2.43 * color + 0.59) + 0.14), 0.0, 1.0);
}

vec2 clampUV(vec2 uv) {
    return clamp(uv, vec2(0.002), vec2(0.998));
}

float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 34.23);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

float waterShimmerPattern(vec2 uv, float t) {
    mat2 rotA = mat2(0.866, -0.500, 0.500, 0.866);
    mat2 rotB = mat2(0.500,  0.866, -0.866, 0.500);
    vec2 p1 = rotA * (uv * vec2(22.0, 38.0)) + vec2(t * 0.14, -t * 0.10);
    vec2 p2 = rotB * (uv * vec2(34.0, 56.0)) + vec2(-t * 0.11, t * 0.15);
    float c1 = abs(valueNoise(p1) - 0.5) * 2.0;
    float c2 = abs(valueNoise(p2) - 0.5) * 2.0;
    return pow(clamp(1.0 - min(c1, c2), 0.0, 1.0), 4.0);
}

float computeApotheosisSSAO(vec2 uv, vec2 texel, float depth) {
    vec2 dirs[8] = vec2[](
        vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
        vec2(0.707, 0.707), vec2(-0.707, 0.707), vec2(0.707, -0.707), vec2(-0.707, -0.707)
    );
    float radius = clamp(24.0 / max(depth, 1.2), 1.5, 6.0);
    float occ = 0.0;
    for (int i = 0; i < 8; i++) {
        float sDepth = linearizeDepth(texture(DepthSampler, clampUV(uv + dirs[i] * texel * radius)).r);
        float diff = depth - sDepth;
        if (diff > 0.04 && diff < 3.2) {
            occ += smoothstep(0.04, 1.4, diff);
        }
    }
    return 1.0 - clamp(occ * 0.24, 0.0, 0.58);
}

vec2 computeApotheosisGodrays(vec2 uv, vec2 texel, float depth) {
    vec2 sunDir = normalize(vec2(0.72, 0.69));
    float shadow = 0.0;
    float shaft = 0.0;
    for (int i = 1; i <= 8; i++) {
        vec2 sampleUV = uv + sunDir * texel * (float(i) * 3.8);
        if (sampleUV.x <= 0.002 || sampleUV.x >= 0.998 || sampleUV.y <= 0.002 || sampleUV.y >= 0.998) break;
        float sDepth = texture(DepthSampler, sampleUV).r;
        if (sDepth >= SKY_DEPTH_THRESHOLD) {
            shaft += (1.0 - float(i) / 64.0) * 0.015;
        } else {
            float diff = depth - linearizeDepth(sDepth);
            if (diff > 0.32 && diff < 36.0) {
                shadow += smoothstep(0.32, 2.5, diff) * (1.0 - float(i) / 64.0);
            }
        }
    }
    return vec2(1.0 - clamp(shadow * 0.14, 0.0, 0.60), shaft);
}

vec3 renderWaterAndRainSurface(vec2 uv, vec2 texel, vec3 color, float depth, float rain, bool apotheosis) {
    bool isWater = depth > 1.15 && color.b > color.r * 1.14 && color.g > color.r * 1.04 && color.b > 0.13 && depth < 140.0;
    float dX = dFdx(depth);
    float dY = dFdy(depth);
    bool flatSurface = abs(dX) < 0.25 && abs(dY) < 0.25;

    if (isWater && flatSurface) {
        float t = GameTime * 1950.0;
        vec2 waveUV = uv * vec2(18.0, 34.0) + vec2(t * 0.12, -t * 0.09);
        float w1 = valueNoise(waveUV);
        float w2 = valueNoise(waveUV * 2.15 - vec2(t * 0.09, t * 0.12));
        float wave = w1 * 0.58 + w2 * 0.42;

        if (apotheosis) {
            float w3 = valueNoise(waveUV * 4.4 + vec2(t * 0.16, t * 0.14));
            wave = wave * 0.78 + w3 * 0.22;
        }

        float distFade = smoothstep(140.0, 10.0, depth);
        float fresnel = clamp(pow(1.0 - uv.y, 2.2), 0.0, 1.0) * distFade;

        vec3 deepWater = vec3(0.03, 0.26, 0.42);
        vec3 shallowTurquoise = vec3(0.08, 0.52, 0.60);
        vec3 body = mix(deepWater, shallowTurquoise, clamp(wave * 0.90, 0.0, 1.0));
        vec3 skyRefl = mix(vec3(0.36, 0.62, 0.92), vec3(0.90, 0.96, 1.00), fresnel);

        float shimmer = waterShimmerPattern(uv, t * 1.45) * distFade * (1.0 - rain * 0.55);
        float sunSparkle = smoothstep(0.62, 0.90, wave * 0.55 + shimmer * 0.75) * 0.62 * distFade * (1.0 - rain * 0.75);

        vec3 waterCol = mix(color, mix(body, skyRefl, 0.28 + 0.54 * fresnel), 0.72 * distFade)
                      + vec3(0.42, 0.90, 0.98) * shimmer * 0.54
                      + vec3(0.95, 0.98, 1.00) * sunSparkle;

        if (apotheosis) {
            vec2 ripple = vec2((w1 - 0.5) * texel.x * 5.0, (w2 - 0.5) * texel.y * 5.4);
            for (int i = 1; i <= 5; i++) {
                vec2 rUV = vec2(clamp(uv.x + ripple.x, 0.004, 0.996), uv.y + texel.y * float(i) * 4.8 + ripple.y);
                if (rUV.y >= 0.94) break;
                float sDepth = texture(DepthSampler, rUV).r;
                if (sDepth >= 0.9985) break;
                float rDepth = linearizeDepth(sDepth);
                if (rDepth < depth * 1.25 && rDepth > depth * 0.62) {
                    vec3 rCol = texture(InSampler, rUV).rgb;
                    if (!(rCol.b > rCol.r * 1.18 && rCol.b > 0.18)) {
                        waterCol = mix(waterCol, rCol * 0.92, distFade * smoothstep(0.92, 0.72, uv.y) * 0.48);
                        break;
                    }
                }
            }
        }
        return waterCol;
    }

    if (rain > 0.04 && flatSurface && !isWater && depth > 1.15 && depth < 76.0) {
        float t = GameTime * 2400.0;
        float puddleNoise = valueNoise(uv * vec2(13.0, 21.0)) * 0.65 + valueNoise(uv * vec2(27.0, 41.0)) * 0.35;
        float puddleMask = smoothstep(0.42, 0.70, puddleNoise);
        float rainRipple = sin(valueNoise(uv * vec2(48.0, 72.0) + vec2(t * 0.15, -t * 0.12)) * 18.0) * 0.5 + 0.5;
        float wetStrength = rain * puddleMask * smoothstep(76.0, 5.0, depth) * smoothstep(0.78, 0.18, uv.y);

        vec3 wetSurface = color * (1.0 - 0.56 * rain);
        vec3 stormRefl = mix(vec3(0.32, 0.40, 0.52), vec3(0.66, 0.74, 0.86), 1.0 - uv.y);
        vec3 bounceCol = apotheosis
            ? mix(stormRefl, texture(InSampler, vec2(clamp(uv.x + (rainRipple - 0.5) * texel.x * 3.0, 0.004, 0.996), clamp(uv.y + texel.y * 9.0, 0.004, 0.996))).rgb, 0.48)
            : stormRefl;

        return mix(wetSurface, bounceCol + vec3(0.06, 0.08, 0.10) * rainRipple * puddleMask, wetStrength * 0.48);
    }

    return color;
}
vec3 applyHeldBlockLight(vec2 uv, vec3 color, float depth, int lightType) {
    if (lightType == 0 || depth > 14.5) return color;

    float distAtten = pow(clamp(1.0 - depth / 14.5, 0.0, 1.0), 1.80);
    vec2 centerOffset = (uv - vec2(0.50, 0.42)) * vec2(1.15, 0.88);
    float playerCircle = exp(-dot(centerOffset, centerOffset) * 2.1);
    float reach = distAtten * (0.22 + 0.78 * playerCircle) * 0.84;

    vec3 lightColor = vec3(1.24, 0.82, 0.32);
    vec3 tintShift  = vec3(1.16, 0.96, 0.74);
    float strength  = 0.64;

    if (lightType == 2) {
        lightColor = vec3(0.16, 0.98, 1.12);
        tintShift  = vec3(0.66, 1.12, 1.24);
    } else if (lightType == 3) {
        lightColor = vec3(0.76, 0.34, 1.14);
        tintShift  = vec3(1.06, 0.82, 1.26);
    } else if (lightType == 4) {
        lightColor = vec3(1.12, 0.64, 0.26);
        tintShift  = vec3(1.14, 0.90, 0.72);
        strength   = 0.56;
    } else if (lightType == 5) {
        lightColor = vec3(0.10, 0.68, 1.28);
        tintShift  = vec3(0.56, 0.92, 1.34);
        strength   = 0.64;
    }

    vec3 tintedBase = mix(color, color * tintShift, reach * 0.52);
    return tintedBase + (color * 0.42 + vec3(0.10)) * lightColor * reach * strength;
}

vec3 applyUnderwaterDepthAndRays(vec2 uv, vec3 color, float depth, float rain) {
    if (depth < 1.15) {
        return color * vec3(0.68, 0.92, 1.02);
    }
    float depthFactor = clamp(1.0 - exp(-depth * 0.048), 0.0, 0.86);
    vec3 shallowTint = vec3(0.07, 0.50, 0.60);
    vec3 abyssTint   = vec3(0.02, 0.15, 0.28);
    vec3 waterFog = mix(shallowTint, abyssTint, depthFactor);

    float t = GameTime * 750.0;
    float shaftNoise = valueNoise(vec2(uv.x * 3.6 + uv.y * 0.85, t * 0.05)) * 0.65
                     + valueNoise(vec2(uv.x * 7.4 + uv.y * 1.60, -t * 0.04)) * 0.35;
    float godRays = smoothstep(0.52, 0.92, shaftNoise)
                  * smoothstep(0.20, 0.95, uv.y)
                  * smoothstep(1.15, 4.5, depth)
                  * (1.0 - depthFactor * 0.72)
                  * (1.0 - rain * 0.60);

    vec3 litUnderwater = mix(color * vec3(0.62, 0.92, 1.04), waterFog, depthFactor);
    litUnderwater += vec3(0.32, 0.80, 0.92) * godRays * 0.28;
    return litUnderwater;
}

vec3 computeApotheosisBloom(vec2 uv, vec2 texel) {
    vec3 sum = vec3(0.0);
    for (int x = -1; x <= 1; x++) {
        for (int y = -1; y <= 1; y++) {
            vec2 sUV = clampUV(uv + vec2(float(x), float(y)) * texel * 2.4);
            if (texture(DepthSampler, sUV).r >= SKY_DEPTH_THRESHOLD) continue;
            vec3 c = texture(InSampler, sUV).rgb;
            float luma = dot(c, LUMINANCE_WEIGHTS);
            sum += max(vec3(0.0), c - vec3(0.72)) * smoothstep(0.70, 1.15, luma);
        }
    }
    return sum / 9.0;
}

void main() {
    float rawDepth = texture(DepthSampler, texCoord).r;
    vec3 baseColor = texture(InSampler, texCoord).rgb;

    float packed = GlintAlpha;
    float preset = mod(packed, 4.0);
    if (preset < 0.05) {
        fragColor = vec4(baseColor, 1.0);
        return;
    }

    float rain      = clamp(mod(floor(packed / 4.0), 8.0) / 7.0, 0.0, 1.0);
    int heldLight   = int(mod(floor((packed + 0.1) / 64.0), 8.0));
    bool underwater = mod(floor((packed + 0.1) / 512.0), 2.0) > 0.5;

    if (rawDepth >= SKY_DEPTH_THRESHOLD) {
        vec3 skyOut = baseColor;
        if (rain > 0.05) {
            vec3 stormSky = vec3(0.24, 0.29, 0.36);
            skyOut = mix(skyOut, stormSky * max(dot(skyOut, LUMINANCE_WEIGHTS) * 1.25, 0.35), rain * 0.72);
        }
        if (underwater) {
            skyOut = mix(skyOut, vec3(0.06, 0.42, 0.54), 0.65);
        }
        fragColor = vec4(clamp(skyOut, 0.0, MAX_OUTPUT_CHANNEL), 1.0);
        return;
    }

    bool cosmicAstral   = preset >= 0.75 && preset < 1.25;
    bool crimsonEclipse = preset >= 1.25 && preset < 1.75;
    bool apotheosis     = preset >= 1.75;

    vec2 texel = 1.0 / max(InSize, vec2(1.0));
    float depth = linearizeDepth(rawDepth);

    vec3 color = renderWaterAndRainSurface(texCoord, texel, baseColor, depth, rain, apotheosis);
    float baseLuma = dot(color, LUMINANCE_WEIGHTS);
    float sat = max(max(color.r, color.g), color.b) - min(min(color.r, color.g), color.b);

    float caveLift = smoothstep(0.18, 0.02, baseLuma) * 0.045 * (1.0 - rain * 0.5);
    vec3 lit = color + vec3(0.86, 0.92, 1.00) * caveLift;

    bool warmTorchPixel = color.r > color.b * 1.28 && baseLuma > 0.52;
    bool glowingOrePixel = sat > 0.28 && baseLuma > 0.48;
    if (warmTorchPixel) {
        lit += vec3(0.32, 0.16, 0.03) * smoothstep(0.52, 0.95, baseLuma);
    } else if (glowingOrePixel) {
        lit += color * 0.26 * smoothstep(0.48, 0.90, baseLuma);
    }

    vec3 mistColor = vec3(0.52, 0.68, 0.90);
    float mistStrength = 0.24;

    if (cosmicAstral) {
        lit *= vec3(0.92, 1.02, 1.16);
        mistColor = vec3(0.32, 0.44, 0.78);
    } else if (crimsonEclipse) {
        lit *= vec3(1.16, 0.88, 0.92);
        mistColor = vec3(0.56, 0.26, 0.42);
    } else if (apotheosis) {

        float ssao = computeApotheosisSSAO(texCoord, texel, depth);
        vec2 godrays = computeApotheosisGodrays(texCoord, texel, depth);
        vec3 softBloom = computeApotheosisBloom(texCoord, texel);
        vec3 shaft = vec3(1.48, 1.16, 0.80) * godrays.y * smoothstep(180.0, 8.0, depth) * 1.85 * (1.0 - rain * 0.72);
        lit = lit * ssao * mix(godrays.x, 1.0, rain * 0.65) + shaft + softBloom * 0.58;
    } else {

        lit *= vec3(1.06, 1.02, 0.95);
    }

    if (rain > 0.05) {
        lit = lit * mix(1.0, 0.60, rain * 0.90) * (1.0 - 0.34 * rain);
        mistColor = mix(mistColor, vec3(0.28, 0.34, 0.44), rain * 0.85);
        mistStrength = mix(mistStrength, 0.46, rain);
    }

    lit = applyHeldBlockLight(texCoord, lit, depth, heldLight);

    if (underwater) {
        lit = applyUnderwaterDepthAndRays(texCoord, lit, depth, rain);
    } else {
        float mist = smoothstep(32.0, 175.0, depth) * mistStrength;
        lit = mix(lit, mistColor, mist);
    }

    vec3 mapped = acesFilmic(pow(max(lit, vec3(0.0)), vec3(1.03)) * 1.14);
    float mappedLuma = dot(mapped, LUMINANCE_WEIGHTS);
    mapped = mix(vec3(mappedLuma), mapped, 1.16);

    if (mappedLuma > 0.78) {
        float soft = 0.78 + (mappedLuma - 0.78) / (1.0 + (mappedLuma - 0.78) * 3.2);
        mapped *= soft / mappedLuma;
    }

    fragColor = vec4(clamp(mapped, 0.0, MAX_OUTPUT_CHANNEL), 1.0);
}