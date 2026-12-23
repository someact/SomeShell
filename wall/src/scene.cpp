#include "scene.hpp"
#include "script.hpp"

#include <GL/glext.h>
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <iostream>

namespace sw {

namespace fs = std::filesystem;

namespace {

GLuint compile_glsl(GLenum type, const char* src) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024];
        glGetShaderInfoLog(s, sizeof(log), nullptr, log);
        std::cerr << "[scene] builtin shader error: " << log << "\n";
        glDeleteShader(s);
        return 0;
    }
    return s;
}

GLuint link_glsl(const char* vs_src, const char* fs_src) {
    GLuint vs = compile_glsl(GL_VERTEX_SHADER, vs_src);
    GLuint fs = compile_glsl(GL_FRAGMENT_SHADER, fs_src);
    if (!vs || !fs) {
        if (vs) glDeleteShader(vs);
        if (fs) glDeleteShader(fs);
        return 0;
    }
    GLuint p = glCreateProgram();
    glAttachShader(p, vs);
    glAttachShader(p, fs);
    glBindAttribLocation(p, 0, "a_Position");
    glBindAttribLocation(p, 1, "a_TexCoord");
    glLinkProgram(p);
    glDeleteShader(vs);
    glDeleteShader(fs);
    return p;
}

void set_gl_blend(const std::string& mode) {
    if (mode == "normal" || mode == "disabled") {
        glDisable(GL_BLEND);
    } else if (mode == "additive") {
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE);
    } else if (mode == "screen") {
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_COLOR);
    } else if (mode == "multiply") {
        glEnable(GL_BLEND);
        glBlendFunc(GL_DST_COLOR, GL_ONE_MINUS_SRC_ALPHA);
    } else {
        // translucent (default)
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    }
}

std::string to_lower_str(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

void create_fbo_target(GLuint& fbo, GLuint& tex, int w, int h, GLint format = GL_RGBA8, bool repeat = false) {
    if (!tex) glGenTextures(1, &tex);
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, format, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

    if (!fbo) glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
}

GLint buffer_format(const std::string& f) {
    static const std::map<std::string, GLint> kFormats = {
        {"r8", GL_R8}, {"rg88", GL_RG8}, {"r16f", GL_R16F}, {"rg1616f", GL_RG16F}, {"r32f", GL_R32F}, {"rg3232f", GL_RG32F},
        {"rgba16161616f", GL_RGBA16F}, {"rgba32323232f", GL_RGBA32F}, {"rgb101111f", GL_R11F_G11F_B10F}, {"rgba1010102", GL_RGB10_A2}};
    auto it = kFormats.find(f);
    return it == kFormats.end() ? GL_RGBA8 : it->second;
}

glm::mat4 make_euler_xyz(const glm::vec3& angles) {
    glm::mat4 m(1.0f);
    m = glm::rotate(m, angles.z, glm::vec3(0.0f, 0.0f, 1.0f));
    m = glm::rotate(m, angles.y, glm::vec3(0.0f, 1.0f, 0.0f));
    m = glm::rotate(m, angles.x, glm::vec3(1.0f, 0.0f, 0.0f));
    return m;
}

} // namespace

SceneObject::~SceneObject() {
    if (text_tex) {
        glDeleteTextures(1, &text_tex);
        text_tex = 0;
    }
}

void Scene::free_targets() {
    for (auto& [key, t] : targets_) {
        glDeleteFramebuffers(1, &t.fbo);
        glDeleteTextures(1, &t.tex);
    }
    targets_.clear();
}

Scene::Scene() = default;

Scene::~Scene() {
    if (cover_cancel_) *cover_cancel_ = true;
    unload();
    if (quad_vbo_) glDeleteBuffers(1, &quad_vbo_);
    if (quad_vao_) glDeleteVertexArrays(1, &quad_vao_);
    if (dummy_vao_) glDeleteVertexArrays(1, &dummy_vao_);
    if (blit_prog_) glDeleteProgram(blit_prog_);
    if (cover_prog_) glDeleteProgram(cover_prog_);
    if (text_prog_) glDeleteProgram(text_prog_);
    if (grab_prog_) glDeleteProgram(grab_prog_);
    if (bloom_extract_prog_) glDeleteProgram(bloom_extract_prog_);
    if (bloom_blur_prog_) glDeleteProgram(bloom_blur_prog_);
    if (bloom_add_prog_) glDeleteProgram(bloom_add_prog_);
    if (main_fbo_) glDeleteFramebuffers(1, &main_fbo_);
    if (main_tex_) glDeleteTextures(1, &main_tex_);
    if (copy_fbo_) glDeleteFramebuffers(1, &copy_fbo_);
    if (copy_tex_) glDeleteTextures(1, &copy_tex_);
    for (int i = 0; i < 2; ++i) {
        if (bloom_fbo_[i]) glDeleteFramebuffers(1, &bloom_fbo_[i]);
        if (bloom_tex_[i]) glDeleteTextures(1, &bloom_tex_[i]);
    }
}

void Scene::set_assets_dir(const fs::path& assets_dir) {
    assets_dir_ = assets_dir;
    vfs_.set_assets_dir(assets_dir);
}

void Scene::unload() {
    scripts_.reset();
    live_.clear();
    objects_.clear();
    free_targets();
    text_renderer_.clear();
    direct_video_.reset();
    direct_image_ = nullptr;
    if (shader_cache_) shader_cache_->clear();
    if (tex_cache_) tex_cache_->clear();
    user_props_.clear();
    user_types_.clear();
    mode_ = Mode::None;
    title_.clear();
    type_str_.clear();
    time_sec_ = 0.0;
}

PropBinding Scene::parse_binding(const Json& j) const {
    PropBinding b;
    if (j.is_object() && j.has("user")) {
        const auto& u = j["user"];
        if (u.is_string()) {
            b.user_key = u.as_string();
        } else if (u.is_object()) {
            b.user_key = u["name"].as_string();
            if (u.has("condition")) {
                b.has_condition = true;
                b.condition = u["condition"].as_string();
            }
        }
        b.fallback = j["value"];
    } else if (j.is_object() && (j.has("value") || j.has("script"))) {
        b.fallback = j["value"];
    } else {
        b.fallback = j;
    }
    return b;
}

Json Scene::resolve_binding(const PropBinding& b) const {
    if (!b.user_key.empty()) {
        auto it = user_props_.find(b.user_key);
        if (it != user_props_.end()) {
            if (b.has_condition) {
                return Json(it->second.as_string() == b.condition);
            }
            return it->second;
        }
    }
    // The default can follow another setting
    if (b.fallback.is_object() && b.fallback.has("value")) return resolve_binding(parse_binding(b.fallback));
    return b.fallback;
}

void Scene::link(const Json& j, const Target& t) {
    if (j.is_null()) return;
    const PropBinding b = parse_binding(j);
    if (const Json v = resolve_binding(b); !v.is_null()) set_value(t, v, true);
    if (!b.user_key.empty()) live_.push_back({b, t});
    if (j.is_object() && j["script"].is_string() && !j["script"].as_string().empty()) {
        if (!scripts_) scripts_ = std::make_unique<ScriptEngine>(*this);
        scripts_->add(t, j["script"].as_string(), j["scriptproperties"]);
    }
}

PuppetLayer* Scene::puppet_layer(SceneObject& obj, int uid) const {
    for (auto& l : obj.puppet_layers)
        if (l.uid == uid) return &l;
    return nullptr;
}

size_t Scene::sprite_frame(const SceneObject& obj) const {
    const Texture* t = obj.textures.empty() ? nullptr : obj.textures[0];
    if (!t || t->frames.empty()) return 0;
    float all = 0.0f;
    for (const auto& f : t->frames) all += std::max(0.01f, f.frametime);
    float at = std::fmod(obj.sprite_time, all);
    if (at < 0.0f) at += all;
    for (size_t i = 0; i < t->frames.size(); ++i) {
        at -= std::max(0.01f, t->frames[i].frametime);
        if (at < 0.0f) return i;
    }
    return t->frames.size() - 1;
}

namespace {

// Text settings that are kept for scripts but change nothing here
bool kept_only(const std::string& p) {
    for (const char* k : {"perspective", "opaquebackground", "backgroundcolor", "padding", "anchor", "fov", "zoom", "rootmotion"})
        if (p == k) return true;
    return false;
}

} // namespace

