#pragma once

#include <cstddef>
#include <cstdint>
#include <span>

namespace openlrr::asset {

enum class RncStatus {
    ok, invalid_header, unsupported_method, size_mismatch, packed_crc,
    unpacked_crc, truncated, invalid_code, invalid_reference, unsupported_flags
};

struct RncHeader {
    uint8_t method{};
    uint32_t unpacked_size{};
    uint32_t packed_size{};
    uint16_t unpacked_crc{};
    uint16_t packed_crc{};
    uint8_t blocks{};
};

RncStatus inspect_rnc(std::span<const uint8_t> input, RncHeader& header) noexcept;
// Caller owns exact-sized, nonoverlapping output. It may be partially modified on failure.
RncStatus decode_rnc(std::span<const uint8_t> input, std::span<uint8_t> output) noexcept;

} // namespace openlrr::asset
