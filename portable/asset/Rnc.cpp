#include "Rnc.h"

#include <algorithm>
#include <array>

namespace openlrr::asset {
namespace {
constexpr size_t header_size = 18;

uint32_t big_endian(std::span<const uint8_t> bytes) noexcept {
    uint32_t result = 0;
    for (const auto byte : bytes) result = (result << 8) | byte;
    return result;
}

constexpr auto crc_table() {
    std::array<uint16_t, 256> table{};
    for (unsigned index = 0; index < table.size(); ++index) {
        unsigned crc = index;
        for (int bit = 0; bit < 8; ++bit) crc = (crc >> 1) ^ ((crc & 1) ? 0xa001u : 0);
        table[index] = static_cast<uint16_t>(crc);
    }
    return table;
}

uint16_t crc16(std::span<const uint8_t> data) noexcept {
    static constexpr auto table = crc_table();
    uint16_t crc = 0;
    for (const auto byte : data) crc = static_cast<uint16_t>((crc >> 8) ^ table[(crc ^ byte) & 0xff]);
    return crc;
}

// Bits and literal bytes share a single cursor. Buffered control bits are not
// discarded by literals; Method 1 prefetches at most one 16-bit word.
template<unsigned Method>
class Input {
    std::span<const uint8_t> data_;
    size_t cursor_{};
    unsigned remaining_{};
    unsigned word_{};

public:
    explicit Input(std::span<const uint8_t> bytes) : data_(bytes) {}
    bool byte(unsigned& value) noexcept {
        if (cursor_ == data_.size()) return false;
        value = data_[cursor_++];
        return true;
    }
    bool bits(unsigned count, unsigned& value) noexcept {
        value = 0;
        for (unsigned n = 0; n < count; ++n) {
            if (remaining_ == 0) {
                if (!byte(word_)) return false;
                remaining_ = 8;
                if constexpr (Method == 1) {
                    unsigned high;
                    if (byte(high)) {
                        word_ |= high << 8;
                        remaining_ = 16;
                    }
                }
            }
            if constexpr (Method == 1) {
                value |= (word_ & 1u) << n;
                word_ >>= 1;
                --remaining_;
            } else {
                value = (value << 1) | ((word_ >> (--remaining_)) & 1u);
            }
        }
        return true;
    }
    bool literal(std::span<uint8_t> output) noexcept {
        if (output.size() > data_.size() - cursor_) return false;
        std::copy_n(data_.begin() + cursor_, output.size(), output.begin());
        cursor_ += output.size();
        return true;
    }
    bool exhausted() const noexcept { return cursor_ == data_.size(); }
};

template<unsigned Method>
RncStatus literal(Input<Method>& input, std::span<uint8_t> out, size_t& cursor, unsigned count) noexcept {
    if (count > out.size() - cursor) return RncStatus::size_mismatch;
    if (!input.literal(out.subspan(cursor, count))) return RncStatus::truncated;
    cursor += count;
    return RncStatus::ok;
}

RncStatus copy(std::span<uint8_t> out, size_t& cursor, unsigned distance, unsigned count) noexcept {
    if (distance == 0 || distance > cursor) return RncStatus::invalid_reference;
    if (count > out.size() - cursor) return RncStatus::size_mismatch;
    for (; count != 0; --count, ++cursor) out[cursor] = out[cursor - distance];
    return RncStatus::ok;
}

class Huffman {
    std::array<unsigned, 16> start_{};
    std::array<unsigned, 16> count_{};
    std::array<unsigned, 16> index_{};
    std::array<unsigned, 16> symbol_{};
public:
    RncStatus read(Input<1>& input) noexcept {
        unsigned entries;
        if (!input.bits(5, entries)) return RncStatus::truncated;
        if (entries > 16) return RncStatus::invalid_code;
        std::array<unsigned, 16> depth{};
        for (unsigned i = 0; i < entries; ++i) {
            if (!input.bits(4, depth[i])) return RncStatus::truncated;
            if (depth[i]) ++count_[depth[i]];
        }
        unsigned codes = 0, symbols = 0;
        for (unsigned len = 1; len <= 15; ++len) {
            codes <<= 1;
            start_[len] = codes;
            index_[len] = symbols;
            codes += count_[len];
            if (codes > (1u << len)) return RncStatus::invalid_code;
            for (unsigned i = 0; i < entries; ++i)
                if (depth[i] == len) symbol_[symbols++] = i;
        }
        return RncStatus::ok;
    }

