#include "../terrain/TerrainGeometry.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <cstdio>
#include <limits>
using namespace lrr::portable;
int main(){const float f=std::numeric_limits<float>::max();TerrainQuad extreme{{f,-f,-f,f},false};assert(std::isfinite(extreme.height(.5f,.5f)));assert(extreme.height(.5f,0)==0);auto n=TerrainQuad::normal({0,f,0},{0,-f,f},{f,-f,0});assert(n.y>0);int count=0;for(bool r:{false,true})for(int a=-3;a<=3;++a)for(int b=-3;b<=3;++b)for(int c=-3;c<=3;++c)for(int d=-3;d<=3;++d){TerrainQuad q{{float(a),float(b),float(c),float(d)},r};assert(q.height(0,0)==a&&q.height(1,0)==b&&q.height(0,1)==c&&q.height(1,1)==d);auto p=q.vertices(1);for(int i=0;i<6;i+=3){auto n=q.normal(p[i],p[i+1],p[i+2]);assert(n.y>0&&std::abs(std::hypot(n.x,n.y,n.z)-1)<1e-5);for(int j=0;j<=10;++j)for(int k=0;k<=10-j;++k){float u=j/10.f,v=k/10.f,w=1-u-v;auto x=w*p[i].x+u*p[i+1].x+v*p[i+2].x;auto z=w*p[i].z+u*p[i+1].z+v*p[i+2].z;auto y=w*p[i].y+u*p[i+1].y+v*p[i+2].y;assert(std::abs(q.height(x,z)-y)<1e-5);++count;}}}printf("PASS: %d triangle interpolation samples\n",count);}
