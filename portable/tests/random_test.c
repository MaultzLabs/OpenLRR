#include "openlrr_random.h"

#include <stdio.h>

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "%s failed at %d\n", #test, __LINE__); return 1; } } while (0)

int main(void)
{
    openlrr_random_state standard = { 1u };
    const uint32_t expected[] = {41u, 18467u, 6334u, 26500u, 19169u, 15724u};
    openlrr_random_state edge = { UINT32_MAX };
    CHECK(openlrr_random_next(&edge) == 35u);
    CHECK(edge.value == UINT32_C(2316998));

    for (unsigned i = 0; i < sizeof(expected) / sizeof(expected[0]); ++i) {
        CHECK(openlrr_random_next(&standard) == expected[i]);
        /* Another stream must not affect this stream. */
        CHECK(openlrr_random_next(&edge) <= 0x7fffu);
    }

    openlrr_random_state restored = { standard.value };
    for (unsigned i = 0; i < 65536u; ++i) {
        const uint32_t next = openlrr_random_next(&standard);
        CHECK(next <= 0x7fffu);
        CHECK(openlrr_random_next(&restored) == next);
        CHECK(standard.value == restored.value);
    }
    return 0;
}
