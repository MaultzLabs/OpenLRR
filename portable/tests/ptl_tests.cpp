#include "openlrr/mission/ptl.hpp"

#include <limits>

using openlrr::mission::MessageType;
using openlrr::mission::PtlTable;

constexpr bool orderedSingleHop() {
    PtlTable table;
    if (table.translate(10) != 10) return false;
    if (!table.append(10, 20) || !table.append(10, 99) ||
        !table.append(20, 30) || !table.append(30, 30) ||
        !table.append(40, 0) || !table.append(0, 50)) return false;
    return table.translate(10) == 20 && table.translate(20) == 30 &&
           table.translate(30) == 30 && table.translate(40) == 0 &&
           table.translate(0) == 50 && table.translate(11) == 11;
}

constexpr bool capacityAndReset() {
    PtlTable table;
    for (std::size_t i = 0; i < PtlTable::capacity; ++i) {
        const auto type = static_cast<MessageType>(i);
        if (!table.append(type, -type)) return false;
    }
    if (table.append(90, 91) || table.size() != PtlTable::capacity ||
        table.translate(39) != -39 || table.translate(90) != 90) return false;
    table.clear();
    if (table.size() != 0 || table.translate(39) != 39) return false;
    constexpr auto min = std::numeric_limits<MessageType>::min();
    constexpr auto max = std::numeric_limits<MessageType>::max();
    return table.append(max, min) && table.translate(max) == min;
}

static_assert(orderedSingleHop());
static_assert(capacityAndReset());

int main() {
    return orderedSingleHop() && capacityAndReset() ? 0 : 1;
}