Json Scene::get_value(const Target& t) const {
    const std::string& p = t.prop;
    if (t.kind == Target::Kind::Scene) {
        if (p == "bloom") return bloom_enabled_;
        if (p == "bloomstrength") return bloom_strength_;
        if (p == "bloomthreshold") return bloom_threshold_;
        if (p == "clearenabled") return clear_enabled_;
        if (p == "clearcolor") return clear_color_;
        if (p == "ambientcolor" || p == "skylightcolor") return glm::vec3(1.0f);
        if (p == "fov") return cam_fov_;
        if (p == "nearz") return cam_near_;
        if (p == "farz") return cam_far_;
        if (p == "zoom") return cam_zoom_;
        if (p == "camerashake") return shake_enabled_;
        if (p == "camerashakespeed") return shake_speed_;
        if (p == "camerashakeamplitude") return shake_amp_;
        if (p == "camerashakeroughness") return 1.0;
        if (p == "cameraparallax") return parallax_enabled_;
        if (p == "cameraparallaxamount") return parallax_amount_;
        if (p == "cameraparallaxdelay") return parallax_delay_;
        if (p == "cameraparallaxmouseinfluence") return parallax_mouse_inf_;
        if (p == "camerafade") return false;
        return {};
    }
    if (!t.obj) return {};
    SceneObject& o = *t.obj;
    switch (t.kind) {
    case Target::Kind::Layer:
        if (p == "origin") return o.origin;
        if (p == "scale") return o.scale;
        if (p == "angles") return glm::degrees(o.angles);
        if (p == "visible") return o.visible;
        if (p == "alpha") return o.alpha;
        if (p == "color") return o.color;
        if (p == "text") return o.text_value;
        if (p == "brightness") return o.brightness;
        if (p == "name") return o.name;
        if (p == "id") return o.id;
        if (p == "size") {
            if (o.kind == SceneObject::Kind::Text && o.text_tex) return glm::vec2(o.text_tex_w, o.text_tex_h);
            return o.size;
        }
        if (p == "parallaxDepth") return o.parallax_depth;
        if (p == "alignment") return o.alignment;
        if (p == "solid") return o.solid;
        if (p == "font") return o.font;
        if (p == "pointsize") return o.point_size;
        if (p == "horizontalalign") return o.halign;
        if (p == "verticalalign") return o.valign;
        if (p == "limitwidth") return o.text_max_width > 0;
        if (p == "maxwidth") return o.text_max_width;
        if (p == "limitrows") return o.text_max_rows > 0;
        if (p == "maxrows") return o.text_max_rows;
        if (p == "volume") return o.volume;
        if (auto it = o.extra.find(p); it != o.extra.end()) return it->second;
        return {};
    case Target::Kind::Effect:
        if (t.a < 0 || t.a >= static_cast<int>(o.effects.size())) return {};
        if (p == "visible") return o.effects[static_cast<size_t>(t.a)].visible;
        if (p == "name") return o.effects[static_cast<size_t>(t.a)].name;
        if (p == "materials") return static_cast<int>(o.effects[static_cast<size_t>(t.a)].passes.size());
        return {};
    case Target::Kind::Material: {
        // Of an effect's pass, or (a < 0) the layer's own
        const std::map<std::string, Json>* values = &o.material_constants;
        const CompiledShader* sh = o.shader;
        if (t.a >= 0) {
            if (t.a >= static_cast<int>(o.effects.size()) || t.b < 0 || t.b >= static_cast<int>(o.effects[static_cast<size_t>(t.a)].passes.size())) return {};
            const auto& pass = o.effects[static_cast<size_t>(t.a)].passes[static_cast<size_t>(t.b)];
            values = &pass.constants;
            sh = pass.shader;
        }
        const std::string low = to_lower_str(p);
        for (const auto& [k, v] : *values)
            if (!v.is_null() && to_lower_str(k) == low) return v;
        if (!sh) return {};
        if (auto it = sh->material_to_uniform.find(low); it != sh->material_to_uniform.end())
            if (auto u = sh->uniforms.find(it->second); u != sh->uniforms.end()) return u->second.default_val.typed();
        return {};
    }
    case Target::Kind::Particles: {
        if (!o.particle_sys) return {};
        const auto& in = o.particle_sys->instance();
        if (p == "alpha") return in.alpha_mul;
        if (p == "size") return in.size_mul;
        if (p == "count") return in.count_mul;
        if (p == "speed") return in.speed_mul;
        if (p == "lifetime") return in.lifetime_mul;
        if (p == "rate") return in.rate_mul;
        if (p == "brightness") return in.brightness_mul;
        if (p == "colorn") return in.color_mul;
        if (p == "color") return in.color_mul * 255.0f;
        if (p.rfind("controlpoint", 0) == 0 && p.size() == 13) return o.particle_sys->control_point(p[12] - '0');
        return {};
    }
    case Target::Kind::Animation: {
        const PuppetLayer* l = puppet_layer(o, t.a);
        Puppet::AnimationInfo a;
        if (!l) return {};
        if (p == "visible") return l->visible;
        if (p == "blend") return l->blend;
        if (p == "rate") return l->rate;
        if (p == "name") return l->name;
        if (p == "playing") return l->playing;
        if (p == "ended") return l->ended;
        if (!o.puppet || !o.puppet->animation(l->animation, a)) return 0;
        if (p == "fps") return a.fps;
        if (p == "frameCount") return a.frames;
        if (p == "duration") return a.length();
        if (p == "frame") return a.single ? l->time * a.fps : std::fmod(l->time, a.length()) * a.fps;
        return {};
    }
    case Target::Kind::Sprite: {
        const Texture* tx = o.textures.empty() ? nullptr : o.textures[0];
        if (p == "rate") return o.sprite_rate;
        if (p == "playing") return o.sprite_playing && o.animated_sprite;
        if (!tx || !o.animated_sprite) return p == "frame" ? 0 : p == "frameCount" ? 1 : 0;
        if (p == "frame") return static_cast<int>(sprite_frame(o));
        if (p == "frameCount") return static_cast<int>(tx->frames.size());
        if (p == "duration") {
            double all = 0.0;
            for (const auto& f : tx->frames) all += std::max(0.01f, f.frametime);
            return all;
        }
        return {};
    }
    default: return {};
    }
}

bool Scene::set_value(const Target& t, const Json& v, bool file) {
    // One NaN from a script would hide a layer for good
    if (auto* n = std::get_if<double>(&v.data); n && !std::isfinite(*n)) return false;
    if (auto* x = std::get_if<Json::Vec>(&v.data)) {
        for (int i = 0; i < x->n; ++i)
            if (!std::isfinite(x->v[i])) return false;
    }
    const std::string& p = t.prop;
    if (t.kind == Target::Kind::Scene) {
        if (p == "bloom") bloom_enabled_ = v.as_bool(bloom_enabled_);
        else if (p == "bloomstrength") bloom_strength_ = v.as_float(bloom_strength_);
        else if (p == "bloomthreshold") bloom_threshold_ = v.as_float(bloom_threshold_);
        else if (p == "clearenabled") clear_enabled_ = v.as_bool(clear_enabled_);
        else if (p == "clearcolor") clear_color_ = v.as_vec3(clear_color_);
        else if (p == "fov") cam_fov_ = v.as_float(cam_fov_);
        else if (p == "nearz") cam_near_ = v.as_float(cam_near_);
        else if (p == "farz") cam_far_ = v.as_float(cam_far_);
        else if (p == "zoom") cam_zoom_ = v.as_float(cam_zoom_);
        else if (p == "camerashake") shake_enabled_ = v.as_bool(shake_enabled_);
        else if (p == "camerashakespeed") shake_speed_ = v.as_float(shake_speed_);
        else if (p == "camerashakeamplitude") shake_amp_ = v.as_float(shake_amp_);
        else if (p == "cameraparallax") parallax_enabled_ = v.as_bool(parallax_enabled_);
        else if (p == "cameraparallaxamount") parallax_amount_ = v.as_float(parallax_amount_);
        else if (p == "cameraparallaxdelay") parallax_delay_ = std::max(0.01f, v.as_float(parallax_delay_));
        else if (p == "cameraparallaxmouseinfluence") parallax_mouse_inf_ = v.as_float(parallax_mouse_inf_);
        else return false;
        return true;
    }
    if (!t.obj) return false;
    SceneObject& o = *t.obj;
    switch (t.kind) {
    case Target::Kind::Layer:
        if (p == "origin") {
            // A Vec2 leaves the depth
            if (auto* x = std::get_if<Json::Vec>(&v.data); x && x->n == 2) o.origin = glm::vec3(x->v.x, x->v.y, o.origin.z);
            else o.origin = v.as_vec3(o.origin);
        } else if (p == "scale") {
            if (auto* x = std::get_if<Json::Vec>(&v.data); x && x->n == 2) o.scale = glm::vec3(x->v.x, x->v.y, o.scale.z);
            else o.scale = v.as_vec3(o.scale);
        } else if (p == "angles") {
            o.angles = file ? v.as_vec3(o.angles) : glm::radians(v.as_vec3(glm::degrees(o.angles)));
        } else if (p == "visible") o.visible = v.as_bool(o.visible);
        else if (p == "alpha") o.alpha = v.as_float(o.alpha);
        else if (p == "color") o.color = v.as_vec3(o.color);
        else if (p == "text") o.text_value = v.as_string();
        else if (p == "brightness") o.brightness = v.as_float(o.brightness);
        else if (p == "name") o.name = v.as_string(o.name);
        else if (p == "parallaxDepth") o.parallax_depth = v.as_vec2(o.parallax_depth);
        else if (p == "alignment") o.alignment = v.as_string(o.alignment);
        else if (p == "solid") o.solid = v.as_bool(o.solid);
        else if (p == "font") o.font = v.as_string(o.font);
        else if (p == "pointsize") o.point_size = std::clamp(v.as_float(o.point_size), 1.0f, 2000.0f);
        else if (p == "horizontalalign") o.halign = v.as_string(o.halign);
        else if (p == "verticalalign") o.valign = v.as_string(o.valign);
        else if (p == "maxwidth") o.text_max_width = std::max(0, v.as_int());
        else if (p == "maxrows") o.text_max_rows = std::max(0, v.as_int());
        else if (p == "limitwidth") { if (!v.as_bool(true)) o.text_max_width = 0; }
        else if (p == "limitrows") { if (!v.as_bool(true)) o.text_max_rows = 0; }
        else if (p == "volume") o.volume = v.as_float(o.volume);
        else if (kept_only(p)) o.extra[p] = v.typed();
        else return false;
        return true;
    case Target::Kind::Effect:
        if (p != "visible" || t.a < 0 || t.a >= static_cast<int>(o.effects.size())) return false;
        o.effects[static_cast<size_t>(t.a)].visible = v.as_bool(true);
        return true;
    case Target::Kind::Material: {
        std::map<std::string, Json>* values = &o.material_constants;
        const CompiledShader* sh = o.shader;
        if (t.a >= 0) {
            if (t.a >= static_cast<int>(o.effects.size()) || t.b < 0 || t.b >= static_cast<int>(o.effects[static_cast<size_t>(t.a)].passes.size())) return false;
            auto& pass = o.effects[static_cast<size_t>(t.a)].passes[static_cast<size_t>(t.b)];
            values = &pass.constants;
            sh = pass.shader;
        }
        const std::string low = to_lower_str(p);
        for (auto& [k, old] : *values)
            if (to_lower_str(k) == low) { old = v.typed(); return true; }
        if (!sh || !sh->material_to_uniform.count(low)) return false;
        (*values)[p] = v.typed();
        return true;
    }
    case Target::Kind::Particles: {
        if (!o.particle_sys) return false;
        auto& in = o.particle_sys->instance();
        if (p == "alpha") in.alpha_mul = v.as_float(in.alpha_mul);
        else if (p == "size") in.size_mul = v.as_float(in.size_mul);
        else if (p == "count") in.count_mul = v.as_float(in.count_mul);
        else if (p == "speed") in.speed_mul = v.as_float(in.speed_mul);
        else if (p == "lifetime") in.lifetime_mul = v.as_float(in.lifetime_mul);
        else if (p == "rate") in.rate_mul = v.as_float(in.rate_mul);
        else if (p == "brightness") in.brightness_mul = v.as_float(in.brightness_mul);
        else if (p == "colorn") in.color_mul = v.as_vec3(in.color_mul);
        else if (p == "color") in.color_mul = v.as_vec3(in.color_mul * 255.0f) / 255.0f;
        else if (p.rfind("controlpoint", 0) == 0 && p.size() == 13) o.particle_sys->set_control_point(p[12] - '0', v.as_vec3());
        else return false;
        return true;
    }
    case Target::Kind::Animation: {
        PuppetLayer* l = puppet_layer(o, t.a);
        Puppet::AnimationInfo a;
        if (!l) return false;
        if (p == "visible") l->visible = v.as_bool(l->visible);
        else if (p == "blend") l->blend = v.as_float(l->blend);
        else if (p == "rate") l->rate = v.as_float(l->rate);
        else if (p == "name") l->name = v.as_string();
        else if (p == "playing") {
            l->playing = v.as_bool();
            // Played again after its end: from the start
            if (l->playing && o.puppet && o.puppet->animation(l->animation, a) && a.single && l->time >= a.length()) l->time = 0.0;
        } else if (p == "frame" && o.puppet && o.puppet->animation(l->animation, a)) l->time = v.as_double() / a.fps;
        else return false;
        return true;
    }
    case Target::Kind::Sprite: {
        const Texture* tx = o.textures.empty() ? nullptr : o.textures[0];
        if (p == "rate") o.sprite_rate = v.as_float(1.0f);
        else if (p == "playing") o.sprite_playing = v.as_bool(true);
        else if (p == "frame" && tx && !tx->frames.empty()) {
            const int n = static_cast<int>(tx->frames.size());
            const int at = ((v.as_int() % n) + n) % n;
            o.sprite_time = 0.001f;
            for (int i = 0; i < at; ++i) o.sprite_time += std::max(0.01f, tx->frames[static_cast<size_t>(i)].frametime);
        } else return false;
        return true;
    }
    default: return false;
    }
}

