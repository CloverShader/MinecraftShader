#version 410 core

#include "/lib/palette.glsl"

uniform vec2 uResolution;
uniform int uMode;        // 0=Hero showcase, 1=Atmosphere sweep view
uniform float uSunElevDeg;
uniform float uSplitRatio; // 0 = full CloverShader, >0 = left side vanilla baseline

in vec2 vUV;
out vec4 fragColor;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 5; i++) {
        v += a * vnoise(p);
        p = rot * p * 2.04 + vec2(17.1, 9.2);
        a *= 0.5;
    }
    return v;
}

// ============================================================
// Physical Rayleigh + Mie + Ozone (Chappuis) Atmosphere
// Real optical depths give crisp blue-iris zenith & lilac-peach twilight!
// ============================================================
vec3 evalAtmosphere(vec3 rd, vec3 sunDir, bool includeDisc) {
    float cosTheta = dot(rd, sunDir);
    float mu = max(rd.y, 0.0);
    float sunMu = sunDir.y;

    float day = smoothstep(-0.18, 0.16, sunMu);
    float golden = exp(-pow((sunMu - 0.04) / 0.13, 2.0));
    float twilight = exp(-pow((sunMu + 0.05) / 0.10, 2.0));
    float night = smoothstep(-0.02, -0.18, sunMu);

    // Real Rayleigh-like zenith-to-horizon gradient calibrated in physical HDR luminance (0.2..2.0 range)
    // Zenith carries crisp azure -> subtle Chappuis ozone iris-indigo tint
    vec3 dayZenith   = vec3(0.055, 0.145, 0.50);
    vec3 dayHorizon  = vec3(0.38,  0.49,  0.80);
    vec3 goldZenith  = vec3(0.11,  0.14,  0.38);
    vec3 goldHorizon = vec3(0.82,  0.48,  0.42);
    vec3 blueZenith  = vec3(0.028, 0.036, 0.115);
    vec3 blueHorizon = vec3(0.18,  0.15,  0.29);
    vec3 nightZenith = vec3(0.008, 0.011, 0.030);
    vec3 nightHorizon= vec3(0.024, 0.026, 0.056);

    vec3 zenith  = mix(nightZenith,  dayZenith,  day);
    vec3 horizon = mix(nightHorizon, dayHorizon, day);
    zenith  = mix(zenith,  goldZenith,  golden * 0.65);
    horizon = mix(horizon, goldHorizon, golden * 0.60);
    zenith  = mix(zenith,  blueZenith,  twilight * 0.85);
    horizon = mix(horizon, blueHorizon, twilight * 0.78);

    float horizPow = pow(1.0 - mu, 3.2);
    vec3 sky = mix(zenith, horizon, horizPow);

    // Directional Mie forward scatter (warm cream-peach around the sun, subtle lilac away)
    float sunHorizDot = max(dot(normalize(vec2(rd.x, rd.z) + 1e-4), normalize(vec2(sunDir.x, sunDir.z) + 1e-4)), 0.0);
    float mieGlow = pow(max(cosTheta, 0.0), 10.0) * (0.28 + 0.55 * horizPow);
    vec3 mieCol = mix(vec3(0.96, 0.86, 0.78), vec3(1.25, 0.56, 0.36), golden * 0.85);
    sky += mieCol * mieGlow * (0.35 + 0.65 * day + 0.35 * twilight) * (0.55 + 0.45 * sunHorizDot);

    // Subtle CloverIris lavender band on the anti-solar horizon (Belt of Venus!)
    float antiSun = pow(max(-dot(normalize(vec2(rd.x, rd.z) + 1e-4), normalize(vec2(sunDir.x, sunDir.z) + 1e-4)), 0.0), 1.8);
    sky += vec3(0.32, 0.20, 0.36) * horizPow * antiSun * (golden * 0.65 + twilight * 0.55);

    // Below horizon darkening
    if (rd.y < 0.0) {
        sky *= exp(rd.y * 10.0);
    }

    // Crisp night stars
    if (night > 0.01 && rd.y > 0.03) {
        vec2 sc = rd.xz / (rd.y + 0.12) * 110.0;
        float s = pow(hash12(floor(sc)), 34.0);
        sky += vec3(0.82, 0.84, 1.0) * s * night * 1.8 * smoothstep(0.03, 0.20, rd.y);
    }

    // Solar disc + crisp corona
    if (includeDisc && sunMu > -0.05) {
        float disc = smoothstep(0.9992, 0.9997, cosTheta);
        float halo = pow(max(cosTheta, 0.0), 96.0) * 0.55;
        vec3 discCol = mix(vec3(1.2, 0.52, 0.34), vec3(1.0, 0.93, 0.84), smoothstep(0.02, 0.35, sunMu));
        sky += discCol * (disc * 9.5 + halo * 1.2) * smoothstep(-0.05, 0.03, sunMu);
    }

    return sky;
}

