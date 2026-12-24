#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:globals.glsl>
#include <minecraft:dynamictransforms.glsl>

layout(location = 0) in float sphericalVertexDistance;
layout(location = 1) in float cylindricalVertexDistance;
layout(location = 2) in vec3 vSkyDir;

layout(location = 0) out vec4 fragColor;

const float PI = 3.14159;

float hash31(vec3 position) {
    position = fract(position * 0.1031);
    position += dot(position, position.yzx + 33.33);

    return fract((position.x + position.y) * position.z);
}

float noise3D(vec3 position) {
    vec3 cell = floor(position);
    vec3 fraction = fract(position);

    fraction = fraction * fraction * (3.0 - 2.0 * fraction);

    float n000 = hash31(cell);
    float n100 = hash31(cell + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(cell + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(cell + vec3(1.0, 1.0, 0.0));

    float n001 = hash31(cell + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(cell + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(cell + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(cell + vec3(1.0, 1.0, 1.0));

    float lower = mix(
        mix(n000, n100, fraction.x),
        mix(n010, n110, fraction.x),
        fraction.y
    );

    float upper = mix(
        mix(n001, n101, fraction.x),
        mix(n011, n111, fraction.x),
        fraction.y
    );

    return mix(lower, upper, fraction.z);
}

float fbm3D(vec3 position) {
    float value = 0.0;
    float amplitude = 0.5;

    for (int octave = 0; octave < 5; octave++) {
        value += amplitude * noise3D(position);

        position = position * 2.05 + vec3(11.3, 27.1, 19.7);
        amplitude *= 0.5;
    }

    return value;
}

float hgPhase(float cosTheta, float anisotropy) {
    float g2 = anisotropy * anisotropy;

    float denominator = max(
        1.0 + g2 - 2.0 * anisotropy * cosTheta,
        0.001
    );

    return (1.0 - g2) / (4.0 * PI * pow(denominator, 1.5));
}

vec2 intersectSphere(
    vec3 rayOrigin,
    vec3 rayDirection,
    vec3 center,
    float radius
) {
    vec3 offset = rayOrigin - center;

    float b = dot(offset, rayDirection);
    float c = dot(offset, offset) - radius * radius;
    float discriminant = b * b - c;

    if (discriminant < 0.0) {
        return vec2(-1.0);
    }

    float root = sqrt(discriminant);

    return vec2(-b - root, -b + root);
}

vec4 renderPlanetaryRing(
    vec3 rayDirection,
    vec3 center,
    vec3 ringNormal,
    float innerRadius,
    float outerRadius,
    vec3 ringColor,
    vec3 sunDirection
) {
    float denominator = dot(rayDirection, ringNormal);

    if (abs(denominator) < 0.0001) {
        return vec4(0.0);
    }

    float intersection = dot(center, ringNormal) / denominator;

    if (intersection <= 0.0) {
        return vec4(0.0);
    }

    vec3 position = rayDirection * intersection - center;
    float radius = length(position);

    if (radius < innerRadius || radius > outerRadius) {
        return vec4(0.0);
    }

    float normalizedRadius =
        (radius - innerRadius) / (outerRadius - innerRadius);

    float bands = 0.55
        + 0.45
        * sin(normalizedRadius * 52.0)
        * cos(normalizedRadius * 19.0);

    float gap = smoothstep(
        0.02,
        0.06,
        abs(normalizedRadius - 0.62)
    );

    float edgeFade =
        smoothstep(0.0, 0.12, normalizedRadius)
        * smoothstep(1.0, 0.85, normalizedRadius);

    float alpha = clamp(
        bands * gap * edgeFade * 0.72,
        0.0,
        0.78
    );

    float lighting = 0.45
        + 0.55 * max(dot(normalize(position), sunDirection), 0.0);

    return vec4(ringColor * lighting, alpha);
}

vec3 acesFilmic(vec3 color) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;

    return clamp(
        (color * (a * color + b))
        / (color * (c * color + d) + e),
        0.0,
        1.0
    );
}

vec3 renderNetherSky(vec3 direction, float time) {
    float ash = fbm3D(
        direction * 3.5
        + vec3(time * 0.12, -time * 0.28, time * 0.09)
    );

    float magmaGlow = pow(1.0 - abs(direction.y), 3.0);

    vec3 sky = mix(
        vec3(0.14, 0.03, 0.02),
        vec3(1.15, 0.28, 0.06),
        magmaGlow * (0.65 + ash * 0.55)
    );

    vec3 emberGrid =
        (direction + vec3(0.0, -time * 0.05, 0.0)) * 180.0;

    float ember =
        smoothstep(0.988, 0.9998, hash31(floor(emberGrid)))
        * smoothstep(
            0.26,
            0.03,
            length(fract(emberGrid) - 0.5)
        );

    sky += vec3(1.45, 0.55, 0.12) * ember * 2.4;

    return sky;
}

vec3 renderEndSky(vec3 direction, float time) {
    float primaryNebula = fbm3D(
        direction * 2.8 + vec3(time * 0.04)
    );

    float secondaryNebula = fbm3D(
        direction * 6.2 - vec3(time * 0.06)
    );

    vec3 sky =
        vec3(0.02, 0.01, 0.05)
        + vec3(0.38, 0.12, 0.62)
        * smoothstep(0.35, 0.85, primaryNebula)
        + vec3(0.12, 0.45, 0.58)
        * smoothstep(0.45, 0.88, secondaryNebula)
        * 0.65;

    vec3 eclipseDirection = normalize(
        vec3(0.25, 0.78, -0.35)
    );

    float angle = acos(
        clamp(dot(direction, eclipseDirection), -1.0, 1.0)
    );

    return sky * smoothstep(0.11, 0.135, angle)
        + vec3(0.85, 0.58, 1.25)
        * exp(-abs(angle - 0.14) * 38.0)
        * 1.8;
}

vec3 renderStars(
    vec3 direction,
    float dayFactor,
    vec3 sky
) {
    float visibility =
        smoothstep(0.05, 0.35, direction.y)
        * mix(1.0, 0.18, dayFactor);

    vec3 grid = direction * 240.0;
    float randomValue = hash31(floor(grid));

    if (randomValue > 0.985 && visibility > 0.01) {
        float point = smoothstep(
            0.28,
            0.03,
            length(fract(grid) - 0.5)
        );

        float twinkle =
            0.65
            + 0.35
            * sin(GameTime * 2400.0 + randomValue * 140.0);

        vec3 starColor = mix(
            vec3(0.68, 0.84, 1.0),
            vec3(1.0, 0.88, 0.68),
            fract(randomValue * 91.0)
        );

        sky += starColor * point * twinkle * visibility * 1.6;
    }

    return sky;
}

vec3 renderCosmicSky(
    vec3 direction,
    vec3 sunDirection,
    float dayFactor,
    float time,
    vec3 sky
) {
    float auroraTime = GameTime * 320.0;

    vec2 auroraUV =
        (direction.xz / (direction.y + 0.26)) * 1.15;

    float ribbon = sin(
        auroraUV.x * 2.3
        + fbm3D(vec3(auroraUV * 1.4, auroraTime * 0.08)) * 4.2
        + auroraTime * 0.16
    );

    float curtain =
        exp(-abs(ribbon) * 5.2)
        * fbm3D(
            vec3(
                auroraUV.x * 4.0,
                auroraUV.y * 1.5,
                -auroraTime * 0.14
            )
        );

    vec3 auroraColor = mix(
        vec3(0.14, 0.88, 0.76),
        vec3(0.64, 0.26, 0.94),
        clamp(direction.y * 1.5 - 0.15, 0.0, 1.0)
    );

    sky += auroraColor
        * curtain
        * smoothstep(0.04, 0.35, direction.y)
        * mix(1.35, 0.26, dayFactor);

    float celestialFade = smoothstep(
        0.02,
        0.22,
        direction.y
    );

    vec3 axisA = normalize(vec3(0.18, 0.88, -0.44));
    vec3 axisB = normalize(vec3(-0.32, 0.82, 0.48));

    float ringA = exp(
        -abs(dot(direction, axisA) - 0.18) * 180.0
    );

    float ringB = exp(
        -abs(dot(direction, axisB) + 0.12) * 210.0
    );

    float ticks =
        smoothstep(
            0.85,
            0.98,
            abs(
                sin(
                    (atan(direction.z, direction.x)
                    + GameTime * 45.0) * 24.0
                )
            )
        ) * 0.5 + 0.5;

    sky += vec3(1.15, 0.88, 0.42)
        * (ringA + ringB)
        * ticks
        * celestialFade
        * 0.42;

    vec3 gasGiantCenter =
        normalize(vec3(-0.52, 0.54, -0.66)) * 10.0;

    vec3 gasGiantRingNormal =
        normalize(vec3(0.32, 0.88, -0.35));

    vec4 gasGiantRing = renderPlanetaryRing(
        direction,
        gasGiantCenter,
        gasGiantRingNormal,
        2.18,
        3.71,
        vec3(0.96, 0.82, 0.62),
        sunDirection
    );

    vec2 gasGiantHit = intersectSphere(
        vec3(0.0),
        direction,
        gasGiantCenter,
        1.65
    );

    if (gasGiantHit.x > 0.0) {
        vec3 normal = normalize(
            direction * gasGiantHit.x - gasGiantCenter
        );

        vec3 planetColor = mix(
            vec3(0.68, 0.44, 0.28),
            vec3(0.98, 0.84, 0.64),
            fbm3D(
                normal * vec3(2.0, 9.5, 2.0)
                + vec3(time * 0.02, 0.0, 0.0)
            )
        );

        float diffuse = smoothstep(
            -0.15,
            0.85,
            dot(normal, sunDirection)
        );

        vec3 atmosphere =
            vec3(0.55, 0.72, 1.0)
            * pow(1.0 - max(dot(normal, -direction), 0.0), 3.0)
            * 0.35
            * diffuse;

        sky = mix(
            sky,
            planetColor * (0.14 + diffuse * 0.95) + atmosphere,
            celestialFade * 0.95
        );
    }

    if (gasGiantRing.a > 0.01
            && (gasGiantHit.x < 0.0
            || dot(
                direction * gasGiantHit.x - gasGiantCenter,
                gasGiantRingNormal
            ) < 0.0)) {

        sky = mix(
            sky,
            gasGiantRing.rgb,
            gasGiantRing.a * celestialFade
        );
    }

    vec3 volcanicCenter =
        normalize(vec3(0.22, 0.24, -0.94)) * 12.0;

    vec2 volcanicHit = intersectSphere(
        vec3(0.0),
        direction,
        volcanicCenter,
        1.15
    );

    if (volcanicHit.x > 0.0) {
        vec3 normal = normalize(
            direction * volcanicHit.x - volcanicCenter
        );

        float lava = smoothstep(
            0.46,
            0.24,
            fbm3D(
                normal * 5.2
                + vec3(0.0, time * 0.015, 0.0)
            )
        );

        float diffuse = smoothstep(
            -0.1,
            0.8,
            dot(normal, sunDirection)
        );

        vec3 planetColor =
            vec3(0.16, 0.08, 0.07)
            * (0.25 + diffuse * 0.85)
            + vec3(1.55, 0.48, 0.10)
            * lava
            * 1.25;

        sky = mix(
            sky,
            planetColor,
            celestialFade * 0.95
        );
    }

    vec3 iceMoonCenter =
        normalize(vec3(0.48, 0.62, -0.62)) * 13.0;

    vec3 iceMoonRingNormal =
        normalize(vec3(-0.42, 0.85, 0.32));

    vec4 iceMoonRing = renderPlanetaryRing(
        direction,
        iceMoonCenter,
        iceMoonRingNormal,
        0.97,
        1.48,
        vec3(0.58, 0.86, 1.0),
        sunDirection
    );

    vec2 iceMoonHit = intersectSphere(
        vec3(0.0),
        direction,
        iceMoonCenter,
        0.72
    );

    if (iceMoonHit.x > 0.0) {
        vec3 normal = normalize(
            direction * iceMoonHit.x - iceMoonCenter
        );

        float diffuse = smoothstep(
            -0.15,
            0.85,
            dot(normal, sunDirection)
        );

        vec3 moonColor = mix(
            vec3(0.28, 0.56, 0.88),
            vec3(0.78, 0.94, 1.0),
            fbm3D(normal * 6.5)
        );

        sky = mix(
            sky,
            moonColor * (0.18 + diffuse * 0.92),
            celestialFade * 0.95
        );
    }

    if (iceMoonRing.a > 0.01 && iceMoonHit.x < 0.0) {
        sky = mix(
            sky,
            iceMoonRing.rgb,
            iceMoonRing.a * celestialFade
        );
    }

    return sky;
}

vec3 renderVolumetricClouds(
    vec3 direction,
    vec3 sunDirection,
    vec3 celestialColor,
    vec3 sky,
    float dayFactor,
    float twilight,
    float cosTheta,
    float time,
    bool highQuality
) {
    if (direction.y <= 0.032 || mod(floor((GlintAlpha + 0.1) / 1024.0), 2.0) > 0.5) {
        return sky;
    }

    float lowerAltitude = 1.75;
    float upperAltitude = 3.35;

    float rayStart = lowerAltitude / max(direction.y, 0.075);
    float rayEnd = upperAltitude / max(direction.y, 0.075);

    int stepCount = highQuality ? 144 : 24;
    int shadowStepCount = highQuality ? 12 : 2;

    float stepLength = (rayEnd - rayStart) / float(stepCount);

    float transmittance = 1.0;
    vec3 accumulatedLight = vec3(0.0);

    float phase = mix(
        hgPhase(cosTheta, 0.78),
        hgPhase(cosTheta, -0.32),
        0.30
    );

    vec3 shadowColor = mix(
        vec3(0.05, 0.08, 0.16),
        mix(vec3(0.24, 0.34, 0.56), vec3(0.36, 0.24, 0.42), twilight * 0.75),
        dayFactor
    );

    vec3 illuminatedColor = mix(
        vec3(0.16, 0.22, 0.36),
        mix(
            vec3(1.52, 1.44, 1.28),
            vec3(1.42, 0.78, 0.46),
            twilight * 0.80
        ),
        dayFactor
    );

    for (int step = 0; step < stepCount; step++) {
        float distance = rayStart + (float(step) + 0.5) * stepLength;

        float heightFraction = float(step) / float(stepCount);
        vec3 windDrift = vec3(time * 0.22 + heightFraction * 0.18, 0.0, -time * 0.11);
        vec3 samplePosition = direction * distance + windDrift;

        float heightProfile = smoothstep(0.0, 0.14, heightFraction)
                            * (1.0 - smoothstep(0.48, 1.0, heightFraction));

        float ozoneScattering = highQuality
            ? exp(-abs(heightFraction - 0.72) * 8.0) * 0.0045
                + exp(-abs(heightFraction - 0.90) * 12.0) * 0.0035
            : 0.0;

        accumulatedLight += transmittance * vec3(0.18, 0.42, 0.92) * ozoneScattering;

        vec3 cloudCoord = samplePosition * vec3(1.15, 0.72, 1.15);
        float macroShape = fbm3D(cloudCoord);
        float billowErosion = fbm3D(cloudCoord * 2.25 + vec3(0.0, -heightFraction * 0.65, 0.0));
        float fineWisps = highQuality ? fbm3D(cloudCoord * 4.8) * 0.11 : 0.0;

        float coverage = smoothstep(0.49, 0.66, macroShape);
        float puffs = 1.0 - abs(billowErosion - 0.5) * 2.0;
        float rawDensity = (macroShape * 0.58 + puffs * 0.42 - fineWisps * 0.70) * heightProfile * coverage;
        float density = max(0.0, (rawDensity - 0.14) * 7.4);

        if (density <= 0.001) {
            continue;
        }

        float shadowOpticalDepth = 0.0;
        for (int shadowStep = 0; shadowStep < shadowStepCount; shadowStep++) {
            vec3 shadowPosition = samplePosition
                + sunDirection * (0.04 + float(shadowStep) * (0.46 / float(shadowStepCount)));
            shadowOpticalDepth += fbm3D(shadowPosition * vec3(1.15, 0.72, 1.15)) * heightProfile;
        }

        float beer = exp(-(shadowOpticalDepth / float(shadowStepCount)) * 3.45);
        float powder = 1.0 - exp(-density * 4.2);
        float verticalGradient = pow(clamp(heightFraction, 0.0, 1.0), 1.30);

        float lighting = clamp(
            beer * powder * (0.85 + phase * 2.1) + verticalGradient * 0.52,
            0.0,
            1.50
        );

        vec3 silverLining = celestialColor * pow(max(beer, 0.0), 1.4) * phase * 0.72 * (1.0 - density * 0.35);
        vec3 sampleColor = mix(shadowColor, illuminatedColor, lighting) + silverLining;

        float opacity = 1.0 - exp(-density * min(stepLength, 0.14) * 3.2);
        accumulatedLight += transmittance * sampleColor * opacity;
        transmittance *= 1.0 - opacity;

        if (transmittance < 0.012 && !highQuality) {
            break;
        }
    }

    vec3 cloudComposite = accumulatedLight + sky * transmittance;

    return mix(
        sky,
        cloudComposite,
        smoothstep(0.06, 0.30, direction.y)
    );
}

vec3 renderOverworldSky(
    vec3 direction,
    float time,
    bool cosmicMode,
    bool highQuality
) {
    float elevation = clamp(direction.y, 0.0, 1.0);

    float dayFactor = clamp(
        dot(ColorModulator.rgb, vec3(0.333)) * 1.45,
        0.04,
        1.0
    );

    float twilight =
        smoothstep(0.08, 0.35, dayFactor)
        * (1.0 - smoothstep(0.45, 0.85, dayFactor));

    vec3 zenithColor = mix(
        vec3(0.01, 0.02, 0.06),
        vec3(0.05, 0.20, 0.64),
        dayFactor
    );

    vec3 middleColor = mix(
        vec3(0.03, 0.04, 0.12),
        mix(
            vec3(0.16, 0.38, 0.82),
            vec3(0.24, 0.38, 0.68),
            twilight * 0.80
        ),
        dayFactor
    );

    vec3 daytimeHorizon = mix(
        vec3(0.44, 0.68, 0.94),
        vec3(1.18, 0.56, 0.32),
        twilight * 0.72
    );

    vec3 horizonColor = mix(
        vec3(0.02, 0.04, 0.10),
        daytimeHorizon,
        dayFactor
    );

    vec3 sky = mix(
        horizonColor,
        middleColor,
        smoothstep(0.0, 0.36, elevation)
    );

    sky = mix(
        sky,
        zenithColor,
        smoothstep(0.28, 0.92, elevation)
    );

    vec3 sunDirection = normalize(
        vec3(0.46, 0.52, 0.38)
    );

    float cosTheta = max(
        dot(direction, sunDirection),
        0.0
    );

    float solarDisc =
        smoothstep(0.9986, 0.9997, cosTheta) * 4.2;

    float mieHalo =
        pow(cosTheta, 8.0) * 0.34
        + pow(cosTheta, 64.0) * 1.05;

    vec3 celestialColor = mix(
        vec3(0.55, 0.72, 1.15),
        mix(
            vec3(1.26, 0.92, 0.54),
            vec3(1.32, 0.74, 0.36),
            twilight * 0.80
        ),
        dayFactor
    );

    sky += celestialColor * (solarDisc + mieHalo);

    sky = renderStars(
        direction,
        dayFactor,
        sky
    );

    if (cosmicMode && direction.y > 0.01) {
        sky = renderCosmicSky(
            direction,
            sunDirection,
            dayFactor,
            time,
            sky
        );
    }

    return renderVolumetricClouds(
        direction,
        sunDirection,
        celestialColor,
        sky,
        dayFactor,
        twilight,
        cosTheta,
        time,
        highQuality
    );
}

void main() {
    float preset = mod(GlintAlpha, 4.0);
    if (preset < 0.05) {
        fragColor = apply_fog(ColorModulator, sphericalVertexDistance, cylindricalVertexDistance, FogEnvironmentalStart, FogEnvironmentalEnd, FogRenderDistanceStart, FogRenderDistanceEnd, FogColor);
        return;
    }

    vec3 direction = normalize(vSkyDir);
    float elevation = clamp(direction.y, 0.0, 1.0);
    float time = GameTime * 240.0;

    bool cosmicMode  = preset >= 0.75 && preset < 1.25;
    bool crimsonMode = preset >= 1.25 && preset < 1.75;
    bool highQuality = preset >= 1.75;

    bool isNether =
        FogColor.r > FogColor.b * 2.6
        && FogColor.g < FogColor.r * 0.48
        && FogColor.r < 0.45;

    bool isEnd =
        !isNether
        && FogColor.r < 0.16
        && FogColor.g < 0.14
        && FogColor.b < 0.22
        && dot(ColorModulator.rgb, vec3(0.333)) < 0.25;

    vec3 skyColor;

    if (isNether) {
        skyColor = renderNetherSky(direction, time);
    } else if (isEnd) {
        skyColor = renderEndSky(direction, time);
    } else {
        skyColor = renderOverworldSky(
            direction,
            time,
            cosmicMode,
            highQuality
        );
    }

    if (crimsonMode && !isNether && !isEnd) {
        skyColor = mix(skyColor, skyColor * vec3(1.42, 0.56, 0.64) + vec3(0.18, 0.03, 0.08), 0.68);
    }

    if (crimsonMode && !isNether && !isEnd) {
        skyColor = mix(skyColor, skyColor * vec3(1.42, 0.56, 0.64) + vec3(0.18, 0.03, 0.08), 0.68);
    }

    vec4 gradedColor = vec4(
        acesFilmic(skyColor * 1.14),
        ColorModulator.a
    );

    float luminance = dot(
        gradedColor.rgb,
        vec3(0.2126, 0.7152, 0.0722)
    );

    if (luminance > 0.80) {
        float softCap =
            0.80
            + (luminance - 0.80)
            / (1.0 + (luminance - 0.80) * 3.2);

        gradedColor.rgb *= softCap / luminance;
    }

    float horizonFog = smoothstep(
        0.14,
        0.0,
        elevation
    );

    fragColor = vec4(
        mix(
            gradedColor.rgb,
            FogColor.rgb,
            horizonFog * 0.85
        ),
        gradedColor.a
    );
}