#include "ground_contact.hpp"

#include <cmath>
#include <cstdlib>
#include <iostream>
#include <limits>

namespace {
#define REQUIRE(e) do { if (!(e)) { std::cerr << #e << " at line " << __LINE__ << '\n'; std::exit(1); } } while (0)

bool near(float a, float b)
{
    return std::fabs(a - b) <= 1e-5f;
}
}

int main()
{
    using namespace openlrr::vehicles;
    const float nan = std::numeric_limits<float>::quiet_NaN();
    const Vec3 towardX {1, 0, 0};
    const Vec3 oldUp {0, 0, 1};
    const Vec3 unknownUp {nan, 0, 0};

    const auto noWheels = alignToTerrain(towardX, oldUp, nullptr);
    REQUIRE(!noWheels.aligned && noWheels.forward.x == 1 && noWheels.containerUp.z == -1);

    const std::array<Vec3, 4> flat {{{0,0,0}, {0,1,0}, {1,1,0}, {1,0,0}}};
    const auto level = alignToTerrain(towardX, oldUp, &flat);
    REQUIRE(level.aligned && near(level.wheelLastUp.z, 1) && near(level.containerUp.z, -1));
    REQUIRE(near(level.forward.x, 1) && near(level.forward.z, 0));

    const std::array<Vec3, 4> slope {{{0,0,0}, {0,1,0}, {1,1,1}, {1,0,1}}};
    const auto instant = alignToTerrain(towardX, unknownUp, &slope);
    REQUIRE(instant.aligned && near(instant.wheelLastUp.x, -std::sqrt(0.5f)));
    REQUIRE(near(instant.forward.x, 0.5f) && near(instant.forward.z, 0.5f));
    REQUIRE(near(instant.containerUp.x, -instant.wheelLastUp.x));
    const auto eased = alignToTerrain(towardX, oldUp, &slope);
    REQUIRE(eased.aligned && near(eased.wheelLastUp.x / eased.wheelLastUp.z,
                                 -std::sqrt(0.5f) / (std::sqrt(0.5f) + 0.4f)));
    REQUIRE(near(eased.forward.x * eased.wheelLastUp.x + eased.forward.z * eased.wheelLastUp.z, 0));

    const std::array<Vec3, 4> degenerate {};
    REQUIRE(!alignToTerrain(towardX, oldUp, &degenerate).aligned);
    REQUIRE(!alignToTerrain({0, 0, 1}, oldUp, &flat).aligned);
    REQUIRE(near(suspensionTravel(10, 7, 2), -1));
    REQUIRE(near(suspensionTravel(8, 7, 2), 1));
    REQUIRE(suspensionTravel(nan, 7, 2) == 0 && suspensionTravel(10, 7, -1) == 0);

    REQUIRE(near(wheelRollRadians({0,0,0}, {3,0,4}, towardX, 2), 2.5f));
    REQUIRE(near(wheelRollRadians({3,0,4}, {0,0,0}, towardX, 2), -2.5f));
    REQUIRE(near(wheelRollRadians({0,0,0}, {0,2,0}, towardX, 2), 1.0f));
    REQUIRE(wheelRollRadians({0,0,0}, {2,0,0}, towardX, 0) == 0);
    REQUIRE(wheelRollRadians({0,0,0}, {nan,0,0}, towardX, 2) == 0);
}
