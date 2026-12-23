#pragma once

#include "cover.hpp"
#include "json.hpp"
#include "particles.hpp"
#include "puppet.hpp"
#include "shader.hpp"
#include "tex.hpp"
#include "text.hpp"
#include "vfs.hpp"
#include "video.hpp"

#include <algorithm>
#include <GL/gl.h>
#include <filesystem>
#include <future>
#include <glm/glm.hpp>
#include <map>
#include <memory>
#include <string>
#include <tuple>
#include <vector>

namespace sw {

class ScriptEngine;

struct PropBinding {
    std::string user_key;
    std::string condition;
    bool has_condition = false;
    Json fallback;
};

struct EffectPass {
    CompiledShader* shader = nullptr;
    std::string blending = "normal";
    std::vector<Texture*> textures; // slot 0 is usually previous pass output (nullptr)
    // Slots that read a buffer: one of the effect's own, "previous" (the
    // picture so far) or "_rt_FullFrameBuffer" (what is behind the layer)
    std::map<int, std::string> binds;
    std::string target;  // the effect's buffer it draws into ("": the picture)
    std::string command; // "copy" or "swap" from `source` to `target`, no shader
    std::string source;
    std::map<std::string, Json> constants;
};

// A buffer an effect keeps between its passes (or, unique, between frames)
struct EffectBuffer {
    std::string name;
    std::string format;
    float scale = 1.0f; // so many times smaller than the layer
    int width = 0, height = 0;
    int fit = 0; // at most this long
    bool unique = false;
    bool repeat = false;
};

struct ImageEffect {
    std::string name;
    bool visible = true;
    std::vector<EffectBuffer> buffers;
    std::vector<EffectPass> passes;
};

struct SceneObject {
    enum class Kind { Image, Particle, Text, Sound, Group };
    Kind kind = Kind::Image;

    int id = 0;
    int parent_id = 0;
    SceneObject* parent = nullptr; // the object it is inside: moves, turns, scales and hides with it
    int handle = 0; // what scripts know it by; never used again
    std::string name;
    bool visible = true;
    bool solid = true;    // feels the cursor
    bool doomed = false;  // a script destroyed it: gone after this frame
    Json config;          // as the file has it (for scripts), without scripts

    glm::vec3 origin{0.0f};
    glm::vec3 scale{1.0f};
    glm::vec3 angles{0.0f}; // radians (pitch, yaw, roll)
    glm::vec2 size{100.0f, 100.0f};
    glm::vec2 parallax_depth{0.0f, 0.0f};
    glm::vec3 color{1.0f};
    float alpha = 1.0f;
    float brightness = 1.0f;
    int color_blend_mode = 0;
    bool copy_background = false;
    bool fullscreen = false;
    bool passthrough = false; // shows what is behind it (compose and fullscreen layers)
    std::string alignment = "center";

    // Image-specific
    CompiledShader* shader = nullptr;
    std::string blending = "translucent";
    std::vector<Texture*> textures;
    std::map<std::string, Json> material_constants;
    std::map<std::string, std::string> user_shader_values;
    std::vector<ImageEffect> effects;
    bool animated_sprite = false;
    // An image cut into parts that move with bones: drawn as this mesh
    // instead of a rectangle
    std::unique_ptr<Puppet> puppet;
    std::vector<PuppetLayer> puppet_layers;
    float sprite_time = 0.0f;
    float sprite_rate = 1.0f;
    bool sprite_playing = true;
    // Slots that show the cover of what plays ("$mediaThumbnail"), and the
    // picture there without one
    std::map<size_t, Texture*> covers;

    // Particle-specific
    std::unique_ptr<ParticleSystem> particle_sys;

    // Text-specific
    std::string font;
    float point_size = 32.0f;
    std::string halign = "center";
    std::string valign = "center";
    int text_max_width = 0;
    int text_max_rows = 0;
    bool text_ellipsis = false;
    std::string text_value;
    std::string rendered_text; // with its style
    std::map<std::string, Json> extra; // settings kept for scripts, not drawn
    GLuint text_tex = 0;
    int text_tex_w = 0;
    int text_tex_h = 0;

    // Sound: wallpapers stay silent. A single one counts as playing for a moment
    float volume = 1.0f;
    bool sound_loops = false;
    double sound_until = -1.0;

    ~SceneObject();
    SceneObject() = default;
    SceneObject(const SceneObject&) = delete;
    SceneObject& operator=(const SceneObject&) = delete;
};

// One value of the scene that a setting or a script changes
struct Target {
    enum class Kind { Layer, Effect, Material, Particles, Animation, Scene, Sprite };
    Kind kind = Kind::Layer;
    SceneObject* obj = nullptr;
    int a = 0, b = 0; // which effect and pass; which animation layer (uid)
    std::string prop;
};

class Scene {
public:
    Scene();
    ~Scene();

    void set_assets_dir(const std::filesystem::path& assets_dir);

    // Load a Wallpaper Engine wallpaper directory (containing project.json),
    // or directly a video/image file.
    bool load(const std::filesystem::path& path);
    void unload();

