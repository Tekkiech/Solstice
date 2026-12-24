#line 2 "Crests.metal"
// Glass Crests: clear waves in front of a soft field of colour. Each one bends what lies behind it.
//
// A sample passes every crest, and three times where the colours part. The outlines, the tints and the drifts
// of colour behind the glass are the same for all samples, so they are worked out once per picture and looked up.

static float crestHeight(float x, float i, constant HGScene &s) {
    uint seed = s.seed * 23u + 11u;
    float n = float(s.layers);
    float t = (i + 0.5) / n;
    float drift = i * pick(seed, 8, 0.7, 1.15) * 4.0 / n;
    float k = pick(seed, 1, 1.35, 2.1);
    float a = pick(seed, 2, 0, 2 * PI), b = pick(seed, 3, 0, 2 * PI);
    float phase = x * k + a + drift + 0.42 * sway(i * 0.8, s) + 0.42 * sin(x * k * 0.7 + b + 0.5 * sway(i * 0.5 + 1.6, s));
    // Round troughs, narrower crests, as in water.
    float wave = 0.78 * sin(phase) - 0.20 * cos(2 * phase) + 0.12 * sin(2.6 * phase + b);
    float base = mix(s.horizon + 0.26, 0.02, t);
    return base + s.relief * mix(0.22, 0.32, t) * wave * (1 + 0.05 * sway(i * 1.3 + 0.7, s));
}

static Edge crestEdge(float x, float i, constant HGScene &s) {
    const float h = 0.004;
    Edge e;
    e.y = crestHeight(x, i, s);
    e.slope = (crestHeight(x + h, i, s) - crestHeight(x - h, i, s)) / (2 * h);
    return e;
}

// MARK: Tables

// In this order: two entries per colour (a tint for each crest, the glass, its reflection of the sky), the
// outlines, the drifts.
constant uint GLASS = HG_LAYERS, SKY = HG_LAYERS + 1;
constant uint EDGES = 2 * (HG_LAYERS + 2), DRIFTS = EDGES + HG_LAYERS * HG_EDGE;

/// Width and height the outlines and drifts cover.
static float2 covered(constant HGScene &s) { return float2(aspect(s), 1) + 2 * HG_MARGIN; }

kernel void hg_crests_tables(constant HGScene &s [[buffer(0)]], device float2 *table [[buffer(3)]], uint at [[thread_position_in_grid]]) {
    if (at < EDGES) {
        uint i = at / 2;
        float3 c;
        if (i == GLASS) {
            c = linear(s.accent.xyz);
        } else if (i == SKY) {
            c = linear(mix(s.upper.xyz, s.accent.xyz, 0.55));
        } else {
            float t = s.layers > 1 ? float(i) / float(s.layers - 1) : 0.5;
            c = linear(mix(body(t, s), s.accent.xyz, 0.42));
            c /= max(max(c.x, c.y), max(c.z, 1e-3));
        }
        table[at] = at % 2 == 0 ? c.xy : float2(c.z, 0);
    } else if (at < DRIFTS) {
        uint i = (at - EDGES) / HG_EDGE, j = (at - EDGES) % HG_EDGE;
        if (i >= s.layers) return;
        Edge e = crestEdge(float(j) / (HG_EDGE - 1) * covered(s).x - HG_MARGIN, float(i), s);
        table[at] = float2(e.y, e.slope);
    } else {
        uint2 c = uint2((at - DRIFTS) % HG_FIELD_W, (at - DRIFTS) / HG_FIELD_W);
        float2 p = float2(c) / float2(HG_FIELD_W - 1, HG_FIELD_H - 1) * covered(s) - HG_MARGIN;
        float2 q = p * 0.9 + 0.35 * float2(noise(p * 0.8, s.seed + 51), noise(p * 0.8 + 4.1, s.seed + 52))
                 + 0.12 * float2(sway(0, s), sway(1.6, s));
        table[at] = float2(noise(q, s.seed + 53), noise(q * 1.3 + 7.7, s.seed + 54));
    }
}

static float3 colourAt(uint i, Table table) { return float3(table[2 * i], table[2 * i + 1].x); }

static Edge crestAt(float x, int i, constant HGScene &s, Table table) {
    float at = saturate((x + HG_MARGIN) / covered(s).x) * (HG_EDGE - 1);
    uint j = min(uint(at), uint(HG_EDGE - 2)), k = EDGES + uint(i) * HG_EDGE + j;
    float2 e = mix(table[k], table[k + 1], at - float(j));
    return Edge{e.x, e.y};
}

static float2 driftsAt(float2 p, constant HGScene &s, Table table) {
    float2 at = saturate((p + HG_MARGIN) / covered(s)) * float2(HG_FIELD_W - 1, HG_FIELD_H - 1);
    uint2 c = min(uint2(at), uint2(HG_FIELD_W - 2, HG_FIELD_H - 2));
    float2 f = at - float2(c);
    uint k = DRIFTS + c.y * HG_FIELD_W + c.x;
    return mix(mix(table[k], table[k + 1], f.x), mix(table[k + HG_FIELD_W], table[k + HG_FIELD_W + 1], f.x), f.y);
}

/// What the glass stands in front of: the sky with two broad drifts of colour.
static float3 field(float2 p, constant HGScene &s, Table table) {
    float3 c = backdrop(p.y, s);
    float2 drifts = driftsAt(p, s, table);
    float below = smoothstep(0.12, -0.42, p.y - s.horizon);
    c = mix(c, s.midBody.xyz, below * 0.85);
    c = mix(c, s.farBody.xyz, 0.55 * smoothstep(0.05, 0.75, drifts.x + 0.25));
    c = mix(c, s.lower.xyz, 0.45 * smoothstep(0.15, 0.85, drifts.y + 0.1));
    return linear(c) + sunlight(p, s);
}

