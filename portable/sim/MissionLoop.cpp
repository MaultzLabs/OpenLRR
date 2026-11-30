#include "MissionLoop.h"

#include <algorithm>
#include <limits>
#include <stdexcept>
#include <utility>

namespace openlrr::sim {
namespace {
constexpr auto unseen = std::numeric_limits<std::size_t>::max();
constexpr std::uint64_t max_tiles = 1024 * 1024;
}

MissionLoop::MissionLoop(MissionConfig config)
    : map_(std::move(config)), raider_(map_.raider) {
    const auto total = std::uint64_t{map_.width} * map_.height;
    if (!total || total > max_tiles || map_.tiles.size() != total ||
        !valid(raider_) || !valid(map_.storage) || !map_.crystals_required ||
        tile(raider_)->surface != Surface::floor ||
        tile(map_.storage)->surface != Surface::floor)
        throw std::invalid_argument("invalid mission geometry or objective");
    for (const auto& cell : map_.tiles) {
        if ((cell.surface != Surface::floor && cell.surface != Surface::drillable &&
             cell.surface != Surface::solid) ||
            (cell.surface == Surface::drillable && !cell.drill_ticks) ||
            (cell.surface != Surface::drillable && cell.drill_ticks) ||
            (cell.surface == Surface::solid && cell.crystals))
            throw std::invalid_argument("inconsistent mission tile");
    }
    drilled_.resize(map_.tiles.size());
}

bool MissionLoop::valid(TilePos p) const { return p.x < map_.width && p.y < map_.height; }

std::size_t MissionLoop::index(TilePos p) const {
    return std::size_t{p.y} * map_.width + p.x;
}

TilePos MissionLoop::pos(std::size_t i) const {
    return {static_cast<std::uint32_t>(i % map_.width),
            static_cast<std::uint32_t>(i / map_.width)};
}

const Tile* MissionLoop::tile(TilePos p) const {
    return valid(p) ? &map_.tiles[index(p)] : nullptr;
}

std::uint16_t MissionLoop::drill_progress(TilePos p) const {
    return valid(p) ? drilled_[index(p)] : 0;
}

std::array<TilePos, 4> MissionLoop::neighbors(TilePos p) const {
    // Unsigned underflow denotes an invalid tile, filtered before indexing.
    // Fixed tie-breaking (not retail route parity): north, east, south, west.
    return {{{p.x, p.y - 1u}, {p.x + 1u, p.y}, {p.x, p.y + 1u}, {p.x - 1u, p.y}}};
}

std::optional<std::vector<TilePos>>
MissionLoop::route(TilePos start, TilePos goal, bool adjacent) const {
    const auto approaches = neighbors(goal);
    std::vector<std::size_t> parents(map_.tiles.size(), unseen);
    std::vector<std::size_t> frontier{index(start)};
    parents[index(start)] = index(start);
    for (std::size_t next = 0; next < frontier.size(); ++next) {
        const auto node = frontier[next];
        const auto here = pos(node);
        if (adjacent ? std::find(approaches.begin(), approaches.end(), here) != approaches.end()
                     : here == goal) {
            std::vector<TilePos> path;
            for (auto i = node; i != index(start); i = parents[i])
                path.push_back(pos(i));
            std::reverse(path.begin(), path.end());
            return path;
        }
        for (const auto neighbor : neighbors(here)) {
            if (!valid(neighbor)) continue;
            const auto i = index(neighbor);
            if (parents[i] == unseen && map_.tiles[i].surface == Surface::floor) {
                parents[i] = node;
                frontier.push_back(i);
            }
        }
    }
    return std::nullopt;
}

void MissionLoop::follow(std::vector<TilePos> steps, Task travelling, Task arrival) {
    steps_ = std::move(steps);
    step_ = 0;
    task_ = steps_.empty() ? arrival : travelling;
    arrival_ = arrival;
}

void MissionLoop::clear_order() {
    steps_.clear();
    step_ = 0;
    task_ = arrival_ = Task::idle;
}

bool MissionLoop::start() {
    if (phase_ != Phase::briefing) return false;
    phase_ = Phase::active;
    return true;
}

Order MissionLoop::drill(TilePos wall) {
    if (phase_ != Phase::active) return Order::not_active;
    if (task_ != Task::idle) return Order::busy;
    const auto* cell = tile(wall);
    if (!cell || cell->surface != Surface::drillable) return Order::invalid_target;
    auto path = route(raider_, wall, true);
    if (!path) return Order::no_route;
    target_ = wall;
    follow(std::move(*path), Task::moving, Task::drilling);
    return Order::accepted;
}

Order MissionLoop::haul(TilePos loose) {
    if (phase_ != Phase::active) return Order::not_active;
    if (task_ != Task::idle) return Order::busy;
    const auto* cell = tile(loose);
    if (!cell || cell->surface != Surface::floor || !cell->crystals)
        return Order::invalid_target;
    auto path = route(raider_, loose, false);
    if (!path || !route(loose, map_.storage, false)) return Order::no_route;
    target_ = loose;
    follow(std::move(*path), Task::moving, Task::collecting);
    return Order::accepted;
}

bool MissionLoop::cancel() {
    if (phase_ != Phase::active || task_ == Task::idle || carrying_) return false;
    clear_order();
    return true;
}

void MissionLoop::tick() {
    if (phase_ != Phase::active) return;
    switch (task_) {
    case Task::idle: break;
    case Task::moving:
    case Task::returning:
        raider_ = steps_[step_++];
        if (step_ == steps_.size()) task_ = arrival_;
        break;
    case Task::drilling: {
        auto& cell = map_.tiles[index(target_)];
        if (++drilled_[index(target_)] < cell.drill_ticks) break;
        cell.surface = Surface::floor;
        cell.drill_ticks = 0;
        clear_order();
        break;
    }
    case Task::collecting: {
        auto path = route(raider_, map_.storage, false);
        if (!path) { clear_order(); break; }
        --map_.tiles[index(target_)].crystals;
        carrying_ = true;
        follow(std::move(*path), Task::returning, Task::depositing);
        break;
    }
    case Task::depositing:
        carrying_ = false;
        ++deposited_;
        clear_order();
        if (deposited_ == map_.crystals_required) phase_ = Phase::completed;
        break;
    }
}

}  // namespace openlrr::sim
