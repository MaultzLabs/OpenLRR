#include "Rnc.h"
#include "RncBridge.h"
#include "Wad.h"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string_view>
#include <vector>

namespace {
using namespace openlrr::asset;
using Bytes = std::vector<uint8_t>;

void check(bool condition, const char* message) {
    if (!condition) {
        std::cerr << message << '\n';
        std::exit(1);
    }
}
void append(Bytes& dest, std::span<const uint8_t> src) {
    dest.insert(dest.end(), src.begin(), src.end());
}
uint16_t checksum(std::span<const uint8_t> bytes) {
    unsigned crc = 0;
    for (auto byte : bytes) {
        crc ^= byte;
        for (int i = 0; i < 8; ++i) {
            const auto carry = crc & 1;
            crc >>= 1;
            if (carry) crc ^= 0xa001;
        }
    }
    return static_cast<uint16_t>(crc);
}
void put(Bytes& bytes, uint32_t value, unsigned n, bool little = false) {
    for (unsigned i = 0; i < n; ++i)
        bytes.push_back(static_cast<uint8_t>(value >> (8 * (little ? i : n - 1 - i))));
}
Bytes wrap(unsigned method, unsigned blocks, const Bytes& payload, const Bytes& decoded) {
    Bytes result{'R','N','C',static_cast<uint8_t>(method)};
    put(result, static_cast<uint32_t>(decoded.size()), 4);
    put(result, static_cast<uint32_t>(payload.size()), 4);
    put(result, checksum(decoded), 2);
    put(result, checksum(payload), 2);
    result.push_back(0);
    result.push_back(static_cast<uint8_t>(blocks));
    append(result, payload);
    return result;
}

// Deliberately use explicit codewords in fixtures rather than duplicating
// the decoder's length and distance trees.
struct M2Writer {
    Bytes payload;
    size_t control{};
    unsigned used{8};
    void bits(std::string_view code) {
        for (auto c : code) {
            if (used == 8) {
                control = payload.size();
                payload.push_back(0);
                used = 0;
            }
            if (c == '1') payload[control] |= 0x80 >> used;
            ++used;
        }
    }
    void bytes(std::span<const uint8_t> data) { append(payload, data); }
    void byte(uint8_t value) { payload.push_back(value); }
    void mark(bool again) { bits("1111"); byte(0); bits(again ? "1" : "0"); }
};
struct M1Writer {
    Bytes payload;
    size_t control{};
    unsigned used{16};
    void bits(unsigned v, unsigned count) {
        for (unsigned i = 0; i < count; ++i) {
            if (used == 16) {
                control = payload.size();
                payload.push_back(0);
                payload.push_back(0);
                used = 0;
            }
            if (v & (1u << i)) payload[control + used / 8] |= 1u << (used % 8);
            ++used;
        }
    }
    void table(std::initializer_list<unsigned> depths) {
        bits(static_cast<unsigned>(depths.size()), 5);
        for (auto d : depths) bits(d, 4);
    }
};

void decode_expected(const Bytes& packed, const Bytes& decoded, const char* description) {
    Bytes buffer(decoded.size());
    const auto status = decode_rnc(packed, buffer);
    if (status != RncStatus::ok) std::cerr << "Codec status " << static_cast<int>(status) << ": ";
    check(status == RncStatus::ok && buffer == decoded, description);
}

Bytes m1_fixture() {
    M1Writer wire;
    wire.bits(0, 2);
    // Block 1: literal 'X', three bytes via a distance-one overlap, no trailing literal.
    wire.table({1,1});
    wire.table({1});
    wire.table({0,1});
    wire.bits(2, 16);
    wire.bits(1,1);
    wire.payload.push_back('X');
    wire.bits(0,1);
    wire.bits(0,1);
    wire.bits(0,1);
    // Block 2: one literal 'Y', then a distance-two back reference across the block boundary.
    wire.table({1,1});
    wire.table({0,1});
    wire.table({1});
    wire.bits(2, 16);
    wire.bits(1,1);
    wire.payload.push_back('Y');
    wire.bits(0,1);
    wire.bits(0,1);
    wire.bits(0,1);
    return wrap(1, 2, wire.payload, {'X','X','X','X','Y','X','Y'});
}

// Recovered OpenLRR-RNC-Regression archive's Method 1 match/multiblock
// matrix, expressed against the consolidated caller-owned decoder API.
void check_recovered_m1_matrix() {
    for (unsigned blocks = 1; blocks <= 32; ++blocks) {
        for (unsigned distance = 1; distance <= 3; ++distance) {
            for (unsigned length = 2; length <= 5; ++length) {
                M1Writer wire;
                wire.bits(0, 2);
                auto val = [&](unsigned v) {
                    if (v == 0) wire.bits(0, 1);
                    else if (v == 1) wire.bits(1, 2);
                    else { wire.bits(3, 2); wire.bits(v - 2, 1); }
                };
                Bytes expected;
                for (unsigned block = 0; block < blocks; ++block) {
                    for (int table = 0; table < 3; ++table) wire.table({1, 2, 2});
                    wire.bits(2, 16);
                    val(distance);
                    for (unsigned j = 0; j < distance; ++j) {
                        const auto byte = static_cast<uint8_t>('A' + j);
                        wire.payload.push_back(byte);
                        expected.push_back(byte);
                    }
                    val(distance - 1);
                    val(length - 2);
                    for (unsigned j = 0; j < length; ++j)
                        expected.push_back(expected[expected.size() - distance]);
                    val(0);
                }
                decode_expected(wrap(1, blocks, wire.payload, expected), expected, "Recovered M1 matrix");
            }
        }
    }
}

void check_mutated_inputs() {
    uint32_t state = 0xa8510927;
    auto next = [&] {
        state = 1664525u * state + 1013904223u;
        return state >> 16;
    };
    for (unsigned i = 0; i < 4096; ++i) {
        const unsigned method = (i % 2) + 1;
        Bytes payload(next() % 96 + 1);
        for (auto& byte : payload) byte = static_cast<uint8_t>(next());
        payload[0] &= static_cast<uint8_t>(method == 1 ? 0xfc : 0x3f);
        const Bytes nominal(next() % 256);
        const auto encoded = wrap(method, next() % 4, payload, nominal);
        Bytes guarded(nominal.size() + 2, 0x7b);
        const auto actual = std::span(guarded).subspan(1, nominal.size());
        const auto status = decode_rnc(encoded, actual);
        check(guarded.front() == 0x7b && guarded.back() == 0x7b, "Guard bytes modified");
        check(status != RncStatus::ok || checksum(actual) == checksum(nominal), "Accepted invalid CRC");
    }
}

struct M2Fixture { Bytes pack; Bytes raw; Bytes payload; };
M2Fixture m2_fixture() {
    M2Writer wire;
    Bytes raw;
    wire.bits("00");
    wire.bits("101110000"); // shortest long literal: 12 bytes
    for (unsigned i = 0; i < 12; ++i) raw.push_back(static_cast<uint8_t>(i + 32));
    wire.bytes(raw);
    wire.bits("0");
    wire.byte('F');
    raw.push_back('F');
    auto match = [&](std::string_view bits, uint8_t low, size_t length, size_t distance) {
        wire.bits(bits);
        wire.byte(low);
        for (size_t i = 0; i < length; ++i) raw.push_back(raw[raw.size() - distance]);
    };
    match("110", 0, 2, 1);
    match("11100", 1, 3, 2);
    match("10000", 4, 4, 5);
    match("10100", 13, 5, 14);
    match("100100", 2, 6, 3);
    match("100110", 4, 7, 5);
    match("101100", 6, 8, 7);
    wire.mark(true);
    wire.bits("101111111"); // longest literal group: 72 bytes
    Bytes literal(72);
    for (size_t i = 0; i < literal.size(); ++i) literal[i] = static_cast<uint8_t>(i * 17);
    wire.bytes(literal);
    append(raw, literal);
    // Long single-byte distance-one copies build data large enough for 4,096.
    for (int i = 0; i < 16; ++i) {
        wire.bits("1111"); wire.byte(255); match("0", 0, 263, 1);
    }
    const std::array<std::string_view, 16> highs{
        "0","110","1000","1001","10101","10111","11101","11111",
        "101000","101001","101100","101101","111000","111001","111100","111101"
    };
    for (unsigned hi = 0; hi < highs.size(); ++hi) {
        wire.bits("1110");
        match(highs[hi], 255, 3, 256 * (hi + 1));
    }
    wire.mark(false);
    return {wrap(2, 2, wire.payload, raw), raw, wire.payload};
}

Bytes wad_fixture(const Bytes& m1, const Bytes& m2, size_t output2) {
    Bytes wad{'W','W','A','D'};
    put(wad, 3, 4, true);
    for (const std::string_view name : {"DATA\\FIRST.BIN","DATA\\SECOND.BIN","name.txt","src1","src2","src3"}) {
        wad.insert(wad.end(), name.begin(), name.end());
        wad.push_back(0);
    }
    const auto start = wad.size() + 48;
    for (uint32_t field : {2u, uint32_t(m1.size()), 7u, uint32_t(start),
            2u, uint32_t(m2.size()), uint32_t(output2), uint32_t(start + m1.size()),
            1u, 2u, 2u, uint32_t(start + m1.size() + m2.size())})
        put(wad, field, 4, true);
    append(wad,m1);
    append(wad,m2);
    wad.insert(wad.end(), {'h','i'});
    return wad;
}

Bytes file(const char* path) {
    std::ifstream in(path, std::ios::binary);
    check(in.good(), "Cannot open test input");
    return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
}

void verify_wad(const Bytes& bytes) {
    const auto wad = WadView::open(bytes);
    check(wad.has_value(), "Invalid retail WWAD");
    std::array<size_t,3> methods{};
    size_t stored = 0;
    for (size_t i = 0; i < wad->entries().size(); ++i) {
        const auto& entry = wad->entries()[i];
        check(entry.unpacked_size <= 50'000'000, "Retail entry exceeded 50MB guard");
        if (entry.compressed()) {
            RncHeader header;
            check(inspect_rnc(std::span(bytes).subspan(entry.offset, entry.packed_size), header) == RncStatus::ok,
                  "Invalid retail RNC header");
            ++methods[header.method];
        } else {
            ++stored;
        }
        Bytes decoded(entry.unpacked_size);
        RncStatus rnc;
        if (wad->read(i, decoded, &rnc) != WadStatus::ok) {
            std::cerr << entry.path << " codec status " << static_cast<int>(rnc) << '\n';
            check(false, "Retail asset failed to decode");
        }
    }
    std::cout << "WWAD stored=" << stored << " RNC0=" << methods[0] << " RNC1=" << methods[1] << " RNC2=" << methods[2] << '\n';
}
} // namespace

