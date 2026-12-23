#include "text.hpp"

#include <fontconfig/fontconfig.h>
#include <ft2build.h>
#include FT_FREETYPE_H

#include <algorithm>
#include <cstring>
#include <iostream>
#include <vector>

namespace sw {

namespace {

// Decode one UTF-8 codepoint
uint32_t next_utf8(const std::string& s, size_t& i) {
    unsigned char c = static_cast<unsigned char>(s[i++]);
    if (c < 0x80) return c;
    if ((c & 0xE0) == 0xC0 && i < s.size()) {
        uint32_t cp = (c & 0x1F) << 6;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F);
        return cp;
    }
    if ((c & 0xF0) == 0xE0 && i + 1 < s.size()) {
        uint32_t cp = (c & 0x0F) << 12;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F) << 6;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F);
        return cp;
    }
    if ((c & 0xF8) == 0xF0 && i + 2 < s.size()) {
        uint32_t cp = (c & 0x07) << 18;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F) << 12;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F) << 6;
        cp |= (static_cast<unsigned char>(s[i++]) & 0x3F);
        return cp;
    }
    return '?';
}

// How much of a pixel a glyph covers. Fonts made of pictures give one bit
// each, or color with the coverage last
uint8_t coverage(const FT_Bitmap& bm, unsigned row, unsigned col) {
    // Rows upward: the first one is the last in memory
    const uint8_t* line = bm.buffer + static_cast<std::ptrdiff_t>(bm.pitch) * (bm.pitch < 0 ? static_cast<int>(row) - static_cast<int>(bm.rows) + 1 : static_cast<int>(row));
    switch (bm.pixel_mode) {
        case FT_PIXEL_MODE_GRAY: return line[col];
        case FT_PIXEL_MODE_MONO: return line[col / 8] & (0x80 >> (col % 8)) ? 255 : 0;
        case FT_PIXEL_MODE_BGRA: return line[col * 4 + 3];
        default: return 0;
    }
}

} // namespace

TextRenderer::TextRenderer() {
    FT_Library lib = nullptr;
    if (FT_Init_FreeType(&lib) == 0) {
        ft_lib_ = lib;
    }
    FcInit();
}

TextRenderer::~TextRenderer() {
    clear();
    if (ft_lib_) {
        FT_Done_FreeType(static_cast<FT_Library>(ft_lib_));
        ft_lib_ = nullptr;
    }
}

const std::vector<uint8_t>* TextRenderer::packed_font(const Vfs& vfs, const std::string& font_spec) {
    if (font_spec.empty() || font_spec.rfind("systemfont_", 0) == 0) return nullptr;
    auto it = fonts_.find(font_spec);
    if (it == fonts_.end()) {
        auto data = vfs.read_bytes(font_spec);
        if (!data) data = vfs.read_bytes("fonts/" + font_spec);
        it = fonts_.emplace(font_spec, data ? std::move(*data) : std::vector<uint8_t>()).first;
    }
    return it->second.empty() ? nullptr : &it->second;
}

std::string TextRenderer::system_font(const std::string& font_spec) {
    // Resolve systemfont_<name> via Fontconfig
    std::string family = "sans-serif";
    if (font_spec.rfind("systemfont_", 0) == 0) {
        family = font_spec.substr(11);
        if (family == "consolas" || family == "courier" || family == "couriernew") {
            family = "monospace";
        }
    } else if (!font_spec.empty()) {
        family = font_spec;
    }

    FcPattern* pat = FcNameParse(reinterpret_cast<const FcChar8*>(family.c_str()));
    FcConfigSubstitute(nullptr, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);
    FcResult res;
    FcPattern* match = FcFontMatch(nullptr, pat, &res);
    std::string path;
    if (match) {
        FcChar8* file = nullptr;
        if (FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch && file) {
            path = reinterpret_cast<const char*>(file);
        }
        FcPatternDestroy(match);
    }
    FcPatternDestroy(pat);
    return path;
}

void TextRenderer::clear() {
    for (auto& [spec, face] : faces_)
        if (face) FT_Done_Face(static_cast<FT_Face>(face));
    faces_.clear();
    fonts_.clear();
}

void* TextRenderer::face_for(const Vfs& vfs, const std::string& font_spec) {
    if (auto it = faces_.find(font_spec); it != faces_.end()) return it->second;
    const auto lib = static_cast<FT_Library>(ft_lib_);
    FT_Face face = nullptr;
    const auto* data = packed_font(vfs, font_spec);
    if (!data || FT_New_Memory_Face(lib, data->data(), static_cast<FT_Long>(data->size()), 0, &face) != 0) {
        const std::string path = system_font(font_spec);
        if (path.empty() || FT_New_Face(lib, path.c_str(), 0, &face) != 0) face = nullptr;
    }
    faces_[font_spec] = face;
    return face;
}

