#include "LevelMaps.h"

#include <algorithm>
#include <array>
#include <utility>

namespace openlrr::mission {
namespace {
constexpr size_t max_map = 32'000'000;
constexpr size_t max_cfg = 10'000'000;
constexpr uint32_t max_side = 4096;
constexpr size_t max_level_map_bytes = 64'000'000;

uint32_t le32(std::span<const uint8_t> b, size_t n) noexcept {
    return uint32_t(b[n]) | (uint32_t(b[n+1]) << 8) |
        (uint32_t(b[n+2]) << 16) | (uint32_t(b[n+3]) << 24);
}

std::optional<std::pair<const asset::WadView*, size_t>>
find(std::span<const asset::WadView> archives, std::string_view path) noexcept {
    for (const auto& wad : archives)
        if (const auto index = wad.find(path)) return std::pair{&wad, *index};
    return std::nullopt;
}

bool safe_path(std::string_view path) {
    if (path.empty() || path.size() > 8192) return false;
    for (const unsigned char c : path)
        if (c <= 0x1f || c == 0x7f || c == ':') return false;
    while (!path.empty()) {
        const auto cut = path.find_first_of("/\\");
        const auto part = path.substr(0, cut);
        if (part.empty() || part == "." || part == "..") return false;
        if (cut == path.npos) return true;
        path.remove_prefix(cut + 1);
    }
    return false;
}

bool ascii_space(char c) { return c == ' ' || c == '\t' || c == '\v' || c == '\f'; }
std::string_view trim(std::string_view s) {
    while (!s.empty() && ascii_space(s.front())) s.remove_prefix(1);
    while (!s.empty() && ascii_space(s.back())) s.remove_suffix(1);
    return s;
}
char fold(char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c; }
bool equals(std::string_view a, std::string_view b) {
    return a.size() == b.size() && std::equal(a.begin(), a.end(), b.begin(),
        [](char x, char y) { return fold(x) == fold(y); });
}

constexpr std::array<std::string_view, 6> keys{
    "TerrainMap", "PredugMap", "SurfaceMap", "CryOreMap", "PathMap", "BlockPointersMap"
};
constexpr std::array<std::string_view, 3> roots{"Lego*", "Lego", "LegoRR"};

std::optional<LevelMapPaths> map_paths(std::string_view cfg, std::string_view level) {
    if (cfg.starts_with("\xEF\xBB\xBF")) cfg.remove_prefix(3);
    std::array<std::array<std::string_view, keys.size()>, roots.size()> settings{};
    std::vector<std::string_view> sections;
    std::string_view pending;
    size_t start = 0;
    bool comment = false;
    const auto property = [&](std::string_view text) {
        const auto sep = text.find_first_of(" \t\v\f");
        if (sep == text.npos) return false;
        if (sections.size() != 3 || !equals(sections[1], "Levels") ||
            !equals(sections[2], level)) return true;
        for (size_t r = 0; r < roots.size(); ++r) {
            if (!equals(roots[r], sections[0])) continue;
            for (size_t k = 0; k < keys.size(); ++k)
                if (equals(keys[k], text.substr(0, sep)) && settings[r][k].empty())
                    settings[r][k] = trim(text.substr(sep + 1));
        }
        return true;
    };
    for (size_t i = 0; i <= cfg.size(); ++i) {
        const char c = i < cfg.size() ? cfg[i] : '\n';
        if (c == 0) return std::nullopt;
        const bool newline = c == '\n' || c == '\r';
        if (comment && !newline) continue;
        if (c != '{' && c != '}' && c != ';' && !newline) continue;
        if (i - start > 8192 && !comment) return std::nullopt;
        const auto chunk = comment ? std::string_view{} : trim(cfg.substr(start, i - start));
        if (c == '{') {
            const auto name = chunk.empty() ? pending : chunk;
            if (name.empty() || name.find_first_of(" \t\v\f") != name.npos || sections.size() == 64)
                return std::nullopt;
            sections.push_back(name);
            pending = {};
        } else if (c == '}') {
            if (sections.empty()) return std::nullopt;
            if (!chunk.empty()) property(chunk);
            sections.pop_back();
            pending = {};
        } else if (!chunk.empty()) {
            pending = property(chunk) ? std::string_view{} : chunk;
        }
        comment = c == ';';
        start = i + 1;
    }
    if (!sections.empty()) return std::nullopt;
    std::array<std::string, keys.size()> resolved;
    for (size_t k = 0; k < keys.size(); ++k)
        for (const auto& root : settings)
            if (!root[k].empty()) { resolved[k] = root[k]; break; }
    return LevelMapPaths{std::move(resolved[0]), std::move(resolved[1]), std::move(resolved[2]),
                         std::move(resolved[3]), std::move(resolved[4]), std::move(resolved[5])};
}
} // namespace

std::optional<MapGrid> MapGrid::decode(std::span<const uint8_t> b) {
    if (b.size() < 16 || b.size() > max_map ||
        b[0] != 'M' || b[1] != 'A' || b[2] != 'P' || b[3] != ' ') return std::nullopt;
    const uint32_t width = le32(b, 8), height = le32(b, 12);
    if (width == 0 || height == 0 || width > max_side || height > max_side) return std::nullopt;
    const size_t count = size_t(width) * height;
    if (b.size() != 16 + 2 * count || le32(b, 4) != b.size() - 8) return std::nullopt;
    MapGrid grid;
    grid.width_ = width;
    grid.height_ = height;
    grid.cells_.reserve(count);
    for (size_t i = 16; i < b.size(); i += 2)
        grid.cells_.push_back(uint16_t(uint16_t(b[i]) | (uint16_t(b[i+1]) << 8)));
    return grid;
}

std::optional<uint16_t> MapGrid::at(uint32_t x, uint32_t y) const noexcept {
    if (x >= width_ || y >= height_) return std::nullopt;
    const size_t i = size_t(y) * width_ + x;
    if (i >= cells_.size()) return std::nullopt;
    return cells_[i];
}

std::optional<LevelTile> LevelMaps::tile(uint32_t x, uint32_t y) const noexcept {
    if (x >= width() || y >= height()) return std::nullopt;
    const auto terrain = terrain_.at(x, y), predug = predug_.at(x, y), elevation = elevation_.at(x, y);
    if (!terrain || !predug || !elevation) return std::nullopt;
    const auto value = [&](const auto& grid) { return grid ? grid->at(x, y).value_or(0) : uint16_t{0}; };
    return LevelTile{*terrain, *predug, *elevation, value(cry_ore_), value(path_), value(block_pointer_)};
}

LevelMapResult LevelMapResult::load(std::span<const asset::WadView> archives,
                                   const LevelMapPaths& paths) {
    const std::array<std::string_view, keys.size()> names{
        paths.terrain, paths.predug, paths.elevation, paths.cry_ore, paths.path, paths.block_pointer
    };
    std::array<std::optional<MapGrid>, keys.size()> values;
    size_t total = 0;
    for (size_t k = 0; k < keys.size(); ++k) {
        const auto name = names[k];
        if (name.empty()) {
            if (k < 3) return {LevelLoadStatus::missing_setting, std::string(keys[k]), {}};
            continue;
        }
        const auto detail = std::string(keys[k]) + ": " + std::string(name);
        if (!safe_path(name)) return {LevelLoadStatus::unsafe_path, detail, {}};
        const auto match = find(archives, name);
        if (!match) return {LevelLoadStatus::missing_entry, detail, {}};
        const auto& [wad, index] = *match;
        const auto size = wad->entries()[index].unpacked_size;
        if (size > max_map || size > max_level_map_bytes - total)
            return {LevelLoadStatus::oversized_entry, detail, {}};
        total += size;
        std::vector<uint8_t> data(size);
        if (wad->read(index, data) != asset::WadStatus::ok)
            return {LevelLoadStatus::unreadable_entry, detail, {}};
        values[k] = MapGrid::decode(data);
        if (!values[k]) return {LevelLoadStatus::invalid_map, detail, {}};
        if (values[k]->width() < 2 || values[k]->height() < 2 ||
            values[k]->width() != values[0]->width() || values[k]->height() != values[0]->height())
            return {LevelLoadStatus::dimensions_mismatch, detail, {}};
    }
    LevelMaps result;
    result.terrain_ = std::move(*values[0]);
    result.predug_ = std::move(*values[1]);
    result.elevation_ = std::move(*values[2]);
    result.cry_ore_ = std::move(values[3]);
    result.path_ = std::move(values[4]);
    result.block_pointer_ = std::move(values[5]);
    return {LevelLoadStatus::ok, {}, std::move(result)};
}

LevelMapResult boot_level_maps(std::span<const asset::WadView> archives, std::string_view level) {
    if (level.size() >= 8 && equals(level.substr(0, 8), "Levels::")) level.remove_prefix(8);
    if (level.empty() || level.size() > 128 || !std::all_of(level.begin(), level.end(), [](char c) {
        const char f = fold(c);
        return (f >= 'a' && f <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
    })) return {LevelLoadStatus::invalid_level_id, "Expected a single level ID such as Level01", {}};
    const auto match = find(archives, "Lego.cfg");
    if (!match) return {LevelLoadStatus::missing_config, "Lego.cfg", {}};
    const auto& [wad, index] = *match;
    const auto size = wad->entries()[index].unpacked_size;
    if (size > max_cfg) return {LevelLoadStatus::oversized_entry, "Lego.cfg", {}};
    if (size == 0) return {LevelLoadStatus::invalid_config, "Lego.cfg", {}};
    std::vector<uint8_t> config(size);
    if (wad->read(index, config) != asset::WadStatus::ok)
        return {LevelLoadStatus::unreadable_entry, "Lego.cfg", {}};
    const std::string_view contents(reinterpret_cast<const char*>(config.data()), config.size());
    const auto paths = map_paths(contents, level);
    if (!paths) return {LevelLoadStatus::invalid_config, "Lego.cfg", {}};
    return load_level_maps(archives, *paths);
}

const char* level_load_status_name(LevelLoadStatus s) noexcept {
    switch (s) {
    case LevelLoadStatus::ok: return "ok";
    case LevelLoadStatus::invalid_level_id: return "invalid level id";
    case LevelLoadStatus::missing_config: return "missing config";
    case LevelLoadStatus::invalid_config: return "invalid config";
    case LevelLoadStatus::unsafe_path: return "unsafe resource path";
    case LevelLoadStatus::missing_setting: return "missing level setting";
    case LevelLoadStatus::missing_entry: return "missing resource entry";
    case LevelLoadStatus::oversized_entry: return "oversized resource entry";
    case LevelLoadStatus::unreadable_entry: return "unreadable resource entry";
    case LevelLoadStatus::invalid_map: return "invalid MAP";
    case LevelLoadStatus::dimensions_mismatch: return "MAP dimension mismatch";
    }
    return "unknown";
}
} // namespace openlrr::mission
