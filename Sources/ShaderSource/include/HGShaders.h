#ifndef HG_SHADERS_H
#define HG_SHADERS_H

#include "HGUniforms.h"

/// The whole Metal program as one string: the uniforms, then the .metal files in order. Each .metal file
/// starts with a #line directive, so compile errors name the right file.
const char *hg_shader_source(void);

#endif