int main(int argc, char** argv) {
    if (argc == 3 && std::string_view(argv[1]) == "--wad") { verify_wad(file(argv[2])); return 0; }
    if (argc == 3) { decode_expected(file(argv[1]), file(argv[2]), "Differential fixture mismatch"); return 0; }
    check_recovered_m1_matrix();
    check_mutated_inputs();
    const Bytes crc_vector{'1','2','3','4','5','6','7','8','9'};
    check(checksum(crc_vector) == 0xbb3d, "CRC-16/ARC known vector");
    const auto m1 = m1_fixture();
    const auto m2 = m2_fixture();
    decode_expected(m1, {'X','X','X','X','Y','X','Y'}, "Method 1 multi-block and overlap");
    decode_expected(m2.pack, m2.raw, "Method 2 coverage fixture");
    decode_expected(wrap(0, 0, {'R','A','W'}, {'R','A','W'}), {'R','A','W'}, "Method 0");
    M2Writer empty; empty.bits("00"); empty.mark(false);
    decode_expected(wrap(2, 1, empty.payload, {}), {}, "Empty Method 2 stream");

    Bytes out(m2.raw.size());
    for (size_t n = 0; n < m2.payload.size(); ++n) {
        const Bytes truncated(m2.payload.begin(), m2.payload.begin() + n);
        check(decode_rnc(wrap(2, 2, truncated, m2.raw), out) != RncStatus::ok, "Truncation accepted");
    }
    auto corrupt = m2.pack;
    corrupt.back() ^= 1;
    check(decode_rnc(corrupt, out) == RncStatus::packed_crc, "Packed CRC mismatch not caught");
    corrupt = m2.pack;
    corrupt[12] ^= 1;
    check(decode_rnc(corrupt, out) == RncStatus::unpacked_crc, "Unpacked CRC mismatch not caught");
    corrupt = m2.pack;
    corrupt[3] = 3;
    check(decode_rnc(corrupt, out) == RncStatus::unsupported_method, "Unsupported method");
    corrupt = m2.pack;
    corrupt[17] = 1;
    check(decode_rnc(corrupt, out) == RncStatus::invalid_code, "Bad block count");
    M2Writer bad;
    bad.bits("00110"); bad.byte(255); bad.mark(false);
    check(decode_rnc(wrap(2, 1, bad.payload, {'!','!'}), std::span(out).first(2))
            == RncStatus::invalid_reference, "Out-of-range back reference");
    const Bytes too_small(5);
    check(decode_rnc(wrap(2, 2, m2.payload, too_small), std::span(out).first(5))
            == RncStatus::size_mismatch, "Caller output overflow");
    check(openlrr_decode_rnc(m2.pack.data(), m2.pack.size(), out.data(), out.size()) == 0 && out == m2.raw,
          "C bridge Method 2");
    check(openlrr_decode_rnc(nullptr, 20, nullptr, 0) != 0, "C bridge null pointer");
    check(lrr_rnc_decode(m2.pack.data(), m2.pack.size(), out.data(), out.size()) == 1 && out == m2.raw,
          "Recovered transactional C bridge valid RNC2");
    std::fill(out.begin(), out.end(), 0xa7);
    corrupt = m2.pack;
    corrupt[12] ^= 1;
    check(lrr_rnc_decode(corrupt.data(), corrupt.size(), out.data(), out.size()) == 0 &&
          std::all_of(out.begin(), out.end(), [](uint8_t byte) { return byte == 0xa7; }),
          "Recovered transactional C bridge preserves output even on output CRC failure");

    auto wad_bytes = wad_fixture(m1, m2.pack, m2.raw.size());
    const auto wad = WadView::open(wad_bytes);
    check(wad && wad->entries().size() == 3 && wad->find("/Data/First.bin/") == 0 &&
          wad->find("data/second.bin") == 1 && !wad->find("missing"), "WWAD entries and lookup");
    Bytes file1(7), file3(2);
    check(wad->read(0, file1) == WadStatus::ok && file1 == Bytes({'X','X','X','X','Y','X','Y'}), "WWAD RNC1");
    check(wad->read(1, out) == WadStatus::ok && out == m2.raw, "WWAD RNC2");
    check(wad->read(2, file3) == WadStatus::ok && file3 == Bytes({'h','i'}), "WWAD stored");
    check(wad->read(0, out) == WadStatus::size_mismatch && wad->read(3, file3) == WadStatus::not_found,
          "WWAD invalid reads");
    for (size_t n = 0; n < wad_bytes.size(); ++n)
        check(!WadView::open(std::span(wad_bytes).first(n)), "Truncated WWAD archive");
    return 0;
}
