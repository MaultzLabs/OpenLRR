#pragma once

#include <array>
#include <bitset>
#include <cmath>
#include <cstddef>
#include <cstdint>

namespace openlrr::terrain {

using TextureId = std::uint8_t;
inline constexpr TextureId invalid_texture = 255;

struct Block {
    std::uint32_t x, y;
    constexpr bool operator==(const Block&) const = default;
};

struct UV {
    float u, v;
    constexpr bool operator==(const UV&) const = default;
};

using QuadUV = std::array<UV, 4>;

// Original quad vertex order. Positive turns advance the original direction;
// the alternate diagonal rotates the vertex axes once more.
[[nodiscard]] constexpr QuadUV static_uv(std::uint8_t direction, bool alternate_diagonal) noexcept
{
    constexpr QuadUV canonical{{{0, 1}, {1, 1}, {1, 0}, {0, 0}}};
    const auto turn = (static_cast<unsigned>(direction) + alternate_diagonal) % 4;
    QuadUV result{};
    for (std::size_t i = 0; i < result.size(); ++i) {
        result[i] = canonical[(i + 4 - turn) % 4];
    }
    return result;
}

class TextureRules {
public:
    void add_mapping(TextureId a, TextureId b) noexcept
    {
        if (a == invalid_texture || b == invalid_texture) return;
        mapped_[a].set(b);
        mapped_[b].set(a);
    }

    void mark_no_fade(TextureId id) noexcept
    {
        if (id != invalid_texture) no_fade_.set(id);
    }

    [[nodiscard]] bool matches(TextureId a, TextureId b) const noexcept
    {
        return a != invalid_texture && b != invalid_texture && mapped_[a].test(b);
    }

    [[nodiscard]] bool fades_from(TextureId id) const noexcept
    {
        return id != invalid_texture && !no_fade_.test(id);
    }

    // Matching is explicit, symmetric and non-transitive. Even two blocks
    // with the same texture need that texture's self-mapping.
    [[nodiscard]] bool block_pair_matches(Block a, TextureId a_id, Block b, TextureId b_id,
                                          std::uint32_t width, std::uint32_t height) const noexcept
    {
        return a != b && a.x < width && b.x < width && a.y < height && b.y < height
            && matches(a_id, b_id);
    }

    [[nodiscard]] bool allows_fade(TextureId from, TextureId to) const noexcept
    {
        return to != invalid_texture && from != to && fades_from(from);
    }

private:
    std::array<std::bitset<255>, 255> mapped_{};
    std::bitset<255> no_fade_{};
};

struct FadeOverlay {
    Block block{};
    TextureId texture{invalid_texture};
    QuadUV uv{};
    float alpha{};
    float progress{};
    bool active{};
};

class FadeOverlays {
public:
    // The caller applies the new base texture regardless of whether an
    // overlay is available. The old texture and UVs are captured for blending.
    [[nodiscard]] bool add(const TextureRules& rules, Block block, TextureId old_texture,
                           TextureId new_texture, const QuadUV& old_uv) noexcept
    {
        if (!rules.allows_fade(old_texture, new_texture)) return false;
        for (auto& overlay : overlays_) {
            if (overlay.active) continue;
            overlay = {block, old_texture, old_uv, 0.95f, 0.05f, true};
            return true;
        }
        return false;
    }

    // Uses elapsed game ticks, not elapsed wall-clock seconds. Renderers draw
    // only active overlays and provide current block geometry.
    void tick(float elapsed_game) noexcept
    {
        if (!std::isfinite(elapsed_game) || elapsed_game < 0.0f) return;
        for (auto& overlay : overlays_) {
            if (!overlay.active) continue;
            overlay.alpha = 1.0f - overlay.progress;
            overlay.progress += elapsed_game * 0.04f;
            if (overlay.progress > 1.0f) overlay.active = false;
        }
    }

    [[nodiscard]] const std::array<FadeOverlay, 10>& overlays() const noexcept { return overlays_; }

private:
    std::array<FadeOverlay, 10> overlays_{};
};

} // namespace openlrr::terrain
