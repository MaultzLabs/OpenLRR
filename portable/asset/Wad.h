#pragma once
#include "Rnc.h"

#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace openlrr::asset {

struct WadEntry {
    std::string path;
    uint32_t flags{}, packed_size{}, unpacked_size{}, offset{};
    bool compressed() const noexcept { return (flags & 2u) != 0; }
};

enum class WadStatus { ok, invalid_archive, not_found, size_mismatch, invalid_resource };

class WadView {
    std::span<const uint8_t> bytes_;
    std::vector<WadEntry> entries_;
public:
    // The archive bytes must outlive the view. No payload is copied on open.
    static std::optional<WadView> open(std::span<const uint8_t> bytes);
    std::span<const WadEntry> entries() const noexcept { return entries_; }
    std::optional<size_t> find(std::string_view path) const noexcept;
    WadStatus read(size_t index, std::span<uint8_t> output, RncStatus* codec_error = nullptr) const noexcept;
};

} // namespace openlrr::asset