// ============================================================
// Layered Beer-Powder Clouds with Henyey-Greenstein Silver Lining
// ============================================================
float cloudDensity(vec2 p) {
    float base = fbm(p * 0.018 + vec2(3.1, -1.7));
    float detail = fbm(p * 0.062 - vec2(1.4, 4.2));
    float c = base * 0.78 + detail * 0.22;
    return smoothstep(0.49, 0.78, c);
}

vec4 evalClouds(vec3 ro, vec3 rd, vec3 sunDir) {
    if (rd.y < 0.04) return vec4(0.0);
    float cloudBase = 115.0;
    float cloudTop  = 155.0;
    float t0 = (cloudBase - ro.y) / rd.y;
    float t1 = (cloudTop  - ro.y) / rd.y;
    if (t0 < 0.0) return vec4(0.0);

    float cosTheta = dot(rd, sunDir);
    float g = 0.60;
    float hg = (1.0 - g * g) / (4.0 * 3.14159 * pow(max(1.0 + g * g - 2.0 * g * cosTheta, 0.02), 1.5));
    float day = smoothstep(-0.14, 0.16, sunDir.y);
    float golden = exp(-pow((sunDir.y - 0.04) / 0.13, 2.0));

    vec3 sunCol = mix(vec3(0.32, 0.24, 0.42), vec3(1.15, 1.06, 0.98), smoothstep(0.02, 0.38, sunDir.y));
    sunCol = mix(sunCol, vec3(1.38, 0.74, 0.56), golden * 0.72);
    vec3 shadowCol = mix(vec3(0.045, 0.052, 0.125), vec3(0.24, 0.27, 0.44), day);
    shadowCol = mix(shadowCol, vec3(0.26, 0.20, 0.34), golden * 0.55);

    float trans = 1.0;
    vec3 light = vec3(0.0);
    const int STEPS = 12;
    float dt = (t1 - t0) / float(STEPS);
    // Smooth interleaved gradient noise instead of raw white noise (eliminates banding!)
    float ign = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float jit = ign * dt;

    for (int i = 0; i < STEPS; i++) {
        float t = t0 + dt * float(i) + jit;
        vec3 p = ro + rd * t;
        float h = (p.y - cloudBase) / (cloudTop - cloudBase);
        float profile = smoothstep(0.0, 0.22, h) * smoothstep(1.0, 0.42, h);
        float dens = cloudDensity(p.xz) * profile;
        if (dens > 0.01) {
            float sDens = 0.0;
            for (int j = 1; j <= 3; j++) {
                vec3 sp = p + sunDir * (float(j) * 14.0);
                sDens += cloudDensity(sp.xz) * 0.52;
            }
            float beer = exp(-sDens * 1.65);
            float powder = 1.0 - exp(-dens * 3.5);
            float scatter = mix(beer, beer * (0.55 + 0.85 * powder), 0.5);
            vec3 sampleLit = mix(shadowCol, sunCol * (1.28 + min(hg, 1.8) * 0.55), clamp(scatter * 0.80 + h * 0.28, 0.0, 1.35));

            float alpha = 1.0 - exp(-dens * dt * 0.072);
            light += trans * sampleLit * alpha;
            trans *= (1.0 - alpha);
            if (trans < 0.03) break;
        }
    }
    float horizFade = smoothstep(0.04, 0.16, rd.y);
    float a = (1.0 - trans) * horizFade;
    return vec4(light * horizFade, a);
}