void Scene::set_user_property(const std::string& key, const Json& val) {
    user_props_[key] = val;
    for (const auto& l : live_) {
        if (l.from.user_key == key) set_value(l.to, resolve_binding(l.from), true);
    }
    for (auto& obj : objects_) {
        for (const auto& [upk, mk] : obj->user_shader_values)
            if (upk == key) obj->material_constants[mk] = val;
        if (obj->particle_sys) obj->particle_sys->set_user_props(user_props_);
    }
    if (scripts_) scripts_->setting_changed(key);
}

// ── What plays, the cursor ──────────────────────────────────────────────

void Scene::set_media(const Json& m) {
    media_ = m;
    const std::string from = m["cover"].as_string();
    if (from == cover_from_) return;
    cover_from_ = from;
    // Decoded aside: it can come from the network
    if (cover_cancel_) *cover_cancel_ = true;
    cover_cancel_ = std::make_shared<std::atomic<bool>>(false);
    cover_loading_ = std::async(std::launch::async, load_cover, from, cover_cancel_);
}

void Scene::put_covers() {
    if (cover_.ok()) {
        if (!cover_tex_) cover_tex_ = std::make_unique<Texture>();
        if (!cover_tex_->id) glGenTextures(1, &cover_tex_->id);
        cover_tex_->tex_width = cover_tex_->img_width = cover_.width;
        cover_tex_->tex_height = cover_tex_->img_height = cover_.height;
        glBindTexture(GL_TEXTURE_2D, cover_tex_->id);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, cover_.width, cover_.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, cover_.rgba.data());
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    }
    for (auto& o : objects_)
        for (const auto& [slot, own] : o->covers) o->textures[slot] = cover_.ok() ? cover_tex_.get() : own;
}

void Scene::sweep_textures(float dt) {
    swept_ += dt;
    if (!removed_ || swept_ < 5.0f) return;
    swept_ = 0.0f;
    std::set<const Texture*> used;
    for (const auto& o : objects_) {
        used.insert(o->textures.begin(), o->textures.end());
        for (const auto& [slot, own] : o->covers) used.insert(own);
        for (const auto& fx : o->effects)
            for (const auto& p : fx.passes) used.insert(p.textures.begin(), p.textures.end());
        if (o->particle_sys) used.insert(o->particle_sys->texture());
    }
    tex_cache_->sweep(used, 6);
}

void Scene::press(bool down) {
    if (scripts_) scripts_->button(down);
}

glm::vec2 Scene::view_size(float aspect) const {
    const float scene_aspect = ortho_w_ / std::max(1.0f, ortho_h_);
    glm::vec2 vis(ortho_w_, ortho_h_);
    // Fill crops the scene to the screen, fit shows all of it (the
    // clear color around it), stretch shows all of it squeezed
    if (fit_ == Fit::Fit) {
        if (aspect > scene_aspect) vis.x = ortho_h_ * aspect;
        else vis.y = ortho_w_ / aspect;
    } else if (fit_ != Fit::Stretch) {
        if (aspect > scene_aspect) vis.y = ortho_w_ / aspect;
        else vis.x = ortho_h_ * aspect;
    }
    return vis / std::max(0.01f, cam_zoom_);
}

glm::vec2 Scene::shake() const {
    if (!shake_enabled_ || shake_amp_ <= 0.0f) return glm::vec2(0.0f);
    const float t = static_cast<float>(time_sec_) * shake_speed_;
    return {std::sin(t * 1.3f) * shake_amp_ * ortho_w_ * 0.01f, std::cos(t * 1.7f) * shake_amp_ * ortho_h_ * 0.01f};
}

glm::vec3 Scene::cursor_world() const {
    const glm::vec2 vis = view_size(static_cast<float>(screen_w_) / static_cast<float>(screen_h_));
    const glm::vec2 from_middle(raw_cursor_.x - 0.5f, 0.5f - raw_cursor_.y);
    return glm::vec3(glm::vec2(ortho_w_, ortho_h_) * 0.5f + from_middle * vis - shake(), 0.0f);
}

glm::vec2 Scene::text_middle(const SceneObject& obj) const {
    // The origin is where the text starts, ends or has its middle
    const float w = static_cast<float>(obj.text_tex_w), h = static_cast<float>(obj.text_tex_h);
    return {obj.halign == "left" ? w * 0.5f : obj.halign == "right" ? -w * 0.5f : 0.0f,
            obj.valign == "top" ? -h * 0.5f : obj.valign == "bottom" ? h * 0.5f : 0.0f};
}

bool Scene::hit(const SceneObject& obj, const glm::vec2& world, glm::vec2& local) const {
    glm::vec2 half = obj.size * 0.5f, middle(0.0f);
    if (obj.fullscreen) {
        local = world - glm::vec2(ortho_w_, ortho_h_) * 0.5f;
        return true;
    }
    if (obj.kind == SceneObject::Kind::Text) {
        if (obj.text_tex) half = glm::vec2(obj.text_tex_w, obj.text_tex_h) * 0.5f;
        middle = text_middle(obj);
    }
    const glm::mat4 m = placed(obj);
    const glm::mat2 flat(m);
    if (std::abs(glm::determinant(flat)) < 1e-8f) return false;
    local = glm::inverse(flat) * (world - glm::vec2(m[3])) - middle;
    return std::abs(local.x) <= half.x && std::abs(local.y) <= half.y;
}

void Scene::set_paused(bool paused) {
    paused_ = paused;
    if (direct_video_) direct_video_->set_paused(paused);
    if (tex_cache_) tex_cache_->set_paused(paused);
}

Scene::Fit Scene::parse_fit(const std::string& s) {
    if (s == "fit") return Fit::Fit;
    if (s == "stretch") return Fit::Stretch;
    if (s == "center" || s == "centre") return Fit::Center;
    return Fit::Fill;
}

void Scene::set_speed(float speed) {
    speed_ = std::clamp(speed, 0.1f, 4.0f);
    if (direct_video_) direct_video_->set_speed(speed_);
    if (tex_cache_) tex_cache_->set_speed(speed_);
}

void Scene::set_cursor(float norm_x, float norm_y) {
    raw_cursor_.x = std::clamp(norm_x, 0.0f, 1.0f);
    raw_cursor_.y = std::clamp(norm_y, 0.0f, 1.0f);
}

bool Scene::load(const fs::path& path) {
    unload();
    error_.clear();
    std::error_code ec;

    // Direct video or image file
    if (fs::is_regular_file(path, ec)) {
        std::string ext = to_lower_str(path.extension().string());
        if (ext == ".mp4" || ext == ".webm" || ext == ".mkv" || ext == ".mov" || ext == ".avi") {
            return load_video(FileSlice{path, 0, fs::file_size(path, ec)});
        }
        if (ext == ".png" || ext == ".jpg" || ext == ".jpeg" || ext == ".webp" || ext == ".bmp") {
            return load_image(path);
        }
        // If user passed path/to/project.json, use parent directory
        if (path.filename() == "project.json") {
            return load(path.parent_path());
        }
        return false;
    }

    if (!fs::is_directory(path, ec)) {
        std::cerr << "[scene] path not found: " << path << "\n";
        return false;
    }

    vfs_.set_assets_dir(assets_dir_);
    vfs_.mount_wallpaper(path);
    tex_cache_ = std::make_unique<TextureCache>(vfs_, tex_divisor_);
    shader_cache_ = std::make_unique<ShaderCache>(vfs_);

    auto proj_txt = vfs_.read_text("project.json");
    if (!proj_txt) {
        std::cerr << "[scene] missing project.json in " << path << "\n";
        return false;
    }

    {
        const fs::path whole = fs::weakly_canonical(path, ec);
        uint32_t sum = 2166136261u;
        for (const char c : whole.string()) sum = (sum ^ static_cast<unsigned char>(c)) * 16777619u;
        char hex[9];
        std::snprintf(hex, sizeof hex, "%08x", sum);
        key_ = whole.filename().string() + "-" + hex;
    }

    Json proj = Json::parse(*proj_txt);
    title_ = proj["title"].as_string(path.filename().string());
    type_str_ = to_lower_str(proj["type"].as_string("scene"));
    std::string main_file = proj["file"].as_string();

    // Load user property defaults from project.json
    const auto& props = proj["general"]["properties"].as_object();
    for (const auto& [k, v] : props) {
        if (!v.is_object()) continue;
        user_types_[k] = to_lower_str(v["type"].as_string());
        if (v.has("value")) user_props_[k] = v["value"];
    }

    if (type_str_ == "video") {
        std::cerr << "[scene] loading video wallpaper '" << title_ << "': " << main_file << "\n";
        // Through the vfs: a file outside the wallpaper's folder is not found
        const auto video = vfs_.locate(main_file);
        return video && load_video(*video);
    }

    if (type_str_ == "scene" || main_file.ends_with(".json")) {
        std::string sf = main_file.empty() ? "scene.json" : main_file;
        std::cerr << "[scene] loading scene wallpaper '" << title_ << "' (" << sf << ")\n";
        return load_scene(proj, sf);
    }

    std::cerr << "[scene] unsupported wallpaper type: " << type_str_ << "\n";
    return false;
}

bool Scene::load_video(const FileSlice& video) {
    if (video.size == 0 || video.size == static_cast<uintmax_t>(-1)) {
        std::cerr << "[scene] video file unreadable: " << video.disk_path << "\n";
        return false;
    }
    direct_video_ = std::make_unique<VideoDecoder>();
    if (!direct_video_->open(video)) {
        direct_video_.reset();
        return false;
    }
    mode_ = Mode::Video;
    type_str_ = "video";
    return true;
}

bool Scene::load_image(const fs::path& image_path) {
    vfs_.mount_wallpaper(image_path.parent_path());
    tex_cache_ = std::make_unique<TextureCache>(vfs_, tex_divisor_);
    direct_image_ = tex_cache_->load(image_path.filename().string());
    if (!direct_image_) return false;
    mode_ = Mode::Image;
    type_str_ = "image";
    return true;
}

