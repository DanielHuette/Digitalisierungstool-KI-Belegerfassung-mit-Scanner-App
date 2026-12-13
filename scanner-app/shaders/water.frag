#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uImpact;
uniform vec2 uCenter;
uniform vec3 uDrop;
uniform float uCalm;
uniform float uLight;
uniform float uRings;

out vec4 fragColor;

float wave(vec2 p, vec2 m, float t0, float strength) {
  float dt = uTime - t0;
  if (strength <= 0.0 || dt < 0.0 || dt > 12.0) return 0.0;
  vec2 d = p - m;
  d.y *= 1.9;
  float r = length(d);
  float x = r - (0.06 + dt * 0.5);
  float b = 0.12 + dt * 0.17;
  float envelope = x > 0.0 ? exp(-x * x * 300.0) : exp(-x * x / (b * b));
  return strength * sin(x * 27.0) * envelope * exp(-dt * 0.34) / (1.0 + r * 1.5);
}

float height(vec2 p) {
  return wave(p, uCenter, uImpact, 1.0) + wave(p, uDrop.xy, uDrop.z, 0.6);
}

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * 0.1031);
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  float aspect = uSize.x / uSize.y;
  vec2 uv = frag / uSize;
  vec2 p = (vec2(uv.x, 1.0 - uv.y) - 0.5) * vec2(aspect, 1.0) * 2.0;
  float px = 2.0 / uSize.y;

  float e = 0.005;
  float h0 = height(p);
  vec2 g = vec2(h0 - height(p + vec2(e, 0.0)), h0 - height(p + vec2(0.0, e))) / e;
  float a1 = p.x * 3.0 + p.y * 9.0 + uTime * 0.42;
  float a2 = -p.x * 5.0 + p.y * 13.0 - uTime * 0.31;
  float a3 = p.x * 1.5 + p.y * 21.0 + uTime * 0.55;
  g -= vec2(3.0, 9.0) * cos(a1) * 0.025 + vec2(-5.0, 13.0) * cos(a2) * 0.015 + vec2(1.5, 21.0) * cos(a3) * 0.006;
  vec3 n = normalize(vec3(g * 0.055 * (1.0 - 0.4 * uCalm), 1.0));

  vec2 lightPos = vec2(-0.75 * aspect, mix(1.08, 1.42, uCalm));
  vec2 d = p - lightPos;
  float along = dot(d, vec2(0.45, -0.893));
  float across = dot(d, vec2(0.893, 0.45));
  float n1 = sin(p.x * 1.9 + uTime * 0.07 + 1.7 * sin(p.y * 1.3 - uTime * 0.05));
  float n2 = sin(p.y * 2.6 - uTime * 0.06 + 1.3 * sin(p.x * 2.2 + uTime * 0.04));
  float mist = 0.5 + 0.25 * (n1 + n2);
  float cone = exp(-(across * across * 2.6 + along * along * 0.75)) * (0.84 + 0.32 * mist) * uLight * mix(1.0, 0.62, uCalm);

  vec3 night = vec3(0.027, 0.047, 0.110);
  vec3 blue = vec3(0.051, 0.137, 0.314);
  vec3 pale = vec3(0.16, 0.20, 0.24);
  vec3 base = night * 0.9 + blue * 0.8 * cone + pale * cone * cone * cone * 0.6;
  base += vec3(0.020, 0.036, 0.075) * mist * smoothstep(0.9, -0.6, p.y) * uLight;

  float tilt = dot(n.xy, vec2(-0.37, 0.93));
  vec3 color = base * (1.0 + tilt * 1.3) + vec3(0.02, 0.04, 0.09) * max(tilt, 0.0);
  float gloss = pow(max(dot(n, vec3(-0.19, 0.46, 0.866)), 0.0), 70.0);
  color += vec3(0.5, 0.62, 0.85) * gloss * (0.3 + cone * 0.8) + vec3(0.95, 0.85, 0.65) * gloss * gloss * gloss * 0.25;

  vec2 q = p - uCenter;
  q.y *= 1.9;
  float r = length(q);
  float dt = uTime - uImpact;
  if (dt > 0.0 && dt < 1.2) {
    color += vec3(0.35, 0.5, 0.85) * exp(-pow((r - dt * 1.1) * 7.0, 2.0)) * exp(-dt * 4.5) * 0.55;
    color += vec3(0.3, 0.42, 0.7) * exp(-r * r * 5.0) * exp(-dt * 6.0) * 0.5;
  }

  float sweep = -0.95 + uTime * 0.03;
  float ringDistance = abs(fract(r * 2.7 - uTime * 0.02) - 0.5) / 2.7;
  float ring = 1.0 - smoothstep(px * 0.5, px * 2.4, ringDistance);
  float visible = uRings * smoothstep(0.18, 0.4, r) * smoothstep(2.3, 0.5, r);
  float angle = abs(mod(atan(q.y, q.x) - sweep + 3.14159265, 6.2831853) - 3.14159265);
  float beam = (1.0 - smoothstep(px * 0.5, px * 2.2, angle * r)) * step(angle, 1.0);
  color += vec3(0.83, 0.71, 0.54) * visible * (ring * 0.24 + beam * 0.26 + exp(-angle * angle * 40.0) * 0.02);

  float vignette = smoothstep(2.0, 0.5, length(p * vec2(0.7 / aspect, 0.8)));
  color = mix(night * 0.8, color, 0.45 + 0.55 * vignette);
  color += (hash(frag) - 0.5) * 0.03;
  fragColor = vec4(max(color, vec3(0.016, 0.028, 0.066)), 1.0);
}
