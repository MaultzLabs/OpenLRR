#include "TerrainTexture.h"
#include <stdexcept>

namespace openlrr::asset {
namespace {
uint32_t little(std::span<const uint8_t> s, size_t offset, unsigned width) {
    uint32_t out = 0;
    for (unsigned i = 0; i < width; ++i) out |= uint32_t(s[offset+i]) << (8*i);
    return out;
}
}

std::optional<RgbaImage> read_terrain_bmp(std::span<const uint8_t> data) {
    // Port and harden the BMP path recovered in OpenLRR-RNC-Regression.zip,
    // TextureAssets.hpp. Keep the WAD/atlas policy out of the byte decoder.
    if (data.size() < 54 || data[0] != 'B' || data[1] != 'M') return std::nullopt;
    const auto dib = little(data, 14, 4), off = little(data, 10, 4);
    if (dib < 40 || off < 14 || dib > off-14 || off > data.size()) return std::nullopt;
    const auto width = little(data, 18, 4), raw_height = little(data, 22, 4);
    const bool top_down = (raw_height >> 31) != 0;
    const auto height = top_down ? 0u - raw_height : raw_height;
    const auto bits = little(data, 28, 2);
    if (!width || !height || width > 4096 || height > 4096 ||
        little(data, 26, 2) != 1 || little(data, 30, 4) != 0 ||
        (bits != 8 && bits != 24 && bits != 32)) return std::nullopt;
    const size_t stride = ((size_t(width) * bits + 31) / 32) * 4;
    if (height > (data.size() - off) / stride) return std::nullopt;
    uint32_t colors = 0;
    const auto palette = size_t(14) + dib;
    if (bits == 8) {
        colors = little(data, 46, 4);
        if (!colors) colors = 256;
        if (colors > 256 || colors > (off - palette) / 4) return std::nullopt;
    }
    RgbaImage image{width, height, std::vector<uint8_t>(size_t(width) * height * 4)};
    for (size_t y = 0; y < height; ++y) for (size_t x = 0; x < width; ++x) {
        auto p = off + stride * (top_down ? y : height - 1 - y) + x * (bits / 8);
        if (bits == 8) {
            const auto index = data[p];
            if (index >= colors) return std::nullopt;
            p = palette + size_t(index) * 4;
        }
        const auto q = (y * width + x) * 4;
        image.rgba[q] = data[p+2];
        image.rgba[q+1] = data[p+1];
        image.rgba[q+2] = data[p];
        image.rgba[q+3] = 255;
    }
    return image;
}

TextureResult TerrainTextureCache::get(unsigned material) {
    using Atlas = lrr::portable::TextureAtlas;
    if (material >= cache_.size() || !Atlas::known(material)) return {TextureStatus::invalid_id, nullptr};
    auto& item = cache_[material];
    if (item) return {TextureStatus::ok, &*item};
    std::string key;
    try {
        key = Atlas::path(family_, material);
    } catch (const std::invalid_argument&) {
        return {TextureStatus::invalid_id, nullptr};
    }
    const auto index = wad_.find(key);
    if (!index) return {TextureStatus::missing, nullptr};
    const auto size = wad_.entries()[*index].unpacked_size;
    constexpr size_t max_bmp_size = 16 * 1024 * 1024;
    if (size > max_bmp_size) return {TextureStatus::resource_limit, nullptr};
    std::vector<uint8_t> bytes(size);
    if (wad_.read(*index, bytes) != WadStatus::ok) return {TextureStatus::wad_error, nullptr};
    auto decoded = read_terrain_bmp(bytes);
    if (!decoded) return {TextureStatus::invalid_bmp, nullptr};
    if (decoded->rgba.size() > cache_limit_ - used_) return {TextureStatus::resource_limit, nullptr};
    used_ += decoded->rgba.size();
    item = std::move(decoded);
    return {TextureStatus::ok, &*item};
}
} // namespace openlrr::asset
