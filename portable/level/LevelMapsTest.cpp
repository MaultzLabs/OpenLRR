#include "LevelMaps.h"
#include <cstdlib>
#include <array>
#include <iostream>
#include <fstream>

namespace {
using namespace openlrr::asset;
using namespace openlrr::mission;
using Bytes = std::vector<uint8_t>;
void check(bool ok, const char* what) {
    if (!ok) { std::cerr << "FAILED: " << what << '\n'; std::exit(1); }
}
void put(Bytes& out, uint32_t x, unsigned n, bool be = false) {
    for (unsigned i = 0; i < n; ++i)
        out.push_back(static_cast<uint8_t>(x >> (8 * (be ? n-i-1 : i))));
}
Bytes map(uint32_t x, uint32_t y, std::initializer_list<uint16_t> cells) {
    Bytes out{'M','A','P',' '};
    put(out, uint32_t(8 + 2 * cells.size()), 4);
    put(out, x, 4); put(out, y, 4);
    for (uint16_t v : cells) put(out, v, 2);
    return out;
}
uint16_t crc(const Bytes& b) {
    uint16_t sum = 0;
    for (const auto v : b) {
        sum ^= v;
        for (int i = 0; i < 8; ++i) sum = uint16_t((sum >> 1) ^ ((sum & 1) ? 0xa001 : 0));
    }
    return sum;
}
Bytes m2_literal(const Bytes& raw) {
    Bytes packed;
    size_t at = 0;
    unsigned used = 8;
    const auto bits = [&](std::string_view code) {
        for (const auto c : code) {
            if (used == 8) { at = packed.size(); packed.push_back(0); used = 0; }
            if (c == '1') packed[at] = uint8_t(packed[at] | (0x80u >> used));
            ++used;
        }
    };
    bits("00");
    for (const auto b : raw) { bits("0"); packed.push_back(b); }
    bits("1111"); packed.push_back(0); bits("0");
    Bytes rnc{'R','N','C',2};
    put(rnc, uint32_t(raw.size()), 4, true);
    put(rnc, uint32_t(packed.size()), 4, true);
    put(rnc, crc(raw), 2, true);
    put(rnc, crc(packed), 2, true);
    rnc.insert(rnc.end(), {0,1});
    rnc.insert(rnc.end(), packed.begin(), packed.end());
    return rnc;
}
Bytes text(std::string_view s) { return Bytes(s.begin(), s.end()); }
struct Entry { std::string path; Bytes data; uint32_t decoded_size = 0; };
Bytes archive(std::initializer_list<Entry> entries) {
    Bytes out{'W','W','A','D'};
    put(out, uint32_t(entries.size()), 4);
    for (const auto& e : entries) {
        out.insert(out.end(), e.path.begin(), e.path.end()); out.push_back(0);
    }
    for (size_t i = 0; i < entries.size(); ++i) out.push_back(0);
    auto offset = uint32_t(out.size() + 16 * entries.size());
    for (const auto& e : entries) {
        const auto size = uint32_t(e.data.size());
        put(out, e.decoded_size ? 2 : 0, 4);
        put(out, size, 4); put(out, e.decoded_size ? e.decoded_size : size, 4);
        put(out, offset, 4);
        offset += size;
    }
    for (const auto& e : entries) out.insert(out.end(), e.data.begin(), e.data.end());
    return out;
}
std::string cfg(std::string_view terrain = "levels\\01\\terrain.map") {
    return "Lego* {\r\nLevels\r\n{ LeVeL01 {\r\n"
           "; comment with braces } }\r\nTerrainMap " + std::string(terrain) +
           " ; ignored\r\nTerrainMap ignored.map\r\nPredugMap levels/01/predug.map\r\n"
           "SurfaceMap levels/01/height.map\r\nCryOreMap levels/01/crystal.map\r\n"
           "PathMap levels/01/path.map\r\nBlockPointersMap levels/01/tutorial.map\r\n} } }\r\n";
}
}
int main(int argc, char** argv) {
    const auto terrain = map(3,2,{4,3,99,1,2,99}), predug = map(3,2,{1,0,88,0,0,88});
    const auto height = map(3,2,{0xabcd,0x1234,99,1,1,99});
    const auto empty = map(3,2,{0,0,0,0,0,0});
    const auto crystals = map(3,2,{0,10,99,0,0,99});
    const auto paths = map(3,2,{2,0,0,0,0,0});
    const auto pointers = map(3,2,{0,7,0,0,0,0});
    const auto low = archive({{"LEGO.CFG", text(cfg("missing.map"))},
        {"LEVELS/01/TERRAIN.MAP", empty}, {"LEVELS/01/PREDUG.MAP", predug},
        {"levels/01/height.map", height}, {"levels/01/crystal.map", crystals},
        {"levels/01/path.map", paths}, {"levels/01/tutorial.map", pointers}});
    const auto high = archive({{"Lego.cfg", text(cfg())},
        {"Levels\\01\\Terrain.map", m2_literal(terrain), uint32_t(terrain.size())}});
    const std::array entries{*WadView::open(high), *WadView::open(low)};
    const auto load = boot_level_maps(entries, "lEvElS::LeVeL01");
    if (!load) std::cerr << level_load_status_name(load.status) << ": " << load.detail << '\n';
    check(bool(load), "config plus required and optional MAP boot");
    check(load.maps->width() == 2 && load.maps->height() == 1, "border excluded");
    const auto a = load.maps->tile(0,0), b = load.maps->tile(1,0);
    check(a && a->terrain == 4 && a->predug == 1 && a->elevation == 0xabcd && a->path == 2, "uint16 and layer semantics");
    check(b && b->terrain == 3 && b->cry_ore == 10 && b->block_pointer == 7, "RNC map override and optional layers");
    check(!load.maps->tile(2,0) && !load.maps->tile(0,1) &&
          load.maps->elevations().at(2,1) == 99, "border preserved only as vertex");
    auto m = terrain;
    for (size_t n = 0; n < m.size(); ++n)
        check(!MapGrid::decode(std::span(m).first(n)), "every truncation rejected");
    m.push_back(0);
    check(!MapGrid::decode(m), "trailing data rejected");
    m = terrain; m[8] = 0; m[9] = 0;
    check(!MapGrid::decode(m), "zero width rejected");
    m[8] = 0xff; m[9] = 0xff;
    check(!MapGrid::decode(m), "oversized width rejected");
    auto check_with = [&](const Bytes& overlay, LevelLoadStatus status) {
        const std::array mounts{*WadView::open(overlay), *WadView::open(low)};
        check(boot_level_maps(mounts).status == status, "expected overlay error");
    };
    check_with(archive({{"Lego.cfg", text(cfg("../escape.map"))}}), LevelLoadStatus::unsafe_path);
    check_with(archive({{"Lego.cfg", text("Lego* {")}}), LevelLoadStatus::invalid_config);
    check_with(archive({{"Lego.cfg", text("Lego* {}")}}), LevelLoadStatus::missing_setting);
    check_with(archive({{"Lego.cfg", text(cfg("nothing.map"))}}), LevelLoadStatus::missing_entry);
    check_with(archive({{"Lego.cfg", text(cfg())}, {"levels/01/terrain.map", {1}, 28}}),
               LevelLoadStatus::unreadable_entry);
    check_with(archive({{"Lego.cfg", text(cfg())}, {"levels/01/terrain.map", {1}, 32'000'001}}),
               LevelLoadStatus::oversized_entry);
    check_with(archive({{"Lego.cfg", text(cfg())}, {"levels/01/terrain.map", {1}}}),
               LevelLoadStatus::invalid_map);
    check_with(archive({{"Lego.cfg", text(cfg())}, {"levels/01/crystal.map", map(2,2,{1,2,3,4})}}),
               LevelLoadStatus::dimensions_mismatch);
    check(boot_level_maps({}, "Level01").status == LevelLoadStatus::missing_config, "empty archives");
    check(boot_level_maps(entries, "Levels::Level01::thing").status == LevelLoadStatus::invalid_level_id,
          "nested or unsafe level id rejected");
    const auto no_optional = load_level_maps(entries, {"levels/01/terrain.map", "levels/01/predug.map",
        "levels/01/height.map", {}, {}, {}});
    check(no_optional && no_optional.maps->tile(1,0)->cry_ore == 0, "omitted optional layers");
    if (argc == 3) {
        const auto write = [](const char* path, const Bytes& b) {
            std::ofstream out(path, std::ios::binary);
            return bool(out.write(reinterpret_cast<const char*>(b.data()), std::streamsize(b.size())));
        };
        check(write(argv[1], low) && write(argv[2], high), "write synthetic CLI fixtures");
    }
    std::cout << "PASS: WWAD -> Lego.cfg -> RNC2/retail-format MAP -> playable tiles\n";
}
