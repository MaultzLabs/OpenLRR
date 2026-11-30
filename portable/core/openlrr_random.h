#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Per-simulation state, initialized with a seed. No ambient/global state.
 * The caller may persist the state as one uint32_t for deterministic replay.
 * The pointer passed to next must designate a writable state. */
typedef struct openlrr_random_state {
    uint32_t value;
} openlrr_random_state;

uint32_t openlrr_random_next(openlrr_random_state* state);

#ifdef __cplusplus
}
#endif