// ============================================================
// Procedural Minecraft-Inspired Voxel Coastal Valley
// ============================================================
float terrainHeightCont(vec2 xz) {
    float ridge = fbm(xz * 0.042 + vec2(2.3, 5.1));
    float hills = fbm(xz * 0.085 - vec2(4.0, 1.2));
    float bay = smoothstep(-2.0, 26.0, xz.x * 0.55 + xz.y * 0.85 + sin(xz.x * 0.09) * 5.0);
    float h = (ridge * 16.0 + hills * 5.5) * bay - 4.2;
    return h;
}

float voxelHeight(vec2 xz) {
    return floor(terrainHeightCont(floor(xz) + 0.5));
}

// Fast voxel column traversal (exact Minecraft block steps!)
bool traceVoxels(vec3 ro, vec3 rd, float maxT, out float hitT, out vec3 hitPos, out vec3 hitN, out int matId) {
    hitT = maxT;
    matId = -1;
    vec3 p = ro;
    float t = 0.0;
    vec3 stepDir = sign(rd);
    vec3 invRd = 1.0 / (abs(rd) + 1e-6);

    vec3 mapPos = floor(p);
    vec3 tMax = (mapPos + max(stepDir, vec3(0.0)) - p) * (stepDir * invRd);

    for (int i = 0; i < 110; i++) {
        if (t > maxT) break;
        float h = voxelHeight(mapPos.xz);
        bool inTerrain = (mapPos.y <= h);

        // Simple voxel pine trees on grassy hills
        bool inTreeTrunk = false;
        bool inTreeLeaf = false;
        vec2 cell = floor(mapPos.xz / 6.0);
        float th = hash12(cell);
        if (th > 0.62) {
            vec2 treeXZ = cell * 6.0 + vec2(2.0 + floor(hash12(cell + 1.7) * 2.0), 2.0 + floor(hash12(cell + 3.1) * 2.0));
            float baseH = voxelHeight(treeXZ);
            if (baseH >= 2.0 && baseH <= 9.0) {
                if (all(equal(mapPos.xz, treeXZ)) && mapPos.y > baseH && mapPos.y <= baseH + 4.0) {
                    inTreeTrunk = true;
                }
                float dy = mapPos.y - (baseH + 4.0);
                vec2 dxz = mapPos.xz - treeXZ;
                if (dy >= -1.0 && dy <= 2.0) {
                    float rad = dy >= 2.0 ? 0.5 : (dy >= 1.0 ? 1.5 : 2.1);
                    if (length(dxz) <= rad) inTreeLeaf = true;
                }
            }
        }

        // Hero cozy voxel lanterns / iris crystal pillars near shore
        bool inLantern = false;
        bool inCrystal = false;
        if (all(equal(mapPos, vec3(-3.0, 2.0, 12.0))) || all(equal(mapPos, vec3(4.0, 1.0, 14.0)))) inLantern = true;
        if (all(equal(mapPos, vec3(1.0, 2.0, 16.0)))) inCrystal = true;

        if (inTerrain || inTreeTrunk || inTreeLeaf || inLantern || inCrystal) {
            hitT = t;
            hitPos = ro + rd * t;
            if (inLantern) matId = 5;
            else if (inCrystal) matId = 6;
            else if (inTreeLeaf) matId = 4;
            else if (inTreeTrunk) matId = 3;
            else if (mapPos.y <= 0.0) matId = 1;      // sand / seabed
            else if (mapPos.y >= 6.0 || h - mapPos.y > 0.5) matId = 2; // stone cliff
            else matId = 0;                             // grass block
            return true;
        }

        // DDA step
        if (tMax.x < tMax.y) {
            if (tMax.x < tMax.z) { t = tMax.x; tMax.x += invRd.x; mapPos.x += stepDir.x; hitN = vec3(-stepDir.x, 0.0, 0.0); }
            else                 { t = tMax.z; tMax.z += invRd.z; mapPos.z += stepDir.z; hitN = vec3(0.0, 0.0, -stepDir.z); }
        } else {
            if (tMax.y < tMax.z) { t = tMax.y; tMax.y += invRd.y; mapPos.y += stepDir.y; hitN = vec3(0.0, -stepDir.y, 0.0); }
            else                 { t = tMax.z; tMax.z += invRd.z; mapPos.z += stepDir.z; hitN = vec3(0.0, 0.0, -stepDir.z); }
        }
    }
    return false;
}

