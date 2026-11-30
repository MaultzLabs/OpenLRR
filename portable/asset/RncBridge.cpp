#include "RncBridge.h"
#include "Rnc.h"

#include <algorithm>
#include <vector>

int openlrr_decode_rnc(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size) {
    using namespace openlrr::asset;
    if ((!input && input_size) || (!output && output_size)) return static_cast<int>(RncStatus::invalid_header);
    return static_cast<int>(decode_rnc({input, input_size}, {output, output_size}));
}

int lrr_rnc_decode(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size) {
    using namespace openlrr::asset;
    constexpr size_t asset_limit = 4'000'000;
    if (!input || (!output && output_size) || input_size > asset_limit + 18 || output_size > asset_limit)
        return 0;
    const std::span<const uint8_t> encoded(input, input_size);
    RncHeader header;
    if (inspect_rnc(encoded, header) != RncStatus::ok || header.unpacked_size != output_size) return 0;
    try {
        std::vector<uint8_t> decoded(output_size);
        if (decode_rnc(encoded, decoded) != RncStatus::ok) return 0;
        if (output_size) std::copy(decoded.begin(), decoded.end(), output);
        return 1;
    } catch (...) {
        return 0;
    }
}
