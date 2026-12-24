#include "SolShaders.h"

#if !defined(__has_embed)
#error "This compiler has no #embed. Use Xcode 16.3 or later."
#endif

static const char source[] = {
#embed "include/SolUniforms.h"
    , '\n',
#embed "metal/Common.metal"
    , '\n',
#embed "metal/Tables.metal"
    , '\n',
#embed "metal/Horizon.metal"
    , '\n',
#embed "metal/Ridges.metal"
    , '\n',
#embed "metal/Depth.metal"
    , '\n',
#embed "metal/Crests.metal"
    , '\n',
#embed "metal/Kernels.metal"
    , '\n', 0
};

const char *sol_shader_source(void) { return source; }
