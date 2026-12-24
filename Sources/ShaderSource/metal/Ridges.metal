#line 2 "Ridges.metal"
// Ribbons & Ridges: thick sheets that overlap and flow in step, lit from the sun's side.

static float ridgeHeight(float x, float i, constant SolScene &s) {
    uint seed = s.seed * 13u + 5u;
    float n = float(s.layers);
    float t = (i + 0.5) / n;
    // Neighbours share most of their shape and drift apart slowly, so the sheets read as one body.
    float drift = i * pick(seed, 8, 0.30, 0.62) * 6.0 / n;
    float k = pick(seed, 1, 1.25, 2.0);
    float a = pick(seed, 2, 0, 2 * PI), b = pick(seed, 3, 0, 2 * PI), c = pick(seed, 4, 0, 2 * PI);
    float bend = 0.55 * sin(x * k * 0.62 + b - drift * 0.7 + 0.40 * sway(i * 0.5 + 1.6, s));
    float wave = 0.66 * sin(x * k + a + drift + bend + 0.42 * sway(i * 0.6, s))
               + 0.26 * sin(x * k * 1.93 + c + drift * 1.7)
               + 0.09 * sin(x * k * 3.40 + b + drift * 2.6);
    float tilt = (x - aspect(s) * 0.5) * pick(seed, 5, -0.22, 0.22) * (1 - t);
    // Uneven spacing: some sheets show a wide face, others only a sliver.
    float place = t + (i > 0 ? pick(seed, 20 + int(i), -0.30, 0.30) / n : 0.0);
    float base = mix(s.horizon + 0.34, -0.16, pow(max(place, 0.0), 0.92));
    return base + tilt + s.relief * mix(0.24, 0.36, t) * wave;
}

static Edge ridgeEdge(float x, float i, constant SolScene &s) {
    const float h = 0.004;
    float l = ridgeHeight(x - h, i, s), r = ridgeHeight(x + h, i, s);
    Edge e;
    e.y = ridgeHeight(x, i, s);
    e.slope = (r - l) / (2 * h);
    return e;
}

kernel void sol_ridges_tables(constant SolScene &s [[buffer(0)]], device float2 *table [[buffer(3)]], uint at [[thread_position_in_grid]]) {
    if (at < OUTLINES) return;
    Point o = outlinePoint(at, SOL_EDGE, s);
    if (o.layer >= s.layers) return;
    Edge e = ridgeEdge(o.x, float(o.layer), s);
    table[at] = float2(e.y, e.slope);
}

struct Ridges {
    static constant bool knowsSharp = true;
    static float3 shade(float2 p, float pixel, constant SolScene &s, Table table, thread bool &sharp) {
        int n = int(s.layers);
        for (int i = n - 1; i >= 0; i--) {
            Edge e = edgeAt(p.x, i, s, table);
            float along = 1 / sqrt(1 + e.slope * e.slope);
            float d = (e.y - p.y) * along;  // distance into the sheet from its edge
            sharp = sharp || abs(d) < 1.5 * pixel;
            if (d < 0) continue;

            float t = n > 1 ? float(i) / float(n - 1) : 0.5;
            float round = mix(0.045, 0.26, s.softness) * mix(0.75, 1.25, t);
            float u = saturate(d / round);
            float curl = 1 - u;
            float2 outward = float2(-e.slope, 1) * along;
            float3 normal = normalize(float3(outward * curl * 1.35, 0.35 + u));
            float3 toSun = normalize(float3((s.sun.x - p.x) * 1.1, 0.95, 0.62));
            float diffuse = saturate(dot(normal, toSun));

            float across = p.x / aspect(s) - 0.5;
            float3 c = body(t + 0.20 * across + 0.10 * (1 - u), s);
            c = mix(c, s.accent.xyz, 0.62 * pow(curl, 2.2) * diffuse);
            c.x += 0.17 * (diffuse - 0.62) - 0.13 * smoothstep(0.0, 0.75, d);
            float3 light = linear(c);
            float gloss = pow(saturate(dot(normal, normalize(toSun + float3(0, 0, 1)))), 48.0);
            light += linear(s.glow.xyz) * s.glowStrength * gloss * 0.16;

            // The sheet in front rests on this one and shades it.
            if (i + 1 < n) {
                Edge f = edgeAt(p.x - toSun.x * 0.035, i + 1, s, table);
                float gap = max((p.y - f.y) / sqrt(1 + f.slope * f.slope), 0.0);
                float shade = 0.62 * exp(-gap / mix(0.022, 0.120, s.softness)) + 0.30 * exp(-gap / 0.34);
                // Shadows keep colour: light that reaches them has bounced off the sheets around.
                float3 bounce = linear(mix(s.nearBody.xyz, s.midBody.xyz, 0.45));
                bounce /= max(max(bounce.x, bounce.y), max(bounce.z, 1e-3));
                light *= mix(float3(1), bounce * 0.50, shade);
            }
            return light;
        }
        float3 light = linear(backdrop(p.y, s)) + sunlight(p, s);
        if (s.night > 0) {
            float star = s.night * stars(p, pixel, s);
            light += star * linear(s.accent.xyz) * 1.6;
            sharp = sharp || star > 0.004;
        }
        Edge f = edgeAt(p.x, 0, s, table);
        float gap = max((p.y - f.y) / sqrt(1 + f.slope * f.slope), 0.0);
        return light * (1 - 0.22 * exp(-gap / 0.12));
    }
};
