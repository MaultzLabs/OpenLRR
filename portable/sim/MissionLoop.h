#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <vector>

namespace openlrr::sim {

struct TilePos {
    std::uint32_t x{};
    std::uint32_t y{};
    friend bool operator==(TilePos, TilePos) = default;
};

enum class Surface : std::uint8_t { floor, drillable, solid };

struct Tile {
    Surface surface{Surface::solid};
    std::uint16_t drill_ticks{};  // Resolved by the rules/asset adapter.
    std::uint16_t crystals{};    // Released on break; loose crystals on floor.
};

struct MissionConfig {
    std::uint32_t width{};
    std::uint32_t height{};
    std::vector<Tile> tiles;     // Row-major.
    TilePos raider{};
    TilePos storage{};          // Walkable drop position, not building geometry.
    std::uint32_t crystals_required{};
};

enum class Phase { briefing, active, completed };
enum class Task { idle, moving, drilling, collecting, returning, depositing };
enum class Order { accepted, not_active, busy, invalid_target, no_route };

// An explicit deterministic gameplay slice. One call to tick advances one
// simulation tick, independent of wall-clock and rendering time.
class MissionLoop final {
public:
    explicit MissionLoop(MissionConfig config);
    [[nodiscard]] bool start();
    [[nodiscard]] Order drill(TilePos wall);
    [[nodiscard]] Order haul(TilePos loose_crystals);
    [[nodiscard]] bool cancel();
    void tick();

    [[nodiscard]] Phase phase() const { return phase_; }
    [[nodiscard]] Task task() const { return task_; }
    [[nodiscard]] TilePos raider() const { return raider_; }
    [[nodiscard]] std::uint32_t deposited() const { return deposited_; }
    [[nodiscard]] bool carrying_crystal() const { return carrying_; }
    [[nodiscard]] const Tile* tile(TilePos pos) const;
    [[nodiscard]] std::uint16_t drill_progress(TilePos pos) const;

private:
    [[nodiscard]] bool valid(TilePos pos) const;
    [[nodiscard]] std::size_t index(TilePos pos) const;
    [[nodiscard]] TilePos pos(std::size_t idx) const;
    [[nodiscard]] std::array<TilePos, 4> neighbors(TilePos pos) const;
    [[nodiscard]] std::optional<std::vector<TilePos>>
        route(TilePos start, TilePos goal, bool adjacent) const;
    void follow(std::vector<TilePos> steps, Task travelling, Task arrival);
    void clear_order();

    MissionConfig map_;
    std::vector<std::uint16_t> drilled_;
    TilePos raider_;
    TilePos target_;
    Phase phase_{Phase::briefing};
    Task task_{Task::idle};
    Task arrival_{Task::idle};
    std::vector<TilePos> steps_;
    std::size_t step_{};
    std::uint32_t deposited_{};
    bool carrying_{};
};

}  // namespace openlrr::sim
