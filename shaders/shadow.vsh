#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

out vec2 texCoord;
out vec4 vertexColor;

void main() {
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vertexColor = gl_Color;
    vec4 clipPos = ftransform();
    gl_Position = vec4(distortShadowPosition(clipPos.xyz), clipPos.w);
}
