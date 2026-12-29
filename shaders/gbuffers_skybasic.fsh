#version 330 compatibility

in vec4 vertexColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 colorOut;

void main() {
    colorOut = vec4(vertexColor.rgb, 1.0);
}
