#include "openlrr_random.h"

// OpenLRR's recovered MS Quick C recurrence, documented in
// src/openlrr/engine/core/Random.hpp and src/openlrr/legacy.h.
// Keep the uint32_t wrap, including on 64-bit host systems.
uint32_t openlrr_random_next(openlrr_random_state* state)
{
    state->value = state->value * UINT32_C(214013) + UINT32_C(2531011);
    return (state->value >> 16u) & UINT32_C(0x7fff);
}