bool Scene::load_scene(const Json& /*proj_json*/, const std::string& scene_file) {
    auto stxt = vfs_.read_text(scene_file);
    if (!stxt) {
        std::cerr << "[scene] missing " << scene_file << "\n";
        return false;
    }
    Json sj = Json::parse(*stxt);
    if (!sj.is_object()) return false;

    // Camera
    const auto& cam = sj["camera"];
    cam_eye_ = cam["eye"].as_vec3(glm::vec3(0.0f, 0.0f, 1.0f));
    cam_center_ = cam["center"].as_vec3(glm::vec3(0.0f, 0.0f, 0.0f));
    cam_up_ = cam["up"].as_vec3(glm::vec3(0.0f, 1.0f, 0.0f));

    // General
    const auto& gen = sj["general"];
    clear_color_ = gen["clearcolor"].as_vec3(glm::vec3(0.0f));
    clear_enabled_ = gen["clearenabled"].as_bool(true);
    cam_fov_ = gen["fov"].as_float(50.0f);
    cam_near_ = gen["nearz"].as_float(0.01f);
    cam_far_ = gen["farz"].as_float(10000.0f);
    cam_zoom_ = gen["zoom"].as_float(1.0f);

    if (gen.has("orthogonalprojection") && gen["orthogonalprojection"].is_object()) {
        is_ortho_ = true;
        ortho_w_ = gen["orthogonalprojection"]["width"].as_float(1920.0f);
        ortho_h_ = gen["orthogonalprojection"]["height"].as_float(1080.0f);
    } else {
        is_ortho_ = false;
        ortho_w_ = 1920.0f;
        ortho_h_ = 1080.0f;
    }

    parallax_enabled_ = gen["cameraparallax"].as_bool(false);
    parallax_amount_ = gen["cameraparallaxamount"].as_float(0.5f);
    parallax_delay_ = std::max(0.01f, gen["cameraparallaxdelay"].as_float(0.1f));
    parallax_mouse_inf_ = gen["cameraparallaxmouseinfluence"].as_float(0.5f);

    shake_enabled_ = gen["camerashake"].as_bool(false);
    shake_amp_ = gen["camerashakeamplitude"].as_float(0.0f);
    shake_speed_ = gen["camerashakespeed"].as_float(1.0f);

    bloom_enabled_ = gen["bloom"].as_bool(false);
    bloom_threshold_ = gen["bloomthreshold"].as_float(0.65f);
    bloom_strength_ = gen["bloomstrength"].is_object() ? gen["bloomstrength"]["value"].as_float(1.0f) : gen["bloomstrength"].as_float(1.0f);

    // Objects. Those whose shader is missing are dropped; without the
    // assets/ folder that is every object on Wallpaper Engine's stock shaders
    no_shader_ = 0;
    size_t listed = 0;
    std::map<int, SceneObject*> by_id;
    std::vector<std::pair<SceneObject*, int>> inside;
    for (const auto& oj : sj["objects"].as_array()) {
        if (!oj.is_object()) continue;
        ++listed;
        if (SceneObject* obj = add_object(oj)) {
            by_id[obj->id] = obj;
            if (const int p = oj["parent"].as_int(0)) inside.emplace_back(obj, p);
        }
    }
    for (const auto& [obj, p] : inside) {
        if (auto it = by_id.find(p); it != by_id.end()) set_parent(*obj, it->second);
    }
    for (const auto& [k, v] : gen.as_object()) {
        if (v.is_object() && (v.has("user") || v.has("script"))) link(v, {Target::Kind::Scene, nullptr, 0, 0, k});
    }
    const bool drawn = std::any_of(objects_.begin(), objects_.end(), [](const auto& o) { return o->kind != SceneObject::Kind::Group && o->kind != SceneObject::Kind::Sound; });

    // A scene that would draw only part of itself (or nothing) is a failed
    // load, so the previous wallpaper comes back instead of a bare clear color
    if (no_shader_ > 0 && assets_dir_.empty()) {
        error_ = "needs Wallpaper Engine's assets folder";
    } else if (!drawn && listed > 0) {
        error_ = "nothing in it could be drawn";
    }
    if (!error_.empty()) {
        std::cerr << "[scene] " << error_ << " (" << objects_.size() << " of " << listed
                  << " objects, " << no_shader_ << " without a shader)\n";
        scripts_.reset();
        live_.clear();
        objects_.clear();
        return false;
    }

    mode_ = Mode::Scene;
    if (cover_.ok()) {
        put_covers();
        if (scripts_) scripts_->cover(cover_);
    }
    std::cerr << "[scene] loaded " << objects_.size() << " scene objects ("
              << ortho_w_ << "x" << ortho_h_ << ", ortho=" << is_ortho_ << ")\n";
    return true;
}

void Scene::set_parent(SceneObject& obj, SceneObject* parent) {
    for (const SceneObject* p = parent; p; p = p->parent)
        if (p == &obj) return; // in a circle
    obj.parent = parent;
}

void Scene::remove_object(SceneObject* obj) {
    removed_ = true;
    std::erase_if(live_, [&](const Live& l) { return l.to.obj == obj; });
    if (scripts_) scripts_->forget(obj);
    for (auto& o : objects_)
        if (o->parent == obj) o->parent = nullptr;
    std::erase_if(objects_, [&](const auto& o) { return o.get() == obj; });
}

SceneObject* Scene::add_object(const Json& oj) {
    objects_.push_back(std::make_unique<SceneObject>());
    SceneObject& obj = *objects_.back();
    obj.handle = next_handle_++;
    obj.id = oj["id"].as_int(0);
    obj.name = oj["name"].as_string();
    obj.config = oj;
    obj.size = oj["size"].as_vec2(glm::vec2(0.0f));
    obj.solid = oj["solid"].as_bool(true);
    obj.color_blend_mode = oj["colorBlendMode"].as_int(0);
    obj.copy_background = oj["copybackground"].as_bool(false);
    const auto linked = [&](std::initializer_list<const char*> names) {
        for (const char* p : names) link(oj[p], {Target::Kind::Layer, &obj, 0, 0, p});
    };
    linked({"visible", "origin", "angles", "scale", "color", "alpha", "brightness", "parallaxDepth", "alignment"});

    // Determine object kind: particle / image / text / sound
    if (oj["particle"].is_string() && !oj["particle"].as_string().empty()) {
        obj.kind = SceneObject::Kind::Particle;
        const auto& io = oj["instanceoverride"];
        ParticleInstanceOverride ov;
        if (io.has("count")) ov.count_mul = resolve_binding(parse_binding(io["count"])).as_float(1.0f);
        obj.particle_sys = std::make_unique<ParticleSystem>();
        if (!obj.particle_sys->load(vfs_, *tex_cache_, *shader_cache_, oj["particle"].as_string(), ov, user_props_)) {
            remove_object(&obj);
            return nullptr;
        }
        for (const auto& [k, v] : io.as_object()) link(v, {Target::Kind::Particles, &obj, 0, 0, k});
    } else if (oj.has("text")) {
        obj.kind = SceneObject::Kind::Text;
        obj.font = "systemfont_consolas";
        obj.text_ellipsis = oj["limituseellipsis"].as_bool(false);
        linked({"font", "pointsize", "horizontalalign", "verticalalign", "text", "opaquebackground", "backgroundcolor", "padding", "anchor"});
        if (oj["limitwidth"].as_bool(false)) linked({"maxwidth"});
        if (oj["limitrows"].as_bool(false)) linked({"maxrows"});
    } else if (oj["image"].is_string() && !oj["image"].as_string().empty()) {
        obj.kind = SceneObject::Kind::Image;
        load_image_object(obj, oj);
    } else if (oj.has("sound")) {
        obj.kind = SceneObject::Kind::Sound;
        obj.sound_loops = oj["playbackmode"].as_string("loop") == "loop";
        linked({"volume"});
    } else {
        // Only holds others (and, for now, models and lights)
        obj.kind = SceneObject::Kind::Group;
    }
    return &obj;
}

void Scene::load_image_object(SceneObject& obj, const Json& oj) {
    // One that cannot be drawn may still hold others
    auto leave_out = [&] { obj.kind = SceneObject::Kind::Group; };
    std::string model_path = oj["image"].as_string();
    auto mtxt = vfs_.read_text(model_path);
    if (!mtxt) { leave_out(); return; }
    Json model_j = Json::parse(*mtxt);
    if (model_j["fullscreen"].as_bool(false)) obj.fullscreen = true;
    obj.passthrough = model_j["passthrough"].as_bool(false);
    if (obj.passthrough && obj.fullscreen) obj.copy_background = true;

    std::string mat_path = model_j["material"].as_string();
    auto mat_txt = vfs_.read_text(mat_path);
    if (!mat_txt) { leave_out(); return; }
    Json mat_j = Json::parse(*mat_txt);
    const auto& passes = mat_j["passes"].as_array();
    if (passes.empty()) { leave_out(); return; }

    const auto& pass0 = passes[0];
    std::string shader_name = pass0["shader"].as_string("genericimage4");
    obj.blending = pass0["blending"].as_string("translucent");

    std::map<std::string, int> combos;
    for (const auto& [ck, cv] : pass0["combos"].as_object()) {
        combos[ck] = cv.as_int(0);
    }
    if (obj.color_blend_mode > 0) {
        combos["BLENDMODE"] = obj.color_blend_mode;
    }
    if (is_ortho_) combos["SCENE_ORTHO"] = 1;

    for (const auto& tj : pass0["textures"].as_array()) {
        if (tj.is_string() && !tj.as_string().empty() && tj.as_string() != "_rt_FullFrameBuffer") {
            obj.textures.push_back(tex_cache_->load(tj.as_string()));
        } else {
            obj.textures.push_back(nullptr);
        }
    }

    const auto& user_tex = pass0["usertextures"].as_array();
    for (size_t ti = 0; ti < user_tex.size(); ++ti) {
        if (user_tex[ti]["name"].as_string().rfind("$media", 0) != 0) continue;
        if (obj.textures.size() <= ti) obj.textures.resize(ti + 1, nullptr);
        obj.covers[ti] = obj.textures[ti];
    }

    for (const auto& [uk, uv] : pass0["constantshadervalues"].as_object()) {
        obj.material_constants[uk] = uv.typed();
    }
    for (const auto& [upk, mk] : pass0["usershadervalues"].as_object()) {
        if (mk.is_string()) {
            obj.user_shader_values[upk] = mk.as_string();
            auto it = user_props_.find(upk);
            if (it != user_props_.end()) obj.material_constants[mk.as_string()] = it->second;
        }
    }

    if (!obj.textures.empty() && obj.textures[0]) {
        Texture* t0 = obj.textures[0];
        combos["TEX0FORMAT"] = static_cast<int>(t0->format);
        if (t0->is_spritesheet && !t0->frames.empty()) {
            combos["SPRITESHEET"] = 1;
            obj.animated_sprite = true;
        }
        if (obj.size.x <= 0.0f || obj.size.y <= 0.0f) {
            obj.size = glm::vec2(model_j["width"].as_float(static_cast<float>(t0->img_width)),
                                 model_j["height"].as_float(static_cast<float>(t0->img_height)));
        }
    }

    if (std::string mdl = model_j["puppet"].as_string(); !mdl.empty()) {
        auto data = vfs_.read_bytes(mdl);
        auto puppet = std::make_unique<Puppet>();
        if (data && puppet->load(*data, mdl)) {
            combos["SKINNING"] = 1;
            combos["BONECOUNT"] = puppet->bone_count();
            obj.puppet = std::move(puppet);
            for (const auto& lj : oj["animationlayers"].as_array()) {
                PuppetLayer l;
                l.uid = next_handle_++;
                l.name = lj["name"].as_string();
                l.animation = lj["animation"].as_int();
                l.additive = lj["additive"].as_bool(false);
                obj.puppet_layers.push_back(l);
                for (const char* p : {"visible", "blend", "rate"}) link(lj[p], {Target::Kind::Animation, &obj, l.uid, 0, p});
            }
        } else {
            // Its picture is only the cut parts side by side: nothing
            // is better than that
            std::cerr << "[scene] left out: " << obj.name << "\n";
            leave_out();
            return;
        }
    }

    std::set<int> bound;
    for (size_t ti = 0; ti < obj.textures.size(); ++ti) {
        if (obj.textures[ti]) bound.insert(static_cast<int>(ti));
    }
    obj.shader = shader_cache_->get(shader_name, combos, bound);
    if (!obj.shader) {
        ++no_shader_;
        leave_out();
        return;
    }

    load_effects(obj, oj);
}

