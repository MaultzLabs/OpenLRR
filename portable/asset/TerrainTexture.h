#pragma once
#include "Wad.h"
#include "../terrain/TextureAtlas.hpp"
#include <array>
#include <optional>

namespace openlrr::asset {
struct RgbaImage {
    uint32_t width{}, height{};
    std::vector<uint8_t> rgba; // top-down, opaque RGBA8
};

// The recovered texture archive only addresses uncompressed 8/24/32-bit BMP.
// Preserve the terrain prototype's opaque palette and do not infer color keys.
std::optional<RgbaImage> read_terrain_bmp(std::span<const uint8_t> bytes);

enum class TextureStatus { ok, invalid_id, missing, resource_limit, wad_error, invalid_bmp };
struct TextureResult {
    TextureStatus status{};
    const RgbaImage* image{};
};
class TerrainTextureCache {
public:
    using Family = lrr::portable::TextureAtlas::Family;
    // The view and its backing bytes must outlive this cache.
    TerrainTextureCache(const WadView& wad, Family family, size_t cache_limit = 64u * 1024 * 1024)
        : wad_(wad), family_(family), cache_limit_(cache_limit) {}
    TerrainTextureCache(WadView&&, Family, size_t = 64u * 1024 * 1024) = delete;
    TextureResult get(unsigned material);

private:
    const WadView& wad_;
    Family family_;
    size_t cache_limit_;
    size_t used_{};
    std::array<std::optional<RgbaImage>, 128> cache_{};
};
} // namespace openlrr::asset
