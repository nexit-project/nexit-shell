#version 440
// The shadow of a box with round corners: an exact Gaussian along x, summed
// over y.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float sigma;
    float radius;
    float margin;
    vec2 size; // of the whole item
    vec4 color;
};

vec2 erf2(vec2 x) {
    vec2 s = sign(x), a = abs(x);
    x = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
    x *= x;
    return s - s / (x * x);
}

float row(float x, float y, vec2 halfSize) {
    float d = min(halfSize.y - radius - abs(y), 0.0);
    float curved = halfSize.x - radius + sqrt(max(0.0, radius * radius - d * d));
    vec2 i = 0.5 + 0.5 * erf2((x + vec2(-curved, curved)) * (0.70710678 / sigma));
    return i.y - i.x;
}

void main() {
    vec2 halfSize = size * 0.5 - margin;
    vec2 p = qt_TexCoord0 * size - size * 0.5;
    float low = p.y - halfSize.y, high = p.y + halfSize.y;
    float from = clamp(-3.0 * sigma, low, high), to = clamp(3.0 * sigma, low, high);
    const int steps = 16;
    float dy = (to - from) / float(steps), y = from + dy * 0.5, sum = 0.0;
    for (int i = 0; i < steps; ++i) {
        sum += row(p.x, p.y - y, halfSize) * exp(-y * y / (2.0 * sigma * sigma)) * dy;
        y += dy;
    }
    fragColor = color * clamp(sum / (2.50662827 * sigma), 0.0, 1.0) * qt_Opacity;
}
