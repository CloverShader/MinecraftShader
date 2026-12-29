#version 410 core

#include "/lib/palette.glsl"

uniform vec2 uResolution;
uniform int uMode; // 0=Direct Only, 1=Naive MC (8 rpp), 2=Radiance Cascades (4-tier), 3=Probe Hierarchy + Gain Heatmap

in vec2 vUV;
out vec4 fragColor;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float sdBox(vec2 p, vec2 c, vec2 b) {
    vec2 d = abs(p - c) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Minecraft-like architectural room cross-section:
//   - Warm lantern block on the left
//   - Iris-blue crystal block on the right
//   - Soft lilac skylight strip opening in the ceiling
//   - Stone pillars & voxel shelves casting crisp penumbra & colorful bounce!
vec4 sceneSDF(vec2 p) {
    // Returns vec4(dist, emissionRGB)
    vec3 emit = vec3(0.0);
    float d = 1e5;

    // Room frame walls (thick outer stone)
    float outer = -sdBox(p, vec2(0.0), vec2(0.92, 0.48));
    d = outer;

    // Pillars / voxel obstacles
    float b1 = sdBox(p, vec2(-0.34, -0.06), vec2(0.07, 0.20));
    float b2 = sdBox(p, vec2( 0.28,  0.08), vec2(0.065, 0.19));
    float b3 = sdBox(p, vec2( 0.00, -0.32), vec2(0.16, 0.055));
    float b4 = sdBox(p, vec2(-0.62,  0.22), vec2(0.08, 0.06));
    d = min(d, min(min(b1, b2), min(b3, b4)));

    // Emissive 1: Warm Minecraft lantern block (left)
    float e1 = sdBox(p, vec2(-0.62, -0.14), vec2(0.075, 0.075));
    if (e1 < d) { d = e1; emit = vec3(4.8, 2.25, 0.72); }

    // Emissive 2: CloverIris blue-violet crystal block (right)
    float e2 = sdBox(p, vec2(0.62, -0.08), vec2(0.072, 0.095));
    if (e2 < d) { d = e2; emit = vec3(1.15, 1.35, 4.9); }

    // Emissive 3: Soft lilac skylight slit (top center)
    float e3 = sdBox(p, vec2(-0.04, 0.43), vec2(0.24, 0.025));
    if (e3 < d) { d = e3; emit = vec3(2.4, 2.1, 2.95); }

    return vec4(d, emit);
}

vec4 traceInterval(vec2 ro, vec2 rd, float tStart, float tEnd) {
    float t = tStart;
    for (int i = 0; i < 24; i++) {
        vec4 s = sceneSDF(ro + rd * t);
        if (s.x < 0.0025) {
            // Hit! Return radiance (emit) and opacity=1 (alpha=0 transmittance)
            return vec4(s.yzw, 0.0);
        }
        t += max(s.x, 0.006);
        if (t >= tEnd) break;
    }
    return vec4(0.0, 0.0, 0.0, 1.0); // escaped interval -> transmittance=1
}

// Evaluate noise-free Radiance Cascade interval hierarchy at point p
// Uses proper ray-interval visibility chain (transmittance merging) with smooth bilinear probe weights!
vec3 evalRadianceCascades(vec2 p) {
    const float TWO_PI = 6.2831853;
    const int DIRS = 32;
    const float baseCell = 0.026;
    const float bounds[5] = float[5](0.002, 0.095, 0.26, 0.62, 1.95);

    vec3 total = vec3(0.0);
    // Trace each angular sector through merged cascade intervals:
    // Near interval evaluated at tight probe spacing, far intervals evaluated at coarser grid with exact transmittance chain!
    for (int d = 0; d < DIRS; d++) {
        float ang = (float(d) + 0.5) * (TWO_PI / float(DIRS));
        vec2 rd = vec2(cos(ang), sin(ang));

        vec3 rad = vec3(0.0);
        float trans = 1.0;
        for (int c = 0; c < 4; c++) {
            if (trans < 0.01) break;
            float tStart = bounds[c];
            float tEnd   = bounds[c + 1];

            // Probe snapping grows coarser per cascade (Penumbra Hypothesis!)
            float cell = (c == 0) ? 0.0 : baseCell * pow(2.0, float(c - 1));
            vec3 cRad = vec3(0.0);
            float cTrans = 1.0;

            if (c == 0) {
                vec4 h = traceInterval(p, rd, tStart, tEnd);
                cRad = h.rgb;
                cTrans = h.a;
            } else {
                // Smoothly blend from the 4 surrounding cascade probes (avoids blocky square seams!)
                vec2 g = p / cell - 0.5;
                vec2 gi = floor(g);
                vec2 gf = fract(g);
                gf = gf * gf * (3.0 - 2.0 * gf);
                float wSum = 0.0;
                vec3 rSum = vec3(0.0);
                float tSum = 0.0;
                for (int ox = 0; ox < 2; ox++) {
                    for (int oy = 0; oy < 2; oy++) {
                        float w = ((ox == 0) ? (1.0 - gf.x) : gf.x) * ((oy == 0) ? (1.0 - gf.y) : gf.y);
                        vec2 probe = (gi + vec2(float(ox), float(oy)) + 0.5) * cell;
                        // Keep probe safely outside solid walls
                        if (sceneSDF(probe).x < 0.008) probe = p;
                        // Anchor ray origin along true direction to prevent interval gap seams
                        vec4 h = traceInterval(mix(p, probe, 0.35), rd, tStart, tEnd);
                        rSum += h.rgb * w;
                        tSum += h.a * w;
                        wSum += w;
                    }
                }
                cRad = rSum / max(wSum, 0.001);
                cTrans = tSum / max(wSum, 0.001);
            }

            rad += trans * cRad;
            trans *= cTrans;
        }
        total += rad;
    }
    return total / float(DIRS);
}

vec3 evalDirectOnly(vec2 p) {
    // Only naive un-bounced inverse-square point light with hard binary shadow
    vec3 col = vec3(0.0);
    vec2 lPos[3] = vec2[3](vec2(-0.62, -0.14), vec2(0.62, -0.08), vec2(-0.04, 0.43));
    vec3 lCol[3] = vec3[3](vec3(2.2, 1.05, 0.34), vec3(0.54, 0.64, 2.35), vec3(1.15, 1.0, 1.45));
    for (int i = 0; i < 3; i++) {
        vec2 toL = lPos[i] - p;
        float dist = length(toL);
        vec2 rd = toL / max(dist, 0.001);
        float vis = 1.0;
        float t = 0.005;
        for (int k = 0; k < 32; k++) {
            vec4 s = sceneSDF(p + rd * t);
            if (s.x < 0.002 && length(s.yzw) < 0.01) { vis = 0.0; break; }
            t += max(s.x, 0.007);
            if (t > dist - 0.085) break;
        }
        float att = 1.0 / (0.28 + 5.2 * dist * dist);
        col += lCol[i] * att * vis * 0.55;
    }
    return col;
}

vec3 evalNaiveMC(vec2 p, int samples) {
    vec3 acc = vec3(0.0);
    float rnd = hash12(gl_FragCoord.xy);
    const float TWO_PI = 6.2831853;
    for (int i = 0; i < samples; i++) {
        float ang = (float(i) + hash12(gl_FragCoord.xy + float(i) * 19.1)) * (TWO_PI / float(samples)) + rnd * 0.25;
        vec2 rd = vec2(cos(ang), sin(ang));
        vec4 hit = traceInterval(p, rd, 0.003, 1.85);
        acc += hit.rgb;
    }
    return acc / float(samples);
}

void main() {
    float aspect = uResolution.x / uResolution.y;
    vec2 p = (vUV - 0.5) * vec2(1.0 * aspect, 1.0);
    // Fit room (-0.95..0.95, -0.50..0.50) nicely
    p *= 1.04;

    vec4 s = sceneSDF(p);
    // Subtle dark architectural wall shading
    if (s.x < 0.0) {
        if (length(s.yzw) > 0.01) {
            fragColor = vec4(cloverLinearToSrgb(cloverTonemap(s.yzw * 1.15, 1.0)), 1.0);
            return;
        }
        // Dark textured stone wall
        float grid = smoothstep(0.004, 0.008, abs(fract(p.x * 8.0) - 0.5)) *
                     smoothstep(0.004, 0.008, abs(fract(p.y * 8.0) - 0.5));
        vec3 wall = mix(vec3(0.04, 0.042, 0.068), vec3(0.082, 0.085, 0.125), grid);
        fragColor = vec4(cloverLinearToSrgb(wall), 1.0);
        return;
    }

    vec3 col;
    if (uMode == 0) {
        col = evalDirectOnly(p);
    } else if (uMode == 1) {
        col = evalNaiveMC(p, 8) * 1.15;
    } else if (uMode == 2) {
        col = evalRadianceCascades(p) * 1.15;
    } else {
        // Panel D: Indirect radiance heatmap + Cascade 2/3 probe lattice overlay!
        vec3 rc = evalRadianceCascades(p) * 1.15;
        vec3 dir = evalDirectOnly(p);
        vec3 gain = abs(rc - dir * 0.55);
        float mag = clamp(length(gain) * 1.6, 0.0, 1.0);
        // CloverIris heatmap: indigo -> lilac -> peach -> sunlit cream
        vec3 h1 = mix(vec3(0.03, 0.03, 0.08), vec3(0.32, 0.25, 0.58), smoothstep(0.0, 0.35, mag));
        vec3 h2 = mix(h1, vec3(0.84, 0.56, 0.52), smoothstep(0.35, 0.72, mag));
        col = mix(h2, vec3(0.98, 0.94, 0.92), smoothstep(0.72, 1.0, mag));

        // Overlay Cascade 2 & 3 probe dots
        vec2 g2 = abs(fract(p / 0.072) - 0.5);
        vec2 g3 = abs(fract(p / 0.144) - 0.5);
        float dot2 = smoothstep(0.08, 0.04, length(g2));
        float dot3 = smoothstep(0.06, 0.03, length(g3));
        col = mix(col, vec3(0.55, 0.76, 1.0), dot2 * 0.55);
        col = mix(col, vec3(1.0, 0.85, 0.55), dot3 * 0.85);
    }

    // Subtle stone floor grid for scale
    float fg = smoothstep(0.0025, 0.006, abs(fract(p.x * 6.0) - 0.5)) *
               smoothstep(0.0025, 0.006, abs(fract(p.y * 6.0) - 0.5));
    col *= (0.90 + 0.10 * fg);

    fragColor = vec4(cloverLinearToSrgb(cloverTonemap(col, 1.0)), 1.0);
}