void Scene::load_effects(SceneObject& obj, const Json& oj) {
    // Parse optional multi-pass effects chain on this image object
    for (const auto& fxj : oj["effects"].as_array()) {
        if (!fxj.is_object()) continue;
        ImageEffect fx;
        fx.name = fxj["name"].as_string();
        // Its values are linked once it is in its place
        std::vector<std::pair<const Json*, Target>> values;
        const int at = static_cast<int>(obj.effects.size());

        std::string fx_file = fxj["file"].as_string();
        auto fx_txt = vfs_.read_text(fx_file);
        if (!fx_txt) continue;
        // Register the effect's directory so its materials/ and shaders/ resolve via VFS
        if (auto fx_loc = vfs_.locate(fx_file); fx_loc && fx_loc->offset == 0) {
            vfs_.add_extra_dir(fx_loc->disk_path.parent_path());
        }
        Json fx_def = Json::parse(*fx_txt);
        const auto& def_passes = fx_def["passes"].as_array();
        const auto& ov_passes = fxj["passes"].as_array();

        for (const auto& fj : fx_def["fbos"].as_array()) {
            EffectBuffer buf;
            buf.name = fj["name"].as_string();
            buf.format = fj["format"].as_string("rgba_backbuffer");
            buf.scale = std::max(0.01f, fj["scale"].as_float(1.0f));
            buf.width = fj["width"].as_int(0);
            buf.height = fj["height"].as_int(0);
            buf.fit = fj["fit"].as_int(0);
            buf.unique = fj["unique"].as_bool(false);
            buf.repeat = fj["uvs"].as_string() == "repeat";
            fx.buffers.push_back(std::move(buf));
        }

        bool whole = true;
        for (size_t pi = 0; pi < def_passes.size(); ++pi) {
            EffectPass ep;
            ep.target = def_passes[pi]["target"].as_string();
            if (def_passes[pi].has("command")) {
                ep.command = def_passes[pi]["command"].as_string();
                ep.source = def_passes[pi]["source"].as_string();
                fx.passes.push_back(std::move(ep));
                continue;
            }
            for (const auto& bj : def_passes[pi]["bind"].as_array()) {
                const int slot = bj["index"].as_int(0);
                if (slot >= 0 && slot < 8) ep.binds[slot] = bj["name"].as_string();
            }
            std::string pmat_path = def_passes[pi]["material"].as_string();
            auto pm_txt = vfs_.read_text(pmat_path);
            if (!pm_txt) { whole = false; break; }
            Json pm_j = Json::parse(*pm_txt);
            const auto& pm_passes = pm_j["passes"].as_array();
            if (pm_passes.empty()) { whole = false; break; }

            const auto& base_p = pm_passes[0];
            std::string pshader = base_p["shader"].as_string();
            ep.blending = base_p["blending"].as_string("normal");

            std::map<std::string, int> pcombos;
            for (const auto& [ck, cv] : base_p["combos"].as_object()) pcombos[ck] = cv.as_int(0);
            for (const auto& [uk, uv] : base_p["constantshadervalues"].as_object()) ep.constants[uk] = uv.typed();

            std::vector<std::string> tex_names;
            for (const auto& t : base_p["textures"].as_array()) {
                tex_names.push_back(t.is_string() ? t.as_string() : "");
            }

            // Apply scene-level overrides for this effect pass
            if (pi < ov_passes.size() && ov_passes[pi].is_object()) {
                const auto& ovp = ov_passes[pi];
                for (const auto& [ck, cv] : ovp["combos"].as_object()) pcombos[ck] = cv.as_int(0);
                for (const auto& [uk, uv] : ovp["constantshadervalues"].as_object()) {
                    ep.constants[uk] = Json();
                    values.push_back({&uv, {Target::Kind::Material, &obj, at, static_cast<int>(fx.passes.size()), uk}});
                }
                const auto& ovt = ovp["textures"].as_array();
                if (ovt.size() > tex_names.size()) tex_names.resize(ovt.size());
                for (size_t ti = 0; ti < ovt.size(); ++ti) {
                    if (ovt[ti].is_string() && !ovt[ti].as_string().empty()) {
                        tex_names[ti] = ovt[ti].as_string();
                    }
                }
            }

            if (tex_names.size() > 8) tex_names.resize(8);
            ep.textures.resize(tex_names.size(), nullptr);
            for (size_t ti = 0; ti < tex_names.size(); ++ti) {
                if (tex_names[ti].empty()) continue;
                const bool own = std::any_of(fx.buffers.begin(), fx.buffers.end(), [&](const auto& f) { return f.name == tex_names[ti]; });
                if (own || tex_names[ti].rfind("_rt_", 0) == 0) ep.binds[static_cast<int>(ti)] = tex_names[ti];
                else ep.textures[ti] = tex_cache_->load(tex_names[ti]);
            }

            std::set<int> bound;
            for (size_t ti = 0; ti < ep.textures.size(); ++ti) {
                if (ep.textures[ti]) bound.insert(static_cast<int>(ti));
            }
            for (const auto& [slot, name] : ep.binds) bound.insert(slot);
            ep.shader = shader_cache_->get(pshader, pcombos, bound);
            if (!ep.shader) { whole = false; break; }
            // What the shader names for the slots nothing fills
            for (const auto& [slot, name] : ep.shader->default_textures) {
                if (slot <= 0 || slot >= 8 || bound.count(slot) || name.empty()) continue;
                if (ep.shader->loc("g_Texture" + std::to_string(slot)) < 0) continue;
                if (name.rfind("_rt_", 0) == 0) { ep.binds[slot] = name; continue; }
                if (ep.textures.size() <= static_cast<size_t>(slot)) ep.textures.resize(static_cast<size_t>(slot) + 1, nullptr);
                ep.textures[static_cast<size_t>(slot)] = tex_cache_->load(name);
            }
            fx.passes.push_back(std::move(ep));
        }
        // Half an effect draws nonsense
        if (!whole) {
            std::cerr << "[scene] effect left out: " << fx_file << " on " << obj.name << "\n";
            continue;
        }

        if (fx.passes.empty()) continue;
        obj.effects.push_back(std::move(fx));
        link(fxj["visible"], {Target::Kind::Effect, &obj, at, 0, "visible"});
        for (const auto& [j, t] : values) link(*j, t);
    }
}

void Scene::ensure_common_gl() {
    if (quad_vao_ != 0) return;

    // Unit centered quad (-0.5..+0.5) with top-left UV (0,0) and bottom-right UV (1,1)
    // Dynamic UVs per object are handled via VBO subdata or scaled in shader
    static const float kQuadVerts[] = {
        // x,     y,     z,    u,    v
        -0.5f,  0.5f, 0.0f, 0.0f, 0.0f,
         0.5f,  0.5f, 0.0f, 1.0f, 0.0f,
         0.5f, -0.5f, 0.0f, 1.0f, 1.0f,
        -0.5f,  0.5f, 0.0f, 0.0f, 0.0f,
         0.5f, -0.5f, 0.0f, 1.0f, 1.0f,
        -0.5f, -0.5f, 0.0f, 0.0f, 1.0f,
    };

    glGenVertexArrays(1, &quad_vao_);
    glGenBuffers(1, &quad_vbo_);
    glBindVertexArray(quad_vao_);
    glBindBuffer(GL_ARRAY_BUFFER, quad_vbo_);
    glBufferData(GL_ARRAY_BUFFER, sizeof(kQuadVerts), kQuadVerts, GL_DYNAMIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 5 * sizeof(float), reinterpret_cast<void*>(0));
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 5 * sizeof(float), reinterpret_cast<void*>(3 * sizeof(float)));
    glBindVertexArray(0);

    glGenVertexArrays(1, &dummy_vao_);

    // Fullscreen triangle vertex shader
    static const char* kFullVS = R"GLSL(
#version 330 core
out vec2 v_uv;
void main() {
    vec2 pos[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
    vec2 uv[3]  = vec2[3](vec2(0.0, 0.0),   vec2(2.0, 0.0),  vec2(0.0, 2.0));
    gl_Position = vec4(pos[gl_VertexID], 0.0, 1.0);
    v_uv = uv[gl_VertexID];
}
)GLSL";

    static const char* kBlitFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_tex;
void main() {
    fragColor = texture(u_tex, v_uv);
}
)GLSL";

    // Aspect-preserving PreserveAspectCrop blit for direct video/image mode
    static const char* kCoverFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_tex;
uniform vec2 u_scale;
uniform vec2 u_offset;
void main() {
    // Flip Y because video/image row 0 is top while v_uv.y=0 is bottom
    vec2 uv = vec2(v_uv.x, 1.0 - v_uv.y);
    uv = uv * u_scale + u_offset;
    fragColor = texture(u_tex, uv);
}
)GLSL";

    static const char* kTextVS = R"GLSL(
#version 330 core
in vec3 a_Position;
in vec2 a_TexCoord;
out vec2 v_uv;
uniform mat4 u_mvp;
void main() {
    gl_Position = u_mvp * vec4(a_Position, 1.0);
    v_uv = a_TexCoord;
}
)GLSL";

    static const char* kTextFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_tex;
uniform vec4 u_color;
void main() {
    vec4 t = texture(u_tex, v_uv);
    fragColor = vec4(t.rgb * u_color.rgb, t.a * u_color.a);
}
)GLSL";

    // What is behind a layer, as that layer's picture (its top in row 0)
    static const char* kGrabVS = R"GLSL(
#version 330 core
in vec3 a_Position;
in vec2 a_TexCoord;
out vec3 v_screen;
uniform mat4 u_mvp;
void main() {
    gl_Position = vec4(a_TexCoord * 2.0 - 1.0, 0.0, 1.0);
    v_screen = (u_mvp * vec4(a_Position, 1.0)).xyw;
}
)GLSL";

    static const char* kGrabFS = R"GLSL(
#version 330 core
in vec3 v_screen;
out vec4 fragColor;
uniform sampler2D u_tex;
void main() {
    fragColor = texture(u_tex, v_screen.xy / v_screen.z * 0.5 + 0.5);
}
)GLSL";

    static const char* kBloomExtractFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_tex;
uniform float u_threshold;
void main() {
    vec3 c = texture(u_tex, v_uv).rgb;
    float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
    float k = max(0.0, lum - u_threshold) / max(lum, 0.001);
    fragColor = vec4(c * k, 1.0);
}
)GLSL";

    static const char* kBloomBlurFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_tex;
uniform vec2 u_dir;
void main() {
    float w[5] = float[5](0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216);
    vec3 sum = texture(u_tex, v_uv).rgb * w[0];
    for (int i = 1; i < 5; ++i) {
        vec2 off = u_dir * float(i);
        sum += texture(u_tex, v_uv + off).rgb * w[i];
        sum += texture(u_tex, v_uv - off).rgb * w[i];
    }
    fragColor = vec4(sum, 1.0);
}
)GLSL";

    static const char* kBloomAddFS = R"GLSL(
