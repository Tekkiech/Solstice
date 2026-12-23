#line 2 "Kernels.metal"
// One compute kernel per family. Each writes a tile of packed 10-bit pixels into a buffer. A pixel
// depends only on its position in the whole picture, so tiles meet without a seam.

template <typename Family>
static uint drawPixel(uint2 px, constant HGScene &s) {
    float pixel = 1 / s.imageSize.y;
    float3 sum = 0;
    for (uint i = 0; i < s.samples; i++) {
        // Sample positions spread evenly for any count.
        float2 offset = s.samples == 1 ? float2(0.5) : fract(0.5 + float(i) * float2(0.7548776662, 0.5698402910));
        float2 p = (float2(px) + offset) * pixel;
        sum += rollOff(Family::shade(float2(p.x, 1 - p.y), pixel, s));
    }
    float3 c = encode(sum / float(s.samples));

    // Film grain, the same size on screen at any resolution, stronger in the mid tones.
    if (s.grain > 0) {
        float2 g = float2(px) * (2160.0 / s.imageSize.y);
        float n = 0.65 * noise(g * 0.83, 9001) + 0.35 * noise(g * 0.41 + 50, 9002);
        float mid = 1 - abs(2 * dot(c, float3(0.25, 0.65, 0.10)) - 1);
        c += n * s.grain * 0.050 * (0.35 + 0.65 * mid);
    }
    // One step of noise before rounding, so slow gradients do not band.
    int2 at = int2(px);
    float3 a = float3(hash01(at, 1), hash01(at, 2), hash01(at, 3));
    float3 b = float3(hash01(at, 4), hash01(at, 5), hash01(at, 6));
    uint3 v = uint3(clamp(c * 1023 + (a - b) + 0.5, 0.0, 1023.0));
    return 3u << 30 | v.r << 20 | v.g << 10 | v.b;
}

#define HG_KERNEL(name, Family) \
kernel void name(constant HGScene &scene [[buffer(0)]], constant HGTile &tile [[buffer(1)]], \
                 device uint *out [[buffer(2)]], uint2 at [[thread_position_in_grid]]) { \
    out[at.y * tile.stride + at.x] = drawPixel<Family>(tile.origin + at, scene); \
}

HG_KERNEL(hg_horizon, Horizon)
HG_KERNEL(hg_ridges, Ridges)
HG_KERNEL(hg_depth, Depth)
HG_KERNEL(hg_crests, Crests)