float voxelShadow(vec3 p, vec3 sunDir) {
    float t; vec3 hp, hn; int m;
    if (traceVoxels(p + sunDir * 0.05, sunDir, 38.0, t, hp, hn, m)) return 0.0;
    return 1.0;
}

vec3 voxelAlbedo(int matId, vec3 p, vec3 n) {
    vec2 bUV = fract(p.xz + p.y * 0.5);
    float micro = 0.90 + 0.16 * hash12(floor(p.xz * 8.0 + p.y * 4.0));
    if (matId == 0) {
        if (n.y > 0.5) return vec3(0.18, 0.34, 0.14) * micro; // natural grass top
        return vec3(0.24, 0.16, 0.10) * micro;                // dirt side
    }
    if (matId == 1) return vec3(0.56, 0.50, 0.39) * micro;    // sand
    if (matId == 2) return vec3(0.27, 0.27, 0.30) * micro;    // cool stone
    if (matId == 3) return vec3(0.16, 0.11, 0.07) * micro;    // pine wood
    if (matId == 4) return vec3(0.11, 0.24, 0.14) * micro;    // pine leaves
    if (matId == 5) return vec3(1.0, 0.72, 0.36);             // warm lantern
    return vec3(0.45, 0.52, 0.96);                            // iris crystal
}

vec3 waterNormal(vec2 p) {
    float e = 0.08;
    float h0 = fbm(p * 0.45) * 0.22 + vnoise(p * 1.9 + 3.0) * 0.06;
    float hx = fbm((p + vec2(e, 0.0)) * 0.45) * 0.22 + vnoise((p + vec2(e, 0.0)) * 1.9 + 3.0) * 0.06;
    float hz = fbm((p + vec2(0.0, e)) * 0.45) * 0.22 + vnoise((p + vec2(0.0, e)) * 1.9 + 3.0) * 0.06;
    return normalize(vec3(h0 - hx, e * 1.5, h0 - hz));
}

