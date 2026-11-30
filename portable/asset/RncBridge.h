#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Return zero on success. The output size must be exact and nonoverlapping. */
int openlrr_decode_rnc(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size);

/* Historical native bridge: returns one on success, zero on failure. Output is
   unchanged on failure, and input/output are capped at 4MB plus the RNC header. */
int lrr_rnc_decode(const uint8_t* input, size_t input_size, uint8_t* output, size_t output_size);

#ifdef __cplusplus
}
#endif
