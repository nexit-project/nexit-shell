#version 440
// Cuts the corners off a layer.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    vec2 size;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 w = abs(qt_TexCoord0 * size - size * 0.5) - size * 0.5 + radius;
    float depth = radius - length(max(w, 0.0)) - min(max(w.x, w.y), 0.0);
    fragColor = texture(source, qt_TexCoord0) * clamp(depth + 0.5, 0.0, 1.0) * qt_Opacity;
}
