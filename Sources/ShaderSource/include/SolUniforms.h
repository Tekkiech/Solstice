// The values Swift hands to the shaders. One definition for both sides: this file is imported by Swift
// as part of the ShaderSource module, and its text is compiled by Metal ahead of the .metal files.
#ifndef SOL_UNIFORMS_H
#define SOL_UNIFORMS_H

#ifdef __METAL_VERSION__
#include <metal_stdlib>
typedef metal::float4 sol_float4;
typedef metal::float2 sol_float2;
typedef metal::uint2 sol_uint2;
typedef float sol_float;
typedef metal::uint32_t sol_uint;
#else
#include <simd/simd.h>
#include <stdint.h>
typedef simd_float4 sol_float4;
typedef simd_float2 sol_float2;
typedef simd_uint2 sol_uint2;
typedef float sol_float;
typedef uint32_t sol_uint;
#endif

/// Everything that is the same for the whole picture. Colours are Oklab: L, a, b, unused.
/// Positions are in units of the picture's height, with x from the left and y from the bottom.
typedef struct {
    sol_float4 zenith;      // top of the backdrop
    sol_float4 upper;       // middle of the backdrop
    sol_float4 lower;       // backdrop at the horizon
    sol_float4 glow;        // sunlight
    sol_float4 farBody;     // the most distant layer
    sol_float4 midBody;
    sol_float4 nearBody;    // the closest layer
    sol_float4 accent;      // rims and highlights

    sol_float2 imageSize;   // pixels
    sol_float2 sun;         // may be below the horizon or outside the picture

    sol_float horizon;      // 0 bottom, 1 top
    sol_float relief;       // 0 flat, 1 tall
    sol_float softness;     // 0 crisp, 1 hazy
    sol_float grain;        // 0 none, 1 strong
    sol_float glowStrength; // how much light the sun adds
    sol_float night;        // 0 day, 1 stars out

    sol_uint layers;
    sol_uint seed;
    sol_uint samples;       // per pixel, 1 to 8
    sol_float drift;        // seconds of movement, for what flows on: water and clouds
    sol_float2 sway;        // the angles of two slow swings
    sol_float life;         // how much of the swings shows: 0 in a still
} SolScene;

// What a family works out once per picture and then only looks up (see Tables.metal).
#define SOL_LAYERS 12       // the most a look can have
#define SOL_EDGE 4096       // points along one outline
#define SOL_LAND 20480      // and along a headland, which is rough
#define SOL_FIELD_W 512     // points in the colours behind the glass
#define SOL_FIELD_H 384
#define SOL_MARGIN 0.6f     // picture heights
/// Pairs of numbers in all tables together, and without the colours behind the glass.
enum {
    SOL_TABLE = 2 * (SOL_LAYERS + 2) + SOL_LAYERS * SOL_EDGE + SOL_FIELD_W * SOL_FIELD_H,
    SOL_TABLE_OUTLINES = 2 * (SOL_LAYERS + 2) + SOL_LAYERS * SOL_EDGE,
};

/// The part of the picture one dispatch draws.
typedef struct {
    sol_uint2 origin;       // pixels from the top left
    sol_uint stride;        // pixels per row of the output buffer
    sol_uint reserved;
} SolTile;

#ifndef __METAL_VERSION__
_Static_assert(sizeof(SolScene) == 208, "SolScene must match the shader");
_Static_assert(sizeof(SolTile) == 16, "SolTile must match the shader");
#endif

#endif
