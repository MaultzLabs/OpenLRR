#pragma once
#include <cmath>
#include <algorithm>
#include <array>
namespace lrr::portable {
struct Vec3 { float x,y,z; };
struct TerrainQuad {
 // SceneKit convention: Y up, X/Z horizontal. Corners TL, TR, BL, BR.
 std::array<float,4> h;
 static bool alternate(const std::array<float,4>& corners) noexcept {
  return std::abs(double(corners[0])-corners[3]) < std::abs(double(corners[1])-corners[2]);
 }
 bool rotated;
 float height(float u,float v) const {
  const double x=u, z=v;
  if(rotated) return static_cast<float>(z>=x ? (1-z)*h[0]+(z-x)*h[2]+x*h[3] : (1-x)*h[0]+(x-z)*h[1]+z*h[3]);
  return static_cast<float>(x+z<=1 ? (1-x-z)*h[0]+x*h[1]+z*h[2] : (x+z-1)*h[3]+(1-x)*h[2]+(1-z)*h[1]);
 }
 std::array<Vec3,6> vertices(float size) const {
  Vec3 a{0,h[0],0},b{size,h[1],0},c{0,h[2],size},d{size,h[3],size};
  return rotated ? std::array<Vec3,6>{a,c,d,a,d,b} : std::array<Vec3,6>{a,c,b,b,c,d};
 }
 static Vec3 normal(Vec3 a,Vec3 b,Vec3 c) {
  const double ux=double(b.x)-a.x, uy=double(b.y)-a.y, uz=double(b.z)-a.z;
  const double vx=double(c.x)-a.x, vy=double(c.y)-a.y, vz=double(c.z)-a.z;
  const double x=uy*vz-uz*vy, y=uz*vx-ux*vz, z=ux*vy-uy*vx;
  const double len=std::hypot(x,y,z);
  return len>0&&std::isfinite(len)?Vec3{float(x/len),float(y/len),float(z/len)}:Vec3{0,1,0};
 }
};
}
