#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform mat4 gbufferModelViewInverse;

in vec2 texCoord;
in vec2 lightMapCoord;
in vec3 worldNormal;
in vec3 worldPos;
in vec4 vertexColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 colorOut;

void main() {
    vec4 tex = texture(gtexture, texCoord) * vertexColor;
    vec3 albedo = srgbToLinear(tex.rgb);

    vec3 n = normalize(worldNormal);
    vec3 viewDir = normalize(-worldPos);
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);

    float ndotv = clamp(dot(n, viewDir), 0.0, 1.0);
    float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

    vec3 reflDir = reflect(-viewDir, n);
    vec3 skyRefl = getSkyGradient(reflDir, sunDir);

    // M0 简化水体颜色：天空反射 + 基础漫反射水体吸收色调
    vec3 waterTint = vec3(0.06, 0.24, 0.34) * (0.35 + 0.65 * lightMapCoord.y);
    vec3 color = mix(albedo * (0.5 + 0.5 * lightMapCoord.y) + waterTint * 0.25, skyRefl, clamp(fresnel * 0.85 + 0.12, 0.0, 1.0));
    float alpha = clamp(mix(tex.a * 0.72, 0.92, fresnel), 0.18, 0.95);

    colorOut = vec4(color, alpha);
}
