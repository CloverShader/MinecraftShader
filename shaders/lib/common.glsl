#ifndef CLOVER_COMMON_GLSL
#define CLOVER_COMMON_GLSL

const float PI = 3.14159265359;

vec3 srgbToLinear(vec3 color) {
    return pow(max(color, vec3(0.0)), vec3(2.2));
}

vec3 linearToSrgb(vec3 color) {
    return pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 acesTonemap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// 简单阴影贴图扭曲（提高玩家附近阴影精度）
vec3 distortShadowPosition(vec3 shadowClipPos) {
    float dist = length(shadowClipPos.xy);
    float distortFactor = mix(1.0, dist, 0.85);
    shadowClipPos.xy /= max(distortFactor, 0.0001);
    shadowClipPos.z *= 0.5;
    return shadowClipPos;
}

vec3 screenToViewPos(vec2 uv, float depth, mat4 projInv) {
    vec4 ndc = vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);
    vec4 view = projInv * ndc;
    return view.xyz / view.w;
}

vec3 getSkyGradient(vec3 dir, vec3 sunDir) {
    float up = clamp(dir.y, -1.0, 1.0);
    float dayFactor = smoothstep(-0.18, 0.25, sunDir.y);
    float sunsetFactor = exp(-abs(sunDir.y) * 6.5);

    vec3 dayZenith   = vec3(0.10, 0.28, 0.72);
    vec3 dayHorizon  = vec3(0.55, 0.74, 0.96);
    vec3 nightZenith = vec3(0.008, 0.014, 0.038);
    vec3 nightHorizon= vec3(0.02, 0.035, 0.07);
    vec3 sunsetTint  = vec3(1.15, 0.42, 0.16);

    vec3 zenith = mix(nightZenith, dayZenith, dayFactor);
    vec3 horizon = mix(nightHorizon, dayHorizon, dayFactor);
    horizon = mix(horizon, sunsetTint, sunsetFactor * max(0.0, dot(normalize(vec3(dir.x, 0.0, dir.z) + 1e-4), normalize(vec3(sunDir.x, 0.0, sunDir.z) + 1e-4)) * 0.5 + 0.5));

    float horizonBlend = pow(1.0 - max(up, 0.0), 3.0);
    vec3 sky = mix(zenith, horizon, horizonBlend);

    // 简单太阳圆盘与光晕
    float sunCos = max(dot(dir, sunDir), 0.0);
    sky += vec3(1.0, 0.90, 0.72) * pow(sunCos, 64.0) * 0.45 * dayFactor;
    sky += vec3(4.0, 3.4, 2.4) * smoothstep(0.9993, 0.9997, sunCos) * dayFactor;

    return sky;
}

#endif
