#include "openlrr/power_grid.hpp"

#include <array>
#include <limits>

using namespace openlrr::construction;

constexpr std::size_t index(Tile t) { return static_cast<std::size_t>(t.y * 4 + t.x); }

constexpr bool pathAndBuildingFlood()
{
    // Ring with one blocked corner, one pre-powered tile, and an isolated diagonal.
    constexpr std::array<char, 16> map{
        '.', 'P', '.', '.',
        'B', '.', 'P', 'P',
        'P', 'B', 'P', '.',
        '.', '.', '.', 'P'
    };
    std::array<bool, 16> powered{};
    powered[index({3, 1})] = true;
    std::array<Tile, 7> history{};
    std::size_t changes = 0;
    powerAdjacent({4, 4}, {1, 1}, [&](Tile t) { return map[index(t)] != '.'; },
                  [&](Tile t) { return powered[index(t)]; },
                  [&](Tile t) {
                      history.at(changes++) = t;
                      powered[index(t)] = true;
                  });
    return changes == 6 &&
           history[0] == Tile{1, 0} && history[1] == Tile{2, 1} &&
           history[2] == Tile{1, 2} && history[3] == Tile{0, 1} &&
           history[4] == Tile{2, 2} && history[5] == Tile{0, 2} &&
           !powered[index({1, 1})] && !powered[index({3, 3})];
}

constexpr bool conductiveCycleAndSeed()
{
    std::array<bool, 4> powered{};
    std::size_t changes = 0;
    auto idx = [](Tile t) { return static_cast<std::size_t>(t.y * 2 + t.x); };
    powerAdjacent({2, 2}, {0, 0}, [](Tile) { return true; },
                  [&](Tile t) { return powered[idx(t)]; },
                  [&](Tile t) {
                      if (!powered[idx(t)]) ++changes;
                      powered[idx(t)] = true;
                  });
    return changes == 4 && powered[0] && powered[1] && powered[2] && powered[3];
}

constexpr bool drainUsesFirstAcceptingGenerator()
{
    std::array<Tile, 3> attempts{};
    std::size_t count = 0;
    const auto result = drainAdjacent({4, 4}, {1, 1}, 3,
        [](Tile t) { return t == Tile{2, 1} || t == Tile{0, 1}; },
        [](Tile t) { return t == Tile{1, 0} || t == Tile{3, 1} || t == Tile{0, 2}; },
        [&](Tile t, std::int32_t amount) {
            attempts.at(count++) = t;
            return t != Tile{1, 0} && amount == 3;
        });
    return result && count == 2 && attempts[0] == Tile{1, 0} && attempts[1] == Tile{3, 1};
}

constexpr bool unsuccessfulDrainClearsVisitState()
{
    bool accept = false;
    std::size_t attempts = 0;
    auto run = [&] {
        return drainAdjacent({3, 2}, {0, 0}, 1,
            [](Tile t) { return t.x <= 1; },
            [](Tile t) { return t == Tile{2, 0}; },
            [&](Tile, std::int32_t) { ++attempts; return accept; });
    };
    if (run() || attempts != 1) return false;
    accept = true;
    return run() && attempts == 2;
}

constexpr bool borderAndInvalidSeeds()
{
    std::size_t calls = 0;
    auto mark = [&](Tile) { ++calls; return false; };
    const auto max = std::numeric_limits<std::int32_t>::max();
    powerAdjacent({max, 1}, {max - 1, 0}, mark, mark, mark);
    powerAdjacent({max, 1}, {max, 0}, mark, mark, mark);
    powerAdjacent({4, 0}, {0, 0}, mark, mark, mark);
    return calls == 1 && !drainAdjacent({4, 4}, {-1, 0}, 1, mark, mark,
                                      [&](Tile, std::int32_t) { ++calls; return true; }) &&
           calls == 1;
}

static_assert(pathAndBuildingFlood());
static_assert(conductiveCycleAndSeed());
static_assert(drainUsesFirstAcceptingGenerator());
static_assert(unsuccessfulDrainClearsVisitState());
static_assert(borderAndInvalidSeeds());

int main()
{
    return pathAndBuildingFlood() && conductiveCycleAndSeed() &&
           drainUsesFirstAcceptingGenerator() && unsuccessfulDrainClearsVisitState() &&
           borderAndInvalidSeeds() ? 0 : 1;
}
