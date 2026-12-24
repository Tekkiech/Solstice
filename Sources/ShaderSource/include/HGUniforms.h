// The values Swift hands to the shaders. One definition for both sides: this file is imported by Swift
// as part of the ShaderSource module, and its text is compiled by Metal ahead of the .metal files.
#ifndef HG_UNIFORMS_H
#define HG_UNIFORMS_H

#ifdef __METAL_VERSION__
#include <metal_stdlib>
typedef metal::float4 hg_float4;
typedef metal::float2 hg_float2;
typedef metal::uint2 hg_uint2;
typedef float hg_float;
typedef metal::uint32_t hg_uint;
#else
#include <simd/simd.h>
#include <stdint.h>
typedef simd_float4 hg_float4;
typedef simd_float2 hg_float2;
typedef simd_uint2 hg_uint2;
typedef float hg_float;
typedef uint32_t hg_uint;
#endif

/// Everything that is the same for the whole picture. Colours are Oklab: L, a, b, unused.
/// Positions are in units of the picture's height, with x from the left and y from the bottom.
typedef struct {
    hg_float4 zenith;      // top of the backdrop
    hg_float4 upper;       // middle of the backdrop
    hg_float4 lower;       // backdrop at the horizon
    hg_float4 glow;        // sunlight
    hg_float4 farBody;     // the most distant layer
    hg_float4 midBody;
    hg_float4 nearBody;    // the closest layer
    hg_float4 accent;      // rims and highlights

    hg_float2 imageSize;   // pixels
    hg_float2 sun;         // may be below the horizon or outside the picture

    hg_float horizon;      // 0 bottom, 1 top
    hg_float relief;       // 0 flat, 1 tall
    hg_float softness;     // 0 crisp, 1 hazy
    hg_float grain;        // 0 none, 1 strong
    hg_float glowStrength; // how much light the sun adds
    hg_float night;        // 0 day, 1 stars out

    hg_uint layers;
    hg_uint seed;
    hg_uint samples;       // per pixel, 1 to 8
    hg_float drift;        // seconds of movement, for what flows on: water and clouds
    hg_float2 sway;        // the angles of two slow swings
    hg_float life;         // how much of the swings shows: 0 in a still
} HGScene;

// What a family works out once per picture and then only looks up (see Tables.metal).
#define HG_LAYERS 12       // the most a look can have
#define HG_EDGE 4096       // points along one outline
#define HG_LAND 20480      // and along a headland, which is rough
#define HG_FIELD_W 512     // points in the colours behind the glass
#define HG_FIELD_H 384
#define HG_MARGIN 0.6f     // picture heights
/// Pairs of numbers in all tables together, and without the colours behind the glass.
enum {
    HG_TABLE = 2 * (HG_LAYERS + 2) + HG_LAYERS * HG_EDGE + HG_FIELD_W * HG_FIELD_H,
    HG_TABLE_OUTLINES = 2 * (HG_LAYERS + 2) + HG_LAYERS * HG_EDGE,
};

/// The part of the picture one dispatch draws.
typedef struct {
    hg_uint2 origin;       // pixels from the top left
    hg_uint stride;        // pixels per row of the output buffer
    hg_uint reserved;
} HGTile;

#ifndef __METAL_VERSION__
_Static_assert(sizeof(HGScene) == 208, "HGScene must match the shader");
_Static_assert(sizeof(HGTile) == 16, "HGTile must match the shader");
#endif

#endif
