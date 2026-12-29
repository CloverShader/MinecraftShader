#version 330 compatibility

#include "/lib/settings.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex0;

in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    vec3 hdr = texture(colortex0, texCoord).rgb * EXPOSURE;
    vec3 mapped = acesTonemap(hdr);
    fragColor = vec4(linearToSrgb(mapped), 1.0);
}
