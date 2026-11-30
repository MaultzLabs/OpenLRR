#include "../terrain/texture_transitions.hpp"

#include <cstdlib>
#include <limits>

using namespace openlrr::terrain;

void check(bool value)
{
    if (!value) std::abort();
}

int main()
{
    constexpr auto zero = static_uv(0, false);
    static_assert(zero == QuadUV{{{0, 1}, {1, 1}, {1, 0}, {0, 0}}});
    static_assert(static_uv(0, true) == static_uv(1, false));
    static_assert(static_uv(3, true) == zero);
    static_assert(static_uv(255, true) == zero);
    static_assert(static_uv(1, false)[0] == zero[3]);

    TextureRules rules;
    constexpr Block a{0, 0}, b{1, 0}, outside{2, 0}, bottom{0, 2};
    check(!rules.block_pair_matches(a, 1, b, 1, 2, 2));
    rules.add_mapping(1, 1);
    rules.add_mapping(1, 2);
    rules.add_mapping(1, 2);
    rules.add_mapping(2, 3);
    rules.add_mapping(invalid_texture, 1);
    check(rules.block_pair_matches(a, 1, b, 1, 2, 2));
    check(rules.block_pair_matches(a, 1, b, 2, 2, 2));
    check(rules.block_pair_matches(b, 2, a, 1, 2, 2));
    check(!rules.block_pair_matches(a, 1, b, 3, 2, 2));
    check(!rules.block_pair_matches(a, 1, a, 2, 2, 2));
    check(!rules.block_pair_matches(a, 1, outside, 2, 2, 2));
    check(!rules.block_pair_matches(a, 1, bottom, 2, 2, 2));
    check(!rules.block_pair_matches(a, invalid_texture, b, 1, 2, 2));

    rules.mark_no_fade(2);
    rules.mark_no_fade(invalid_texture);
    FadeOverlays fades;
    check(!fades.add(rules, a, 2, 1, zero));
    check(!fades.add(rules, a, 1, 1, zero));
    check(!fades.add(rules, a, invalid_texture, 1, zero));
    check(!fades.add(rules, a, 1, invalid_texture, zero));
    for (std::uint32_t i = 0; i < 10; ++i)
        check(fades.add(rules, {i, 0}, 1, 2, i == 0 ? static_uv(1, false) : zero));
    check(!fades.add(rules, a, 1, 2, zero));
    check(fades.overlays()[0].texture == 1);
    check(fades.overlays()[0].uv == static_uv(1, false));
    check(fades.overlays()[0].alpha == 0.95f);
    fades.tick(-1);
    fades.tick(std::numeric_limits<float>::quiet_NaN());
    fades.tick(std::numeric_limits<float>::infinity());
    check(fades.overlays()[0].progress == 0.05f);
    fades.tick(5.0f);
    check(fades.overlays()[0].alpha == 0.95f);
    fades.tick(0.0f);
    check(fades.overlays()[0].alpha > 0.74f && fades.overlays()[0].alpha < 0.76f);
    fades.tick(25.0f);
    check(!fades.overlays()[0].active);
    check(fades.add(rules, b, 1, 2, zero));
    check(fades.overlays()[0].active && fades.overlays()[0].block == b);
}
