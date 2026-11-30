/*
 * Apple Liquid Glass Optical Fragment Shader for Flutter Impeller
 * (ui.ImageFilter.compose with outer ImageFilter.shader + inner TileMode.mirror blur).
 *
 * Physical rounded-rectangle / continuous superellipse SDF, analytic outward
 * normal, smoothstep curved bevel refraction, ultra-subtle perimeter-only RGB
 * chromatic dispersion, luminance-preserving vibrancy, and dual-angle specular
 * bevel rim lighting inspired by Kyant0/AndroidLiquidGlass
 * (https://github.com/Kyant0/AndroidLiquidGlass).
 *
 * Copyright 2025 Kyant (Original AndroidLiquidGlass AGSL shaders)
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#version 460 core

#include <flutter/runtime_effect.glsl>

// Auto-populated by Flutter Impeller ui.ImageFilter.shader:
//   - float indices 0..1: physical-pixel size of the filtered backdrop layer
//   - sampler index 0:    live TileMode.mirror blurred backdrop texture
// NEVER write float indices 0 or 1 from Dart!
layout(location = 0) uniform vec2 uSize;
uniform sampler2D uTexture;

// Custom Dart-supplied uniforms (strictly starting at float index 2):
//   float 2:  corner radius in physical pixels
layout(location = 1) uniform float uRadiusPx;
//   float 3:  bevel rim thickness in physical pixels (clamped to <= min(halfSize))
layout(location = 2) uniform float uRefractionHeightPx;
//   float 4:  optical rim bend displacement in physical pixels
layout(location = 3) uniform float uRefractionStrength;
//   float 5:  perimeter-only RGB chromatic dispersion in physical pixels
layout(location = 4) uniform float uDispersionPx;
//   float 6:  interior optical magnification (1.0 = neutral, 1.04-1.10 = active droplet)
layout(location = 5) uniform float uZoom;
//   float 7:  luminance-preserving saturation vibrancy (1.08-1.18)
layout(location = 6) uniform float uVibrancy;
//   float 8:  dual-angle specular rim sheen strength (0.0-1.0)
layout(location = 7) uniform float uHighlightIntensity;
//   floats 9..12: adaptive luminous glass tint (straight RGBA)
layout(location = 8) uniform float uTintR;
layout(location = 9) uniform float uTintG;
layout(location = 10) uniform float uTintB;
layout(location = 11) uniform float uTintA;

layout(location = 0) out vec4 fragColor;

vec2 safeNormalize(vec2 v) {
    float len = length(v);
    return len > 1e-5 ? (v / len) : vec2(0.0, -1.0);
}

vec2 safeSign(vec2 v) {
    return vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0);
}

// Rounded-rectangle / continuous superellipse SDF in local filter coordinates
// (adapted from Kyant0/AndroidLiquidGlass, Apache-2.0).
// Returns negative values inside, 0.0 at boundary, positive outside.
float sdRoundedRect(vec2 p, vec2 halfSize, float radius) {
    float minHalf = min(halfSize.x, halfSize.y);
    float r = clamp(radius, 0.0, minHalf);
    vec2 q = abs(p) - (halfSize - vec2(r));
    vec2 posQ = max(q, vec2(0.0));

    // Exact circular geometry for capsules/circles (r ~= minHalf), subtle
    // continuous superellipse curvature for sheets and rounded rectangles.
    float capsuleRatio = clamp(r / max(minHalf, 1.0), 0.0, 1.0);
    float expK = mix(2.25, 2.0, smoothstep(0.60, 0.96, capsuleRatio));

    float cornerDist;
    if (expK <= 2.01 || (posQ.x <= 0.0 && posQ.y <= 0.0)) {
        cornerDist = length(posQ);
    } else {
        float px = pow(max(posQ.x, 1e-6), expK);
        float py = pow(max(posQ.y, 1e-6), expK);
        cornerDist = pow(px + py, 1.0 / expK);
    }

    float outside = cornerDist - r;
    float inside = min(max(q.x, q.y), 0.0);
    return outside + inside;
}

// Smooth analytic outward unit normal of rounded-rect / capsule SDF
// (adapted from Kyant0/AndroidLiquidGlass, Apache-2.0).
vec2 gradSdRoundedRect(vec2 p, vec2 halfSize, float radius) {
    float minHalf = min(halfSize.x, halfSize.y);
    float r = clamp(radius, 0.0, minHalf);
    vec2 q = abs(p) - (halfSize - vec2(r));
    if (q.x >= 0.0 || q.y >= 0.0) {
        return safeSign(p) * safeNormalize(max(q, vec2(0.0)));
    }
    // Smooth transition across the 45-degree inner crease so straight-edge
    // bevel normals never produce a visible diagonal seam.
    float edgeBlend = smoothstep(-2.0, 2.0, q.x - q.y);
    return safeNormalize(safeSign(p) * vec2(edgeBlend, 1.0 - edgeBlend));
}

// Safe clamped backdrop texture lookup (never divides by 0 or pulls border artifacts).
vec3 sampleBackdropRgb(vec2 sampleCoord, vec2 size) {
    vec2 uv = clamp(sampleCoord / size, vec2(0.002), vec2(0.998));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    vec4 s = texture(uTexture, uv);
    return s.a > 0.001 ? clamp(s.rgb / s.a, vec3(0.0), vec3(1.0)) : vec3(0.0);
}

void main() {
    // 1. Strict local physical-pixel SDF & smooth analytic outward normal.
    vec2 size = max(uSize, vec2(1.0));
    vec2 center = size * 0.5;
    vec2 halfSize = size * 0.5;
    vec2 p = FlutterFragCoord().xy - center;
    float minHalf = min(halfSize.x, halfSize.y);
    float r = min(max(uRadiusPx, 0.0), minHalf);

    float sd = sdRoundedRect(p, halfSize, r);
    float gradRadius = min(r * 1.5, minHalf);
    vec2 n = gradSdRoundedRect(p, halfSize, gradRadius);

    // 2. Smoothstep bevel dome profile — strictly 0.0 across the flat interior
    // so text behind the center NEVER ghosts or duplicates.
    float distFromEdge = max(-sd, 0.0);
    float refHeight = clamp(uRefractionHeightPx, 1.0, max(minHalf, 1.0));
    float rimT = clamp(1.0 - (distFromEdge / refHeight), 0.0, 1.0);
    float bend = rimT * rimT * (3.0 - 2.0 * rimT);

    // 3. Refracted UV + optional droplet magnification around local center.
    float safeZoom = max(uZoom, 1.0);
    vec2 zoomedPos = center + p / safeZoom;
    vec2 refractedPos = zoomedPos - n * (bend * max(uRefractionStrength, 0.0));

    // 4. Ultra-subtle perimeter-only RGB chromatic dispersion (quadratic falloff
    // keeps interior dispersion strictly 0.0).
    float dispPx = clamp(uDispersionPx, 0.0, max(minHalf * 0.35, 1.0));
    vec2 dispVec = n * (bend * bend * dispPx);

    vec3 sampleG = sampleBackdropRgb(refractedPos, size);
    vec3 col;
    if (dispPx > 0.01 && bend > 0.01) {
        vec3 sampleR = sampleBackdropRgb(refractedPos + dispVec, size);
        vec3 sampleB = sampleBackdropRgb(refractedPos - dispVec, size);
        col = vec3(sampleR.r, sampleG.g, sampleB.b);
    } else {
        col = sampleG;
    }

    // 5. Apple-style luminance-preserving vibrancy & adaptive luminous tint.
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = mix(vec3(luma), col, clamp(uVibrancy, 0.85, 1.35));
    col = clamp(col, vec3(0.0), vec3(1.0));

    vec3 tintRgb = clamp(vec3(uTintR, uTintG, uTintB), vec3(0.0), vec3(1.0));
    float tintA = clamp(uTintA, 0.0, 0.85);
    col = mix(col, tintRgb, tintA);

    // 6. Crisp dual-angle specular bevel rim lighting (no blown-out white walls).
    float highlight = clamp(uHighlightIntensity, 0.0, 1.0);
    if (highlight > 0.001) {
        // Scale hairline band naturally with devicePixelRatio via uRefractionHeightPx.
        float rimWidthPx = clamp(uRefractionHeightPx * 0.14, 1.8, 7.2);
        float rimBand = smoothstep(rimWidthPx, 0.0, distFromEdge);

        vec2 primaryLight = normalize(vec2(-0.65, -0.76));
        vec2 bounceLight = normalize(vec2(0.65, 0.76));

        float primarySpec = max(dot(n, primaryLight), 0.0);
        float bounceSpec = 0.45 * max(dot(n, bounceLight), 0.0);
        float directionalRim = pow(primarySpec, 1.35) + pow(bounceSpec, 1.5);
        float ambientEdge = 0.12;

        float rimSheen = rimBand * (directionalRim + ambientEdge) * highlight;
        float subtleBevelGlow = bend * (primarySpec * 0.065 + bounceSpec * 0.03) * highlight;

        // Soft screen-like additive highlight that stays crisp on dark OLED
        // and luminous on light themes without clipping to solid white walls.
        col += vec3(1.0) * (rimSheen * 0.48 + subtleBevelGlow) * (1.0 - col * 0.28);
    }

    // Mandatory solid opaque alpha inside ClipRRect — never punches transparent
    // holes through buttons or turns edges solid white.
    fragColor = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