// MARK: Glass

struct Crests {
    /// A view on its way through the glass, front to back: where it looks by now, the light it has picked up,
    /// and how much of what lies behind still comes through.
    struct View { float2 p; float3 added; float3 through; float bent; bool sharp; };

    /// What is the same for every crest a sample passes.
    struct Lamp { float3 toSun; float3 halfway; float3 glass; float3 sky; float3 flat; };

    /// Takes a view past crest i. Where it meets the rounded edge without a `bend`, nothing is done and the
    /// answer is false: there the colours part.
    static bool pass(thread View &v, int i, float bend, float pixel, thread const Lamp &lamp, constant HGScene &s, Table table) {
        float t = s.layers > 1 ? float(i) / float(s.layers - 1) : 0.5;
        Edge e = crestAt(v.p.x, i, s, table);
        float along = 1 / sqrt(1 + e.slope * e.slope);
        float d = (e.y - v.p.y) * along;
        float round = mix(0.030, 0.150, s.softness) * mix(0.8, 1.35, t);
        // An outline and the bright line inside it are the only sharp things here.
        v.sharp = v.sharp || (d > -1.5 * pixel && d < 0.0016 + 2.5 * max(0.0012, pixel));
        if (d < 0) {
            // The glass in front throws a faint shadow on what is behind it.
            float away = d / (round * 0.55);
            if (away > -9) v.through *= 1 - 0.20 * exp(away);
            return true;
        }
        float3 tint = colourAt(uint(i), table);
        if (d >= round) {
            v.added += v.through * lamp.flat;
            v.through *= 0.96 * 0.86 * mix(float3(1), tint, 0.42);
            return true;
        }
        if (bend == 0) return false;

        float u = d / round, curl = 1 - u;
        float2 outward = float2(-e.slope, 1) * along;
        float steep = curl * curl * (0.6 + 0.4 * curl);
        float3 normal = normalize(float3(outward * steep * 2.2, 1));
        float fresnel = 0.04 + 0.60 * pow(1 - normal.z, 1.6);

        // Light reflected by the rounded edge, and a thin line where it catches the sun.
        float facing = saturate(dot(outward, normalize(lamp.toSun.xy)));
        float gloss = pow(saturate(dot(normal, lamp.halfway)), 90.0);
        // The edge line is bright near the sun and fades along the crest.
        float close = 0.22 + 0.78 * exp(-pow((v.p.x - s.sun.x) / 0.62, 2.0));
        float line = exp(-pow((d - 0.0016) / max(0.0012, pixel), 2.0)) * close;
        // Seen through a rounded edge the line can be magnified into a blot, in one colour before the others. A still
        // hardly ever hits that, a movement passes through it again and again.
        line *= 1 - s.life * smoothstep(0.02, 0.30, v.bent);
        float inner = exp(-pow((u - 0.42) / 0.20, 2.0));
        v.added += v.through * (lamp.sky * fresnel * 0.55 + lamp.glass * (0.62 * line * (0.25 + 0.75 * facing)
                                + 0.30 * gloss * s.glowStrength + 0.075 * inner * facing));

        // The body of the glass tints and dims a little.
        v.through *= (1 - fresnel) * mix(float3(1), tint, mix(0.14, 0.42, u)) * mix(0.98, 0.86, u);
        // Bend the view: the rounded edge shows what lies further inside.
        v.p -= outward * steep * round * bend;
        v.bent += steep * bend;
        return true;
    }

    static constant bool knowsSharp = true;
    static float3 shade(float2 p, float pixel, constant HGScene &s, Table table, thread bool &sharp) {
        Lamp lamp;
        lamp.toSun = normalize(float3((s.sun.x - p.x) * 0.9, 0.9, 0.7));
        lamp.halfway = normalize(lamp.toSun + float3(0, 0, 1));
        lamp.glass = colourAt(GLASS, table);
        lamp.sky = colourAt(SKY, table);
        lamp.flat = lamp.sky * 0.04 * 0.55 + lamp.glass * 0.30 * pow(lamp.halfway.z, 90.0) * s.glowStrength;

        View view = {p, float3(0), float3(1), 0, false};
        int i = int(s.layers) - 1;
        while (i >= 0 && pass(view, i, 0, pixel, lamp, s, table)) i--;
        float3 light;
        if (i < 0) {
            light = view.added + view.through * field(view.p, s, table);
            sharp = view.sharp;
        } else {
            // Glass bends blue more than red, so from the first rounded edge on each goes its own way.
            const float3 bends = float3(1.05, 1.25, 1.48);
            for (int c = 0; c < 3; c++) {
                View own = view;
                for (int j = i; j >= 0; j--) pass(own, j, bends[c], pixel, lamp, s, table);
                light[c] = own.added[c] + own.through[c] * field(own.p, s, table)[c];
                sharp = sharp || own.sharp;
            }
        }
        if (s.night > 0) {
            // Stars only where no glass covers the sky.
            float top = -1;
            for (int j = 0; j < int(s.layers); j++) top = max(top, crestAt(p.x, j, s, table).y);
            if (p.y > top) {
                light += s.night * stars(p, pixel, s) * linear(s.accent.xyz) * 1.6;
                sharp = true;
            }
        }
        return light;
    }
};
