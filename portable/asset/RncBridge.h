#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Return zero on success. The output size must be exact and nonoverlapping. */
int openlrr_decode_rnc(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size);

#ifdef __cplusplus
}
#endif
