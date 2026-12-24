#line 2 "Horizon.metal"
// Horizon Light: a low sun over water, with headlands reaching in from the sides.

/// Thin cloud streaks above the horizon: how much of them covers this point.
static float cloudCover(float2 p, constant HGScene &s) {
    float e = (p.y - s.horizon) / (1 - s.horizon);
    float band = smoothstep(0.03, 0.16, e) * (1 - smoothstep(0.30, 0.85, e));
    if (band <= 0) return 0;
    float2 q = float2(p.x * 0.95 + s.drift * 0.010, (p.y - s.horizon) * 6.5);
    q += 0.45 * float2(noise(q * 0.6, s.seed + 31), noise(q * 0.6 + 9.2, s.seed + 32));
    float n = fbm(q, 5, s.seed + 30) * 0.5 + 0.5;
    float edge = mix(0.10, 0.34, s.softness);
    return smoothstep(0.56 - edge * 0.5, 0.56 + edge, n) * band;
}

/// The sky with everything in it but the sun's disc.
static float3 openSky(float2 p, float pixel, constant HGScene &s) {
    float3 sun = sunlight(p, s);
    float3 light = linear(backdrop(p.y, s)) + sun;
    if (s.night > 0) {
        float clear = smoothstep(0.04, 0.5, (p.y - s.horizon) / (1 - s.horizon));
        light += s.night * clear * stars(p, pixel, s) * linear(s.accent.xyz) * 2.2;
    }
    float near = exp(-length((p - s.sun) * float2(0.8, 1.6)) * 1.7);
    float3 lit = linear(mix(s.upper.xyz, s.glow.xyz, 0.18 + 0.62 * near)) + sun * 0.35;
    return mix(light, lit, cloudCover(p, s) * 0.62);
}

struct Land { float base; float top; float t; };

/// Headland i of n, 0 the farthest. Each rises from one side of the picture and runs out to sea.
/// False if height y is above anything it can reach at x, which saves working out its outline.
static bool headland(float x, float y, uint i, constant HGScene &s, thread Land &land) {
    float n = float(s.layers), a = aspect(s);
    float t = s.layers > 1 ? float(i) / (n - 1) : 0.6;
    uint seed = s.seed * 31u + i * 101u;
    land.t = t;
    land.base = s.horizon - 0.115 * t * t;
    // Most land gathers on one side, chosen by the seed, so the light keeps an open stretch of sea.
    bool right = (hash01(int2(3, 5), s.seed) < 0.5) != (hash01(int2(int(i), 9), s.seed) < 0.30);
    float fromEdge = right ? a - x : x;
    float reach = a * mix(0.98, 0.46, t) * pick(seed, 1, 0.72, 1.05);
    float slope = 1 - smoothstep(0.0, 1.0, saturate(fromEdge / reach));
    float height = s.relief * mix(0.20, 0.52, t) * pick(seed, 2, 0.75, 1.15) * slope;
    if (y > land.base + height * 1.5) return false;
    float rough = min(fbm(float2(x * mix(2.6, 1.5, t) + float(i) * 17.3, float(i) * 3.7), 7, seed), 1.2);
    land.top = land.base + height * (0.82 + 0.55 * rough) - 0.012;
    return y < land.top;
}

/// Colour of a headland at height y above its own waterline.
static float3 landColour(float2 p, Land land, constant HGScene &s) {
    float3 c = body(land.t, s);
    float height = p.y - land.base;
    // Air between us and the land, and mist lying on the water.
    float haze = (1 - land.t) * mix(0.25, 0.75, s.softness);
    float mist = exp(-max(height, 0.0) / mix(0.015, 0.075, s.softness)) * mix(0.18, 0.55, s.softness) * (1 - 0.55 * land.t);
    c = mix(c, s.lower.xyz, saturate(haze * 0.72 + mist));
    // That air glows near the sun. The farther the land, the more of it there is.
    return linear(c) + linear(s.glow.xyz) * s.glowStrength * 0.10 * exp(-length(p - s.sun) * 2.2) * (1 - land.t);
}

struct Horizon {
    static constant bool knowsSharp = false;
    static float3 shade(float2 p, float pixel, constant HGScene &s, Table, thread bool &) {
        // Nearest first. Land stands on its own waterline, which is lower the nearer it is.
        for (int i = int(s.layers) - 1; i >= 0; i--) {
            Land land;
            if (headland(p.x, p.y, uint(i), s, land) && p.y >= land.base) return landColour(p, land, s);
        }
        if (p.y >= s.horizon) {
            float disc = smoothstep(1.12, 0.92, length(p - s.sun) / 0.030);
            return openSky(p, pixel, s) + linear(s.glow.xyz) * disc * s.glowStrength * 2.4;
        }

        // Water.
        float below = s.horizon - p.y;
        float distance = 1 / (below + 0.028);
        // Ripples get finer with distance until a pixel cannot show them.
        float fine = 1 / (1 + pow(distance * distance * pixel * 5.0, 2.0));
        float2 q = float2(p.x * distance * 0.34, distance * 1.15 + s.drift * 0.10);
        float swell = fbm(q * float2(1.0, 2.2), 4, s.seed + 400) * fine;
        float chop = fbm(q * float2(3.6, 9.0) + 40, 3, s.seed + 410) * fine;

        float2 mirrored = float2(p.x + 0.030 * swell, s.horizon + below * (1.05 + 0.25 * swell) + 0.012 * chop);
        mirrored.y = max(mirrored.y, s.horizon + 0.0005);
        float3 light = openSky(mirrored, 0.004, s);
        float sunlit = 1;
        for (int i = int(s.layers) - 1; i >= 0; i--) {
            float t = s.layers > 1 ? float(i) / (float(s.layers) - 1) : 0.6;
            float base = s.horizon - 0.115 * t * t;
            if (p.y >= base) continue;
            Land land;
            float2 r = float2(mirrored.x, base + (base - p.y) * 1.05 + 0.014 * chop + 0.02 * swell * below);
            if (headland(r.x, r.y, uint(i), s, land)) {
                float fade = exp(-(base - p.y) * 5.5);
                light = mix(light, landColour(r, land, s), 0.80 * fade + 0.10);
                sunlit = 1 - 0.9 * fade;  // the land stands between this water and the sun
                break;
            }
        }
        // Looking down into the water near the viewer, its own colour takes over.
        float3 deep = linear(mix(s.nearBody.xyz, s.midBody.xyz, 0.35));
        light = mix(deep, light, mix(0.42, 0.94, exp(-below * 3.2)));

        // The sun's path across the water, brightest where a mirror would show the sun.
        float path = (p.x - s.sun.x) / (0.030 + 0.42 * below);
        float sparkle = pow(saturate(0.5 + 0.62 * chop + 0.38 * swell), 3.0);
        float mirror = (below - max(s.sun.y - s.horizon, 0.0)) / 0.16;
        float reach = exp(-path * path) * (exp(-below * 1.9) + 0.55 * exp(-mirror * mirror));
        float up = saturate(1 + (s.sun.y - s.horizon) * 7);  // nothing once the sun is well down
        return light + linear(s.glow.xyz) * s.glowStrength * up * sunlit * reach * (0.16 + 1.5 * sparkle);
    }
};
