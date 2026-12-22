#pragma once

#include <atomic>
#include <cstdint>
#include <glm/glm.hpp>
#include <memory>
#include <string>
#include <vector>

namespace sw {

// The cover of what plays, for the layers that show it, and the colors in it
struct Cover {
    int width = 0, height = 0;
    std::vector<uint8_t> rgba;
    glm::vec3 primary{0.0f}, secondary{0.0f}, tertiary{0.0f}, text{0.0f}, contrast{0.0f};
    bool ok() const { return !rgba.empty(); }
};

// From a file, a web address or a data: address. Blocks: run it aside.
// Turning `cancel` on ends it early
Cover load_cover(const std::string& from, std::shared_ptr<std::atomic<bool>> cancel);

} // namespace sw
