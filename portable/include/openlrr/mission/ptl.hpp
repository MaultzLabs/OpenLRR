#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

namespace openlrr::mission {

// Retail PTL_Globs at 0x00556be0 holds at most 40 rules. Preserve
// insertion order: PTL_TranslateEvent (0x0045db30) applies the first hit
// exactly once, even if its target would match another rule.
using MessageType = std::int32_t;
class PtlTable {
public:
    static constexpr std::size_t capacity = 40;

    constexpr void clear() noexcept { size_ = 0; }
    constexpr std::size_t size() const noexcept { return size_; }

    [[nodiscard]] constexpr bool append(MessageType from, MessageType to) noexcept {
        if (size_ == capacity) return false;
        rules_[size_++] = Rule{from, to};
        return true;
    }

    [[nodiscard]] constexpr MessageType translate(MessageType type) const noexcept {
        for (std::size_t i = 0; i < size_; ++i) {
            if (rules_[i].from == type) return rules_[i].to;
        }
        return type;
    }

private:
    struct Rule { MessageType from; MessageType to; };
    std::array<Rule, capacity> rules_{};
    std::size_t size_{};
};

} // namespace openlrr::mission
