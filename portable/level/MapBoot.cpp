#include "LevelMaps.h"
#include <filesystem>
#include <fstream>
#include <iostream>

int main(int argc, char** argv) {
    if (argc < 3 || argc > 4) {
        std::cerr << "Usage: openlrr_map_boot Level01 LegoRR0.wad [LegoRR1.wad]\n";
        return 2;
    }
    // The views borrow their archive bytes, and index 1 overrides index 0.
    std::vector<std::vector<uint8_t>> bytes;
    std::vector<openlrr::asset::WadView> wads;
    for (int i = argc - 1; i >= 2; --i) {
        std::error_code error;
        const std::filesystem::path path(argv[i]);
        if (!std::filesystem::is_regular_file(path, error) || error) {
            std::cerr << "Expected a readable WAD file: " << argv[i] << '\n';
            return 1;
        }
        const auto size = std::filesystem::file_size(path, error);
        if (error || size < 8 || size > 512'000'000) {
            std::cerr << "Invalid archive size: " << argv[i] << '\n';
            return 1;
        }
        auto& data = bytes.emplace_back(static_cast<size_t>(size));
        std::ifstream input(path, std::ios::binary);
        if (!input.read(reinterpret_cast<char*>(data.data()), static_cast<std::streamsize>(size))) {
            std::cerr << "Cannot read archive: " << argv[i] << '\n';
            return 1;
        }
        auto wad = openlrr::asset::WadView::open(data);
        if (!wad) { std::cerr << "Invalid WWAD: " << argv[i] << '\n'; return 1; }
        wads.push_back(std::move(*wad));
    }
    using namespace openlrr::mission;
    const auto load = boot_level_maps(wads, argv[1]);
    if (!load) {
        std::cerr << level_load_status_name(load.status) << ": " << load.detail << '\n';
        return 1;
    }
    size_t exposed_tiles = 0, resource_tiles = 0;
    for (uint32_t y = 0; y < load.maps->height(); ++y)
        for (uint32_t x = 0; x < load.maps->width(); ++x) {
            const auto t = load.maps->tile(x, y);
            if (!t) return 1;
            exposed_tiles += t->predug == 1 || t->predug == 3;
            resource_tiles += t->cry_ore != 0;
        }
    std::cout << argv[1] << ": " << load.maps->width() << 'x' << load.maps->height()
              << " playable tiles; " << exposed_tiles << " exposed, " << resource_tiles
              << " resource markers; MAP load only (not mission simulation)\n";
}