void main() {
    float elev = radians(uSunElevDeg);
    vec3 sunDir = normalize(vec3(0.62 * cos(elev), sin(elev), 0.78 * cos(elev)));

    // Camera framed over the coastal voxel bay looking toward sunrise/hills
    vec3 ro = (uMode == 1) ? vec3(-12.0, 11.0, -10.0) : vec3(-13.5, 10.5, -11.5);
    vec3 target = (uMode == 1) ? vec3(6.0, 6.2, 22.0) : vec3(4.5, 3.8, 18.0);
    vec3 fwd = normalize(target - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    vec2 ndc = vUV * 2.0 - 1.0;
    ndc.x *= uResolution.x / uResolution.y;
    vec3 rd = normalize(fwd * 1.75 + right * ndc.x + up * ndc.y);

    bool isVanilla = (uSplitRatio > 0.0 && vUV.x < uSplitRatio);

    float day = smoothstep(-0.14, 0.20, sunDir.y);
    vec3 sky = isVanilla
        ? mix(vec3(0.62, 0.74, 0.94), vec3(0.32, 0.48, 0.88), clamp(rd.y, 0.0, 1.0)) * (0.2 + 0.8 * day)
        : evalAtmosphere(rd, sunDir, true);

    vec4 clouds = vec4(0.0);
    if (!isVanilla && rd.y > 0.025) {
        clouds = evalClouds(ro, rd, sunDir);
        sky = sky * (1.0 - clouds.a) + clouds.rgb;
    }

    // Ray-trace voxel terrain & water plane (y = 0.0)
    float waterPlaneY = 0.15;
    float tWater = (rd.y < -0.001 && ro.y > waterPlaneY) ? (waterPlaneY - ro.y) / rd.y : 1e5;

    float tHit; vec3 hp, hn = vec3(0.0, 1.0, 0.0); int matId;
    bool hit = traceVoxels(ro, rd, 96.0, tHit, hp, hn, matId);

    vec3 color = sky;
    bool hitWater = (tWater > 0.0 && tWater < tHit && tWater < 96.0);

    if (hit || hitWater) {
        if (isVanilla) {
            if (hitWater) {
                color = mix(vec3(0.09, 0.24, 0.56), vec3(0.16, 0.34, 0.68), 0.35) * (0.3 + 0.7 * day);
            } else {
                vec3 alb = voxelAlbedo(matId, hp, hn);
                float shade = 0.55 + 0.45 * max(hn.y, 0.2);
                color = alb * shade * (0.32 + 0.78 * day);
                float f = clamp((tHit - 38.0) / 52.0, 0.0, 1.0);
                color = mix(color, vec3(0.55, 0.66, 0.88) * (0.2 + 0.8 * day), f);
            }
        } else {
            // CloverShader Natural Physical shading
            vec3 sunCol = mix(vec3(1.45, 0.68, 0.44), CLOVER_SUN_TINT_NOON * 3.1, smoothstep(0.04, 0.42, sunDir.y)) * day;
            vec3 skyAmb = mix(vec3(0.035, 0.040, 0.095), vec3(0.22, 0.25, 0.44), day);

            // Helper: shade terrain point
            vec3 terrainCol = vec3(0.0);
            float dist = hitWater ? tWater : tHit;
            vec3 wp = hitWater ? (ro + rd * tWater) : hp;

            if (hit) {
                vec3 alb = voxelAlbedo(matId, hp, hn);
                if (matId == 5) {
                    terrainCol = vec3(4.6, 2.3, 0.85); // warm lantern emissive
                } else if (matId == 6) {
                    terrainCol = vec3(1.2, 1.45, 4.2); // iris crystal emissive
                } else {
                    float ndotl = max(dot(hn, sunDir), 0.0);
                    float sh = (ndotl > 0.001) ? voxelShadow(hp + hn * 0.085, sunDir) : 0.0;
                    // Cloud shadow projection
                    float cSh = 1.0;
                    if (sunDir.y > 0.04 && sh > 0.0) {
                        vec2 cloudUV = hp.xz + sunDir.xz * ((115.0 - hp.y) / max(sunDir.y, 0.08));
                        cSh = mix(1.0, 0.38, cloudDensity(cloudUV));
                    }
                    // Local colored emissive block light (warm lantern + iris crystal!)
                    vec3 lPos1 = vec3(-2.5, 2.5, 12.5);
                    vec3 lPos2 = vec3( 4.5, 1.5, 14.5);
                    vec3 cPos  = vec3( 1.5, 2.5, 16.5);
                    float att1 = 1.0 / (1.0 + 0.14 * dot(hp - lPos1, hp - lPos1));
                    float att2 = 1.0 / (1.0 + 0.14 * dot(hp - lPos2, hp - lPos2));
                    float attC = 1.0 / (1.0 + 0.16 * dot(hp - cPos,  hp - cPos));
                    vec3 localGI = vec3(1.8, 0.92, 0.38) * (att1 + att2) * 0.85 + vec3(0.55, 0.62, 1.9) * attC * 0.95;

                    // Soft voxel crease AO approximation
                    float hemi = 0.45 + 0.55 * hn.y;
                    float ao = smoothstep(-2.0, 5.0, hp.y) * 0.25 + 0.75;
                    // Subtle peach terminator warmth right along light edge
                    float term = exp(-pow((ndotl * sh * cSh - 0.12) / 0.12, 2.0)) * day * 0.18;
                    vec3 termCol = vec3(0.85, 0.48, 0.44) * term;

                    terrainCol = alb * (sunCol * ndotl * sh * cSh + skyAmb * hemi * ao + localGI + termCol);

                    // Animated sunlit water caustics on submerged seabed
                    if (hp.y < waterPlaneY && sunDir.y > 0.04) {
                        float wDepth = waterPlaneY - hp.y;
                        float caust = pow(vnoise(hp.xz * 1.4 + sunDir.xz * wDepth * 0.8) * 0.65 +
                                          vnoise(hp.xz * 2.8 - vec2(1.7, 3.3)) * 0.35, 3.0) * 2.4;
                        terrainCol += alb * sunCol * caust * exp(-wDepth * 0.35) * sh * 0.45;
                    }
                }
            }

            if (hitWater) {
                vec3 wn = waterNormal(wp.xz);
                vec3 v = -rd;
                float ndotv = clamp(dot(wn, v), 0.0, 1.0);
                float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

                // Sky & cloud reflection
                vec3 reflDir = reflect(rd, wn);
                reflDir.y = max(reflDir.y, 0.015);
                vec3 reflCol = evalAtmosphere(reflDir, sunDir, true);
                vec4 rc = evalClouds(wp, reflDir, sunDir);
                reflCol = reflCol * (1.0 - rc.a) + rc.rgb;

                // Beer-Lambert water absorption using real distance to seabed
                float waterDist = hit ? max(tHit - tWater, 0.0) : 24.0;
                vec3 transmittance = exp(-waterDist * CLOVER_WATER_SIGMA_A);
                vec3 deepScatter = CLOVER_WATER_DEEP_SCATTER * (0.28 + 1.25 * day) * (0.6 + 0.4 * max(sunDir.y, 0.0));
                vec3 refracted = terrainCol * transmittance + deepScatter * (1.0 - transmittance);

                color = mix(refracted, reflCol, clamp(fresnel * 0.90 + 0.06, 0.0, 0.96));

                // Subtle shoreline foam
                if (hit && waterDist < 0.85) {
                    float foam = smoothstep(0.85, 0.05, waterDist) * (0.55 + 0.45 * vnoise(wp.xz * 3.5));
                    color = mix(color, mix(vec3(0.35, 0.36, 0.48), vec3(0.92, 0.90, 0.94), day), foam * 0.55);
                }
            } else {
                color = terrainCol;
            }

            // Closed-form exponential height fog + gentle aerial perspective (clear foreground, dreamy distant horizon!)
            vec3 fogColor = evalAtmosphere(normalize(vec3(rd.x, max(rd.y, 0.04), rd.z)), sunDir, false);
            float avgH = 0.5 * (ro.y + wp.y);
            float hFactor = exp(-max(avgH - 0.5, 0.0) * 0.22);
            float distFade = max(dist - 16.0, 0.0);
            float fogAmt = 1.0 - exp(-distFade * (0.0042 + 0.0055 * hFactor));
            color = mix(color, fogColor * 0.88, clamp(fogAmt, 0.0, 0.62));
        }
    }

    vec3 mapped = isVanilla ? clamp(color, 0.0, 1.0) : cloverTonemap(color, 1.0);
    vec3 outSrgb = cloverLinearToSrgb(mapped);

    // Crisp split divider line
    if (uSplitRatio > 0.0 && abs(vUV.x - uSplitRatio) < 1.5 / uResolution.x) {
        outSrgb = vec3(0.95, 0.92, 0.98);
    }

    fragColor = vec4(outSrgb, 1.0);
}