    // Runtime controls
    void set_user_property(const std::string& key, const Json& val);
    void set_paused(bool paused);
    void set_cursor(float norm_x, float norm_y); // [0..1] top-left origin
    void press(bool down);           // the left button, where the cursor is
    void set_media(const Json& m);   // what plays: the shell's `media` command
    // Where scripts keep what they store, one file per wallpaper ("": nowhere)
    void set_storage_dir(const std::filesystem::path& dir) { storage_dir_ = dir; }

    // How the picture meets the screen: fill (crop, default), fit (whole,
    // bars), stretch, center (native size; scenes treat it as fill)
    enum class Fit { Fill, Fit, Stretch, Center };
    static Fit parse_fit(const std::string& s);
    void set_fit(Fit f) { fit_ = f; }
    // Playback speed (0.1..4): scene time and video frame pacing
    void set_speed(float speed);
    // Texture resolution for the next load: 1 (full), 2 (half), 4 (quarter)
    void set_texture_divisor(int d) { tex_divisor_ = (d == 2 || d == 4) ? d : 1; }
    int texture_divisor() const { return tex_divisor_; }

    // Steps the wallpaper. True when the picture changed and must be drawn
    // again: always for a scene, only on a new frame for a video, never for an image
    bool update(float dt);
    void render(int fb_width, int fb_height);
    // The screen it is about to be drawn on: scripts ask for it before the
    // first picture
    void set_screen_size(int w, int h) { screen_w_ = std::max(1, w); screen_h_ = std::max(1, h); }

    // Whether anything reads the cursor (camera parallax, particles linked to
    // the mouse): without it, the cursor is never asked for
    bool uses_cursor() const;
    // What else it listens to: "media", "button", "audio"
    std::vector<std::string> wants() const;
    // For a plain video: readable when its next frame is ready (else -1)
    int wake_fd() const;
    // A plain video or image: drawn only when it changes, not on a timer
    // Which decoders play its videos ("" without video)
    std::string video_decoders() const;
    bool is_static_paced() const { return mode_ == Mode::Video || mode_ == Mode::Image; }

    bool is_loaded() const { return mode_ != Mode::None; }
    std::string title() const { return title_; }
    std::string type() const { return type_str_; }
    // Why the last load failed, in words for the user ("" when it did not fail
    // or there is nothing more to say)
    std::string error() const { return error_; }

private:
    friend class ScriptEngine;
    enum class Mode { None, Scene, Video, Image };

    bool load_scene(const Json& proj_json, const std::string& scene_file);
    bool load_video(const FileSlice& video);
    bool load_image(const std::filesystem::path& image_path);

    Json resolve_binding(const PropBinding& b) const;
    PropBinding parse_binding(const Json& j) const;
    // Gives `t` the value `j` has now, and from then on whenever the user's
    // setting or the script in it says so
    void link(const Json& j, const Target& t);
    Json get_value(const Target& t) const;
    // `file`: as the scene file writes it (angles in radians, not degrees)
    bool set_value(const Target& t, const Json& v, bool file = false);

    // Makes an object as the scene file describes it, last in the drawing
    // order. nullptr when it cannot be drawn and holds nothing
    SceneObject* add_object(const Json& oj);
    void load_image_object(SceneObject& obj, const Json& oj);
    void load_effects(SceneObject& obj, const Json& oj);
    void set_parent(SceneObject& obj, SceneObject* parent);
    void remove_object(SceneObject* obj);
    PuppetLayer* puppet_layer(SceneObject& obj, int uid) const;
    size_t sprite_frame(const SceneObject& obj) const;
    void put_covers();
    void sweep_textures(float dt);
    float swept_ = 0.0f;
    bool removed_ = false; // a layer went away since the last sweep that found nothing to do

    // How much of the scene a screen of this shape shows
    glm::vec2 view_size(float aspect) const;
    glm::vec2 shake() const;
    glm::vec3 cursor_world() const;
    // Whether `world` is on the object; `local`: where, from its center
    bool hit(const SceneObject& obj, const glm::vec2& world, glm::vec2& local) const;
    glm::vec2 text_middle(const SceneObject& obj) const;

    void ensure_common_gl();
    void ensure_fbos(int w, int h);
    void render_scene(int fb_w, int fb_h);
    void render_video_or_image(int fb_w, int fb_h, GLuint tex_id, int tex_w, int tex_h);
    bool shown(const SceneObject& obj) const;
    glm::mat4 world_matrix(const SceneObject& obj) const;
    glm::mat4 placed(const SceneObject& obj) const; // with camera parallax
    void draw_quad(float hx, float hy, float u_max, float v_max);
    void draw_texture(GLuint tex, const glm::mat4& mvp, const glm::vec2& half, const glm::vec2& uv_max, const glm::vec4& color);
    void set_common_uniforms(const CompiledShader& sh, const std::map<std::string, Json>& constants, int fb_w, int fb_h);
    GLuint run_effects(SceneObject& obj, GLuint picture, bool raw, int w, int h, const glm::vec2& view_size, const glm::mat4& model, int fb_w, int fb_h);
    void draw_material(SceneObject& obj, GLuint picture, const glm::vec2& half, const glm::vec2& uv_max, const glm::mat4& mvp,
                       const glm::mat4& model, const glm::mat4& view_proj, int fb_w, int fb_h);
    void draw_image_object(SceneObject& obj, const glm::mat4& view, const glm::mat4& proj, int fb_w, int fb_h);
    void draw_text_object(SceneObject& obj, const glm::mat4& view, const glm::mat4& proj);
    void apply_bloom(int fb_w, int fb_h);
    void blit_tex_to_screen(GLuint tex_id, int fb_w, int fb_h);

