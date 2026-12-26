// Bends the picture behind a rounded shape near its edge, like thick glass.
// The caller captures that picture with a margin and draws everything else.
#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;     // the glass, in logical pixels
uniform vec2 uFrom;     // where it lies in the captured picture
uniform float uScale;   // captured pixels per logical pixel
uniform vec2 uTotal;    // size of the captured picture in pixels
uniform vec2 uShape;    // the shape the bend is worked out for, stretched to uSize
uniform float uRadius;  // corner radius of uShape
uniform float uBand;    // how far from the edge the bend reaches
uniform float uBend;    // strongest shift
uniform float uSpread;  // difference between red and blue
uniform float uRim;     // 1: only the edge is drawn and fades towards the middle
uniform float uSaturation;
uniform vec4 uBase;     // page colour behind transparent parts
uniform sampler2D uBack;
uniform sampler2D uFront;

out vec4 fragColor;

vec3 pixel(vec2 at, vec2 total) {
  vec2 uv = (at + 0.5) / total;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  vec4 back = texture(uBack, uv);
  vec4 front = texture(uFront, uv);
  vec3 color = back.rgb + uBase.rgb * (1.0 - back.a);
  return front.rgb + color * (1.0 - front.a);
}

// Samplers may not interpolate, so it is done here.
vec3 picture(vec2 point) {
  vec2 total = uTotal;
  vec2 at = clamp((point + uFrom) * uScale - 0.5, vec2(0.0), total - 1.001);
  vec2 i = floor(at), f = at - i;
  return mix(mix(pixel(i, total), pixel(i + vec2(1.0, 0.0), total), f.x),
             mix(pixel(i + vec2(0.0, 1.0), total), pixel(i + vec2(1.0, 1.0), total), f.x), f.y);
}

void main() {
  vec2 point = FlutterFragCoord().xy;
  vec2 p = (point / uSize - 0.5) * uShape;
  vec2 q = abs(p) - (uShape * 0.5 - uRadius);
  vec2 outer = max(q, vec2(0.0));
  float len = length(outer);
  float depth = uRadius - len - min(max(q.x, q.y), 0.0);
  vec2 side = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  vec2 normal = len > 0.0 ? outer / max(len, 0.0001) * side
                          : q.x > q.y ? vec2(side.x, 0.0) : vec2(0.0, side.y);
  float k = depth >= uBand ? 0.0 : pow(clamp(1.0 - depth / uBand, 0.0, 1.0), 2.0);
  vec2 shift = -normal * k * uBend * 0.5;
  vec3 color = vec3(picture(point + shift * (1.0 - uSpread)).r,
                    picture(point + shift).g,
                    picture(point + shift * (1.0 + uSpread)).b);
  float grey = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color = clamp(mix(vec3(grey), color, uSaturation), 0.0, 1.0);
  float alpha = mix(1.0, clamp(1.5 - depth / (uBand * 0.42), 0.0, 1.0), uRim);
  fragColor = vec4(color * alpha, alpha);
}
