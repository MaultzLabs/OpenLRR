#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <initializer_list>
#include <optional>
#include <string_view>

namespace openlrr::ai {

// IDs match AI_Priority in src/openlrr/game/GameCommon.h.
enum class Priority : std::int32_t {
    Crystal, Ore, DefaultCollect, Destruction, Construction, Request,
    Reinforce, Repair, Clearing, Storage, Refining, HealthLow, GetIn, Upgrade,
    BuildPath, AttackRockMonster, Barrier, FindLoad, Recharge, UpgradeBuilding,
    Gather, Steal, Punch, Depart, AttackPath, AttackObject, Congregate, Count
};

struct ConfigPriority {
    std::string_view name;
    std::string_view value;
};

class PriorityTable {
public:
    PriorityTable() noexcept;
    static std::optional<Priority> parseName(std::string_view name) noexcept;

    // Reads entries in Lego.cfg order; traversing/parsing the CFG is the caller's job.
    // Returns false if recognised rows exceeded capacity; a failed load changes nothing.
    bool loadLevel(const ConfigPriority* entries, std::size_t count) noexcept;
    bool loadLevel(std::initializer_list<ConfigPriority> entries) noexcept {
        return loadLevel(entries.begin(), entries.size());
    }
    void resetLevel() noexcept;

    std::size_t rowCount() const noexcept { return rowCount_; }
    std::optional<Priority> row(std::size_t index) const noexcept;
    bool moveUp(std::size_t index) noexcept;
    bool moveTop(std::size_t index) noexcept;
    // Returns a type only when disabling Crystal or Ore (the retail UI warns).
    std::optional<Priority> toggleRow(std::size_t index) noexcept;

    std::optional<std::int32_t> value(Priority type) const noexcept;
    std::optional<bool> isOff(Priority type) const noexcept;
    bool setValue(Priority type, std::int32_t value) noexcept;
    bool setOff(Priority type, bool off) noexcept;

private:
    static constexpr std::size_t count_ = static_cast<std::size_t>(Priority::Count);
    struct InitialRow { Priority type; bool off; };
    std::array<std::int32_t, count_> values_{};
    std::array<bool, count_> disabled_{};
    std::array<Priority, count_> order_{};
    std::array<InitialRow, count_> initial_{};
    std::size_t rowCount_ = 0;
};

} // namespace openlrr::ai
