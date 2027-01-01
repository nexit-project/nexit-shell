#version 440
// Klara Glass. Bends and tints what is behind a panel, and lights its edge.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    float tintEnd;  // how much tint at the bottom
    float rim;      // brightness of the edge
    vec2 size;      // of the panel
    vec2 origin;    // of the panel in the backdrop
    vec2 onScreen;  // pixels of the screen for one of the panel
    vec2 backdrop;  // size of the backdrop
    vec4 tint;      // rgb, and how much of it at the top
    float shade;    // the shadow of the panel, seen through it
    float bare;     // 1: only the wallpaper is behind; 0: soft is all there is, blurred
    float spread;   // the sigma of the blur
    vec4 paper;     // a: 1 if the panel is in a window of this colour
    vec4 paperRect; // left, top, right, bottom of that window, from the panel
};
layout(binding = 1) uniform sampler2D soft;
layout(binding = 2) uniform sampler2D clear;

// How much of a blurred edge is there, `d` inside of it.
float inside(float d) {
    float x = d / (spread * 1.41421);
    return 0.5 + 0.5 * sign(x) * sqrt(1.0 - exp(-1.27324 * x * x));
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 q = p - size * 0.5;
    float r = radius;

    // How deep inside the panel, and which way is out.
    vec2 w = abs(q) - size * 0.5 + r;
    vec2 side = vec2(q.x < 0.0 ? -1.0 : 1.0, q.y < 0.0 ? -1.0 : 1.0);
    vec2 corner = max(w, 0.0);
    float len = length(corner);
    float depth = r - len - min(max(w.x, w.y), 0.0);
    vec2 normal = len > 0.001 ? corner / len * side : (w.x > w.y ? vec2(side.x, 0.0) : vec2(0.0, side.y));

    // The edge is round, like that of a lens.
    float bevel = min(16.0, min(size.x, size.y) * 0.3);
    float edge = clamp(1.0 - depth / bevel, 0.0, 1.0);
    float bend = edge * edge * edge;
    float amount = mix(tint.a, tintEnd, clamp(p.y / size.y, 0.0, 1.0));

    // Light from the top left; a little comes out on the other side.
    float facing = dot(normal, normalize(vec2(-0.5, -0.85)));
    float lit = 0.22 + 0.78 * max(facing, 0.0) + 0.38 * max(-facing, 0.0);
    float line = 1.0 - smoothstep(0.7, 1.5, depth);
    float light = clamp(rim * lit * (line + 0.16 * bend), 0.0, 1.0);

    vec2 at = (origin + (p - normal * bend * 26.0 * bare) * onScreen) / backdrop;
    vec3 back = texture(soft, at).rgb;
    vec3 sharp = texture(clear, at).rgb;
    if (paper.a > 0.5) {
        float on = (inside(p.x - paperRect.x) + inside(paperRect.z - p.x) - 1.0) * (inside(p.y - paperRect.y) + inside(paperRect.w - p.y) - 1.0);
        back = mix(back, paper.rgb, clamp(on, 0.0, 1.0));
    } else if (bare > 0.5) {
        back = mix(back, sharp, 0.75 * smoothstep(0.0, 0.6, edge));
        float grey = dot(back, vec3(0.299, 0.587, 0.114));
        back = clamp(mix(vec3(grey), back, 1.2), 0.0, 1.0);
    } else {
        back *= 1.0 - shade;
    }
    vec3 c = mix(mix(back, tint.rgb, amount), vec3(1.0), light);
    fragColor = vec4(c, 1.0) * clamp(depth + 0.5, 0.0, 1.0) * qt_Opacity;
}
