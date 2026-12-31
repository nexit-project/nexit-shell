#version 460 core
#include <flutter/runtime_effect.glsl>

// Klara Glass. Bends and tints the wallpaper behind a panel, and lights its
// edge. See lib/src/glass_surface.dart.

precision highp float;

uniform vec2 uSize;     // of the panel
uniform vec2 uOrigin;   // of the panel in the backdrop
uniform vec2 uScale;    // of the panel on the screen
uniform vec2 uBackdrop; // size of the backdrop; 0 = blurred by BackdropFilter
uniform vec4 uRadii;    // top left, top right, bottom right, bottom left
uniform vec4 uTint;     // rgb, and how much of it at the top
uniform float uTintEnd; // how much at the bottom
uniform float uRim;     // brightness of the edge

uniform sampler2D uSoft;
uniform sampler2D uClear;

out vec4 fragColor;

// The engine samples without filtering, and the pictures are small.
// A function cannot take a sampler, so this gives only the places.
void places(vec2 at, out vec4 box, out vec2 f) {
  vec2 size = max(floor(uBackdrop * 0.25), vec2(1.0));
  vec2 p = clamp(at / uBackdrop, 0.0, 1.0) * size - 0.5;
  vec2 i = floor(p);
  f = p - i;
  box = vec4(clamp(i + 0.5, vec2(0.5), size - 0.5) / size, clamp(i + 1.5, vec2(0.5), size - 0.5) / size);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 q = p - uSize * 0.5;
  float r = q.x < 0.0 ? (q.y < 0.0 ? uRadii.x : uRadii.w) : (q.y < 0.0 ? uRadii.y : uRadii.z);

  // How deep inside the panel, and which way is out.
  vec2 w = abs(q) - uSize * 0.5 + r;
  vec2 side = vec2(q.x < 0.0 ? -1.0 : 1.0, q.y < 0.0 ? -1.0 : 1.0);
  vec2 corner = max(w, 0.0);
  float len = length(corner);
  float depth = r - len - min(max(w.x, w.y), 0.0);
  vec2 normal = len > 0.001 ? corner / len * side : (w.x > w.y ? vec2(side.x, 0.0) : vec2(0.0, side.y));

  // The edge is round, like that of a lens.
  float bevel = min(16.0, min(uSize.x, uSize.y) * 0.3);
  float edge = clamp(1.0 - depth / bevel, 0.0, 1.0);
  float bend = edge * edge * edge;

  float tint = mix(uTint.a, uTintEnd, clamp(p.y / uSize.y, 0.0, 1.0));

  // Light from the top left; a little comes out on the other side.
  float facing = dot(normal, normalize(vec2(-0.5, -0.85)));
  float lit = 0.22 + 0.78 * max(facing, 0.0) + 0.38 * max(-facing, 0.0);
  float line = 1.0 - smoothstep(0.7, 1.5, depth);
  float light = clamp(uRim * lit * (line + 0.16 * bend), 0.0, 1.0);

  // One way out: some drivers fail on samplers next to an early return.
  if (uBackdrop.x < 1.0) {
    float a = tint + light * (1.0 - tint);
    fragColor = vec4(uTint.rgb * tint * (1.0 - light) + vec3(light), a);
  } else {
    vec2 at = uOrigin + (p - normal * bend * 26.0) * uScale;
    vec4 b;
    vec2 f;
    places(at, b, f);
    vec3 blurred = mix(mix(texture(uSoft, b.xy).rgb, texture(uSoft, b.zy).rgb, f.x),
                       mix(texture(uSoft, b.xw).rgb, texture(uSoft, b.zw).rgb, f.x), f.y);
    vec3 sharp = mix(mix(texture(uClear, b.xy).rgb, texture(uClear, b.zy).rgb, f.x),
                     mix(texture(uClear, b.xw).rgb, texture(uClear, b.zw).rgb, f.x), f.y);
    vec3 back = mix(blurred, sharp, 0.75 * smoothstep(0.0, 0.6, edge));
    float grey = dot(back, vec3(0.299, 0.587, 0.114));
    back = clamp(mix(vec3(grey), back, 1.2), 0.0, 1.0);
    fragColor = vec4(mix(mix(back, uTint.rgb, tint), vec3(1.0), light), 1.0);
  }
}
