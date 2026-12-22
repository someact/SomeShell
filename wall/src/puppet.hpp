#pragma once

#include <GL/gl.h>
#include <cstdint>
#include <glm/glm.hpp>
#include <glm/gtc/quaternion.hpp>
#include <string>
#include <vector>

namespace sw {

// One animation playing on a puppet (an image object's "animationlayers")
struct PuppetLayer {
    int uid = 0; // scripts hold on to it by this
    std::string name;
    int animation = 0;
    double time = 0.0; // of the animation, in seconds: its rate is already in it
    bool playing = true;
    bool once = false; // played once by a script, then removed
    float blend_in = 0.0f, blend_out = 0.0f; // seconds
    int ended = 0;     // how often it reached its end
    float blend = 1.0f;
    float rate = 1.0f;
    bool additive = false;
    bool visible = true;
};

// A puppet (models/*_puppet.mdl): an image cut into parts, as a mesh over the
// picture whose vertices follow bones ("puppet warp"). Positions are pixels
// around the image's center, y up. The file, little endian:
//   "MDLV00nn\0"  u32 vertex flags, u32, u32 meshes, material\0, bounds,
//                 u32 vertex flags, u32 bytes, vertices, u32 bytes, indices
//   "MDLS00nn\0"  u32 end, u32 bones, each: name\0, u32 kind, i32 parent,
//                 u32 64, the bone's matrix at rest (in its parent), text\0
//   "MDLA00nn\0"  u32 end, u32 animations, each: u32 id, u32 0, name\0,
//                 mode\0, f32 fps, u32 frames, u32, u32 bones, and per bone
//                 u32 0, u32 bytes, keys of 9 floats (position, angles, scale)
// with other sections in between, which are skipped by their end.
class Puppet {
public:
    ~Puppet();
    Puppet() = default;
    Puppet(const Puppet&) = delete;
    Puppet& operator=(const Puppet&) = delete;

    // False (with a line on stderr) when the file is not understood
    bool load(const std::vector<uint8_t>& data, const std::string& name);

    int bone_count() const { return static_cast<int>(bones_.size()); }
    int bone_index(const std::string& name) const; // -1: none
    int bone_parent(int bone) const { return bones_[static_cast<size_t>(bone)].parent; }

    struct AnimationInfo {
        int id = 0;
        float fps = 30.0f;
        int frames = 0;
        bool single = false;
        double length() const { return frames / static_cast<double>(fps); }
    };
    bool animation(int id, AnimationInfo& out) const;
    int animation_id(const std::string& name) const; // 0: none

    // Moves its animations on and puts every bone where they say. Between
    // this and pose() scripts may move bones by hand
    void advance(std::vector<PuppetLayer>& layers, double dt);
    // The bones' matrices (rest pose to posed), for g_Bones
    const std::vector<glm::mat4x3>& pose();
    // A bone in its parent, or in the picture
    glm::mat4 local(int bone);
    glm::mat4 world(int bone);
    void set_local(int bone, const glm::mat4& m);
    void set_world(int bone, const glm::mat4& m);
    glm::vec3 local_angles(int bone); // radians
    void set_local_angles(int bone, const glm::vec3& a);
    // `uv_max`: the part of the texture the picture fills
    void draw(const glm::vec2& uv_max);

private:
    struct Trs {
        glm::vec3 pos{0.0f};
        glm::quat rot{1.0f, 0.0f, 0.0f, 0.0f};
        glm::vec3 scale{1.0f};
    };
    struct Bone {
        std::string name;
        int parent = -1;
        Trs rest;
        glm::mat4 inverse_rest{1.0f};
    };
    struct Animation {
        int id = 0;
        std::string name;
        std::string mode;
        float fps = 30.0f;
        int frames = 0;
        std::vector<std::vector<Trs>> keys; // per bone
    };
    // As the shaders name them: a_Position, a_TexCoord, a_Normal, a_Tangent4,
    // a_BlendIndices, a_BlendWeights
    struct Vertex {
        glm::vec3 pos{0.0f};
        glm::vec3 normal{0.0f, 0.0f, 1.0f};
        glm::vec4 tangent{1.0f, 0.0f, 0.0f, 1.0f};
        glm::uvec4 bones{0};
        glm::vec4 weights{0.0f};
        glm::vec2 uv{0.0f};
    };

    static glm::mat4 matrix(const Trs& t);
    static Trs parts(const glm::mat4& m);
    const Animation* find(int id) const;
    void rest_if_new();
    static Trs sample(const Animation& a, size_t bone, double frame);
    void upload();

    std::vector<Vertex> vertices_;
    std::vector<uint32_t> indices_;
    std::vector<Bone> bones_;
    std::vector<Animation> animations_;
    std::vector<glm::mat4x3> matrices_;
    std::vector<glm::mat4> world_;
    std::vector<Trs> now_; // each bone in its parent, this frame

    GLuint vao_ = 0, vbo_ = 0, uv_vbo_ = 0, ibo_ = 0;
    GLsizei index_count_ = 0;
    std::vector<glm::vec2> uvs_;
    glm::vec2 uv_now_{0.0f}; // what the uv buffer was made with
};

} // namespace sw
