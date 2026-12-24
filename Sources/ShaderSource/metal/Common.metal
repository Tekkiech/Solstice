#line 2 "Common.metal"
#include <metal_stdlib>
using namespace metal;

// Shared by every family: noise, colour, the sky and the sun.
// Positions are in picture heights: x from the left edge, y from the bottom.

constant float PI = 3.14159265358979;

// MARK: Random numbers and noise

static uint hash(int2 cell, uint seed) {
    uint h = (uint(cell.x) * 0x9E3779B1u) ^ (uint(cell.y) * 0x85EBCA77u + seed * 0xC2B2AE3Du);
    h ^= h >> 15; h *= 0x2C1B3C6Du;
    h ^= h >> 12; h *= 0x297A2D39u;
    return h ^ (h >> 15);
}

/// From 0 up to 1.
static float hash01(int2 cell, uint seed) { return float(hash(cell, seed) >> 8) * (1.0 / 16777216.0); }

/// The n-th random choice a seed makes, from lo to hi.
static float pick(uint seed, int n, float lo, float hi) { return mix(lo, hi, hash01(int2(n, 7919), seed)); }

static float corner(int2 cell, int2 step, float2 f, uint seed) {
    float a = hash01(cell + step, seed) * 2 * PI;
    return dot(float2(cos(a), sin(a)), f - float2(step));
}

/// Gradient noise, about -1 to 1.
static float noise(float2 p, uint seed) {
    float2 whole = floor(p), f = p - whole;
    int2 c = int2(whole);
    float2 u = f * f * f * (f * (f * 6 - 15) + 10);
    float bottom = mix(corner(c, int2(0, 0), f, seed), corner(c, int2(1, 0), f, seed), u.x);
    float top = mix(corner(c, int2(0, 1), f, seed), corner(c, int2(1, 1), f, seed), u.x);
    return mix(bottom, top, u.y) * 1.5;
}

/// Octaves of noise, about -1 to 1.
static float fbm(float2 p, int octaves, uint seed) {
    const float2x2 turn = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));
    float sum = 0, amplitude = 0.55;
    for (int i = 0; i < octaves; i++) {
        sum += amplitude * noise(p, seed + uint(i));
        p = turn * p * 2.03 + 11.7;
        amplitude *= 0.5;
    }
    return sum;
}

// MARK: Colour

/// Oklab to linear Display P3.
static float3 linear(float3 lab) {
    float3 lms = float3(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
                        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
                        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    lms = lms * lms * lms;
    return float3(dot(float3(3.12776896, -2.25713577, 0.12936681), lms),
                  dot(float3(-1.09100902, 2.41333171, -0.32232270), lms),
                  dot(float3(-0.02601081, -0.50804132, 1.53405213), lms));
}

/// Leaves colours up to 0.72 alone and rolls brighter light off towards white.
static float3 rollOff(float3 c) {
    const float knee = 0.72;
    c = max(c, 0);
    if (all(c <= knee)) return c;
    return select(c, knee + (1 - knee) * tanh((c - knee) / (1 - knee)), c > knee);
}

/// Linear to the display's transfer curve (Display P3 uses the sRGB one).
static float3 encode(float3 c) {
    return select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308);
}

/// Far, middle and near body colours as one ramp. t from 0 (far) to 1 (near).
static float3 body(float t, constant HGScene &s) {
    t = saturate(t);
    return t < 0.5 ? mix(s.farBody.xyz, s.midBody.xyz, smoothstep(0.0, 0.5, t))
                   : mix(s.midBody.xyz, s.nearBody.xyz, smoothstep(0.5, 1.0, t));
}

static float aspect(constant HGScene &s) { return s.imageSize.x / s.imageSize.y; }

// MARK: Movement

/// A slow swing that starts at 0 and does not repeat, because its two parts never come round together.
/// `i` sets neighbours apart, so they follow one another.
static float sway(float i, constant HGScene &s) {
    return 0.62 * (sin(s.sway.x + i) - sin(i)) + 0.38 * (sin(s.sway.y + 1.7 * i) - sin(1.7 * i));
}

/// Values worked out once per picture. Only Glass Crests uses them.
typedef device const float2 *Table;

// MARK: Sky

/// The backdrop without the sun, Oklab.
static float3 backdrop(float y, constant HGScene &s) {
    float e = saturate((y - s.horizon) / (1 - s.horizon));
    float3 c = mix(s.lower.xyz, s.upper.xyz, smoothstep(-0.12, 0.55, e));
    return mix(c, s.zenith.xyz, smoothstep(0.30, 1.15, e));
}

/// Light around the sun, linear. Wider than tall close to the horizon, as low light is.
static float3 sunlight(float2 p, constant HGScene &s) {
    float2 d = p - s.sun;
    float low = 1 - saturate((p.y - s.horizon) * 2.2);
    d.x *= mix(1.0, 0.58, low);
    float r = length(d);
    float halo = 0.42 * exp(-r * 2.4) + 0.75 * exp(-r * 8.5) + 0.8 * exp(-r * 30.0);
    return linear(s.glow.xyz) * s.glowStrength * halo;
}

/// Stars, brighter ones rarer. `pixel` is the size of one pixel, so small previews do not lose them.
static float stars(float2 p, float pixel, constant HGScene &s) {
    float total = 0;
    for (int layer = 0; layer < 2; layer++) {
        float cells = layer == 0 ? 26.0 : 58.0;
        float2 q = p * cells;
        int2 c = int2(floor(q));
        uint seed = s.seed + 7100u + uint(layer) * 13u;
        if (hash01(c, seed) > 0.42) continue;
        float2 centre = 0.15 + 0.7 * float2(hash01(c, seed + 1), hash01(c, seed + 2));
        float d = length(q - float2(c) - centre) / cells;
        float rarity = pow(hash01(c, seed + 3), 5.0);
        float size = mix(0.00042, 0.00105, rarity);
        float drawn = max(size, 0.7 * pixel);
        total += mix(0.16, 1.0, rarity) * (size * size) / (drawn * drawn) * exp(-(d * d) / (drawn * drawn));
    }
    return total;
}
