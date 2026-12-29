#version 330 compatibility

uniform sampler2D gtexture;

in vec2 texCoord;
in vec4 vertexColor;

void main() {
    vec4 color = texture(gtexture, texCoord) * vertexColor;
    if (color.a < 0.1) discard;
    gl_FragData[0] = color;
}
