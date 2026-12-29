#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex1; // albedo
uniform sampler2D colortex2; // worldNormal * 0.5 + 0.5
uniform sampler2D colortex3; // lightmap (r=block, g=sky)
uniform sampler2D depthtex0;
uniform sampler2DShadow shadowtex0;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;

in vec2 texCoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 colorOut;

float computeShadow(vec3 worldPos, vec3 worldNormal, vec3 lightDir) {
    float ndotl = max(dot(worldNormal, lightDir), 0.0);
    if (ndotl <= 0.001) return 0.0;

    vec4 shadowView = shadowModelView * vec4(worldPos + worldNormal * 0.04, 1.0);
    vec4 shadowClip = shadowProjection * shadowView;
    shadowClip.xyz = distortShadowPosition(shadowClip.xyz);

    vec3 shadowCoord = shadowClip.xyz * 0.5 + 0.5;
    if (shadowCoord.x < 0.0 || shadowCoord.x > 1.0 || shadowCoord.y < 0.0 || shadowCoord.y > 1.0 || shadowCoord.z > 1.0) {
        return 1.0;
    }

    float bias = mix(0.0018, 0.0004, ndotl);
    shadowCoord.z -= bias;

    float texel = 1.0 / float(shadowMapResolution);
    float sum = 0.0;
    sum += texture(shadowtex0, shadowCoord + vec3(-texel, -texel, 0.0));
    sum += texture(shadowtex0, shadowCoord + vec3( texel, -texel, 0.0));
    sum += texture(shadowtex0, shadowCoord + vec3(-texel,  texel, 0.0));
    sum += texture(shadowtex0, shadowCoord + vec3( texel,  texel, 0.0));
    return sum * 0.25;
}

void main() {
    float depth = texture(depthtex0, texCoord).r;
    vec3 viewPos = screenToViewPos(texCoord, depth, gbufferProjectionInverse);
    vec3 worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 viewDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(viewPos));
    vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDirWorld = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);

    if (depth >= 0.9999) {
        colorOut = vec4(getSkyGradient(viewDirWorld, sunDirWorld), 1.0);
        return;
    }

    vec3 albedo = srgbToLinear(texture(colortex1, texCoord).rgb);
    vec3 normal = normalize(texture(colortex2, texCoord).rgb * 2.0 - 1.0);
    vec2 lm = texture(colortex3, texCoord).rg;

    float dayFactor = smoothstep(-0.15, 0.25, sunDirWorld.y);
    float sunsetFactor = exp(-abs(sunDirWorld.y) * 6.0);

    vec3 sunColor = mix(vec3(1.0, 0.94, 0.85), vec3(1.3, 0.55, 0.25), sunsetFactor);
    vec3 moonColor = vec3(0.14, 0.19, 0.34);
    vec3 directColor = mix(moonColor, sunColor * 2.6, dayFactor);

    float ndotl = max(dot(normal, lightDirWorld), 0.0);
    float shadow = computeShadow(worldPos, normal, lightDirWorld);
    vec3 direct = directColor * ndotl * shadow;

    // 简易半球环境光 + 天空/方块光照图
    float hemi = normal.y * 0.35 + 0.65;
    vec3 skyAmbient = mix(vec3(0.03, 0.045, 0.09), vec3(0.32, 0.44, 0.66), dayFactor);
    vec3 ambient = skyAmbient * hemi * (0.15 + 0.85 * lm.y * lm.y);

    // 方块暖光（M0 基线，后续 M4 由 RC/SSGI 增强）
    vec3 blockLight = vec3(1.0, 0.58, 0.26) * pow(lm.x, 2.2) * 1.15;

    vec3 lit = albedo * (direct + ambient + blockLight + vec3(0.012));
    colorOut = vec4(lit, 1.0);
}
