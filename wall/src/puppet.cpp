#include "puppet.hpp"

#include <GL/glext.h>
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <iostream>
#include <stdexcept>

namespace sw {

namespace {

// Vertex flags: what each vertex holds, in this order
constexpr uint32_t kNormal = 0x2, kTangent = 0x4, kUv = 0x8;
constexpr uint32_t kBoneIndices = 0x800000, kBoneWeights = 0x1000000;
constexpr uint32_t kSkinned = 0x1 | kUv | kBoneIndices | kBoneWeights;
constexpr uint32_t kKnown = kSkinned | kNormal | kTangent;

struct Reader {
    const std::vector<uint8_t>& d;
    size_t o = 0;

    void need(size_t n) const {
        if (n > d.size() || o > d.size() - n) throw std::runtime_error("it ends too early");
    }
    template <typename T> T get() {
        need(sizeof(T));
        T v;
        std::memcpy(&v, d.data() + o, sizeof(T));
        o += sizeof(T);
        return v;
    }
    uint32_t u32() { return get<uint32_t>(); }
    std::string str() {
        auto from = d.begin() + static_cast<std::ptrdiff_t>(std::min(o, d.size()));
        auto end = std::find(from, d.end(), uint8_t{0});
        if (end == d.end()) throw std::runtime_error("it ends inside a name");
        std::string s(from, end);
        o += s.size() + 1;
        return s;
    }
    void to(size_t p) {
        if (p < o || p > d.size()) throw std::runtime_error("a section ends outside the file");
        o = p;
    }
};

uint32_t stride_of(uint32_t flags) {
    return 12 + (flags & kNormal ? 12 : 0) + (flags & kTangent ? 16 : 0) + 16 + 16 + 8;
}

glm::quat from_angles(const glm::vec3& a) {
    return glm::angleAxis(a.z, glm::vec3(0, 0, 1)) * glm::angleAxis(a.y, glm::vec3(0, 1, 0)) * glm::angleAxis(a.x, glm::vec3(1, 0, 0));
}

} // namespace

Puppet::~Puppet() {
    if (vao_) glDeleteVertexArrays(1, &vao_);
    for (GLuint* b : {&vbo_, &uv_vbo_, &ibo_})
        if (*b) glDeleteBuffers(1, b);
}

bool Puppet::load(const std::vector<uint8_t>& data, const std::string& name) {
    try {
        Reader r{data};
        r.need(9);
        if (std::memcmp(data.data(), "MDLV", 4) != 0) throw std::runtime_error("not a model file");
        r.o = 9;
        uint32_t flags = r.u32();
        r.u32();
        if (r.u32() != 1) throw std::runtime_error("more than one mesh");
        r.str(); // the material, which the image names too

        // Newer files have bounds and the flags again before the vertices
        // (their size changed between versions); older ones only a zero
        const size_t after = r.o;
        bool found = false;
        for (size_t p = after; p < after + 64 && !found; ++p) {
            r.o = p;
            uint32_t v = r.u32();
            if ((v & kSkinned) == kSkinned && !(v & ~kKnown)) {
                flags = v;
                found = true;
            }
        }
        if (!found) r.o = after + 4;
        if ((flags & kSkinned) != kSkinned || (flags & ~kKnown)) throw std::runtime_error("vertices of another kind");

        const uint32_t vbytes = r.u32(), stride = stride_of(flags);
        if (vbytes == 0 || vbytes % stride != 0) throw std::runtime_error("vertices of another size");
        r.need(vbytes);
        vertices_.resize(vbytes / stride);
        for (auto& v : vertices_) {
            v.pos = r.get<glm::vec3>();
            if (flags & kNormal) v.normal = r.get<glm::vec3>();
            if (flags & kTangent) v.tangent = r.get<glm::vec4>();
            v.bones = r.get<glm::uvec4>();
            v.weights = r.get<glm::vec4>();
            v.uv = r.get<glm::vec2>();
        }
        const uint32_t ibytes = r.u32();
        r.need(ibytes);
        const bool wide = vertices_.size() > 65536;
        indices_.resize(ibytes / (wide ? 4 : 2));
        for (auto& i : indices_) {
            i = wide ? r.u32() : r.get<uint16_t>();
            if (i >= vertices_.size()) throw std::runtime_error("a triangle without its corner");
        }

        // What follows the mesh differs between versions: go on at the bones
        static const char kBones[] = "MDLS00";
        auto at = std::search(data.begin() + static_cast<std::ptrdiff_t>(r.o), data.end(), kBones, kBones + 6);
        if (at == data.end()) throw std::runtime_error("no bones");
        r.o = static_cast<size_t>(at - data.begin()) + 9;
        size_t end = r.u32();
        const uint32_t nb = r.u32();
        if (nb == 0 || nb > 1024) throw std::runtime_error("too many bones");
        std::vector<glm::mat4> rest(nb);
        for (uint32_t i = 0; i < nb; ++i) {
            Bone b;
            b.name = r.str();
            r.u32();
            b.parent = r.get<int32_t>();
            if (b.parent >= static_cast<int>(i) || b.parent < -1) throw std::runtime_error("a bone before its parent");
            if (r.u32() != 64) throw std::runtime_error("bones of another size");
            const glm::mat4 m = r.get<glm::mat4>();
            r.str();
            b.rest = parts(m);
            rest[i] = b.parent >= 0 ? rest[static_cast<size_t>(b.parent)] * m : m;
            b.inverse_rest = glm::inverse(rest[i]);
            bones_.push_back(b);
        }
        for (auto& v : vertices_)
            for (int c = 0; c < 4; ++c)
                if (v.bones[c] >= nb) throw std::runtime_error("a vertex without its bone");

        // The sections after it, each with its end. Without its animations a
        // puppet still stands in its rest pose
        try {
            r.to(end);
            while (r.o + 13 <= data.size() && std::memcmp(data.data() + r.o, "MDLA", 4) != 0) {
                if (std::memcmp(data.data() + r.o, "MD", 2) != 0) break;
                r.o += 9;
                r.to(r.u32());
            }
            if (r.o + 13 <= data.size() && std::memcmp(data.data() + r.o, "MDLA", 4) == 0) {
                r.o += 9;
                end = std::min<size_t>(r.u32(), data.size());
                const uint32_t na = r.u32();
                for (uint32_t i = 0; i < na && i < 1024; ++i) {
                    // Between two animations is a block whose size differs between
                    // versions: the next one starts where a header reads as one
                    Animation a;
                    bool ok = false;
                    for (size_t p = r.o; p + 32 < end && !ok; ++p) {
                        r.o = p;
                        a.id = static_cast<int>(r.u32());
                        if (r.u32() != 0 || a.id <= 0) continue;
                        if (data[r.o] < 0x20) continue;
                        a.name = r.str();
                        a.mode = r.str();
                        if (a.mode != "loop" && a.mode != "mirror" && a.mode != "single") continue;
                        a.fps = r.get<float>();
                        a.frames = static_cast<int>(r.u32());
                        r.u32();
                        ok = a.fps > 0.0f && a.fps < 1000.0f && a.frames > 0 && r.u32() == nb;
                    }
                    if (!ok) {
                        std::cerr << "[puppet] " << name << ": " << animations_.size() << " of " << na << " animations read\n";
                        break;
                    }
                    a.keys.resize(nb);
                    for (auto& keys : a.keys) {
                        r.u32();
                        const uint32_t bytes = r.u32();
                        if (bytes % 36 != 0) throw std::runtime_error("keys of another size");
                        r.need(bytes);
                        keys.resize(bytes / 36);
                        for (auto& k : keys) {
                            k.pos = r.get<glm::vec3>();
                            k.rot = from_angles(r.get<glm::vec3>());
                            k.scale = r.get<glm::vec3>();
                        }
                    }
                    animations_.push_back(std::move(a));
                }
            }
        } catch (const std::exception& e) {
            std::cerr << "[puppet] " << name << ": " << animations_.size() << " animations read, then " << e.what() << "\n";
        }
        return true;
    } catch (const std::exception& e) {
        std::cerr << "[puppet] " << name << " is not understood: " << e.what() << " ("
                  << std::string(data.begin(), data.begin() + static_cast<std::ptrdiff_t>(std::min<size_t>(8, data.size()))) << ")\n";
        return false;
    }
}

glm::mat4 Puppet::matrix(const Trs& t) {
    glm::mat4 m = glm::mat4_cast(t.rot);
    m[0] *= t.scale.x;
    m[1] *= t.scale.y;
    m[2] *= t.scale.z;
    m[3] = glm::vec4(t.pos, 1.0f);
    return m;
}

Puppet::Trs Puppet::sample(const Animation& a, size_t bone, double frame) {
    const auto& k = a.keys[bone];
    // The last key is the first again (loop), or the end
    const double length = std::min<double>(a.frames, static_cast<double>(k.size()) - 1.0);
    if (length <= 0.0) return k[0];
    if (a.mode == "single") {
        frame = std::clamp(frame, 0.0, length);
    } else if (a.mode == "mirror") {
        frame = std::fmod(frame, 2.0 * length);
        if (frame < 0.0) frame += 2.0 * length;
        if (frame > length) frame = 2.0 * length - frame;
    } else {
        frame = std::fmod(frame, length);
        if (frame < 0.0) frame += length;
    }
    const size_t i = std::min(static_cast<size_t>(frame), k.size() - 1), j = std::min(i + 1, k.size() - 1);
    const float t = static_cast<float>(frame - static_cast<double>(i));
    return {glm::mix(k[i].pos, k[j].pos, t), glm::slerp(k[i].rot, k[j].rot, t), glm::mix(k[i].scale, k[j].scale, t)};
}

Puppet::Trs Puppet::parts(const glm::mat4& m) {
    Trs t;
    t.pos = glm::vec3(m[3]);
    glm::mat3 rot(m);
    for (int c = 0; c < 3; ++c) {
        t.scale[c] = glm::length(rot[c]);
        if (t.scale[c] > 1e-6f) rot[c] /= t.scale[c];
    }
    if (glm::determinant(rot) < 0.0f) { // mirrored
        t.scale.x = -t.scale.x;
        rot[0] = -rot[0];
    }
    t.rot = glm::quat_cast(rot);
    return t;
}

const Puppet::Animation* Puppet::find(int id) const {
    for (const auto& a : animations_)
        if (a.id == id) return &a;
    return nullptr;
}

bool Puppet::animation(int id, AnimationInfo& out) const {
    const Animation* a = find(id);
    if (a) out = {a->id, a->fps, a->frames, a->mode == "single"};
    return a != nullptr;
}

int Puppet::animation_id(const std::string& name) const {
    for (const auto& a : animations_)
        if (a.name == name) return a.id;
    return 0;
}

int Puppet::bone_index(const std::string& name) const {
    for (size_t i = 0; i < bones_.size(); ++i)
        if (!name.empty() && bones_[i].name == name) return static_cast<int>(i);
    return -1;
}

void Puppet::advance(std::vector<PuppetLayer>& layers, double dt) {
    struct Playing {
        const Animation* a;
        const PuppetLayer* l;
        float blend;
    };
    std::vector<Playing> on;
    for (size_t li = 0; li < layers.size();) {
        auto& l = layers[li];
        const Animation* a = find(l.animation);
        const double length = a ? a->frames / static_cast<double>(a->fps) : 0.0;
        if (l.playing && a && length > 0.0) {
            const double before = l.time;
            l.time += dt * l.rate;
            if (std::floor(l.time / length) > std::floor(before / length)) {
                ++l.ended;
                if (l.once) {
                    layers.erase(layers.begin() + static_cast<std::ptrdiff_t>(li));
                    continue;
                }
                if (a->mode == "single") {
                    l.time = length;
                    l.playing = false;
                }
            }
        }
        ++li;
    }
    for (const auto& l : layers) {
        const Animation* a = find(l.animation);
        if (!a || !l.visible) continue;
        float blend = l.blend;
        if (l.blend_in > 0.0f) blend *= std::clamp(static_cast<float>(l.time) / l.blend_in, 0.0f, 1.0f);
        if (l.blend_out > 0.0f) blend *= std::clamp(static_cast<float>(a->frames / static_cast<double>(a->fps) - l.time) / l.blend_out, 0.0f, 1.0f);
        if (blend != 0.0f) on.push_back({a, &l, blend});
    }
    now_.resize(bones_.size());
    for (size_t i = 0; i < bones_.size(); ++i) {
        const Trs& rest = bones_[i].rest;
        Trs now = rest;
        for (const auto& [a, l, blend] : on) {
            if (a->keys[i].empty()) continue;
            const Trs s = sample(*a, i, l->time * a->fps);
            if (l->additive) {
                // What the animation moves away from the rest pose, on top
                now.pos += (s.pos - rest.pos) * blend;
                now.rot = now.rot * glm::slerp(glm::quat(1, 0, 0, 0), glm::inverse(rest.rot) * s.rot, blend);
                for (int c = 0; c < 3; ++c)
                    if (std::abs(rest.scale[c]) > 1e-6f) now.scale[c] *= 1.0f + (s.scale[c] / rest.scale[c] - 1.0f) * blend;
            } else {
                now.pos = glm::mix(now.pos, s.pos, blend);
                now.rot = glm::slerp(now.rot, s.rot, blend);
                now.scale = glm::mix(now.scale, s.scale, blend);
            }
        }
        now_[i] = now;
    }
}

void Puppet::rest_if_new() {
    if (now_.size() == bones_.size()) return;
    now_.clear();
    for (const auto& b : bones_) now_.push_back(b.rest);
}

const std::vector<glm::mat4x3>& Puppet::pose() {
    rest_if_new();
    matrices_.resize(bones_.size());
    world_.resize(bones_.size());
    for (size_t i = 0; i < bones_.size(); ++i) {
        const glm::mat4 local = matrix(now_[i]);
        world_[i] = bones_[i].parent >= 0 ? world_[static_cast<size_t>(bones_[i].parent)] * local : local;
        matrices_[i] = glm::mat4x3(world_[i] * bones_[i].inverse_rest);
    }
    return matrices_;
}

glm::mat4 Puppet::local(int bone) {
    rest_if_new();
    return matrix(now_[static_cast<size_t>(bone)]);
}

glm::mat4 Puppet::world(int bone) {
    glm::mat4 m = local(bone);
    for (int p = bone_parent(bone); p >= 0; p = bone_parent(p)) m = local(p) * m;
    return m;
}

void Puppet::set_local(int bone, const glm::mat4& m) {
    rest_if_new();
    now_[static_cast<size_t>(bone)] = parts(m);
}

void Puppet::set_world(int bone, const glm::mat4& m) {
    const int p = bone_parent(bone);
    set_local(bone, p >= 0 ? glm::inverse(world(p)) * m : m);
}

glm::vec3 Puppet::local_angles(int bone) {
    rest_if_new();
    // The angles from_angles() makes this turn of: around x, then y, then z
    const glm::mat3 r = glm::mat3_cast(now_[static_cast<size_t>(bone)].rot);
    return {std::atan2(r[1][2], r[2][2]), std::asin(std::clamp(-r[0][2], -1.0f, 1.0f)), std::atan2(r[0][1], r[0][0])};
}

void Puppet::set_local_angles(int bone, const glm::vec3& a) {
    rest_if_new();
    now_[static_cast<size_t>(bone)].rot = from_angles(a);
}

void Puppet::upload() {
    glGenVertexArrays(1, &vao_);
    glGenBuffers(1, &vbo_);
    glGenBuffers(1, &uv_vbo_);
    glGenBuffers(1, &ibo_);
    glBindVertexArray(vao_);
    glBindBuffer(GL_ARRAY_BUFFER, vbo_);
    glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(vertices_.size() * sizeof(Vertex)), vertices_.data(), GL_STATIC_DRAW);
    // The places ShaderCache::get binds the attributes to
    auto attr = [](GLuint loc, GLint n, size_t off) {
        glEnableVertexAttribArray(loc);
        glVertexAttribPointer(loc, n, GL_FLOAT, GL_FALSE, sizeof(Vertex), reinterpret_cast<void*>(off));
    };
    attr(0, 3, offsetof(Vertex, pos));
    attr(5, 3, offsetof(Vertex, normal));
    attr(6, 4, offsetof(Vertex, tangent));
    attr(8, 4, offsetof(Vertex, weights));
    glEnableVertexAttribArray(7);
    glVertexAttribIPointer(7, 4, GL_UNSIGNED_INT, sizeof(Vertex), reinterpret_cast<void*>(offsetof(Vertex, bones)));
    glBindBuffer(GL_ARRAY_BUFFER, uv_vbo_);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, sizeof(glm::vec2), nullptr);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, ibo_);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, static_cast<GLsizeiptr>(indices_.size() * sizeof(uint32_t)), indices_.data(), GL_STATIC_DRAW);
    glBindVertexArray(0);

    index_count_ = static_cast<GLsizei>(indices_.size());
    uvs_.reserve(vertices_.size());
    for (const auto& v : vertices_) uvs_.push_back(v.uv);
    // On the GPU now
    std::vector<Vertex>().swap(vertices_);
    std::vector<uint32_t>().swap(indices_);
}

void Puppet::draw(const glm::vec2& uv_max) {
    if (!vao_) upload();
    if (uv_max != uv_now_) {
        uv_now_ = uv_max;
        std::vector<glm::vec2> uv(uvs_.size());
        for (size_t i = 0; i < uv.size(); ++i) uv[i] = uvs_[i] * uv_max;
        glBindBuffer(GL_ARRAY_BUFFER, uv_vbo_);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(uv.size() * sizeof(glm::vec2)), uv.data(), GL_STATIC_DRAW);
    }
    glBindVertexArray(vao_);
    glDrawElements(GL_TRIANGLES, index_count_, GL_UNSIGNED_INT, nullptr);
    glBindVertexArray(0);
}

} // namespace sw
