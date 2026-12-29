#version 330 compatibility

#include "/lib/settings.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;

in vec2 texCoord;
in vec2 lightMapCoord;
in vec3 worldNormal;
in vec4 vertexColor;

/* RENDERTARGETS: 1,2,3 */
layout(location = 0) out vec4 albedoOut;
layout(location = 1) out vec4 normalOut;
layout(location = 2) out vec4 dataOut;

void main() {
    vec4 albedo = texture(gtexture, texCoord) * vertexColor;
    if (albedo.a < alphaTestRef) discard;

    albedoOut = albedo;
    normalOut = vec4(normalize(worldNormal) * 0.5 + 0.5, 1.0);
    dataOut = vec4(clamp(lightMapCoord, 0.0, 1.0), 1.0, MAT_TERRAIN);
}
