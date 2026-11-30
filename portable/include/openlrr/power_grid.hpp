#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <utility>
#include <vector>

namespace openlrr::construction {

struct Tile {
    std::int32_t x;
    std::int32_t y;
    friend constexpr bool operator==(Tile, Tile) = default;
};

struct GridBounds {
    std::int32_t width;
    std::int32_t height;

    [[nodiscard]] constexpr bool contains(Tile tile) const
    {
        return tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height;
    }
};

namespace detail {

// Recovered Construction.cpp traverses breadth first in N/E/S/W order, including
// neighbors of the seed even if the seed itself is not conductive. The visitor
// returns {enqueue, stop}; it must mark enqueueable tiles before returning.
template<class Visitor>
constexpr bool visitGrid(GridBounds bounds, Tile seed, Visitor&& visit)
{
    if (!bounds.contains(seed)) return false;
    constexpr std::array<Tile, 4> steps{{{0, -1}, {1, 0}, {0, 1}, {-1, 0}}};
    std::vector<Tile> queue{seed};
    for (std::size_t i = 0; i < queue.size(); ++i) {
        const auto current = queue[i];
        for (const auto step : steps) {
            // Every queued coordinate is within [0, INT32_MAX - 1].
            const Tile next{current.x + step.x, current.y + step.y};
            if (!bounds.contains(next)) continue;
            const auto [enqueue, stop] = visit(next);
            if (stop) return true;
            if (enqueue) queue.push_back(next);
        }
    }
    return false;
}

} // namespace detail

// Construction_PowerGrid_PowerAdjacentBlocks, LegoRR.exe @004092e0.
// "conducts" is path OR solid building (including building power-path squares).
// "setPowered" must update the state observed by "isPowered" synchronously.
template<class Conducts, class IsPowered, class SetPowered>
constexpr void powerAdjacent(GridBounds bounds, Tile seed, Conducts&& conducts,
                             IsPowered&& isPowered, SetPowered&& setPowered)
{
    detail::visitGrid(bounds, seed, [&](Tile tile) {
        if (!conducts(tile) || isPowered(tile)) return std::pair{false, false};
        setPowered(tile);
        return std::pair{true, false};
    });
}

// Construction_PowerGrid_DrainAdjacentBlocks[_Recurse], @00409380/@004093a0.
// Generation is tested before conductivity or visitation, as in recovered source.
// tryDrain performs the building lookup and only mutates charge on acceptance.
// Per-search visit state must start clear; the wrapper below owns and clears it.
template<class Conducts, class Generates, class TryDrain>
constexpr bool drainAdjacent(GridBounds bounds, Tile seed, std::int32_t amount,
                             Conducts&& conducts, Generates&& generates, TryDrain&& tryDrain)
{
    if (!bounds.contains(seed)) return false;
    const auto width = static_cast<std::size_t>(bounds.width);
    const auto height = static_cast<std::size_t>(bounds.height);
    if (height > std::vector<bool>{}.max_size() / width) return false;
    std::vector<bool> visited(width * height, false);

    return detail::visitGrid(bounds, seed, [&](Tile tile) {
        if (generates(tile) && tryDrain(tile, amount)) return std::pair{false, true};
        if (!conducts(tile)) return std::pair{false, false};
        const auto index = static_cast<std::size_t>(tile.y) * width + static_cast<std::size_t>(tile.x);
        if (visited[index]) return std::pair{false, false};
        visited[index] = true;
        return std::pair{true, false};
    });
}

} // namespace openlrr::construction
