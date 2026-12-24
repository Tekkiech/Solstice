#line 2 "Horizon.metal"
// Horizon Light: a low sun over water, with headlands reaching in from the sides.

/// Thin cloud streaks above the horizon: how much of them covers this point.
static float cloudCover(float2 p, constant SolScene &s) {
    float e = (p.y - s.horizon) / (1 - s.horizon);
    float band = smoothstep(0.03, 0.16, e) * (1 - smoothstep(0.30, 0.85, e));
    if (band <= 0) return 0;
    float2 q = float2(p.x * 0.95 + s.drift * 0.010, (p.y - s.horizon) * 6.5);
    q += 0.45 * float2(noise(q * 0.6, s.seed + 31), noise(q * 0.6 + 9.2, s.seed + 32));
    float n = fbm(q, 5, s.seed + 30) * 0.5 + 0.5;
    float edge = mix(0.10, 0.34, s.softness);
    return smoothstep(0.56 - edge * 0.5, 0.56 + edge, n) * band;
}

/// The sky with everything in it but the sun's disc. `sharp` is set where there is a star.
static float3 openSky(float2 p, float pixel, constant SolScene &s, thread bool &sharp) {
    float3 sun = sunlight(p, s);
    float3 light = linear(backdrop(p.y, s)) + sun;
    if (s.night > 0) {
        float clear = smoothstep(0.04, 0.5, (p.y - s.horizon) / (1 - s.horizon));
        float star = s.night * clear * stars(p, pixel, s);
        light += star * linear(s.accent.xyz) * 2.2;
        sharp = sharp || star > 0.004;
    }
    float near = exp(-length((p - s.sun) * float2(0.8, 1.6)) * 1.7);
    float3 lit = linear(mix(s.upper.xyz, s.glow.xyz, 0.18 + 0.62 * near)) + sun * 0.35;
    return mix(light, lit, cloudCover(p, s) * 0.62);
}

/// A headland at one x: its waterline, its height, how steep its outline is there, and how near it is (0 far, 1 near).
struct Land { float base; float top; float rise; float t; };

static float landNearness(uint i, constant SolScene &s) { return s.layers > 1 ? float(i) / (float(s.layers) - 1) : 0.6; }
static float waterline(float t, constant SolScene &s) { return s.horizon - 0.115 * t * t; }

/// Headland i, 0 the farthest. Each rises from one side of the picture and runs out to sea.
static float landTop(float x, uint i, constant SolScene &s) {
    float a = aspect(s), t = landNearness(i, s);
    uint seed = s.seed * 31u + i * 101u;
    // Most land gathers on one side, chosen by the seed, so the light keeps an open stretch of sea.
    bool right = (hash01(int2(3, 5), s.seed) < 0.5) != (hash01(int2(int(i), 9), s.seed) < 0.30);
    float fromEdge = right ? a - x : x;
    float reach = a * mix(0.98, 0.46, t) * pick(seed, 1, 0.72, 1.05);
    float slope = 1 - smoothstep(0.0, 1.0, saturate(fromEdge / reach));
    float height = s.relief * mix(0.20, 0.52, t) * pick(seed, 2, 0.75, 1.15) * slope;
    float rough = min(fbm(float2(x * mix(2.6, 1.5, t) + float(i) * 17.3, float(i) * 3.7), 7, seed), 1.2);
    return waterline(t, s) + height * (0.82 + 0.55 * rough) - 0.012;
}

kernel void sol_horizon_tables(constant SolScene &s [[buffer(0)]], device float2 *table [[buffer(3)]], uint at [[thread_position_in_grid]]) {
    if (at < OUTLINES) return;
    Point o = outlinePoint(at, SOL_LAND, s);
    if (o.layer < s.layers) table[at] = float2(landTop(o.x, o.layer, s), 0);
}

static Land landAt(float x, int i, constant SolScene &s, Table table) {
    Land land;
    land.t = landNearness(uint(i), s);
    land.base = waterline(land.t, s);
    land.top = outline(x, i, SOL_LAND, s, table, land.rise).x;
    return land;
}

/// Whether height y is within a pixel or two of the land's outline.
static bool nearOutline(float y, Land land, float pixel) { return abs(y - land.top) < pixel * (1.5 + min(abs(land.rise), 6.0)); }

/// Colour of a headland at height y above its own waterline.
static float3 landColour(float2 p, Land land, constant SolScene &s) {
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
    static constant bool knowsSharp = true;
    static float3 shade(float2 p, float pixel, constant SolScene &s, Table table, thread bool &sharp) {
        sharp = abs(p.y - s.horizon) < 1.5 * pixel;
        // Nearest first. Land stands on its own waterline, which is lower the nearer it is.
        for (int i = int(s.layers) - 1; i >= 0; i--) {
            Land land = landAt(p.x, i, s, table);
            sharp = sharp || nearOutline(p.y, land, pixel) || (abs(p.y - land.base) < 1.5 * pixel && land.top > land.base);
            if (p.y < land.top && p.y >= land.base) return landColour(p, land, s);
        }
        if (p.y >= s.horizon) {
            float across = length(p - s.sun) / 0.030;
            float disc = smoothstep(1.12, 0.92, across);
            sharp = sharp || abs(across - 1.02) < 0.15;
            return openSky(p, pixel, s, sharp) + linear(s.glow.xyz) * disc * s.glowStrength * 2.4;
        }

        // Water.
        float below = s.horizon - p.y;
        float distance = 1 / (below + 0.028);
        // Up to here a ripple is only a few pixels high.
        sharp = sharp || distance * distance * pixel > 0.008;
        // Ripples get finer with distance until a pixel cannot show them.
        float fine = 1 / (1 + pow(distance * distance * pixel * 5.0, 2.0));
        float2 q = float2(p.x * distance * 0.34, distance * 1.15 + s.drift * 0.10);
        float swell = fbm(q * float2(1.0, 2.2), 4, s.seed + 400) * fine;
        float chop = fbm(q * float2(3.6, 9.0) + 40, 3, s.seed + 410) * fine;

        float2 mirrored = float2(p.x + 0.030 * swell, s.horizon + below * (1.05 + 0.25 * swell) + 0.012 * chop);
        mirrored.y = max(mirrored.y, s.horizon + 0.0005);
        bool star = false;  // blurred by the water
        float3 light = openSky(mirrored, 0.004, s, star);
        float sunlit = 1;
        for (int i = int(s.layers) - 1; i >= 0; i--) {
            float base = waterline(landNearness(uint(i), s), s);
            if (p.y >= base) continue;
            float2 r = float2(mirrored.x, base + (base - p.y) * 1.05 + 0.014 * chop + 0.02 * swell * below);
            Land land = landAt(r.x, i, s, table);
            sharp = sharp || nearOutline(r.y, land, 2 * pixel);
            if (r.y < land.top) {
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
