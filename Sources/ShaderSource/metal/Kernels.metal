#line 2 "Kernels.metal"
// Two compute kernels per family. One writes a tile of packed 10-bit pixels into a buffer, for stills. The
// other fills a display's next picture. A pixel depends only on its position in the whole picture, so tiles
// meet without a seam.

/// Film grain at a pixel, the same size on screen at any resolution.
static float grainAt(uint2 px, constant SolScene &s) {
    float2 g = float2(px) * (2160.0 / s.imageSize.y);
    return 0.65 * noise(g * 0.83, 9001) + 0.35 * noise(g * 0.41 + 50, 9002);
}

/// The display's colour at a pixel, with the noise that hides rounding to 10 bits. `sparing` takes one sample
/// where a family says that nothing sharp is near.
template <typename Family>
static float3 colour(uint2 px, float grain, bool sparing, constant SolScene &s, Table table) {
    float pixel = 1 / s.imageSize.y;
    float3 sum = 0;
    uint count = s.samples;
    for (uint i = 0; i < count; i++) {
        // Sample positions spread evenly for any count.
        float2 offset = s.samples == 1 ? float2(0.5) : fract(0.5 + float(i) * float2(0.7548776662, 0.5698402910));
        float2 p = (float2(px) + offset) * pixel;
        bool sharp = !Family::knowsSharp;
        sum += rollOff(Family::shade(float2(p.x, 1 - p.y), pixel, s, table, sharp));
        if (sparing && i == 0 && !sharp) count = 1;
    }
    float3 c = encode(sum / float(count));

    // Grain is stronger in the mid tones.
    if (s.grain > 0) {
        float mid = 1 - abs(2 * dot(c, float3(0.25, 0.65, 0.10)) - 1);
        c += grain * s.grain * 0.050 * (0.35 + 0.65 * mid);
    }
    // One step of noise before rounding, so slow gradients do not band.
    int2 at = int2(px);
    float3 a = float3(hash01(at, 1), hash01(at, 2), hash01(at, 3));
    float3 b = float3(hash01(at, 4), hash01(at, 5), hash01(at, 6));
    return c * 1023 + (a - b);
}

#define SOL_KERNEL(name, Family) \
kernel void name(constant SolScene &scene [[buffer(0)]], constant SolTile &tile [[buffer(1)]], \
                 device uint *out [[buffer(2)]], Table table [[buffer(3)]], uint2 at [[thread_position_in_grid]]) { \
    uint2 px = tile.origin + at; \
    float grain = scene.grain > 0 ? grainAt(px, scene) : 0; \
    uint3 v = uint3(clamp(colour<Family>(px, grain, false, scene, table) + 0.5, 0.0, 1023.0)); \
    out[at.y * tile.stride + at.x] = 3u << 30 | v.r << 20 | v.g << 10 | v.b; \
} \
kernel void name##_live(constant SolScene &scene [[buffer(0)]], constant SolTile &tile [[buffer(1)]], Table table [[buffer(3)]], \
                        texture2d<float, access::write> out [[texture(0)]], texture2d<float, access::read> grain [[texture(1)]], \
                        uint2 at [[thread_position_in_grid]]) { \
    out.write(float4(colour<Family>(tile.origin + at, grain.read(at).x, true, scene, table) / 1023, 1), at); \
}

/// The grain of a whole picture, for drawing it many times.
kernel void sol_grain(constant SolScene &scene [[buffer(0)]], constant SolTile &tile [[buffer(1)]],
                     texture2d<float, access::write> out [[texture(1)]], uint2 at [[thread_position_in_grid]]) {
    out.write(grainAt(tile.origin + at, scene), at);
}

SOL_KERNEL(sol_horizon, Horizon)
SOL_KERNEL(sol_ridges, Ridges)
SOL_KERNEL(sol_depth, Depth)
SOL_KERNEL(sol_crests, Crests)