    RncStatus value(Input<1>& input, unsigned& value) const noexcept {
        unsigned code = 0;
        for (unsigned len = 1; len <= 15; ++len) {
            unsigned bit;
            if (!input.bits(1, bit)) return RncStatus::truncated;
            code = (code << 1) | bit;
            const auto offset = code - start_[len];
            if (offset >= count_[len]) continue;
            const auto category = symbol_[index_[len] + offset];
            if (category <= 1) {
                value = category;
                return RncStatus::ok;
            }
            if (!input.bits(category - 1, value)) return RncStatus::truncated;
            value |= 1u << (category - 1);
            return RncStatus::ok;
        }
        return RncStatus::invalid_code;
    }
};

RncStatus method1(std::span<const uint8_t> data, std::span<uint8_t> out, unsigned blocks) noexcept {
    Input<1> stream(data);
    unsigned flags;
    if (!stream.bits(2, flags)) return RncStatus::truncated;
    if ((flags & 1u) != 0) return RncStatus::unsupported_flags;
    size_t written = 0;
    unsigned completed = 0;
    while (written < out.size()) {
        Huffman raw, distance, length;
        for (auto* table : {&raw, &distance, &length})
            if (const auto s = table->read(stream); s != RncStatus::ok) return s;
        unsigned runs;
        if (!stream.bits(16, runs)) return RncStatus::truncated;
        if (runs == 0) return RncStatus::invalid_code;
        for (unsigned run = 0; run < runs; ++run) {
            if (run != 0) {
                unsigned offset, count;
                if (auto s = distance.value(stream, offset); s != RncStatus::ok) return s;
                if (auto s = length.value(stream, count); s != RncStatus::ok) return s;
                if (auto s = copy(out, written, offset + 1, count + 2); s != RncStatus::ok) return s;
            }
            unsigned count;
            if (auto s = raw.value(stream, count); s != RncStatus::ok) return s;
            if (auto s = literal(stream, out, written, count); s != RncStatus::ok) return s;
        }
        ++completed;
    }
    return blocks && (completed & 0xffu) != blocks ? RncStatus::invalid_code : RncStatus::ok;
}

bool method2_distance(Input<2>& stream, unsigned& distance) noexcept {
    unsigned high = 0, wide, branch, bit;
    if (!stream.bits(1, wide)) return false;
    if (wide) {
        if (!stream.bits(1, high) || !stream.bits(1, branch)) return false;
        if (branch) {
            if (!stream.bits(1, bit)) return false;
            high = 4 + 2 * high + bit;
            if (!stream.bits(1, branch)) return false;
            if (!branch) {
                if (!stream.bits(1, bit)) return false;
                high = 2 * high + bit;
            }
        } else if (high == 0) {
            if (!stream.bits(1, bit)) return false;
            high = 2 + bit;
        }
    }
    unsigned low;
    if (!stream.byte(low)) return false;
    distance = 256 * high + low + 1;
    return true;
}

RncStatus method2(std::span<const uint8_t> data, std::span<uint8_t> out, unsigned blocks) noexcept {
    Input<2> stream(data);
    unsigned flags;
    if (!stream.bits(2, flags)) return RncStatus::truncated;
    if ((flags & 1u) != 0) return RncStatus::unsupported_flags;
    size_t written = 0;
    unsigned completed = 0;
    for (;;) {
        unsigned prefix;
        if (!stream.bits(1, prefix)) return RncStatus::truncated;
        if (!prefix) {
            if (auto s = literal(stream, out, written, 1); s != RncStatus::ok) return s;
            continue;
        }

        if (!stream.bits(1, prefix)) return RncStatus::truncated;
        unsigned count = 2, distance;
        if (!prefix) {
            unsigned a, extended;
            if (!stream.bits(1, a) || !stream.bits(1, extended)) return RncStatus::truncated;
            count = 4 + a;
            if (extended) {
                unsigned b;
                if (!stream.bits(1, b)) return RncStatus::truncated;
                count = 2 * count - 2 + b;
            }
            if (count == 9) {
                unsigned words;
                if (!stream.bits(4, words)) return RncStatus::truncated;
                if (auto s = literal(stream, out, written, 12 + 4 * words); s != RncStatus::ok) return s;
                continue;
            }
        } else {
            if (!stream.bits(1, prefix)) return RncStatus::truncated;
            if (!prefix) {
                if (!stream.byte(distance)) return RncStatus::truncated;
                if (auto s = copy(out, written, distance + 1, 2); s != RncStatus::ok) return s;
                continue;
            }
            if (!stream.bits(1, prefix)) return RncStatus::truncated;
            count = 3;
            if (prefix) {
                if (!stream.byte(count)) return RncStatus::truncated;
                if (count != 0) {
                    count += 8;
                } else {
                    if (!stream.bits(1, prefix)) return RncStatus::truncated;
                    ++completed;
                    // The count field wraps after 255 blocks, and some encoders leave
                    // it unset. The stream's marker is the authoritative delimiter.
                    if (prefix) continue;
                    if ((blocks && (completed & 0xffu) != blocks) || !stream.exhausted())
                        return RncStatus::invalid_code;
                    return written == out.size() ? RncStatus::ok : RncStatus::size_mismatch;
                }
            }
        }
        if (!method2_distance(stream, distance)) return RncStatus::truncated;
        if (auto s = copy(out, written, distance, count); s != RncStatus::ok) return s;
    }
}
} // namespace

RncStatus inspect_rnc(std::span<const uint8_t> input, RncHeader& header) noexcept {
    header = {};
    if (input.size() < header_size || input[0] != 'R' || input[1] != 'N' || input[2] != 'C')
        return RncStatus::invalid_header;
    if (input[3] > 2) return RncStatus::unsupported_method;
    RncHeader candidate{input[3], big_endian(input.subspan(4, 4)), big_endian(input.subspan(8, 4)),
        static_cast<uint16_t>(big_endian(input.subspan(12, 2))),
        static_cast<uint16_t>(big_endian(input.subspan(14, 2))), input[17]};
    if (candidate.packed_size != input.size() - header_size) return RncStatus::size_mismatch;
    header = candidate;
    return RncStatus::ok;
}

RncStatus decode_rnc(std::span<const uint8_t> input, std::span<uint8_t> output) noexcept {
    RncHeader header;
    if (auto s = inspect_rnc(input, header); s != RncStatus::ok) return s;
    if (header.unpacked_size != output.size()) return RncStatus::size_mismatch;
    const auto data = input.subspan(header_size);
    if (crc16(data) != header.packed_crc) return RncStatus::packed_crc;
    if (header.method == 0) {
        if (data.size() != output.size()) return RncStatus::size_mismatch;
        std::copy(data.begin(), data.end(), output.begin());
    } else {
        const auto s = header.method == 1 ? method1(data, output, header.blocks)
                                          : method2(data, output, header.blocks);
        if (s != RncStatus::ok) return s;
    }
    return crc16(output) == header.unpacked_crc ? RncStatus::ok : RncStatus::unpacked_crc;
}
} // namespace openlrr::asset
