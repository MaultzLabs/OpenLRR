#include "priority_table.h"

#include <utility>

namespace openlrr::ai {
namespace {

constexpr auto count = static_cast<std::size_t>(Priority::Count);
constexpr std::array names {
    "Crystal", "Ore", "DefaultCollect", "Destruction", "Construction", "Request",
    "Reinforce", "Repair", "Clearing", "Storage", "Refining", "HealthLow", "GetIn",
    "Upgrade", "BuildPath", "AttackRockMonster", "Barrier", "FindLoad", "Recharge",
    "UpgradeBuilding", "Gather", "Steal", "Punch", "Depart", "AttackPath",
    "AttackObject", "Congregate"
};
static_assert(names.size() == count);

constexpr auto toIndex(Priority type) noexcept { return static_cast<std::size_t>(type); }
constexpr auto valueForRow(std::size_t row) noexcept {
    return 80 - 5 * static_cast<std::int32_t>(row);
}

constexpr char lowerAscii(char c) noexcept {
    return (c >= 'A' && c <= 'Z') ? static_cast<char>(c + ('a' - 'A')) : c;
}

bool equalAscii(std::string_view a, std::string_view b) noexcept {
    if (a.size() != b.size()) return false;
    for (std::size_t i = 0; i < a.size(); ++i) {
        if (lowerAscii(a[i]) != lowerAscii(b[i])) return false;
    }
    return true;
}

} // namespace

PriorityTable::PriorityTable() noexcept {
    // AITask_Initialise, LegoRR.exe 00401c30. Startup off flags are zeroed.
    values_.fill(49);
    constexpr std::pair<Priority, std::int32_t> defaults[] = {
        {Priority::Crystal, 55}, {Priority::Destruction, 40}, {Priority::Construction, 60},
        {Priority::Request, 20}, {Priority::Reinforce, 70}, {Priority::Clearing, 20},
        {Priority::Storage, 5}, {Priority::Refining, 15}, {Priority::AttackRockMonster, 56},
        {Priority::UpgradeBuilding, 99}, {Priority::Steal, 90}, {Priority::Depart, 0},
        {Priority::AttackPath, 20}, {Priority::AttackObject, 30}, {Priority::Congregate, 99},
    };
    for (const auto& entry : defaults) values_[toIndex(entry.first)] = entry.second;
}

std::optional<Priority> PriorityTable::parseName(std::string_view name) noexcept {
    // AIPriority_GetType, 00401bf0: case-insensitive match against registered full enum names.
    constexpr std::string_view prefix = "AI_Priority_";
    if (name.size() <= prefix.size() || !equalAscii(name.substr(0, prefix.size()), prefix))
        return std::nullopt;
    name.remove_prefix(prefix.size());
    for (std::size_t i = 0; i < names.size(); ++i) {
        if (equalAscii(name, names[i])) return static_cast<Priority>(i);
    }
    return std::nullopt;
}

bool PriorityTable::loadLevel(const ConfigPriority* entries, std::size_t size) noexcept {
    // Priorities_LoadLevel, 0045d210. No mutation before bounds validation.
    if (size != 0 && entries == nullptr) return false;
    std::array<InitialRow, count_> initial{};
    std::size_t rows = 0;
    for (std::size_t i = 0; i < size; ++i) {
        const auto type = parseName(entries[i].name);
        if (!type) continue;
        if (rows == count_) return false;
        const auto value = entries[i].value;
        const bool enabled = equalAscii(value, "YES") || equalAscii(value, "TRUE") ||
                             equalAscii(value, "ON");
        initial[rows++] = {*type, !enabled};
    }
    initial_ = initial;
    rowCount_ = rows;
    resetLevel();
    return true;
}

void PriorityTable::resetLevel() noexcept {
    // Priorities_Reset, 0045d1c0. Non-panel priorities are not touched.
    for (std::size_t i = 0; i < rowCount_; ++i) {
        order_[i] = initial_[i].type;
        setValue(order_[i], valueForRow(i));
        setOff(order_[i], initial_[i].off);
    }
}

std::optional<Priority> PriorityTable::row(std::size_t index) const noexcept {
    return index < rowCount_ ? std::optional{order_[index]} : std::nullopt;
}

bool PriorityTable::moveUp(std::size_t index) noexcept {
    // Priorities_MovePriorityUp, 0045d730.
    if (index == 0 || index >= rowCount_) return false;
    std::swap(order_[index], order_[index - 1]);
    setValue(order_[index], valueForRow(index));
    setValue(order_[index - 1], valueForRow(index - 1));
    return true;
}

bool PriorityTable::moveTop(std::size_t index) noexcept {
    // Priorities_MovePriorityTop, 0045d6b0.
    if (index == 0 || index >= rowCount_) return false;
    const auto type = order_[index];
    for (; index > 0; --index) {
        order_[index] = order_[index - 1];
        setValue(order_[index], valueForRow(index));
    }
    order_[0] = type;
    setValue(type, valueForRow(0));
    return true;
}

std::optional<Priority> PriorityTable::toggleRow(std::size_t index) noexcept {
    // Priorities_TurnPriorityOff, 0045d7b0.
    const auto type = row(index);
    if (!type) return std::nullopt;
    const auto off = !*isOff(*type);
    setOff(*type, off);
    if (off && (*type == Priority::Crystal || *type == Priority::Ore)) return type;
    return std::nullopt;
}

std::optional<std::int32_t> PriorityTable::value(Priority type) const noexcept {
    const auto i = toIndex(type);
    return i < count_ ? std::optional{values_[i]} : std::nullopt;
}
std::optional<bool> PriorityTable::isOff(Priority type) const noexcept {
    const auto i = toIndex(type);
    return i < count_ ? std::optional{disabled_[i]} : std::nullopt;
}
bool PriorityTable::setValue(Priority type, std::int32_t value) noexcept {
    const auto i = toIndex(type);
    if (i >= count_) return false;
    values_[i] = value;
    return true;
}
bool PriorityTable::setOff(Priority type, bool off) noexcept {
    const auto i = toIndex(type);
    if (i >= count_) return false;
    disabled_[i] = off;
    return true;
}

} // namespace openlrr::ai