#version 330 core
in vec2 v_uv;
out vec4 fragColor;
uniform sampler2D u_scene;
uniform sampler2D u_bloom;
uniform float u_strength;
void main() {
    vec3 s = texture(u_scene, v_uv).rgb;
    vec3 b = texture(u_bloom, v_uv).rgb;
    fragColor = vec4(s + b * u_strength, 1.0);
}
)GLSL";

    blit_prog_ = link_glsl(kFullVS, kBlitFS);
    cover_prog_ = link_glsl(kFullVS, kCoverFS);
    text_prog_ = link_glsl(kTextVS, kTextFS);
    grab_prog_ = link_glsl(kGrabVS, kGrabFS);
    bloom_extract_prog_ = link_glsl(kFullVS, kBloomExtractFS);
    bloom_blur_prog_ = link_glsl(kFullVS, kBloomBlurFS);
    bloom_add_prog_ = link_glsl(kFullVS, kBloomAddFS);
}

void Scene::ensure_fbos(int w, int h) {
    if (fbo_w_ == w && fbo_h_ == h && main_fbo_ != 0) return;
    fbo_w_ = w;
    fbo_h_ = h;
    create_fbo_target(main_fbo_, main_tex_, w, h);
    create_fbo_target(copy_fbo_, copy_tex_, w, h);
    int bw = std::max(1, w / 4);
    int bh = std::max(1, h / 4);
    create_fbo_target(bloom_fbo_[0], bloom_tex_[0], bw, bh);
    create_fbo_target(bloom_fbo_[1], bloom_tex_[1], bw, bh);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

bool Scene::uses_cursor() const {
    if (mode_ != Mode::Scene) return false;
    if (parallax_enabled_ || (scripts_ && scripts_->wants_cursor())) return true;
    return std::any_of(objects_.begin(), objects_.end(), [](const auto& o) { return o->particle_sys && o->particle_sys->uses_mouse(); });
}

std::vector<std::string> Scene::wants() const {
    std::vector<std::string> w;
    if (mode_ != Mode::Scene) return w;
    const bool cover = std::any_of(objects_.begin(), objects_.end(), [](const auto& o) { return !o->covers.empty(); });
    if (cover || (scripts_ && scripts_->wants_media())) w.push_back("media");
    if (scripts_ && scripts_->wants_button()) w.push_back("button");
    return w;
}

std::string Scene::video_decoders() const {
    if (direct_video_) return direct_video_->decoder_name();
    return tex_cache_ ? tex_cache_->video_decoders() : std::string();
}

int Scene::wake_fd() const {
    return (mode_ == Mode::Video && direct_video_) ? direct_video_->frame_fd() : -1;
}

bool Scene::update(float dt) {
    if (paused_ || mode_ == Mode::None) return false;
    dt = std::clamp(dt, 0.0f, 0.1f) * speed_;
    time_sec_ += dt;
    frame_dt_ = dt;

    if (mode_ == Mode::Video) {
        return direct_video_ && direct_video_->update_gl();
    }
    if (mode_ != Mode::Scene) return false;

    // Update any embedded video-in-TEX decoders
    if (tex_cache_) tex_cache_->update_videos();

    // Smooth parallax cursor (convert top-left [0,1] -> bottom-left [-0.5, +0.5])
    glm::vec2 target(raw_cursor_.x - 0.5f, (1.0f - raw_cursor_.y) - 0.5f);
    float smooth_k = 1.0f - std::exp(-dt / std::max(0.01f, parallax_delay_));
    smooth_cursor_ += (target - smooth_cursor_) * smooth_k;

    // Bones first: scripts move them on from where the animations put them
    for (auto& o : objects_)
        if (o->puppet) o->puppet->advance(o->puppet_layers, dt);
    if (cover_loading_.valid() && cover_loading_.wait_for(std::chrono::seconds(0)) == std::future_status::ready) {
        cover_ = cover_loading_.get();
        put_covers();
        if (scripts_) scripts_->cover(cover_);
    }
    if (scripts_) scripts_->frame(dt);
    sweep_textures(dt);

    const glm::vec3 cursor = cursor_world();
    for (size_t i = 0; i < objects_.size(); ++i) {
        auto& obj = *objects_[i];
        if (obj.kind == SceneObject::Kind::Image && obj.animated_sprite) {
            if (obj.sprite_playing) obj.sprite_time += dt * obj.sprite_rate;
        } else if (obj.kind == SceneObject::Kind::Particle && obj.particle_sys && shown(obj)) {
            // Convert world cursor to particle local space
            const glm::mat4 world = world_matrix(obj);
            glm::vec3 local_cursor = cursor - glm::vec3(world[3]);
            const glm::mat2 flat(world);
            if (std::abs(glm::determinant(flat)) > 1e-8f) {
                const glm::vec2 l = glm::inverse(flat) * glm::vec2(local_cursor);
                local_cursor.x = l.x;
                local_cursor.y = l.y;
            }
            obj.particle_sys->update(dt, local_cursor);
        }
    }
    return true;
}

void Scene::render(int fb_width, int fb_height) {
    screen_w_ = std::max(1, fb_width);
    screen_h_ = std::max(1, fb_height);
    if (fb_width <= 0 || fb_height <= 0 || mode_ == Mode::None) return;
    ensure_common_gl();

    if (mode_ == Mode::Video) {
        if (direct_video_) {
            // The frame was uploaded in update(): every monitor draws the same one
            if (direct_video_->texture() == 0) direct_video_->update_gl();
            if (direct_video_->texture() != 0) {
                render_video_or_image(fb_width, fb_height, direct_video_->texture(),
                                      direct_video_->width(), direct_video_->height());
                return;
            }
        }
        glViewport(0, 0, fb_width, fb_height);
        glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        return;
    }

    if (mode_ == Mode::Image) {
        if (direct_image_) {
            render_video_or_image(fb_width, fb_height, direct_image_->gl_id(),
                                  direct_image_->img_width, direct_image_->img_height);
        }
        return;
    }

    render_scene(fb_width, fb_height);
}

void Scene::render_video_or_image(int fb_w, int fb_h, GLuint tex_id, int tex_w, int tex_h) {
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, fb_w, fb_h);
    glDisable(GL_BLEND);
    glDisable(GL_DEPTH_TEST);

    // Where the picture lands (may be larger than the screen), then the part
    // of it that shows: that part of the texture, drawn into that viewport
    const float fw = static_cast<float>(fb_w), fh = static_cast<float>(fb_h);
    const float tw = static_cast<float>(std::max(1, tex_w)), th = static_cast<float>(std::max(1, tex_h));
    float dw = fw, dh = fh;
    if (fit_ == Fit::Fill || fit_ == Fit::Fit) {
        float s = fit_ == Fit::Fill ? std::max(fw / tw, fh / th) : std::min(fw / tw, fh / th);
        dw = tw * s;
        dh = th * s;
    } else if (fit_ == Fit::Center) {
        dw = tw;
        dh = th;
    }
    const float dx = (fw - dw) * 0.5f, dy = (fh - dh) * 0.5f;
    const float vx0 = std::max(0.0f, dx), vx1 = std::min(fw, dx + dw);
    const float vy0 = std::max(0.0f, dy), vy1 = std::min(fh, dy + dh);
    glm::vec2 uv_scale((vx1 - vx0) / dw, (vy1 - vy0) / dh);
    glm::vec2 uv_off((vx0 - dx) / dw, (vy0 - dy) / dh);

    if (vx0 > 0.0f || vy0 > 0.0f) {
        // Bars around a picture smaller than the screen
        glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    glViewport(static_cast<GLint>(vx0 + 0.5f), static_cast<GLint>(vy0 + 0.5f),
               static_cast<GLsizei>(vx1 - vx0 + 0.5f), static_cast<GLsizei>(vy1 - vy0 + 0.5f));

    glUseProgram(cover_prog_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, tex_id);
    glUniform1i(glGetUniformLocation(cover_prog_, "u_tex"), 0);
    glUniform2fv(glGetUniformLocation(cover_prog_, "u_scale"), 1, glm::value_ptr(uv_scale));
    glUniform2fv(glGetUniformLocation(cover_prog_, "u_offset"), 1, glm::value_ptr(uv_off));

    glBindVertexArray(dummy_vao_);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glBindVertexArray(0);
}

void Scene::render_scene(int fb_w, int fb_h) {
    ensure_fbos(fb_w, fb_h);

    // Buffers nothing asked for in a while (another monitor or scale, a layer
    // turned off) are given back
    ++frame_;
    for (auto it = targets_.begin(); it != targets_.end();) {
        if (frame_ - it->second.used < 600) { ++it; continue; }
        glDeleteFramebuffers(1, &it->second.fbo);
        glDeleteTextures(1, &it->second.tex);
        it = targets_.erase(it);
    }

    glBindFramebuffer(GL_FRAMEBUFFER, main_fbo_);
    glViewport(0, 0, fb_w, fb_h);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);

    if (clear_enabled_) {
        glClearColor(clear_color_.r, clear_color_.g, clear_color_.b, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
    }

    // Build camera matrices
    glm::mat4 proj(1.0f);
    glm::mat4 view(1.0f);
    glm::vec3 eye_pos(ortho_w_ * 0.5f, ortho_h_ * 0.5f, 1.0f);

    float screen_aspect = static_cast<float>(fb_w) / static_cast<float>(fb_h);
    if (is_ortho_) {
        const glm::vec2 vis = view_size(screen_aspect), off = shake();
        proj = glm::ortho(-vis.x * 0.5f, vis.x * 0.5f, -vis.y * 0.5f, vis.y * 0.5f, -10000.0f, 10000.0f);
        view = glm::translate(glm::mat4(1.0f),
                              glm::vec3(-ortho_w_ * 0.5f + off.x, -ortho_h_ * 0.5f + off.y, 0.0f));
    } else {
        proj = glm::perspective(glm::radians(cam_fov_), screen_aspect, cam_near_, cam_far_);
        view = glm::lookAt(cam_eye_, cam_center_, cam_up_);
        eye_pos = cam_eye_;
    }

    // Draw objects in scene order
    for (auto& o : objects_) {
        auto& obj = *o;
        if (!shown(obj)) continue;

        if (obj.kind == SceneObject::Kind::Image) {
            draw_image_object(obj, view, proj, fb_w, fb_h);
        } else if (obj.kind == SceneObject::Kind::Particle && obj.particle_sys) {
            const glm::mat4 model = placed(obj);
            obj.particle_sys->render(model, view, proj, eye_pos, static_cast<float>(time_sec_), obj.alpha);
        } else if (obj.kind == SceneObject::Kind::Text) {
            draw_text_object(obj, view, proj);
        }
    }

    if (bloom_enabled_ && bloom_strength_ > 0.001f) {
        apply_bloom(fb_w, fb_h);
    } else {
        blit_tex_to_screen(main_tex_, fb_w, fb_h);
    }
}

bool Scene::shown(const SceneObject& obj) const {
    for (const SceneObject* o = &obj; o; o = o->parent)
        if (!o->visible) return false;
    return true;
}

glm::mat4 Scene::world_matrix(const SceneObject& obj) const {
    const glm::mat4 own = glm::translate(glm::mat4(1.0f), obj.origin) * make_euler_xyz(obj.angles) * glm::scale(glm::mat4(1.0f), obj.scale);
    return obj.parent ? world_matrix(*obj.parent) * own : own;
}

glm::mat4 Scene::placed(const SceneObject& obj) const {
    glm::mat4 m = world_matrix(obj);
    if (parallax_enabled_) {
        // What is inside another moves along with it
        const SceneObject* top = &obj;
        while (top->parent) top = top->parent;
        const glm::vec2 k = smooth_cursor_ * glm::vec2(ortho_w_, ortho_h_) * 0.15f * parallax_amount_ * parallax_mouse_inf_ * top->parallax_depth;
        m[3].x += k.x;
        m[3].y += k.y;
    }
    return m;
}

Scene::Pooled& Scene::target(int w, int h, GLint format, int slot, int owner, bool repeat) {
    Pooled& t = targets_[{w, h, format, slot, owner}];
    if (!t.fbo) {
        t.w = w;
        t.h = h;
        create_fbo_target(t.fbo, t.tex, w, h, format, repeat);
        glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    t.used = frame_;
    return t;
}

// A rectangle around the center with the picture's top (v = 0) at its top
void Scene::draw_quad(float hx, float hy, float u_max, float v_max) {
    const float verts[] = {
        -hx,  hy, 0.0f, 0.0f,  0.0f,
         hx,  hy, 0.0f, u_max, 0.0f,
         hx, -hy, 0.0f, u_max, v_max,
        -hx,  hy, 0.0f, 0.0f,  0.0f,
         hx, -hy, 0.0f, u_max, v_max,
        -hx, -hy, 0.0f, 0.0f,  v_max,
    };
    glBindBuffer(GL_ARRAY_BUFFER, quad_vbo_);
    glBufferSubData(GL_ARRAY_BUFFER, 0, sizeof(verts), verts);
    glBindVertexArray(quad_vao_);
    glDrawArrays(GL_TRIANGLES, 0, 6);
    glBindVertexArray(0);
}

void Scene::draw_texture(GLuint tex, const glm::mat4& mvp, const glm::vec2& half, const glm::vec2& uv_max, const glm::vec4& color) {
    glUseProgram(text_prog_);
    glUniformMatrix4fv(glGetUniformLocation(text_prog_, "u_mvp"), 1, GL_FALSE, glm::value_ptr(mvp));
    glUniform4fv(glGetUniformLocation(text_prog_, "u_color"), 1, glm::value_ptr(color));
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, tex);
    glUniform1i(glGetUniformLocation(text_prog_, "u_tex"), 0);
    draw_quad(half.x, half.y, uv_max.x, uv_max.y);
}

void Scene::set_common_uniforms(const CompiledShader& sh, const std::map<std::string, Json>& constants, int fb_w, int fb_h) {
    sh.set_float("g_Time", static_cast<float>(time_sec_));
    sh.set_float("g_Frametime", frame_dt_);
    sh.set_vec3("g_Screen", glm::vec3(fb_w, fb_h, static_cast<float>(fb_w) / static_cast<float>(fb_h)));
    sh.set_vec2("g_TexelSize", glm::vec2(1.0f / static_cast<float>(fb_w), 1.0f / static_cast<float>(fb_h)));
    sh.set_vec2("g_TexelSizeHalf", glm::vec2(0.5f / static_cast<float>(fb_w), 0.5f / static_cast<float>(fb_h)));
    for (const auto& [un, um] : sh.uniforms) {
        if (!um.default_val.is_null() && um.type != "sampler2D") sh.apply_json_uniform(un, um.default_val);
    }
    for (const auto& [mk, val] : constants) {
        auto it = sh.material_to_uniform.find(to_lower_str(mk));
        if (it != sh.material_to_uniform.end()) sh.apply_json_uniform(it->second, val);
    }
}

// Puts a layer's picture through its effects. Every buffer here has the
// picture's top in row 0, as its texture has, so the masks painted over it fit
// `view_size`: its size in the scene, which shaders are told; `w`, `h`: the
// pixels it is drawn with
GLuint Scene::run_effects(SceneObject& obj, GLuint picture, bool raw, int w, int h, const glm::vec2& view_size, const glm::mat4& model, int fb_w, int fb_h) {
    const Texture* t0 = obj.textures.empty() ? nullptr : obj.textures[0];
    Pooled* pair[2] = {&target(w, h, GL_RGBA8, -1, 0), &target(w, h, GL_RGBA8, -2, 0)};
    int next = picture == pair[0]->tex ? 1 : 0;

    struct Named { Pooled* t; glm::vec2 size; };
    for (size_t fi = 0; fi < obj.effects.size(); ++fi) {
        const ImageEffect& fx = obj.effects[fi];
        if (!fx.visible) continue;

        std::map<std::string, Named> named;
        for (size_t bi = 0; bi < fx.buffers.size(); ++bi) {
            const EffectBuffer& b = fx.buffers[bi];
            auto scaled = [&](const glm::vec2& of) {
                if (b.width > 0 && b.height > 0) return glm::vec2(b.width, b.height);
                if (b.fit > 0) return of * std::min(1.0f, static_cast<float>(b.fit) / std::max(of.x, of.y));
                return of / b.scale;
            };
            const glm::vec2 px = glm::max(glm::vec2(1.0f), glm::floor(scaled(glm::vec2(w, h))));
            // One that keeps its picture from frame to frame is this layer's alone
            const int owner = b.unique ? obj.handle * 64 + static_cast<int>(fi) : 0;
            named[b.name] = {&target(static_cast<int>(px.x), static_cast<int>(px.y), buffer_format(b.format), static_cast<int>(bi) + (b.repeat ? 64 : 0), owner, b.repeat),
                             glm::max(glm::vec2(1.0f), scaled(view_size))};
        }

        for (const EffectPass& pass : fx.passes) {
            auto to = named.find(pass.target);
            if (!pass.command.empty()) {
                auto from = named.find(pass.source);
                if (to == named.end() || (from == named.end() && pass.source != "previous")) continue;
                if (pass.command == "swap" && from != named.end()) {
                    std::swap(from->second.t->fbo, to->second.t->fbo);
                    std::swap(from->second.t->tex, to->second.t->tex);
                } else if (pass.command == "copy") {
                    glBindFramebuffer(GL_FRAMEBUFFER, to->second.t->fbo);
                    glViewport(0, 0, to->second.t->w, to->second.t->h);
                    glDisable(GL_BLEND);
                    draw_texture(from == named.end() ? picture : from->second.t->tex, glm::scale(glm::mat4(1.0f), glm::vec3(1.0f, -1.0f, 1.0f)),
                                 glm::vec2(1.0f), glm::vec2(1.0f), glm::vec4(1.0f));
                }
                continue;
            }
            if (!pass.shader) continue;

            Pooled* dst = to != named.end() ? to->second.t : pair[next];
            glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
            glViewport(0, 0, dst->w, dst->h);
            glDisable(GL_BLEND);
            const CompiledShader& sh = *pass.shader;
            glUseProgram(sh.program);
            // Shaders use a_Position either as it is or through the matrix
            sh.set_mat4("g_ModelViewProjectionMatrix", glm::mat4(1.0f));
            sh.set_mat4("g_ModelMatrix", model);
            sh.set_mat4("g_LayerModelMatrix", model);
            sh.set_vec4("g_Texture0Rotation", glm::vec4(1, 0, 0, 1));
            sh.set_vec2("g_Texture0Translation", glm::vec2(0, 0));
            set_common_uniforms(sh, pass.constants, fb_w, fb_h);

            int slots = std::max(1, static_cast<int>(pass.textures.size()));
            if (!pass.binds.empty()) slots = std::max(slots, pass.binds.rbegin()->first + 1);
            for (int ti = 0; ti < slots; ++ti) {
                GLuint tid = tex_cache_->white()->gl_id();
                glm::vec4 size(1.0f);
                auto b = pass.binds.find(ti);
                const std::string name = b != pass.binds.end() ? b->second : "";
                if (auto n = named.find(name); n != named.end()) {
                    tid = n->second.t->tex;
                    size = glm::vec4(n->second.size, n->second.size);
                } else if (name == "_rt_FullFrameBuffer") {
                    tid = copy_tex_;
                    size = glm::vec4(fb_w, fb_h, fb_w, fb_h);
                } else if (name == "previous" || (ti == 0 && (pass.textures.empty() || !pass.textures[0]))) {
                    tid = picture;
                    size = raw && t0 ? glm::vec4(t0->tex_width, t0->tex_height, t0->img_width, t0->img_height) : glm::vec4(view_size, view_size);
                } else if (ti < static_cast<int>(pass.textures.size()) && pass.textures[static_cast<size_t>(ti)]) {
                    const Texture* t = pass.textures[static_cast<size_t>(ti)];
                    tid = t->gl_id();
                    size = glm::vec4(t->tex_width, t->tex_height, t->img_width, t->img_height);
                }
                glActiveTexture(GL_TEXTURE0 + static_cast<GLenum>(ti));
                glBindTexture(GL_TEXTURE_2D, tid);
                const std::string sname = "g_Texture" + std::to_string(ti);
                sh.set_int(sname, ti);
                sh.set_vec4(sname + "Resolution", size);
            }

            // Row 0 is the bottom for GL: turned over, so v = 0 lands there
            draw_quad(1.0f, -1.0f, 1.0f, 1.0f);
            if (to == named.end()) {
                picture = dst->tex;
                raw = false;
                next = 1 - next;
            }
        }
    }
    return picture;
}

// The layer's own shader over its rectangle or mesh
void Scene::draw_material(SceneObject& obj, GLuint picture, const glm::vec2& half, const glm::vec2& uv_max, const glm::mat4& mvp,
                          const glm::mat4& model, const glm::mat4& view_proj, int fb_w, int fb_h) {
    const CompiledShader& sh = *obj.shader;
    const Texture* t0 = obj.textures.empty() ? nullptr : obj.textures[0];
    glUseProgram(sh.program);
    sh.set_mat4("g_ModelViewProjectionMatrix", mvp);
    sh.set_mat4("g_ModelMatrix", model);
    sh.set_mat4("g_ViewProjectionMatrix", view_proj);
    sh.set_vec4("g_Color4", glm::vec4(obj.color * obj.brightness, obj.alpha));
    sh.set_float("g_Brightness", obj.brightness);
    sh.set_float("g_UserAlpha", obj.alpha);

    // Spritesheet UV transform for animated image layers
    if (obj.animated_sprite && t0 && !t0->frames.empty()) {
        const auto& fr = t0->frames[sprite_frame(obj)];
        float tw = static_cast<float>(std::max(1, t0->tex_width));
        float th = static_cast<float>(std::max(1, t0->tex_height));
        sh.set_vec2("g_Texture0Translation", glm::vec2(fr.x / tw, fr.y / th));
        sh.set_vec4("g_Texture0Rotation", glm::vec4(fr.width / tw, fr.width_y / th, fr.height_x / tw, fr.height / th));
    } else {
        sh.set_vec2("g_Texture0Translation", glm::vec2(0.0f, 0.0f));
        sh.set_vec4("g_Texture0Rotation", glm::vec4(1.0f, 0.0f, 0.0f, 1.0f));
    }
    set_common_uniforms(sh, obj.material_constants, fb_w, fb_h);

    for (size_t i = 0; i < obj.textures.size(); ++i) {
        const Texture* tex = obj.textures[i] ? obj.textures[i] : tex_cache_->white();
        glActiveTexture(GL_TEXTURE0 + static_cast<GLenum>(i));
        glBindTexture(GL_TEXTURE_2D, i == 0 && picture ? picture : tex->gl_id());
        std::string sn = "g_Texture" + std::to_string(i);
        sh.set_int(sn, static_cast<int>(i));
        sh.set_vec4(sn + "Resolution", glm::vec4(tex->tex_width, tex->tex_height, tex->img_width, tex->img_height));
    }
    // Blend modes read what is behind
    if (obj.color_blend_mode > 0) {
        glActiveTexture(GL_TEXTURE4);
        glBindTexture(GL_TEXTURE_2D, copy_tex_);
        sh.set_int("g_Texture4", 4);
    }

    if (obj.puppet) {
        const auto& bones = obj.puppet->pose();
        if (GLint l = sh.loc("g_Bones[0]"); l >= 0)
            glUniformMatrix4x3fv(l, static_cast<GLsizei>(bones.size()), GL_FALSE, glm::value_ptr(bones[0]));
        obj.puppet->draw(uv_max);
    } else {
        draw_quad(half.x, half.y, uv_max.x, uv_max.y);
    }
}

void Scene::draw_image_object(SceneObject& obj, const glm::mat4& view, const glm::mat4& proj, int fb_w, int fb_h) {
    if (!obj.shader) return;

    bool has_fx = false, reads_behind = obj.color_blend_mode > 0 || obj.copy_background || obj.passthrough;
    for (const auto& fx : obj.effects) {
        if (!fx.visible || fx.passes.empty()) continue;
        has_fx = true;
        for (const auto& pass : fx.passes)
            for (const auto& [slot, name] : pass.binds) reads_behind = reads_behind || name == "_rt_FullFrameBuffer";
    }
    // What is behind it, put through its effects: without any it changes nothing
    if (obj.passthrough && !has_fx) return;

    if (reads_behind) {
        glBindFramebuffer(GL_READ_FRAMEBUFFER, main_fbo_);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, copy_fbo_);
        glBlitFramebuffer(0, 0, fb_w, fb_h, 0, 0, fb_w, fb_h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
        glBindFramebuffer(GL_FRAMEBUFFER, main_fbo_);
    }

    // The corners are in pixels around the center, as a puppet's mesh: shaders
    // read a_Position as that
    const Texture* t0 = obj.textures.empty() ? nullptr : obj.textures[0];
    glm::vec2 half = obj.size * 0.5f;
    glm::mat4 model = placed(obj), mvp = proj * view * model;
    const bool whole_screen = obj.fullscreen && (obj.passthrough || !is_ortho_);
    if (whole_screen) {
        half = glm::vec2(1.0f);
        model = mvp = glm::mat4(1.0f);
    } else if (obj.fullscreen) {
        half = glm::vec2(ortho_w_, ortho_h_) * 0.5f;
        model = glm::translate(glm::mat4(1.0f), glm::vec3(half, 0.0f));
        mvp = proj * view * model;
    }

    // Texture padding UV ratio (e.g. 411x326 inside 512x512 POT texture)
    glm::vec2 uv_max(1.0f);
    if (t0 && t0->tex_width > 0 && t0->tex_height > 0 && !obj.animated_sprite) {
        uv_max = glm::vec2(static_cast<float>(t0->img_width) / static_cast<float>(t0->tex_width),
                           static_cast<float>(t0->img_height) / static_cast<float>(t0->tex_height));
    }

    GLuint picture = t0 ? t0->gl_id() : 0;
    if (has_fx) {
        // As many pixels as it takes on the screen, never more than it has.
        // In a few steps below the screen's size, so layers share buffers
        glm::vec2 size(fb_w, fb_h), px = size;
        if (!whole_screen) {
            size = obj.puppet || (t0 && !obj.animated_sprite) ? glm::vec2(t0->img_width, t0->img_height) : half * 2.0f;
            if (is_ortho_) {
                const float per = static_cast<float>(fb_h) / std::max(1.0f, ortho_h_) * std::max(1.0f, cam_zoom_);
                px = (obj.puppet ? size : half * 2.0f) * glm::vec2(glm::length(glm::vec3(model[0])), glm::length(glm::vec3(model[1]))) * per;
            }
            for (int c = 0; c < 2; ++c) {
                const float full = static_cast<float>(c ? fb_h : fb_w);
                if (px[c] <= full * 1.05f) px[c] = px[c] <= full * 0.25f ? full * 0.25f : px[c] <= full * 0.5f ? full * 0.5f : full;
                else px[c] = std::min(px[c], std::max(full, size[c]));
            }
        }
        const int w = std::clamp(static_cast<int>(std::ceil(px.x)), 1, 8192), h = std::clamp(static_cast<int>(std::ceil(px.y)), 1, 8192);
        const glm::mat4 turned = glm::scale(glm::mat4(1.0f), glm::vec3(1.0f / half.x, -1.0f / half.y, 1.0f));

        // Layers without a picture of their own to start from: what is behind,
        // or what their shader draws (a color, one frame of a sheet)
        const bool own_shader = !obj.passthrough && !obj.puppet && obj.color_blend_mode == 0 && (!t0 || obj.animated_sprite);
        bool raw = true;
        if (obj.passthrough || own_shader || uv_max != glm::vec2(1.0f)) {
            Pooled& t = target(w, h, GL_RGBA8, -1, 0);
            glBindFramebuffer(GL_FRAMEBUFFER, t.fbo);
            glViewport(0, 0, w, h);
            glDisable(GL_BLEND);
            if (obj.passthrough) {
                glUseProgram(grab_prog_);
                glUniformMatrix4fv(glGetUniformLocation(grab_prog_, "u_mvp"), 1, GL_FALSE, glm::value_ptr(mvp));
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, copy_tex_);
                glUniform1i(glGetUniformLocation(grab_prog_, "u_tex"), 0);
                draw_quad(half.x, half.y, 1.0f, 1.0f);
            } else if (own_shader) {
                draw_material(obj, 0, half, uv_max, turned, model, proj * view, fb_w, fb_h);
            } else {
                draw_texture(picture, turned, half, uv_max, glm::vec4(1.0f));
            }
            picture = t.tex;
            raw = false;
            uv_max = glm::vec2(1.0f);
        }
        picture = run_effects(obj, picture, raw, w, h, size, model, fb_w, fb_h);

        glBindFramebuffer(GL_FRAMEBUFFER, main_fbo_);
        glViewport(0, 0, fb_w, fb_h);
        if (obj.passthrough || own_shader) {
            set_gl_blend(obj.blending);
            draw_texture(picture, mvp, half, uv_max, obj.passthrough ? glm::vec4(obj.color * obj.brightness, obj.alpha) : glm::vec4(1.0f));
            return;
        }
    }

    // With a blend mode the shader already mixes in what is behind
    if (obj.color_blend_mode > 0) glDisable(GL_BLEND);
    else set_gl_blend(obj.blending);
    draw_material(obj, picture, half, uv_max, mvp, model, proj * view, fb_w, fb_h);
}

