#include "ground_contact.hpp"

#include <cmath>

namespace openlrr::vehicles {
namespace {
constexpr Vec3 kContainerUp {0.0f, 0.0f, -1.0f};

bool finite(Vec3 v) noexcept
{
    return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

Vec3 subtract(Vec3 a, Vec3 b) noexcept
{
    return {a.x - b.x, a.y - b.y, a.z - b.z};
}

float dot(Vec3 a, Vec3 b) noexcept
{
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

Vec3 cross(Vec3 a, Vec3 b) noexcept
{
    return {a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x};
}

bool normalize(Vec3& value) noexcept
{
    const float length = std::sqrt(dot(value, value));
    if (!(length > 0.0f) || !std::isfinite(length))
        return false;
    value = {value.x / length, value.y / length, value.z / length};
    return true;
}

bool validRadius(float radius) noexcept
{
    return radius > 0.0f && std::isfinite(radius);
}
}

// Recovered Vehicle_SetPosition, LegoRR.exe @0046d640; plane order matches
// Maths_PlaneNormal @004797f0. For missing/degenerate footprints keep the
// stock no-wheels orientation instead of passing invalid vectors to render.
TerrainPose alignToTerrain(Vec3 forward, Vec3 previousUp,
                           const std::array<Vec3, 4>* contacts) noexcept
{
    const TerrainPose fallback {previousUp, forward, kContainerUp, false};
    if (!contacts || !finite(forward))
        return fallback;

    const auto& p = *contacts;
    Vec3 planeA = cross(subtract(p[0], p[1]), subtract(p[2], p[0]));
    Vec3 planeB = cross(subtract(p[2], p[3]), subtract(p[0], p[2]));
    if (!normalize(planeA) || !normalize(planeB))
        return fallback;

    Vec3 up {planeA.x + planeB.x, planeA.y + planeB.y, planeA.z + planeB.z};
    if (!normalize(up))
        return fallback;
    if (!finite(previousUp))
        previousUp = up;
    up = {up.x + 0.4f * previousUp.x, up.y + 0.4f * previousUp.y,
          up.z + 0.4f * previousUp.z};
    if (!normalize(up))
        return fallback;

    const float parallel = dot(forward, up);
    forward = {forward.x - parallel * up.x, forward.y - parallel * up.y,
               forward.z - parallel * up.z};
    if (!finite(forward) || !(dot(forward, forward) > 0.0f))
        return fallback;
    return {up, forward, {-up.x, -up.y, -up.z}, true};
}

float suspensionTravel(float groundZ, float wheelNullZ, float radius) noexcept
{
    if (!validRadius(radius))
        return 0.0f;
    const float travel = -(groundZ - wheelNullZ - radius);
    return std::isfinite(travel) ? travel : 0.0f;
}

float wheelRollRadians(Vec3 previousCenter, Vec3 center, Vec3 forward,
                       float radius) noexcept
{
    if (!validRadius(radius) || !finite(forward))
        return 0.0f;
    const Vec3 delta = subtract(center, previousCenter);
    const float angle = std::sqrt(dot(delta, delta)) / radius;
    const float along = dot(delta, forward);
    if (!std::isfinite(angle) || !std::isfinite(along))
        return 0.0f;
    return along < 0.0f ? -angle : angle;
}

}
