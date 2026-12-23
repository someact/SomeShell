#pragma once

#include "vfs.hpp"

#include <GL/gl.h>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace sw {

struct TextStyle {
    std::string font;
    float points = 32.0f;
    std::string halign = "center";
    int max_width = 0; // 0: as long as it is
    int max_rows = 0;  // 0: as many as it takes
    bool ellipsis = false;
};

// Rasterizes a Wallpaper Engine text object into a GL_RGBA8 texture using FreeType2 + Fontconfig.
class TextRenderer {
public:
    TextRenderer();
    ~TextRenderer();

    TextRenderer(const TextRenderer&) = delete;
    TextRenderer& operator=(const TextRenderer&) = delete;

    // out_w, out_h: the texture's size, in the layer's units
    bool render_to_texture(const Vfs& vfs, const std::string& text, const TextStyle& style, GLuint& tex_id, int& out_w, int& out_h);
    // Another wallpaper: its fonts may have the same names
    void clear();

private:
    // A font file of the wallpaper or of the assets folder, or nullptr
    const std::vector<uint8_t>* packed_font(const Vfs& vfs, const std::string& font_spec);
    std::string system_font(const std::string& font_spec);
    // The open font (an FT_Face), kept: a clock is drawn again every second
    void* face_for(const Vfs& vfs, const std::string& font_spec);

    std::map<std::string, std::vector<uint8_t>> fonts_;
    std::map<std::string, void*> faces_; // they read from fonts_
    void* ft_lib_ = nullptr; // FT_Library
};

} // namespace sw
