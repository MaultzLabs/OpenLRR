#pragma once
#include "Wad.h"

namespace openlrr::mission {

enum class LevelLoadStatus {
    ok, invalid_level_id, missing_config, invalid_config, unsafe_path, missing_setting,
    missing_entry, oversized_entry, unreadable_entry, invalid_map, dimensions_mismatch,
};

struct LevelMapPaths {
    std::string terrain, predug, elevation, cry_ore, path, block_pointer;
};

struct LevelTile {
    uint16_t terrain, predug, elevation, cry_ore, path, block_pointer;
};

// Exact MAP bytes: "MAP ", payload size LE32 (including dimensions), width
// and height LE32, then row-major little-endian 16-bit cells.
class MapGrid {
    uint32_t width_{}, height_{};
    std::vector<uint16_t> cells_;
public:
    static std::optional<MapGrid> decode(std::span<const uint8_t> bytes);
    uint32_t width() const noexcept { return width_; }
    uint32_t height() const noexcept { return height_; }
    std::span<const uint16_t> cells() const noexcept { return cells_; }
    std::optional<uint16_t> at(uint32_t x, uint32_t y) const noexcept;
};

class LevelMaps {
    MapGrid terrain_, predug_, elevation_;
    std::optional<MapGrid> cry_ore_, path_, block_pointer_;
    friend struct LevelMapResult;
public:
    // Retail playable tile dimensions are one smaller than the MAP vertex grid.
    uint32_t width() const noexcept { return terrain_.width() ? terrain_.width() - 1 : 0; }
    uint32_t height() const noexcept { return terrain_.height() ? terrain_.height() - 1 : 0; }
    const MapGrid& elevations() const noexcept { return elevation_; }
    std::optional<LevelTile> tile(uint32_t x, uint32_t y) const noexcept;
};

struct LevelMapResult {
    LevelLoadStatus status;
    std::string detail;
    std::optional<LevelMaps> maps;
    explicit operator bool() const noexcept { return status == LevelLoadStatus::ok && maps.has_value(); }
    static LevelMapResult load(std::span<const asset::WadView> archives_newest_first,
                               const LevelMapPaths& paths);
};

inline LevelMapResult load_level_maps(std::span<const asset::WadView> archives_newest_first,
                                      const LevelMapPaths& paths) {
    return LevelMapResult::load(archives_newest_first, paths);
}

// Reads only Lego.cfg and the configured MAP entries from the explicit WADs.
// Higher-priority corrupt entries are errors, never silently overridden.
LevelMapResult boot_level_maps(std::span<const asset::WadView> archives_newest_first,
                              std::string_view level_id = "Level01");
const char* level_load_status_name(LevelLoadStatus status) noexcept;

} // namespace openlrr::mission
