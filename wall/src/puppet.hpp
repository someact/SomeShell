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
    int animation = 0;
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
    // The bones' matrices at this time (rest pose to posed), for g_Bones
    const std::vector<glm::mat4x3>& pose(const std::vector<PuppetLayer>& layers, double time);
    // `from_fbo`: the picture was drawn by effects (upside down in GL), else
    // `uv_max` is the part of the texture the picture fills
    void draw(bool from_fbo, const glm::vec2& uv_max);

private:
    struct Trs {
        glm::vec3 pos{0.0f};
        glm::quat rot{1.0f, 0.0f, 0.0f, 0.0f};
        glm::vec3 scale{1.0f};
    };
    struct Bone {
        int parent = -1;
        Trs rest;
        glm::mat4 inverse_rest{1.0f};
    };
    struct Animation {
        int id = 0;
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
    static Trs sample(const Animation& a, size_t bone, double frame);
    void upload();

    std::vector<Vertex> vertices_;
    std::vector<uint32_t> indices_;
    std::vector<Bone> bones_;
    std::vector<Animation> animations_;
    std::vector<glm::mat4x3> matrices_;
    std::vector<glm::mat4> world_;

    GLuint vao_ = 0, vbo_ = 0, uv_vbo_ = 0, ibo_ = 0;
    GLsizei index_count_ = 0;
    std::vector<glm::vec2> uvs_;
    glm::vec4 uv_now_{0.0f}; // scale and offset the uv buffer was made with
};

} // namespace sw
