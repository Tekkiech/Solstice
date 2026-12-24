#line 2 "Depth.metal"
// Depth Gradient: openings nested one behind the other, with the light at the far end.

/// Distance from the rim of opening k (0 the nearest), negative inside the opening.
static float rimDistance(float2 p, float k, constant SolScene &s, thread float2 &outward) {
    uint seed = s.seed * 17u + 3u;
    float n = float(s.layers);
    float z = k / n;
    float a = aspect(s);
    float2 front = float2(a * 0.5, 0.5);
    float2 back = float2(mix(a * 0.5, s.sun.x, 0.45), s.horizon);
    float2 centre = mix(front, back, smoothstep(0.0, 1.0, z));
    float radius = mix(0.80, 0.075, pow(z, 0.78));
    float2 v = (p - centre) / float2(1.52, 1.0);
    float r = length(v), angle = atan2(v.y, v.x);
    float twist = k * pick(seed, 6, 0.16, 0.34) * 6.0 / n + 0.32 * sway(k * 0.45, s);
    float shape = 0.52 * sin(2 * angle + pick(seed, 1, 0, 2 * PI) + twist)
                + 0.32 * sin(3 * angle + pick(seed, 2, 0, 2 * PI) - twist * 1.4)
                + 0.13 * sin(5 * angle + pick(seed, 3, 0, 2 * PI) + twist * 2.1);
    outward = r > 1e-5 ? v / r : float2(0, 1);
    return r - radius * (1 + 0.42 * s.relief * shape);
}

struct Depth {
    static constant bool knowsSharp = true;
    static float3 shade(float2 p, float pixel, constant SolScene &s, Table, thread bool &sharp) {
        int n = int(s.layers);
        float3 light = 0;
        float through = 1;   // how much of what lies behind still shows
        float shadow = 1;    // cast by the frames in front
        for (int k = 0; k < n && through > 0.002; k++) {
            float2 outward;
            float d = rimDistance(p, float(k), s, outward);
            float z = float(k) / float(n);
            // Nearer frames are further out of focus.
            float blur = pixel + mix(0.0, 0.060, s.softness * s.softness) * (1 - 0.72 * z);
            float cover = smoothstep(-blur, blur, d);
            sharp = sharp || (blur < 4 * pixel && abs(d) < blur + pixel);
            if (cover > 0) {
                float3 c = body(1 - z, s);
                float height = saturate(p.y);
                c = mix(c, mix(s.zenith.xyz, s.upper.xyz, z), 0.55 * (1 - 0.8 * z) * smoothstep(0.25, 1.05, height));
                float width = mix(0.09, 0.20, s.softness);
                float lit = exp(-max(d, 0.0) / width);
                float facing = 0.55 + 0.45 * dot(outward, normalize(float2(0.25, -1.0)));  // light spills downwards
                c = mix(c, mix(s.accent.xyz, s.lower.xyz, 0.45), lit * mix(0.20, 0.62, z) * facing);
                c.x -= 0.10 * smoothstep(0.0, 0.5, d) * (1 - z);
                light += through * cover * shadow * linear(c);
            }
            // Just inside a rim, the frame behind it is in shade.
            float inside = max(-d, 0.0);
            shadow *= 1 - (1 - cover) * mix(0.46, 0.30, z) * exp(-inside / mix(0.020, 0.085, s.softness));
            through *= 1 - cover;
        }
        if (through > 0.002) {
            float2 end = float2(mix(aspect(s) * 0.5, s.sun.x, 0.45), s.horizon);
            float r = length((p - end) / float2(1.5, 1.0));
            float3 c = mix(s.glow.xyz, s.lower.xyz, smoothstep(0.0, 0.16, r));
            light += through * shadow * linear(c) * (0.55 + 0.75 * s.glowStrength);
        }
        return light;
    }
};
