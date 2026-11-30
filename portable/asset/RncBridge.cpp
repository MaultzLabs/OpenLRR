#include "RncBridge.h"
#include "Rnc.h"

int openlrr_decode_rnc(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size) {
    using namespace openlrr::asset;
    if ((!input && input_size) || (!output && output_size)) return static_cast<int>(RncStatus::invalid_header);
    return static_cast<int>(decode_rnc({input, input_size}, {output, output_size}));
}