    Vfs vfs_;
    std::unique_ptr<TextureCache> tex_cache_;
    std::unique_ptr<ShaderCache> shader_cache_;
    TextRenderer text_renderer_;

    Mode mode_ = Mode::None;
    std::string title_;
    std::string type_str_;
    std::string error_;
    std::filesystem::path assets_dir_;

    // User properties from project.json + runtime overrides
    std::map<std::string, Json> user_props_;
    std::map<std::string, std::string> user_types_; // color, combo, slider...

    // Video / Static image mode
    std::unique_ptr<VideoDecoder> direct_video_;
    Texture* direct_image_ = nullptr;

    // Scene general parameters
    bool is_ortho_ = true;
    float ortho_w_ = 1920.0f;
    float ortho_h_ = 1080.0f;
    glm::vec3 clear_color_{0.0f};
    bool clear_enabled_ = true;
    glm::vec3 cam_eye_{0.0f, 0.0f, 1.0f};
    glm::vec3 cam_center_{0.0f, 0.0f, 0.0f};
    glm::vec3 cam_up_{0.0f, 1.0f, 0.0f};
    float cam_fov_ = 50.0f;
    float cam_near_ = 0.01f;
    float cam_far_ = 10000.0f;
    float cam_zoom_ = 1.0f;

    bool parallax_enabled_ = false;
    float parallax_amount_ = 0.5f;
    float parallax_delay_ = 0.1f;
    float parallax_mouse_inf_ = 0.5f;

    bool shake_enabled_ = false;
    float shake_amp_ = 0.0f;
    float shake_speed_ = 1.0f;

    bool bloom_enabled_ = false;
    float bloom_threshold_ = 0.65f;
    float bloom_strength_ = 1.0f;

    std::vector<std::unique_ptr<SceneObject>> objects_;
    int next_handle_ = 1;
    int no_shader_ = 0; // objects left out for it while loading
    // Values that follow a setting of the user
    struct Live {
        PropBinding from;
        Target to;
    };
    std::vector<Live> live_;
    std::unique_ptr<ScriptEngine> scripts_;
    std::filesystem::path storage_dir_;
    std::string key_; // names this wallpaper's own files

    // What plays
    Json media_;
    std::string cover_from_;
    std::future<Cover> cover_loading_;
    std::shared_ptr<std::atomic<bool>> cover_cancel_;
    Cover cover_;
    std::unique_ptr<Texture> cover_tex_;

    // Runtime state
    Fit fit_ = Fit::Fill;
    float speed_ = 1.0f;
    int tex_divisor_ = 1;
    double time_sec_ = 0.0;
    bool paused_ = false;
    glm::vec2 raw_cursor_{0.5f, 0.5f};     // normalized [0,1] top-left
    glm::vec2 smooth_cursor_{0.0f, 0.0f};  // [-0.5, +0.5] bottom-left

    // Common GL resources
    GLuint quad_vao_ = 0;
    GLuint quad_vbo_ = 0;
    GLuint dummy_vao_ = 0;
    GLuint blit_prog_ = 0;
    GLuint cover_prog_ = 0;
    GLuint text_prog_ = 0;
    GLuint grab_prog_ = 0;
    GLuint bloom_extract_prog_ = 0;
    GLuint bloom_blur_prog_ = 0;
    GLuint bloom_add_prog_ = 0;

    int screen_w_ = 1920, screen_h_ = 1080; // the last screen drawn on
    // The picture being drawn, a copy of it for _rt_FullFrameBuffer, and bloom:
    // this frame's from the pool below, for the size of the monitor drawn on
    GLuint main_fbo_ = 0, main_tex_ = 0;
    GLuint copy_fbo_ = 0, copy_tex_ = 0;
    // Buffers effects draw into, by size, format, place in the effect and (for
    // those kept between frames) owner
    struct Pooled {
        GLuint fbo = 0, tex = 0;
        int w = 0, h = 0;
        uint64_t used = 0; // frame_ when last asked for
    };
    std::map<std::tuple<int, int, int, int, int>, Pooled> targets_;
    Pooled& target(int w, int h, GLint format, int slot, int owner, bool repeat = false);
    void free_targets();
    float frame_dt_ = 0.0f;
    uint64_t frame_ = 0;
    GLuint bloom_fbo_[2] = {0, 0};
    GLuint bloom_tex_[2] = {0, 0};
};

} // namespace sw
