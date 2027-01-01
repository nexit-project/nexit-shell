#version 440
// One direction of a Gaussian blur.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float sigma;
    vec2 stride; // one pixel in texture coordinates
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 sum = vec4(0.0);
    float total = 0.0;
    for (int i = -24; i <= 24; ++i) {
        float w = exp(-float(i * i) / (2.0 * sigma * sigma));
        sum += texture(source, clamp(qt_TexCoord0 + stride * float(i), stride * 0.5, 1.0 - stride * 0.5)) * w;
        total += w;
    }
    fragColor = sum / total * qt_Opacity;
}
