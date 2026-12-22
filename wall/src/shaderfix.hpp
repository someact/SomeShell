#pragma once

#include <string>

namespace sw {

// Wallpaper Engine's authors write shaders that Windows compiles as HLSL,
// where a vec4 may be put into a vec3, a comparison multiplied, a float kept
// in an int. GLSL refuses all of that. This rewrites both stages with those
// conversions spelled out: it runs the preprocessor, follows every
// expression's type, and adds the casts HLSL would have made. Also: inputs and
// uniforms a shader writes to, and varyings the two stages declare differently.
//
// Only for shaders the driver has refused; false when it cannot follow the
// source (then neither string is changed).
bool repair_glsl(std::string& vert, std::string& frag);

} // namespace sw
