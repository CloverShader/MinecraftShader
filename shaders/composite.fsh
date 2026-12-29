#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex0;
uniform sampler2D depthtex0;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 cameraPosition;
uniform int isEyeInWater;
uniform float far;

in vec2 texCoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 colorOut;

void main() {
    vec3 color = texture(colortex0, texCoord).rgb;
    float depth = texture(depthtex0, texCoord).r;

    if (depth < 0.9999) {
        vec3 viewPos = screenToViewPos(texCoord, depth, gbufferProjectionInverse);
        vec3 worldOffset = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
        float dist = length(worldOffset);
        vec3 viewDirWorld = normalize(worldOffset);
        vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * sunPosition);

        if (isEyeInWater == 1) {
            // M0 水下基础吸收雾（M3 会升级为完整水下光束与斯涅尔窗）
            vec3 extinction = exp(-dist * vec3(0.24, 0.08, 0.05) * WATER_ABSORPTION);
            vec3 waterFogColor = vec3(0.02, 0.14, 0.22);
            color = mix(waterFogColor, color, extinction);
        } else {
#ifdef ENABLE_HEIGHT_FOG
            float worldY = cameraPosition.y + worldOffset.y;
            float heightFactor = exp(-max(worldY - 62.0, 0.0) * 0.025);
            float fogAmount = 1.0 - exp(-dist * 0.0045 * (0.25 + 0.75 * heightFactor));
            vec3 fogColor = getSkyGradient(normalize(vec3(viewDirWorld.x, max(viewDirWorld.y, 0.02), viewDirWorld.z)), sunDirWorld);
            color = mix(color, fogColor, clamp(fogAmount, 0.0, 0.85));
#endif
        }
    }

    colorOut = vec4(color, 1.0);
}
