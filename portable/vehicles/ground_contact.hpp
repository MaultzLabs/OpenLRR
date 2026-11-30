#pragma once
#include <array>

namespace openlrr::vehicles {

struct Vec3 {
    float x, y, z;
};

struct TerrainPose {
    // Original SetPosition stores the unnegated normal for the next update,
    // but passes the negative of that vector to the activity container.
    Vec3 wheelLastUp;
    Vec3 forward;
    Vec3 containerUp;
    bool aligned;
};

// Positions are the first four wheel nulls in asset order, after sampling
// terrain Z at each null's world XY. Use no pointer for a missing four-wheel
// footprint. This does not move scene nodes or sample Map3D itself.
TerrainPose alignToTerrain(Vec3 forward, Vec3 previousUp,
                           const std::array<Vec3, 4>* contacts) noexcept;

// Scene-graph adapter applies the resulting suspension displacement as a
// local Y translation, and computes wheel spin from post-suspension centers.
float suspensionTravel(float groundZ, float wheelNullZ, float wheelRadius) noexcept;
float wheelRollRadians(Vec3 previousCenter, Vec3 center, Vec3 forward,
                       float wheelRadius) noexcept;

}
