#ifndef SOL_SHADERS_H
#define SOL_SHADERS_H

#include "SolUniforms.h"

/// The whole Metal program as one string: the uniforms, then the .metal files in order. Each .metal file
/// starts with a #line directive, so compile errors name the right file.
const char *sol_shader_source(void);

#endif
