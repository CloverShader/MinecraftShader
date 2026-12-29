#version 330 compatibility

uniform mat4 gbufferModelViewInverse;

out vec2 texCoord;
out vec2 lightMapCoord;
out vec3 worldNormal;
out vec3 worldPos;
out vec4 vertexColor;

void main() {
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lightMapCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vec3 viewNormal = normalize(gl_NormalMatrix * gl_Normal);
    worldNormal = normalize(mat3(gbufferModelViewInverse) * viewNormal);

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    worldPos = (gbufferModelViewInverse * viewPos).xyz;
    vertexColor = gl_Color;
    gl_Position = gl_ProjectionMatrix * viewPos;
}
