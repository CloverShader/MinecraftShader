#version 410 core

#include "/lib/palette.glsl"

uniform vec2 uResolution;
uniform int uMode; // 0=Linear Clamp, 1=Reinhard, 2=ACES Neutral, 3=CloverIris Tuned Filmic

in vec2 vUV;
out vec4 fragColor;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float mapScene(vec3 p, out int matId) {
    float ground = p.y;
    matId = 0; // concrete

    float s1 = length(p - vec3(0.0, 0.85, 0.0)) - 0.85;   // ceramic matte/lilac
    float s2 = length(p - vec3(-1.65, 0.55, 0.65)) - 0.55; // iris glossy glass/metal
    float s3 = length(p - vec3(1.55, 0.52, 0.45)) - 0.52;  // warm alabaster stone

    float d = ground;
    if (s1 < d) { d = s1; matId = 1; }
    if (s2 < d) { d = s2; matId = 2; }
    if (s3 < d) { d = s3; matId = 3; }
    return d;
}

vec3 calcNormal(vec3 p) {
    int dummy;
    const vec2 e = vec2(0.0015, 0.0);
    return normalize(vec3(
        mapScene(p + e.xyy, dummy) - mapScene(p - e.xyy, dummy),
        mapScene(p + e.yxy, dummy) - mapScene(p - e.yxy, dummy),
        mapScene(p + e.yyx, dummy) - mapScene(p - e.yyx, dummy)
    ));
}

float softShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.03;
    int dummy;
    for (int i = 0; i < 40; i++) {
        float h = mapScene(ro + rd * t, dummy);
        if (h < 0.001) return 0.0;
        res = min(res, 10.0 * h / t);
        t += clamp(h, 0.02, 0.25);
        if (t > 12.0) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 skyColor(vec3 rd, vec3 sunDir) {
    float up = clamp(rd.y, 0.0, 1.0);
    vec3 zenith = mix(vec3(0.08, 0.12, 0.34), vec3(0.14, 0.22, 0.56), clamp(sunDir.y * 2.5, 0.0, 1.0));
    vec3 horizon = mix(vec3(0.76, 0.58, 0.68), vec3(0.58, 0.62, 0.84), clamp(sunDir.y * 1.8, 0.0, 1.0));
    vec3 c = mix(horizon, zenith, pow(up, 0.55));
    float mu = max(dot(rd, sunDir), 0.0);
    c += vec3(2.8, 1.9, 1.45) * pow(mu, 18.0) * 0.35;
    c += vec3(12.0, 10.2, 9.0) * smoothstep(0.9985, 0.9996, mu);
    return c;
}

vec3 acesNeutral(vec3 x) {
    x = max(x, vec3(0.0));
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

void main() {
    vec2 uv = vUV * 2.0 - 1.0;
    uv.x *= uResolution.x / uResolution.y;

    vec3 ro = vec3(0.0, 1.55, 4.6);
    vec3 target = vec3(0.0, 0.72, 0.0);
    vec3 fwd = normalize(target - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    vec3 rd = normalize(fwd * 1.65 + right * uv.x + up * uv.y);

    vec3 sunDir = normalize(vec3(0.78, 0.34, -0.35));

    float t = 0.0;
    int matId = -1;
    bool hit = false;
    for (int i = 0; i < 96; i++) {
        int m;
        float d = mapScene(ro + rd * t, m);
        if (d < 0.0015) {
            matId = m;
            hit = true;
            break;
        }
        t += d;
        if (t > 28.0) break;
    }

    vec3 hdr;
    if (!hit) {
        hdr = skyColor(rd, sunDir);
    } else {
        vec3 p = ro + rd * t;
        vec3 n = calcNormal(p);
        vec3 v = -rd;

        // Concrete & character-matched materials
        vec3 albedo = vec3(0.42);
        float rough = 0.85;
        float specStrength = 0.04;
        if (matId == 0) {
            float g = noise(p.xz * 2.5) * 0.5 + noise(p.xz * 9.0) * 0.25;
            float tile = smoothstep(0.015, 0.03, abs(fract(p.x * 0.5) - 0.5)) *
                         smoothstep(0.015, 0.03, abs(fract(p.z * 0.5) - 0.5));
            albedo = mix(vec3(0.28, 0.28, 0.32), vec3(0.42, 0.40, 0.42), g) * (0.78 + 0.22 * tile);
            rough = 0.90;
        } else if (matId == 1) {
            albedo = CLOVER_HEX_LILAC_HIGH * 0.85;
            rough = 0.36;
            specStrength = 0.06;
        } else if (matId == 2) {
            albedo = CLOVER_HEX_IRIS_VIVID * 1.45;
            rough = 0.14;
            specStrength = 0.20;
        } else if (matId == 3) {
            albedo = CLOVER_HEX_SUN_CREAM * 0.92;
            rough = 0.52;
            specStrength = 0.05;
        }

        float ndotl = max(dot(n, sunDir), 0.0);
        float sh = softShadow(p + n * 0.01, sunDir);

        // Dramatic dynamic range so tonemapping differences are unmistakable!
        vec3 sunIrrad = vec3(4.2, 3.82, 3.55);
        // Subtle warm golden-peach terminator fringe on grazing light/shadow boundary (natural physical!)
        float terminator = exp(-pow((ndotl * sh - 0.13) / 0.11, 2.0)) * (uMode == 3 ? 1.0 : 0.0);
        vec3 termTint = vec3(0.32, 0.14, 0.08) * terminator * (1.0 - smoothstep(0.35, 0.80, sh) * 0.45);

        vec3 h = normalize(sunDir + v);
        float ndoth = max(dot(n, h), 0.0);
        float specPow = mix(128.0, 6.0, rough * rough);
        vec3 spec = sunIrrad * specStrength * pow(ndoth, specPow) * sh * ndotl;

        float hemi = 0.5 + 0.5 * n.y;
        vec3 skyAmb = (uMode == 3)
            ? mix(vec3(0.055, 0.052, 0.105), vec3(0.26, 0.29, 0.48), hemi)
            : mix(vec3(0.06, 0.06, 0.07), vec3(0.28, 0.32, 0.42), hemi);

        // Soft AO near contact
        int dmy;
        float ao = clamp(mapScene(p + n * 0.22, dmy) / 0.22, 0.25, 1.0);
        vec3 envRefl = skyColor(reflect(rd, n), sunDir) * specStrength * (1.0 - rough) * 0.85;

        hdr = albedo * (sunIrrad * ndotl * sh + skyAmb * ao + termTint) + spec + envRefl;

        // Subtle atmospheric haze
        float fog = 1.0 - exp(-t * 0.042);
        hdr = mix(hdr, skyColor(rd, sunDir) * 0.55, fog);
    }

    vec3 outCol;
    if (uMode == 0) {
        outCol = clamp(hdr, 0.0, 1.0);
    } else if (uMode == 1) {
        outCol = hdr / (hdr + vec3(1.0));
    } else if (uMode == 2) {
        outCol = acesNeutral(hdr);
    } else {
        outCol = cloverTonemap(hdr, 1.0);
    }

    fragColor = vec4(cloverLinearToSrgb(outCol), 1.0);
}