void Scene::draw_text_object(SceneObject& obj, const glm::mat4& view, const glm::mat4& proj) {
    const std::string want = obj.text_value + '\x01' + obj.font + '\x01' + obj.halign + '\x01' + std::to_string(obj.point_size) + '\x01' +
                             std::to_string(obj.text_max_width) + '\x01' + std::to_string(obj.text_max_rows);
    if (want != obj.rendered_text || obj.text_tex == 0) {
        const TextStyle style{obj.font, obj.point_size, obj.halign, obj.text_max_width, obj.text_max_rows, obj.text_ellipsis};
        if (text_renderer_.render_to_texture(vfs_, obj.text_value, style, obj.text_tex, obj.text_tex_w, obj.text_tex_h)) {
            obj.rendered_text = want;
        }
    }
    if (!obj.text_tex) return;

    float w = static_cast<float>(obj.text_tex_w);
    float h = static_cast<float>(obj.text_tex_h);
    glm::mat4 model = placed(obj) * glm::translate(glm::mat4(1.0f), glm::vec3(text_middle(obj), 0.0f)) * glm::scale(glm::mat4(1.0f), glm::vec3(w, h, 1.0f));
    glm::mat4 mvp = proj * view * model;

    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    draw_texture(obj.text_tex, mvp, glm::vec2(0.5f), glm::vec2(1.0f), glm::vec4(obj.color, obj.alpha));
}

