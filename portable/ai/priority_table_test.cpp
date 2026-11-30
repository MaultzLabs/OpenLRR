#include "priority_table.h"

#include <array>
#include <cstdlib>
#include <iostream>
#include <limits>

using openlrr::ai::ConfigPriority;
using openlrr::ai::Priority;
using openlrr::ai::PriorityTable;

#define CHECK(expr) do { if (!(expr)) { std::cerr << __LINE__ << ": " #expr "\n"; std::abort(); } } while (false)

int main() {
    PriorityTable table;
    constexpr std::array<std::int32_t, 27> original {
        55, 49, 49, 40, 60, 20, 70, 49, 20, 5, 15, 49, 49, 49, 49, 56, 49,
        49, 49, 99, 49, 90, 49, 0, 20, 30, 99
    };
    for (std::size_t i = 0; i < original.size(); ++i) {
        const auto id = static_cast<Priority>(i);
        CHECK(table.value(id) == original[i]);
        CHECK(table.isOff(id) == false);
    }
    CHECK(PriorityTable::parseName("ai_PRIORITY_CRYSTAL") == Priority::Crystal);
    CHECK(PriorityTable::parseName("AI_Priority_AttackRockMonster") == Priority::AttackRockMonster);
    CHECK(!PriorityTable::parseName("AI_Priority_Count"));
    CHECK(!PriorityTable::parseName("Ore"));
    CHECK(!PriorityTable::parseName("AI_Priority_Ore "));

    CHECK(table.setOff(Priority::Steal, true));
    CHECK(table.setValue(Priority::Steal, 77));
    CHECK(table.loadLevel({
        {"AI_Priority_Ore", "ON"},
        {"Unrecognized", "YES"},
        {"AI_Priority_Crystal", "error"},
        {"AI_Priority_Clearing", "nO"},
        {"AI_Priority_Construction", "yEs"},
        {"AI_Priority_Destruction", "TrUe"},
        {"AI_Priority_Request", "1"},
    }));
    CHECK(table.rowCount() == 6);
    CHECK(table.row(0) == Priority::Ore);
    CHECK(table.row(5) == Priority::Request);
    CHECK(!table.row(6));
    CHECK(table.value(Priority::Ore) == 80);
    CHECK(table.value(Priority::Crystal) == 75);
    CHECK(table.value(Priority::Request) == 55);
    CHECK(table.isOff(Priority::Ore) == false);
    CHECK(table.isOff(Priority::Crystal) == true);
    CHECK(table.isOff(Priority::Construction) == false);
    CHECK(table.isOff(Priority::Destruction) == false);
    CHECK(table.isOff(Priority::Request) == true);

    CHECK(!table.moveUp(0));
    CHECK(!table.moveTop(6));
    CHECK(table.moveUp(1));
    CHECK(table.row(0) == Priority::Crystal);
    CHECK(table.value(Priority::Crystal) == 80);
    CHECK(table.value(Priority::Ore) == 75);
    CHECK(!table.toggleRow(0));
    CHECK(table.isOff(Priority::Crystal) == false);
    CHECK(table.toggleRow(0) == Priority::Crystal);
    CHECK(table.toggleRow(1) == Priority::Ore);
    CHECK(table.moveTop(2));
    CHECK(table.row(0) == Priority::Clearing);
    CHECK(table.row(1) == Priority::Crystal);
    CHECK(table.row(2) == Priority::Ore);
    CHECK(table.value(Priority::Clearing) == 80);
    CHECK(table.value(Priority::Crystal) == 75);
    CHECK(table.value(Priority::Ore) == 70);
    CHECK(table.isOff(Priority::Clearing) == true);
    CHECK(!table.toggleRow(0));
    CHECK(table.isOff(Priority::Clearing) == false);
    CHECK(!table.toggleRow(100));

    table.resetLevel();
    CHECK(table.row(0) == Priority::Ore);
    CHECK(table.row(2) == Priority::Clearing);
    CHECK(table.value(Priority::Ore) == 80);
    CHECK(table.isOff(Priority::Ore) == false);
    CHECK(table.isOff(Priority::Clearing) == true);
    CHECK(table.isOff(Priority::Steal) == true);
    CHECK(table.value(Priority::Steal) == 77);

    std::array<ConfigPriority, 28> overflow;
    overflow.fill({"AI_Priority_Ore", "OFF"});
    CHECK(!table.loadLevel(overflow.data(), overflow.size()));
    CHECK(!table.loadLevel(nullptr, 1));
    CHECK(table.rowCount() == 6);
    CHECK(table.isOff(Priority::Ore) == false);
    CHECK(table.loadLevel(overflow.data(), overflow.size() - 1));
    CHECK(table.rowCount() == 27);
    CHECK(table.value(Priority::Ore) == -50);
    CHECK(table.isOff(Priority::Ore) == true);
    CHECK(table.loadLevel({}));
    CHECK(table.rowCount() == 0);
    CHECK(table.value(Priority::Ore) == -50);

    constexpr auto negative = static_cast<Priority>(-1);
    constexpr auto huge = static_cast<Priority>(std::numeric_limits<std::int32_t>::max());
    CHECK(!table.value(negative));
    CHECK(!table.isOff(huge));
    CHECK(!table.setOff(negative, true));
    CHECK(!table.setValue(Priority::Count, 0));
}
