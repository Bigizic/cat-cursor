/// The graphics-chip half of the furry cats: grows every hair on the body of the moment, lights it and draws it. Compiled when the app starts.
let furShader = """
#include <metal_stdlib>
using namespace metal;
struct Prim { float4 a, b, u, v, flow, r, wind, wear; }; // wear: place along the clothes at both ends, z 1 body 2 sleeve   // a.w b.w radii | u.w kind | v.w group | flow.w hair length | r = ellipsoid radii, r.w 1 if one | wind.w skin inset
struct Eye { float4 c, n, u, v; };                   // c.w radius
struct Ear { float4 o, u, v, w; };                   // o.w height | u.w half width | w.w side | v.w unused
struct Uni {
  float4 hc, hx, hy, hz;      // head centre (w size) and axes
  float4 view;                // offset x, y; 1/half box; pixels per unit
  float4 misc;                // floor, time, prims, breeze
  float4 eye;                 // open, happy, dizzy, phase
  float4 gaze, nose;          // nose: head coordinates, w size
  float4 base, spec, soft, rim, edge, fill, skin, inner, iris, iris2, noseCol, whisker, halo;
  float4 look;                // face hair reach y, hair width factor, root shade, mouth open
  float4 line, suit, suit2, trim;   // line: style, width, strength, 1 = flat cat | suit.w pattern, suit2.w 1 if dressed
  Eye eyes[2]; Ear ears[2];
};
struct Piece { float4 a, b, c, d, color, color2; };
struct Seed { float4 d, r, c; uint4 id; };           // d: direction (or ear u,v,side), w = t | r: randoms | c: clump, w length factor | id: prim, type, -, -
struct Hair { float4 p, n, d, bend, lit, col; };          // p.w length | n.w tint | d.w width | lit: ao key rim long
constant float SE = 0.37460659, CE = 0.92718385;
constant float3 VIEW = float3(0, SE, CE), DOWN = float3(0, -1, 0);
constant float3 KEY = float3(-0.4637, 0.7166, 0.5227), RIM = float3(0.6698, 0.4912, -0.5537), FILL = float3(0.5924, 0.2468, 0.7899);
static float3 hue(float h) { return saturate(abs(fract(h + float3(0, 0.667, 0.333)) * 6 - 3) - 1); }
// the cloth's colour at g (from 0 at the hem to 1 at the collar) and a (round the body, 0 at the belly side)
static float3 cloth(float g, float a, float side, constant float4& s1, constant float4& s2, constant float4& s3) {
  int k = int(s1.w); float3 c = s1.rgb; if (g < 0.07 || g > 0.94) return s3.rgb;
  if (k == 1) { float z = abs(fract(a * 7) - 0.5) * 0.10, y = fract((g + z) * 3.2); c = y < 0.14 ? s2.rgb : y > 0.42 && y < 0.54 ? s3.rgb : c; }
  if (k == 2) c = fract(g * 4.5) < 0.5 ? c : s2.rgb;
  if (k == 3) { float2 q = float2(a * 8, g * 5); float d = abs(fract(q.x) - 0.5) + abs(fract(q.y) - 0.5); c = (d < 0.5) == (side > 0) ? c : s2.rgb; if (abs(d - 0.5) < 0.045) c = s3.rgb; }
  if (k == 4 && side < 1.5) { float w = abs(a - 0.5) * 2; if (w < 0.24) c = abs(fract(g * 4) - 0.5) < 0.07 && w < 0.03 ? s1.rgb : s2.rgb; }
  if (k == 5) { float2 q = float2(a * 8, g * 5); q.x += 0.5 * fmod(floor(q.y), 2.0); if (length(fract(q) - 0.5) < 0.27) c = s2.rgb; }
  if (k == 6) { float y = floor(g * 7) / 7; c = pow(mix(hue(y), float3(1), 0.12), 1.6) * 0.85; }
  return c;
}
static float3 nz(float3 v, float3 f) { float l = length(v); return l > 1e-5 ? v / l : f; }
static float sm(float v, float a, float b) { float t = saturate((v - a) / (b - a)); return t * t * (3 - 2 * t); }
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float dP(constant Prim& q, float3 p, constant Uni& U) {
  if (q.r.w > 0.5) { float3 d = p - q.a.xyz, l = float3(dot(d, U.hx.xyz), dot(d, U.hy.xyz), dot(d, U.hz.xyz)); float k0 = length(l / q.r.xyz), k1 = length(l / (q.r.xyz * q.r.xyz)); return k1 < 1e-6 ? -min(q.r.x, q.r.y) : k0 * (k0 - 1) / k1; }
  float3 ab = q.b.xyz - q.a.xyz; float t = saturate(dot(p - q.a.xyz, ab) / max(dot(ab, ab), 1e-6)); return length(p - q.a.xyz - ab * t) - mix(q.a.w, q.b.w, t);
}
// Distance to the skin, over the parts close to one hair.
struct Near { int n; int at[18]; };
static float sdfN(float3 p, thread const Near& N, constant Prim* P, constant Uni& U) {
  float g[7] = {50, 50, 50, 50, 50, 50, 50};
  for (int j = 0; j < N.n; j++) { constant Prim& q = P[N.at[j]]; int k = int(q.v.w); float d = dP(q, p, U); g[k] = k == 0 ? smin(g[0], d, 4) : k == 5 ? min(g[5], d) : smin(g[k], d, k == 6 ? 1.4 : 1.0); }
  float d = smin(g[0], g[6], 4); for (int i = 1; i < 5; i++) d = min(d, smin(g[0], g[i], 4)); return smin(d, g[5], 2);
}
static float3 grad(float3 p, thread const Near& P, constant Prim* Q, constant Uni& U) {
  float e = 0.06; float3 a = float3(1, -1, -1), b = float3(-1, -1, 1), c = float3(-1, 1, -1), d = float3(1, 1, 1);
  return nz(a * sdfN(p + a * e, P, Q, U) + b * sdfN(p + b * e, P, Q, U) + c * sdfN(p + c * e, P, Q, U) + d * sdfN(p + d * e, P, Q, U), float3(0, 1, 0));
}
static float3 toH(float3 p, constant Uni& U) { float3 d = (p - U.hc.xyz) / U.hc.w; return float3(dot(d, U.hx.xyz), dot(d, U.hy.xyz), dot(d, U.hz.xyz)); }
static float lids(constant Eye& e, float3 p, float open, float happy) { // below 0: inside the opening of the eye
  float3 d = (p - e.c.xyz) / e.c.w; float x = dot(d, e.u.xyz), y = dot(d, e.v.xyz); if (dot(d, e.n.xyz) < 0.1) return 1;
  float q = saturate(1 - pow(abs(x) / 0.93, 2.1)), top = mix(0.74, 0.90, e.n.w) * open * pow(q, mix(0.62, 0.5, e.n.w)) + 0.03, bot = -mix(0.66, 0.88, e.n.w) * open * pow(q, mix(0.75, 0.5, e.n.w)) - 0.03, up = happy * (0.5 * q - 0.1);
  return abs(x) > 0.93 ? abs(x) - 0.9 : max(y - top - up, bot + up - y);
}
static float earHalf(constant Ear& e, float v) { float t = saturate(v); return e.u.w * pow(1 - t, 0.92) * (1 + 0.5 * t) + 0.1; }
static float earMid(constant Ear& e, float q, float v, float hs) { float t = saturate(v); return -0.30 * hs * (1 - t) * (1 - min(1.3, q * q)) + 0.08 * hs * t; }
static float3 earAt(constant Ear& e, float q, float v, float f, float hs) { return e.o.xyz + e.u.xyz * (q * earHalf(e, v)) + e.v.xyz * (v * e.o.w) + e.w.xyz * (earMid(e, q, v, hs) + f * 0.035 * hs); }

static float shade(float3 p, float3 l, constant Prim* P, constant Uni& U) { float t = 3.5, s = 1; int n = int(U.misc.z); for (int i = 0; i < 4; i++) { float d = 50; float3 q = p + l * t; for (int j = 0; j < n; j++) if (P[j].b.w > 4.2 || (P[j].r.w > 0.5 && P[j].r.x > 8)) d = min(d, dP(P[j], q, U)); d -= 1; s = min(s, 5 * d / t + 0.4); if (s <= 0) return 0; t += max(3.0, d); if (t > 36) break; } return saturate(s); }

kernel void grow(device Hair* H [[buffer(0)]], constant Seed* S [[buffer(1)]], constant Prim* P [[buffer(2)]], constant Uni& U [[buffer(3)]], uint i [[thread_position_in_grid]]) {
  constant Seed& s = S[i]; device Hair& o = H[i]; o.p = float4(0); float hs = U.hc.w, time = U.misc.y;
  if (s.id.y == 1) { // on an ear: d = across, up, front or back
    constant Ear& e = U.ears[s.id.x]; float3 p = earAt(e, s.d.x, s.d.y, s.d.z, hs), n = nz(e.w.xyz * s.d.z + e.u.xyz * (s.d.x * 0.9), e.w.xyz); bool tuft = s.d.w > 0.5; if (dot(n, VIEW) < (tuft ? 0.0 : -0.5)) return;
    float3 d = tuft ? nz(e.v.xyz * 0.75 + e.u.xyz * (e.w.w * 0.6) + e.w.xyz * 0.55 + s.c.xyz * 0.13, e.v.xyz) : nz(e.v.xyz * 0.9 + e.u.xyz * (s.d.x * 0.25) + n * 0.3 + s.c.xyz * 0.09, e.v.xyz);
    float L = tuft ? hs * (0.2 + 0.24 * s.r.x) * U.look.x : (0.9 + 0.9 * s.r.x) * U.look.x; float3 w = P[int(U.misc.z) - 1].wind.xyz;
    o.p = float4(p, L); o.n = float4(n, tuft ? 1.1 + 0.8 * s.r.y : 0.7 + 0.6 * s.r.y); o.d = float4(d, 0.10); o.bend = float4(w * (tuft ? 0.5 : 0.1) * L, 0); o.lit = float4(0.9, 0.9, 0.8, 0.3); return;
  }
  if (s.id.y == 2) { // a whisker: d = where on the face (head coordinates), c = direction (head axes), c.w length
    float3 f = s.d.xyz, c = s.c.xyz, p = U.hc.xyz + (U.hx.xyz * f.x + U.hy.xyz * f.y + U.hz.xyz * f.z) * hs, d = nz(U.hx.xyz * c.x + U.hy.xyz * c.y + U.hz.xyz * c.z, U.hx.xyz); float L = s.c.w * hs;
    float3 w = P[int(U.misc.z) - 1].wind.xyz; o.p = float4(p, L); o.n = float4(d, -1); o.d = float4(d, s.d.w); o.bend = float4(DOWN * (0.10 * L * s.r.x) - U.hz.xyz * (0.13 * L) + w * (0.35 * L), 0); o.lit = float4(1); return;
  }
  constant Prim& q = P[s.id.x]; float3 p; float3 ax = nz(q.b.xyz - q.a.xyz, float3(0, 1, 0));
  if (q.r.w > 0.5) p = q.a.xyz + U.hx.xyz * (s.d.x * q.r.x) + U.hy.xyz * (s.d.y * q.r.y) + U.hz.xyz * (s.d.z * q.r.z);
  else { float t = saturate(s.d.w); float3 d = q.u.xyz * s.d.x + q.v.xyz * s.d.y; if (s.d.w != t) d = nz(d + ax * s.d.z, d); p = mix(q.a.xyz, q.b.xyz, t) + d * mix(q.a.w, q.b.w, t); }
  { float3 m = q.r.w > 0.5 ? p - q.a.xyz : p - mix(q.a.xyz, q.b.xyz, saturate(s.d.w)); if (dot(nz(m, VIEW), VIEW) < -0.8) return; } // at the back: never seen
  Near B; B.n = 0; for (int j = 0; j < int(U.misc.z) && B.n < 18; j++) { if (P[j].v.w > 6.5) continue; float d = dP(P[j], p, U); if (d < -4.5 && int(P[j].v.w) != int(q.v.w)) return; if (d < 8) B.at[B.n++] = j; }
  float d0 = sdfN(p, B, P, U); if (d0 < -1.1) return; float3 n = grad(p, B, P, U); if (dot(n, VIEW) < -0.42) return; p -= n * (d0 * 0.95);
  float3 h = toH(p, U); int grp = int(q.v.w);
  if (grp == 6) { for (int k = 0; k < 2; k++) if (lids(U.eyes[k], p + U.eyes[k].n.xyz * 0.6, max(U.eye.x * (1 - U.eye.y), 0.10), U.eye.y) < 0.12) return;
    float3 a = (h - U.nose.xyz) / U.nose.w; if (h.z > U.nose.z - 0.3 && abs(a.x) < 0.17 * saturate((a.y + 0.14) / 0.2 + 0.25) && abs(a.y) < 0.11) return; if (U.look.w > 0.05 && h.z > U.nose.z - 0.4 && abs(h.x) < 0.17 && h.y < U.nose.y - 0.17 && h.y > U.nose.y - 0.17 - 0.42 * U.look.w) return; }
  // direction, length and movement, blended between the parts that meet here
  float3 fl = 0, wind = 0; float ln = 0, ws = 0;
  for (int j = 0; j < B.n; j++) { constant Prim& o2 = P[B.at[j]]; float w = exp(-max(0.0, dP(o2, p, U)) / 1.6); if (w < 0.01) continue; float3 f = o2.flow.xyz; float L = o2.flow.w; int kind = int(o2.u.w);
    if (int(o2.v.w) == 6) { float3 mz = U.hc.xyz + (U.hy.xyz * (U.nose.y + 0.11) + U.hz.xyz * (U.nose.z - 0.08)) * hs, away = nz(p - mz, U.hy.xyz); f = nz(away + U.hy.xyz * mix(-0.25, 0.25, sm(h.y, 0.0, 0.4)) + DOWN * (1.6 * sm(-h.z, -0.25, 0.45)), away); L *= mix(0.42, 1.0, sm(1 - h.z, 0.1, 1.0)); L += 4.8 * U.look.x * (1 - sm(h.y, -0.1, 0.3)) * sm(abs(h.x), 0.5, 0.9) * sm(1 - h.z, 0.3, 0.9); f = nz(f + DOWN * (0.5 * (1 - sm(h.y, -0.2, 0.3)) * (1 - sm(h.z, 0.5, 0.8))), f);
      float ed = min(length(p - U.eyes[0].c.xyz) / U.eyes[0].c.w, length(p - U.eyes[1].c.xyz) / U.eyes[1].c.w); L *= mix(0.45, 1.0, sm(ed, 1.0, 1.9)); }
    if (kind == 1) L *= 1 + 0.95 * saturate(dot(n, nz(U.hz.xyz * float3(1, 0, 1) + DOWN * 0.2, VIEW))); if (kind == 0) L *= 1 + 0.35 * saturate(-n.y);
    fl += f * w; ln += L * w; wind += o2.wind.xyz * w; ws += w; }
  if (ws < 1e-6) return; ln /= ws; wind /= ws; fl = nz(fl, DOWN); fl = nz(fl - n * dot(fl, n), DOWN);
  float3 sw = float3(sin(p.y * 0.21 + p.x * 0.13), sin(p.z * 0.19 + p.y * 0.1), sin(p.x * 0.23 + p.z * 0.12)); float lng = sm(ln, 1.5, 7);
  float3 dir = nz(n * mix(0.22, 0.42, lng) + fl + s.c.xyz * mix(0.03, 0.085, lng) + (s.r.xyz * 2 - 1) * mix(0.05, 0.065, lng), n); float L = ln * s.c.w * (0.80 + 0.34 * s.r.w);
  float ao = 0, w = 1; for (int k = 1; k < 3; k++) { float hh = k * 3.6 - 0.6; ao += w * 1.25 * max(0.0, hh - sdfN(p + n * hh, B, P, U)) / hh; w *= 0.6; } ao = saturate(1 - ao * 0.6) * (0.55 + 0.45 * saturate((p.y - U.misc.x) / 14));
  // a light breath of air runs over the coat
  float ph = time * 1.9 - p.x * 0.09 - p.z * 0.07; float3 air = float3(sin(ph) + 0.5 * sin(ph * 2.3 + p.y * 0.2), 0.25 * sin(ph * 1.7 + 1.0), 0.6 * sin(ph * 1.3 + 2.0)) * U.misc.w;
  float3 bend = (DOWN * 0.30 - n * 0.13) * lng + sw * (0.08 * lng) + wind * mix(0.25, 1.0, lng) + air * lng; bend -= n * min(0.0, dot(bend, n) + 0.32); // never through the skin
  int kd = int(q.u.w); float tint = (0.86 + 0.28 * s.id.z / 65535.0) * (0.84 + 0.32 * s.r.x) * (kd == 2 ? mix(0.68, 1.0, U.base.w) : kd == 3 ? mix(1.7, 1.0, U.base.w) : 1.0);
  // the part of the body nearest to this spot says which bit of the clothes covers it, whichever part the hair grows on: no holes at the seams
  o.col = 0; float gg = -1, side = 0, a = 0; bool by = false; if (U.suit2.w > 0.5) { int at = -1; float near = 1e6; for (int j = 0; j < B.n; j++) { constant Prim& o2 = P[B.at[j]]; if (int(o2.v.w) == 6) continue; float d = dP(o2, p, U); if (d < near) { near = d; at = B.at[j]; } }
    if (at >= 0 && P[at].wear.z > 0.5 && grp != 6) { constant Prim& c = P[at]; float3 ab = c.b.xyz - c.a.xyz; float t = saturate(dot(p - c.a.xyz, ab) / max(dot(ab, ab), 1e-6)); float3 m = p - c.a.xyz - ab * t; gg = mix(c.wear.x, c.wear.y, t); by = true; a = atan2(dot(m, c.v.xyz), dot(m, c.u.xyz)) / 6.2831853 + 0.5; side = c.wear.z > 1.5 ? 2.0 : dot(nz(m, VIEW), c.u.xyz); } }
  if (by && gg > 0 && gg < 1) { // under clothes the hair turns into wool
    float3 X = nz(cross(q.b.xyz - q.a.xyz, U.hz.xyz), U.hx.xyz); o.col = float4(cloth(gg, fract(a + 0.25), side, U.suit, U.suit2, U.trim), 1); bool hem = gg < 0.07 || gg > 0.94;
    p += n * min(ln * 0.30, 1.8); L = (hem ? 1.9 : 1.25) * (0.8 + 0.4 * s.r.w); dir = nz(n * 0.45 + fl * 0.8 + (s.r.xyz * 2 - 1) * 0.35 + X * 0.001, n); bend *= 0.15; lng = 0.4; tint = 0.9 + 0.2 * s.r.x; }
  else if (by || (U.suit2.w > 0.5 && grp == 0)) { L *= 0.55; bend *= 0.5; } // no long hair hanging over the clothes
  o.p = float4(p - n * 0.2, L); o.n = float4(n, tint); o.d = float4(dir, mix(0.085, 0.125, lng)); o.bend = float4(bend * L, 0); float pl = U.base.w; o.lit = float4(mix(ao, 1.0, pl * 0.45), mix(shade(p, KEY, P, U), 1.0, pl * 0.5), saturate(dot(n, RIM) + 0.4), lng);
}

struct VO { float4 pos [[position]]; float4 c; };
static float4 toClip(float3 p, constant Uni& U) { float x = p.x, y = p.z * SE - p.y * CE, d = p.z * CE + p.y * SE; return float4((x + U.view.x) * U.view.z, -(y + U.view.y) * U.view.z, 0.5 - d / 700, 1); }
static float strand(float3 t, float3 n, float3 L, float e, float sh) { float a = dot(nz(t + n * sh, t), normalize(L + VIEW)); return pow(sqrt(max(0.0, 1 - a * a)), e); }
static float3 enc(float3 v) { v = saturate(v); return select(1.055 * pow(v, 1 / 2.4) - 0.055, 12.92 * v, v < 0.0031308); }
vertex VO hairV(uint v [[vertex_id]], uint i [[instance_id]], constant Hair* H [[buffer(0)]], constant Uni& U [[buffer(1)]]) {
  constant Hair& h = H[i]; VO o; if (h.p.w <= 0) { o.pos = float4(0, 0, -5, 1); o.c = 0; return o; }
  float s = float(v / 2) / 5.0; float3 p = h.p.xyz + h.d.xyz * (h.p.w * s) + h.bend.xyz * (s * s), t = nz(h.d.xyz * h.p.w + h.bend.xyz * (2 * s), h.d.xyz); if (p.y < U.misc.x + 0.25) p.y = U.misc.x + 0.25;
  float2 g = float2(t.x, -(t.z * SE - t.y * CE)); g = length(g) > 1e-4 ? normalize(g) : float2(0, 1); bool wk = h.n.w < 0;
  float w = wk ? max(h.d.w, 0.75 / U.view.w) * (1 - 0.7 * s) : max(h.d.w * U.look.y, 1.15 / U.view.w) * (1 - 0.65 * s * s); o.pos = toClip(p, U); o.pos.xy += float2(-g.y, g.x) * ((v & 1) ? 0.5 : -0.5) * w * U.view.z;
  if (wk) { float a = (0.95 - 0.5 * s) * U.whisker.w; o.c = float4(U.whisker.rgb * a, a); return o; }
  float3 n = h.n.xyz; float ao = h.lit.x, kd = max(0.0, dot(n, KEY) * 0.75 + 0.25) * h.lit.y, rd = max(0.0, dot(n, RIM) * 0.7 + 0.3) * h.lit.z, fd = max(0.0, dot(n, FILL) * 0.6 + 0.4) * ao, ed = pow(1 - saturate(dot(n, VIEW)), 2.2), sky = (0.5 + 0.5 * n.y) * ao;
  if (h.col.a > 0.5) { o.c = float4(enc(h.col.rgb * (0.42 * sky + 0.85 * kd + 0.35 * fd + 0.05) * mix(0.62, 1.05, s) * h.n.w + 0.02 * ed * ao), 1); return o; }
  float3 c = U.base.rgb * (0.35 * sky + kd + 0.4 * fd) + U.spec.rgb * (strand(t, n, KEY, 26, 0.12) * kd * 0.75) + U.soft.rgb * (strand(t, n, KEY, 9, -0.1) * kd * 0.65) + U.rim.rgb * (rd * (0.25 + ed) * strand(t, n, RIM, 12, 0) * 0.9) + U.edge.rgb * (ed * ao * 0.7) + U.fill.rgb * (strand(t, n, FILL, 16, 0) * fd);
  o.c = float4(enc(c * (mix(U.look.z, 1.0, pow(s, 0.8)) * mix(h.n.w, 1.0, U.base.w * 0.84))), 1); return o;
}
fragment float4 flat(VO i [[stage_in]]) { return i.c; }

// the skin below, the nose, the mouth
struct SO { float4 pos [[position]]; float3 p, n; int kind [[flat]]; float4 wear; };
vertex SO skinV(uint v [[vertex_id]], uint i [[instance_id]], constant Prim* P [[buffer(0)]], constant Uni& U [[buffer(1)]]) {
  constant Prim& q = P[i]; const int A = 14, R = 10; int quad = v / 6, k = v % 6, a = quad % A, r = quad / A; a += (k == 1 || k == 2 || k == 4); r += (k == 2 || k == 4 || k == 5); float an = float(a) / A * 6.2831853, la = (float(r) / R - 0.5) * 3.14159265;
  float3 d = float3(cos(an) * cos(la), sin(an) * cos(la), sin(la)), p, n; float in = q.wind.w, ww = r > R / 2 ? q.wear.y : q.wear.x; if (U.suit2.w > 0.5 && q.wear.z > 0.5 && ((q.wear.x > 0 && q.wear.x < 1) || (q.wear.y > 0 && q.wear.y < 1)) && U.line.w < 0.5) in = ww <= 0 || ww >= 1.2 ? in : -min(q.flow.w * 0.30, 1.8) - 0.5; SO o; o.kind = int(q.u.w); o.wear = float4(r > R / 2 ? q.wear.y : q.wear.x, float(a) / A, d.x, q.wear.z);
  if (q.r.w > 0.5) { float3 e = float3(d.x, d.z, d.y), rr = max(q.r.xyz - in, 0.05); if (o.kind == 8) e.x *= mix(0.55, 1.12, saturate(e.y * 0.9 + 0.6)); n = nz(U.hx.xyz * (e.x / rr.x) + U.hy.xyz * (e.y / rr.y) + U.hz.xyz * (e.z / rr.z), VIEW); p = q.a.xyz + U.hx.xyz * (e.x * rr.x) + U.hy.xyz * (e.y * rr.y) + U.hz.xyz * (e.z * rr.z); }
  else { float3 ax = nz(q.b.xyz - q.a.xyz, float3(0, 1, 0)); n = q.u.xyz * d.x + q.v.xyz * d.y + ax * d.z; p = (r > R / 2 ? q.b.xyz : q.a.xyz) + n * max((r > R / 2 ? q.b.w : q.a.w) - in, 0.05); }
  if (p.y < U.misc.x) p.y = U.misc.x; o.p = p; o.n = n; o.pos = toClip(p, U); return o;
}
fragment float4 skinF(SO i [[stage_in]], constant Uni& U [[buffer(1)]]) {
  float3 n = normalize(i.n); float k = max(0.0, dot(n, KEY)); bool worn = U.suit2.w > 0.5 && i.wear.w > 0.5 && i.wear.x > 0 && i.wear.x < 1; float3 wc = worn ? cloth(i.wear.x, fract(i.wear.y + 0.75), i.wear.w > 1.5 ? 2.0 : i.wear.z, U.suit, U.suit2, U.trim) : 0;
  if (U.line.w > 0.5) return worn ? float4(enc(wc * (dot(n, KEY) > 0.12 ? 1.0 : 0.80)), 1) : float4(0); if (worn) return float4(enc(wc * (0.4 + 0.6 * k)), 1); if (i.kind == 9) { float3 h = toH(i.p, U); float t = sm(h.y, U.nose.y - 0.2 - 0.30 * U.look.w, U.nose.y - 0.26 - 0.34 * U.look.w); return float4(enc(mix(float3(0.10, 0.012, 0.018), float3(0.62, 0.19, 0.19), t)), 1); }
  if (i.kind == 8) { float3 h = (toH(i.p, U) - U.nose.xyz) / U.nose.w; float sp = pow(max(0.0, dot(n, normalize(KEY + VIEW))), 24); bool hole = length(float2(abs(h.x) - 0.066, (h.y + 0.03) * 1.5)) < 0.026; return float4(enc(hole ? U.noseCol.rgb * 0.12 : U.noseCol.rgb * (0.5 + k) + sp * U.noseCol.w), 1); }
  float3 c = U.skin.rgb * (0.6 + 0.5 * k); float3 h = toH(i.p, U); if (i.kind == 5 && h.z > 0.5 && abs(h.x) < 0.016 && h.y < U.nose.y - 0.08) c *= 0.25; return float4(enc(c), 1);
}
struct EO { float4 pos [[position]]; float3 p, n; float2 q; float f [[flat]]; };
vertex EO earV(uint v [[vertex_id]], uint i [[instance_id]], constant Uni& U [[buffer(1)]]) {
  constant Ear& e = U.ears[i / 2]; int quad = v / 6, k = v % 6, a = quad % 8, r = quad / 8; a += (k == 1 || k == 2 || k == 4); r += (k == 2 || k == 4 || k == 5); float q = float(a) / 4 - 1, t = float(r) / 8 * 1.12 - 0.12; float f = (i & 1) ? 0.8 : -0.8;
  EO o; o.p = earAt(e, q, t, f, U.hc.w); o.n = nz(e.w.xyz * f + e.u.xyz * (-q * 0.7 * f), e.w.xyz); o.q = float2(q, t); o.f = f; o.pos = toClip(o.p, U); return o;
}
fragment float4 earF(EO i [[stage_in]], constant Uni& U [[buffer(1)]]) { if (i.f < 0) return float4(enc(U.skin.rgb), 1); float3 n = normalize(i.n); float g = saturate(1 - abs(i.q.x)); return float4(enc(U.inner.rgb * (0.25 + 0.9 * max(0.0, dot(n, KEY)) + 0.35 * max(0.0, dot(n, FILL))) * (0.3 + 0.8 * g)), 1); }

// the eyes
struct YO { float4 pos [[position]]; float2 q; int i [[flat]]; };
struct YF { float4 c [[color(0)]]; float z [[depth(any)]]; };
vertex YO eyeV(uint v [[vertex_id]], uint i [[instance_id]], constant Uni& U [[buffer(1)]]) { float2 q = float2((v & 1) ? 1 : -1, (v & 2) ? 1 : -1); constant Eye& e = U.eyes[i]; YO o; o.pos = toClip(e.c.xyz, U); o.pos.xy += q * e.c.w * U.view.z * 1.02; o.q = q * 1.02; o.i = i; return o; }
fragment YF eyeF(YO i [[stage_in]], constant Uni& U [[buffer(1)]]) {
  constant Eye& e = U.eyes[i.i]; float r2 = dot(i.q, i.q); if (r2 > 1) discard_fragment(); float z = sqrt(max(0.0, 1 - r2)); float3 n = float3(i.q.x, i.q.y * CE + z * SE, -i.q.y * SE + z * CE), p = e.c.xyz + n * e.c.w; // back from screen to space
  float open = U.eye.x * (1 - U.eye.y), a = lids(e, p, open, U.eye.y); YF o; float dep = p.z * CE + p.y * SE + 0.45; o.z = 0.5 - dep / 700; if (a > 0.10) discard_fragment();
  float aa = 0.9 / (U.view.w * e.c.w); float3 lid = U.skin.w > 0.5 ? float3(0.10, 0.075, 0.08) : float3(0.0035, 0.003, 0.003);
  float3 gz = U.gaze.xyz; gz = normalize(e.n.xyz + gz); float3 g = n - gz * dot(n, gz); float gu = dot(g, e.u.xyz), gv = dot(g, nz(e.v.xyz - gz * dot(e.v.xyz, gz), e.v.xyz)), rr = length(float2(gu, gv)), an = atan2(gv, gu);
  float pw = U.gaze.w, pup = length(float2(gu / pw, gv / 0.50)), fib = 0.86 + 0.10 * sin(an * 47 + sin(an * 13) * 2) + 0.06 * sin(an * 91 + rr * 9);
  float3 c = mix(U.iris2.rgb, U.iris.rgb, sm(rr, 0.28, 0.6)); c = mix(c, U.iris.rgb * 0.2, sm(rr, 0.70, 0.95)) * fib; c *= 0.55 + 0.75 * saturate(0.55 - gv * 0.7);
  c *= 1 - 0.6 * sm(-a, 0.26, 0.0); c *= 1 - 0.4 * sm(dot(n, e.v.xyz), 0.15, 0.75);
  if (U.eye.z > 0.5) { float sp = fract(an / 6.2831853 + rr * 2.3 - U.eye.w / 6.2831853); c = U.iris.rgb * sm(abs(sp - 0.5), 0.12, 0.22); } else c = mix(float3(0.002), c, sm(pup, 1 - 1.2 * aa - 0.05, 1 + 1.2 * aa + 0.05));
  c += sm(dot(n, normalize(KEY + VIEW * 1.35)), 0.968, 0.982) * (U.eye.z > 0.5 ? 0.0 : 0.95); if (open < 0.12) c = U.iris.rgb * (U.skin.w > 0.5 ? 0.25 : 0.8);
  o.c = float4(enc(mix(c, lid, sm(a, -aa, aa))), 1); return o;
}

// things to wear
struct GO { float4 pos [[position]]; float3 p, n; float2 q; int i [[flat]]; };
vertex GO gearV(uint v [[vertex_id]], uint i [[instance_id]], constant Piece* G [[buffer(0)]], constant Uni& U [[buffer(1)]]) {
  constant Piece& g = G[i]; const int A = 22, R = 14; int quad = v / 6, k = v % 6, a = quad % A, r = quad / A; a += (k == 1 || k == 2 || k == 4); r += (k == 2 || k == 4 || k == 5); float x = float(a) / A, y = float(r) / R, an = x * 6.2831853; int t = int(g.d.w); GO o; o.q = float2(x, y); o.i = i; float3 p, n;
  if (t == 0) { float s = saturate((y * R - 1) / (R - 2)), cap = y == 0 || y == 1 ? 0.0 : 1.0; float3 m = g.c.xyz, A0 = g.a.xyz, B = g.b.xyz, d = nz(mix(m - A0, B - m, s), float3(0, 1, 0)); p = mix(mix(A0, m, s), mix(m, B, s), s); float3 u = nz(g.d.xyz - d * dot(g.d.xyz, d), nz(cross(d, float3(0, 0, 1)), float3(1, 0, 0))), w = cross(d, u); float rr = mix(g.a.w, g.b.w, s); n = u * cos(an) + w * sin(an); p += n * rr * cap; n = cap > 0.5 ? nz(n * length(B - A0) + d * (g.a.w - g.b.w), n) : (y > 0.5 ? d : -d); }
  else if (t == 1) { float la = (y - 0.5) * 3.14159265; float3 d = float3(cos(an) * cos(la), sin(an) * cos(la), sin(la)); p = g.a.xyz + g.b.xyz * d.x + g.c.xyz * d.y + g.d.xyz * d.z; n = nz(g.b.xyz * (d.x / dot(g.b.xyz, g.b.xyz)) + g.c.xyz * (d.y / dot(g.c.xyz, g.c.xyz)) + g.d.xyz * (d.z / dot(g.d.xyz, g.d.xyz)), VIEW); }
  else if (t == 2) { float b = mix(g.b.w, g.c.w, x), e = y * 6.2831853; float3 c = g.b.xyz * cos(b) + g.c.xyz * sin(b), ax = nz(cross(g.b.xyz, g.c.xyz), float3(0, 1, 0)), d = nz(c, ax); n = d * cos(e) + ax * sin(e); p = g.a.xyz + c + n * g.a.w; }
  else if (t == 4) { float3 e = mix(g.b.xyz, g.c.xyz, x) - g.a.xyz; float w = y * (1 - 0.26 * sin(x * 3.14159265)); p = g.a.xyz + e * w + g.d.xyz * (1.6 * sin(x * 3.14159265) * w); n = nz(g.d.xyz + (g.c.xyz - g.b.xyz) * (0.03 * cos(x * 3.14159265)), VIEW); } // the skin of a wing between two fingers
  else { float s = (x * 2 - 1) * g.a.w, w = y; float3 c = mix(g.a.xyz, g.b.xyz, w), out = g.c.xyz * cos(s) + g.d.xyz * sin(s); float wave = 1 + 0.10 * w * sin(x * 19 + U.misc.y * 2.2) + 0.12 * w; p = c + out * wave; p.y = max(p.y - 3 * w * w * abs(s), U.misc.x + 0.6); n = nz(out + g.d.xyz * (0.35 * w * cos(x * 19 + U.misc.y * 2.2)), VIEW); }
  o.p = p; o.n = n; o.pos = toClip(p, U); return o;
}
fragment float4 gearF(GO i [[stage_in]], constant Piece* G [[buffer(0)]], constant Uni& U [[buffer(1)]]) {
  constant Piece& g = G[i.i]; int m = int(g.color.w), t = int(g.d.w); float3 n = normalize(i.n), c = g.color.rgb; if (dot(n, VIEW) < 0) { n = -n; if (t == 3) c *= 0.55; }
  if (m == 9) return float4(0); // unseen: only hides what is behind the ears of a flat cat
  if (m == 2) { float al = t == 2 ? g.color2.w : 1.0; return float4(enc(mix(c, float3(1), al > 0.9 ? 0.35 : 0.0)) * al, al > 0.9 ? 1.0 : al * 0.55); }
  if (t == 3 && (i.q.y > 0.93 || abs(i.q.x - 0.5) > 0.47)) c = g.color2.rgb;
  if (m == 5) c = fract((t == 2 ? i.q.x * 14 : i.q.y * 5) + (t == 0 ? i.q.x : 0.0)) < 0.5 ? c : g.color2.rgb; if (m == 6) { float2 q = i.q * float2(8, 6); q.x += 0.5 * fmod(floor(q.y), 2.0); if (length((fract(q) - 0.5) * float2(1, 1)) < 0.20) c = g.color2.rgb; }
  float k = max(0.0, dot(n, KEY)), f = max(0.0, dot(n, FILL)), sp = max(0.0, dot(n, normalize(KEY + VIEW)));
  if (U.line.w > 0.5) { float3 s = c * (dot(n, KEY) > 0.15 ? 1.0 : 0.72); if ((m == 1 || m == 8) && sp > 0.965) s = mix(s, float3(1), 0.75); return float4(enc(s), 1); }
  float3 r = c * (0.30 + 0.80 * k + 0.22 * f); if (m == 3) { float h = fract(sin(dot(floor(i.p * 2.6), float3(12.9, 78.2, 37.7))) * 43758.5); r *= 0.86 + 0.22 * h; } else if (m == 0 || m == 5 || m == 6) r *= 0.95 + 0.05 * sin(i.p.y * 9 + i.p.x * 3);
  if (m == 1) r += (0.35 * c + 0.25) * pow(sp, 30) + c * 0.35 * pow(1 - saturate(dot(n, VIEW)), 2); if (m == 8) r += 0.75 * pow(sp, 60) + float3(0.05, 0.07, 0.12) * saturate(n.y); return float4(enc(r), 1);
}

// put together: shadow on the floor, a faint edge of light so the cat shows on any background, the cat
struct FO { float4 pos [[position]]; float2 uv; };
vertex FO fullV(uint v [[vertex_id]]) { float2 q = float2((v & 1) ? 3 : -1, (v & 2) ? 3 : -1); FO o; o.pos = float4(q, 0, 1); o.uv = float2(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5); return o; }
fragment float4 joinF(FO i [[stage_in]], texture2d<float> T [[texture(0)]], texture2d<float> F [[texture(1)]], constant Prim* P [[buffer(0)]], constant Uni& U [[buffer(1)]]) {
  constexpr sampler S(filter::linear, address::clamp_to_zero); float4 c = T.sample(S, i.uv); if (c.a > 0.995) return c; float2 px = 1.0 / float2(T.get_width(), T.get_height()); float R = U.line.y * U.view.w, a = 0; int st = int(U.line.x);
  if (U.line.w > 0.5) { float4 b = F.sample(S, i.uv); c = c + b * (1 - c.a); }
  if (st == 1) { R = max(R, 1.0); for (int j = 1; j < 4; j++) for (int k = 0; k < 20; k++) { float t = (k + 0.33 * j) * 0.31415927; float2 u = i.uv + float2(cos(t), sin(t)) * px * R * j / 3; a = max(a, max(T.sample(S, u).a, U.line.w > 0.5 ? F.sample(S, u).a : 0.0)); } a = sm(a, 0.30, 0.75); }
  if (st == 2) { R = max(R, 1.6); for (int j = 1; j < 4; j++) for (int k = 0; k < 12; k++) { float t = (k + 0.33 * j) * 0.52359878; float2 u = i.uv + float2(cos(t), sin(t)) * px * R * j / 3; a += max(T.sample(S, u).a, U.line.w > 0.5 ? sm(F.sample(S, u).a, 0.3, 0.8) : 0.0) * (4 - j) / 72; } a = saturate(a * 1.7); }
  float2 w = float2((i.uv.x * 2 - 1) / U.view.z - U.view.x, ((i.uv.y * 2 - 1) / U.view.z - U.view.y + U.misc.x * CE) / SE); float sh = 1; int n = int(U.misc.z);
  if (c.a + a < 0.99) for (int k = 0; k < n; k++) { if (P[k].v.w > 6.5) continue; float2 A = P[k].a.xz, B = P[k].b.xz, ab = B - A; float t = saturate(dot(w - A, ab) / max(dot(ab, ab), 1e-4)), h = max(0.0, mix(P[k].a.y, P[k].b.y, t) - U.misc.x), r = P[k].r.w > 0.5 ? P[k].r.x : mix(P[k].a.w, P[k].b.w, t); float d = length(w - A - ab * t - float2(0.34, 0.13) * h) - r * 0.85, s = 2.5 + h * 0.45; sh *= 1 - 0.55 * sm(-d, -s, s) * exp(-max(0.0, h - r) / 22); }
  // the edge of light keeps out of the gaps inside the cat
  if (U.line.w > 0.5) sh = 1; float4 u = float4(0, 0, 0, (1 - sh) * 0.30 * U.eyes[0].v.w); float ha = a * U.line.z * (st == 2 && U.line.w < 0.5 ? 1 - 0.6 * sm(a, 0.80, 1.0) : 1.0); u = float4(U.halo.rgb * ha, ha) + u * (1 - ha); return c + u * (1 - c.a);
}
"""