void Scene::apply_bloom(int fb_w, int fb_h) {
    int bw = std::max(1, fb_w / 4);
    int bh = std::max(1, fb_h / 4);
    glDisable(GL_BLEND);

    // 1. Bright extract -> bloom_fbo_[0]
    glBindFramebuffer(GL_FRAMEBUFFER, bloom_fbo_[0]);
    glViewport(0, 0, bw, bh);
    glUseProgram(bloom_extract_prog_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, main_tex_);
    glUniform1i(glGetUniformLocation(bloom_extract_prog_, "u_tex"), 0);
    glUniform1f(glGetUniformLocation(bloom_extract_prog_, "u_threshold"), bloom_threshold_);
    glBindVertexArray(dummy_vao_);
    glDrawArrays(GL_TRIANGLES, 0, 3);

    // 2. Separable blur (2 iterations)
    glUseProgram(bloom_blur_prog_);
    glUniform1i(glGetUniformLocation(bloom_blur_prog_, "u_tex"), 0);
    for (int it = 0; it < 2; ++it) {
        glBindFramebuffer(GL_FRAMEBUFFER, bloom_fbo_[1]);
        glBindTexture(GL_TEXTURE_2D, bloom_tex_[0]);
        glUniform2f(glGetUniformLocation(bloom_blur_prog_, "u_dir"), 1.5f / bw, 0.0f);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        glBindFramebuffer(GL_FRAMEBUFFER, bloom_fbo_[0]);
        glBindTexture(GL_TEXTURE_2D, bloom_tex_[1]);
        glUniform2f(glGetUniformLocation(bloom_blur_prog_, "u_dir"), 0.0f, 1.5f / bh);
        glDrawArrays(GL_TRIANGLES, 0, 3);
    }

    // 3. Combine main_tex_ + bloom_tex_[0] -> screen FBO 0
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, fb_w, fb_h);
    glUseProgram(bloom_add_prog_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, main_tex_);
    glUniform1i(glGetUniformLocation(bloom_add_prog_, "u_scene"), 0);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, bloom_tex_[0]);
    glUniform1i(glGetUniformLocation(bloom_add_prog_, "u_bloom"), 1);
    glUniform1f(glGetUniformLocation(bloom_add_prog_, "u_strength"), bloom_strength_ * 0.5f);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glBindVertexArray(0);
}

void Scene::blit_tex_to_screen(GLuint tex_id, int fb_w, int fb_h) {
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, fb_w, fb_h);
    glDisable(GL_BLEND);
    glUseProgram(blit_prog_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, tex_id);
    glUniform1i(glGetUniformLocation(blit_prog_, "u_tex"), 0);
    glBindVertexArray(dummy_vao_);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    glBindVertexArray(0);
}

} // namespace sw