bool TextRenderer::render_to_texture(const Vfs& vfs, const std::string& text, const TextStyle& style,
                                     GLuint& tex_id, int& out_w, int& out_h) {
    if (!ft_lib_) return false;
    const auto face = static_cast<FT_Face>(face_for(vfs, style.font));
    if (!face) return false;

    // Wallpaper Engine's points are at 300 dpi (measured: the sizes it saves
    // for its text layers are the text's at exactly that)
    const int px_h = std::clamp(static_cast<int>(style.points * 300.0f / 72.0f + 0.5f), 4, 2048);
    // A font of pictures has only its own sizes: the largest, rather than nothing
    if (FT_Set_Pixel_Sizes(face, 0, static_cast<FT_UInt>(px_h)) != 0 && face->num_fixed_sizes > 0) {
        int best = 0;
        for (int i = 1; i < face->num_fixed_sizes; ++i)
            if (face->available_sizes[i].height > face->available_sizes[best].height) best = i;
        FT_Select_Size(face, best);
    }

    auto width_of = [&](const std::string& t) {
        int pen = 0;
        for (size_t i = 0; i < t.size();) {
            if (FT_Load_Char(face, next_utf8(t, i), FT_LOAD_DEFAULT) == 0) pen += static_cast<int>(face->glyph->advance.x >> 6);
        }
        return pen;
    };

    // Lines: the text's own, wrapped at spaces where a width is set
    std::vector<std::string> lines;
    {
        std::vector<std::string> own(1);
        for (char c : text) {
            if (c == '\n') own.emplace_back();
            else if (c != '\r') own.back().push_back(c);
        }
        for (const std::string& line : own) {
            if (style.max_width <= 0 || width_of(line) <= style.max_width) {
                lines.push_back(line);
                continue;
            }
            std::string cur;
            for (size_t i = 0; i < line.size();) {
                size_t e = line.find(' ', i + 1);
                if (e == std::string::npos) e = line.size();
                const std::string word = line.substr(i, e - i);
                if (!cur.empty() && width_of(cur + word) > style.max_width) {
                    lines.push_back(cur);
                    cur = word.substr(word[0] == ' ' ? 1 : 0);
                } else {
                    cur += word;
                }
                i = e;
            }
            lines.push_back(cur);
        }
        if (style.max_rows > 0 && lines.size() > static_cast<size_t>(style.max_rows)) {
            lines.resize(static_cast<size_t>(style.max_rows));
            if (style.ellipsis) {
                std::string& last = lines.back();
                while (!last.empty() && style.max_width > 0 && width_of(last + "…") > style.max_width) {
                    while (!last.empty() && (static_cast<unsigned char>(last.back()) & 0xC0) == 0x80) last.pop_back();
                    if (!last.empty()) last.pop_back();
                }
                last += "…";
            }
        }
    }

    int line_h = static_cast<int>(face->size->metrics.height >> 6);
    if (line_h <= 0) line_h = px_h;
    int ascender = static_cast<int>(face->size->metrics.ascender >> 6);

    std::vector<int> line_widths;
    int max_w = 1;
    for (const auto& l : lines) {
        line_widths.push_back(width_of(l));
        max_w = std::max(max_w, line_widths.back());
    }
    const int total_h = std::max(1, static_cast<int>(lines.size()) * line_h);
    // A little room for what reaches over its own width
    const int margin = std::max(2, px_h / 6);
    const int w = std::min(8192, max_w + margin * 2), h = std::min(8192, total_h + margin * 2);
    out_w = w;
    out_h = h;

    // White everywhere, so that edges do not turn dark when it is scaled down
    std::vector<uint8_t> rgba(static_cast<size_t>(w) * static_cast<size_t>(h) * 4, 255);
    for (size_t i = 3; i < rgba.size(); i += 4) rgba[i] = 0;

    const int start_y = margin;

    for (size_t li = 0; li < lines.size(); ++li) {
        int pen_x = margin;
        if (style.halign == "center") pen_x = (w - line_widths[li]) / 2;
        else if (style.halign == "right") pen_x = w - line_widths[li] - margin;
        int baseline_y = start_y + static_cast<int>(li) * line_h + ascender;

        size_t i = 0;
        while (i < lines[li].size()) {
            uint32_t cp = next_utf8(lines[li], i);
            if (FT_Load_Char(face, cp, FT_LOAD_RENDER) == 0) {
                FT_GlyphSlot g = face->glyph;
                const FT_Bitmap& bm = g->bitmap;
                int gx = pen_x + g->bitmap_left;
                int gy = baseline_y - g->bitmap_top;

                for (unsigned int row = 0; bm.buffer && row < bm.rows; ++row) {
                    int dy = gy + static_cast<int>(row);
                    if (dy < 0 || dy >= h) continue;
                    for (unsigned int col = 0; col < bm.width; ++col) {
                        int dx = gx + static_cast<int>(col);
                        if (dx < 0 || dx >= w) continue;
                        uint8_t a = coverage(bm, row, col);
                        if (a == 0) continue;
                        size_t idx = (static_cast<size_t>(dy) * w + dx) * 4;
                        rgba[idx + 3] = std::max(rgba[idx + 3], a);
                    }
                }
                pen_x += static_cast<int>(g->advance.x >> 6);
            }
        }
    }

    if (!tex_id) glGenTextures(1, &tex_id);
    glBindTexture(GL_TEXTURE_2D, tex_id);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba.data());
    glGenerateMipmap(GL_TEXTURE_2D); // mostly drawn much smaller
    return true;
}

} // namespace sw
