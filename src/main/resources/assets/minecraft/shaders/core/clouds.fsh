#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:fog.glsl>
#include <minecraft:globals.glsl>

layout(location = 0) in float vertexDistance;
layout(location = 1) in vec4 vertexColor;

layout(location = 0) out vec4 fragColor;

void main() {
    if (mod(GlintAlpha, 4.0) >= 0.05 && mod(floor((GlintAlpha + 0.1) / 1024.0), 2.0) < 0.5) {
        discard;
    }
    vec4 color = vertexColor;
    color.a *= 1.0 - linear_fog_value(vertexDistance, 0.0, FogCloudsEnd);
    fragColor = color;
}