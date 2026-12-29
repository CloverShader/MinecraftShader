#ifndef CLOVER_PALETTE_GLSL
#define CLOVER_PALETTE_GLSL

// CloverShader - Color Science & Character-Derived Palette Module
// Extracted from CloverIris reference sheet (media_1798549451061_9e3c201c.jpg)
// All values stored in linear RGB (sRGB -> linear approx pow 2.2) for physically-based shading.

// ---- Reference sRGB Hex -> Linear RGB Constants ----
// Sunlit Cream       #EEE3E0  (阳光直射高光 / 云亮面基调)
const vec3 CLOVER_HEX_SUN_CREAM      = vec3(0.854, 0.770, 0.747);
// Lilac Silver       #E3D1DE  (银紫发丝高光 / 柔和天空雾辉光)
const vec3 CLOVER_HEX_LILAC_HIGH     = vec3(0.768, 0.640, 0.730);
// Lilac Mid          #9F8EB4  (丁香紫中调 / 晨昏臭氧散射辅助)
const vec3 CLOVER_HEX_LILAC_MID      = vec3(0.347, 0.270, 0.456);
// Iris Vivid Blue    #7064A1  (鸢尾紫蓝 / 天空主强调色 / 深水)
const vec3 CLOVER_HEX_IRIS_VIVID     = vec3(0.162, 0.127, 0.356);
// Hoodie Ice Blue    #9091BC  (冰灰蓝 / 日间环境漫反射)
const vec3 CLOVER_HEX_HOODIE_ICE     = vec3(0.279, 0.283, 0.502);
// Terminator Peach   #BBA0A0  (明暗交界暖粉灰过渡)
const vec3 CLOVER_HEX_TERM_PEACH     = vec3(0.502, 0.351, 0.351);
// Cool Slate Shadow  #5D5D77  (冷岩蓝灰阴影)
const vec3 CLOVER_HEX_SHADOW_SLATE   = vec3(0.109, 0.109, 0.184);
// Deep Indigo Shadow #2B283D  (深靛紫暗部，避免死黑)
const vec3 CLOVER_HEX_SHADOW_INDIGO  = vec3(0.024, 0.021, 0.047);

// ---- Physical Shader Tinting Factors (subtle, preserving natural physics!) ----
const vec3 CLOVER_SUN_TINT_NOON      = vec3(1.00, 0.965, 0.935);
const vec3 CLOVER_SUN_TINT_GOLDEN    = vec3(1.12, 0.74,  0.56);
const vec3 CLOVER_SHADOW_AMBIENT_TINT= vec3(0.78, 0.80,  1.05); // cool indigo-slate lift
const vec3 CLOVER_OZONE_ABSORPTION   = vec3(0.00065, 0.001881, 0.000085); // real Chappuis band (1/km)
const vec3 CLOVER_WATER_SIGMA_A      = vec3(0.32, 0.105, 0.058); // Beer-Lambert absorption (red dies first)
const vec3 CLOVER_WATER_DEEP_SCATTER = vec3(0.022, 0.068, 0.165); // iris-tinted deep ocean scatter

// ---- CloverIris Filmic Tonemapping ----
// Based on ACES/AgX curve with subtle split-toning:
//   - Deep shadows roll gently toward cool indigo-slate (#2B283D feel)
//   - Midtones remain crisp and physically faithful
//   - Highlights softly desaturate toward creamy silver-lilac white
vec3 cloverTonemap(vec3 hdr, float styleStrength) {
    vec3 x = max(hdr, vec3(0.0));

    // Gentle highlight-preserving filmic matrix (subtle cross-talk prevents harsh yellow/orange clipping)
    const mat3 toFilmic = mat3(
        0.92, 0.04, 0.04,
        0.04, 0.92, 0.04,
        0.03, 0.04, 0.93
    );
    vec3 fx = mix(x, toFilmic * x, 0.55 * styleStrength);

    // ACES fitted curve (Narkowicz)
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = clamp((fx * (a * fx + b)) / (fx * (c * fx + d) + e), 0.0, 1.0);

    // Subtle CloverIris shadow indigo-slate lift & creamy highlight whisper
    float luma = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
    float shadowMask = pow(1.0 - clamp(luma, 0.0, 1.0), 3.0);
    float highlightMask = smoothstep(0.62, 1.0, luma);

    vec3 shadowLift = vec3(0.011, 0.010, 0.024) * shadowMask * styleStrength;
    vec3 highlightCream = mix(mapped, vec3(luma) * vec3(1.015, 0.992, 1.010), 0.25 * highlightMask * styleStrength);

    // Tiny mid-low chroma balance so concrete/stone keeps cool-neutral clarity
    return clamp(highlightCream + shadowLift, 0.0, 1.0);
}

// Utility: linear -> sRGB
vec3 cloverLinearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    vec3 lo = c * 12.92;
    vec3 hi = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
    return mix(lo, hi, step(vec3(0.0031308), c));
}

#endif
