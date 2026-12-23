#line 2 "Crests.metal"
// Glass Crests: clear waves in front of a soft field of colour. Each one bends what lies behind it.

static float crestHeight(float x, float i, constant HGScene &s) {
    uint seed = s.seed * 23u + 11u;
    float n = float(s.layers);
    float t = (i + 0.5) / n;
    float drift = i * pick(seed, 8, 0.7, 1.15) * 4.0 / n;
    float k = pick(seed, 1, 1.35, 2.1);
    float a = pick(seed, 2, 0, 2 * PI), b = pick(seed, 3, 0, 2 * PI);
    float phase = x * k + a + drift + 0.42 * sin(x * k * 0.7 + b);
    // Round troughs, narrower crests, as in water.
    float wave = 0.78 * sin(phase) - 0.20 * cos(2 * phase) + 0.12 * sin(2.6 * phase + b);
    float base = mix(s.horizon + 0.26, 0.02, t);
    return base + s.relief * mix(0.22, 0.32, t) * wave;
}

static Edge crestEdge(float x, float i, constant HGScene &s) {
    const float h = 0.004;
    Edge e;
    e.y = crestHeight(x, i, s);
    e.slope = (crestHeight(x + h, i, s) - crestHeight(x - h, i, s)) / (2 * h);
    return e;
}

/// What the glass stands in front of: the sky with two broad drifts of colour.
static float3 field(float2 p, constant HGScene &s) {
    float3 c = backdrop(p.y, s);
    float2 q = p * 0.9 + 0.35 * float2(noise(p * 0.8, s.seed + 51), noise(p * 0.8 + 4.1, s.seed + 52));
    float below = smoothstep(0.12, -0.42, p.y - s.horizon);
    c = mix(c, s.midBody.xyz, below * 0.85);
    c = mix(c, s.farBody.xyz, 0.55 * smoothstep(0.05, 0.75, noise(q, s.seed + 53) + 0.25));
    c = mix(c, s.lower.xyz, 0.45 * smoothstep(0.15, 0.85, noise(q * 1.3 + 7.7, s.seed + 54) + 0.1));
    return linear(c) + sunlight(p, s);
}

struct Crests {
    /// One view through the glass. `bend` is how strongly it refracts; red, green and blue differ a little.
    static float3 look(float2 p, float bend, float pixel, constant HGScene &s) {
        int n = int(s.layers);
        float3 added = 0, through = 1;
        float3 toSun = normalize(float3((s.sun.x - p.x) * 0.9, 0.9, 0.7));
        float3 glass = linear(s.accent.xyz);
        for (int i = n - 1; i >= 0; i--) {
            float t = n > 1 ? float(i) / float(n - 1) : 0.5;
            Edge e = crestEdge(p.x, float(i), s);
            float along = 1 / sqrt(1 + e.slope * e.slope);
            float d = (e.y - p.y) * along;
            float round = mix(0.030, 0.150, s.softness) * mix(0.8, 1.35, t);
            if (d < 0) {
                // The glass in front throws a faint shadow on what is behind it.
                through *= 1 - 0.20 * exp(d / (round * 0.55));
                continue;
            }
            float u = saturate(d / round), curl = 1 - u;
            float2 outward = float2(-e.slope, 1) * along;
            float steep = curl * curl * (0.6 + 0.4 * curl);
            float3 normal = normalize(float3(outward * steep * 2.2, 1));
            float fresnel = 0.04 + 0.60 * pow(1 - normal.z, 1.6);

            // Light reflected by the rounded edge, and a thin line where it catches the sun.
            float facing = saturate(dot(normalize(outward), normalize(toSun.xy)));
            float gloss = pow(saturate(dot(normal, normalize(toSun + float3(0, 0, 1)))), 90.0);
            // The edge line is bright near the sun and fades along the crest.
            float close = 0.22 + 0.78 * exp(-pow((p.x - s.sun.x) / 0.62, 2.0));
            float line = exp(-pow((d - 0.0016) / max(0.0012, pixel), 2.0)) * close;
            float inner = exp(-pow((u - 0.42) / 0.20, 2.0));
            float3 sky = linear(mix(s.upper.xyz, s.accent.xyz, 0.55));
            added += through * (sky * fresnel * 0.55 + glass * (0.62 * line * (0.25 + 0.75 * facing)
                                + 0.30 * gloss * s.glowStrength + 0.075 * inner * facing));

            // The body of the glass tints and dims a little.
            float3 tint = linear(mix(body(t, s), s.accent.xyz, 0.42));
            float peak = max(max(tint.x, tint.y), max(tint.z, 1e-3));
            through *= (1 - fresnel) * mix(float3(1), tint / peak, mix(0.14, 0.42, u)) * mix(0.98, 0.86, u);
            // Bend the view: the rounded edge shows what lies further inside.
            p -= outward * steep * round * bend;
        }
        return added + through * field(p, s);
    }

    static float3 shade(float2 p, float pixel, constant HGScene &s) {
        float3 red = look(p, 1.05, pixel, s), green = look(p, 1.25, pixel, s), blue = look(p, 1.48, pixel, s);
        float3 light = float3(red.x, green.y, blue.z);
        if (s.night > 0) {
            // Stars only where no glass covers the sky.
            float top = -1;
            for (int i = 0; i < int(s.layers); i++) top = max(top, crestHeight(p.x, float(i), s));
            if (p.y > top) light += s.night * stars(p, pixel, s) * linear(s.accent.xyz) * 1.6;
        }
        return light;
    }
};
