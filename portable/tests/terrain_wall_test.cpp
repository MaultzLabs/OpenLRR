#include "../terrain/WallGeometry.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <iostream>
using namespace lrr::portable;
int main(){unsigned cases=0;for(unsigned pattern=0;pattern<512;++pattern){WallGeometry g(3,3,2);for(unsigned y=0;y<3;++y)for(unsigned x=0;x<3;++x)g.expose(x,y,(pattern>>(y*3+x))&1);for(unsigned y=0;y<3;++y)for(unsigned x=0;x<3;++x){auto q=g.quad(x,y);if(g.exposed(x,y))for(float h:q.h)assert(h==0);if(x<2){auto r=g.quad(x+1,y);assert(q.h[1]==r.h[0]&&q.h[3]==r.h[2]);}if(y<2){auto r=g.quad(x,y+1);assert(q.h[2]==r.h[0]&&q.h[3]==r.h[1]);}auto v=g.mesh(x,y,1);for(int i=0;i<6;i+=3){auto n=TerrainQuad::normal(v[i],v[i+1],v[i+2]);assert(n.y>0);assert(std::abs(std::hypot(n.x,n.y,n.z)-1)<1e-5);}++cases;}}WallGeometry g(2,2,3);g.setBase(1,1,4);assert(g.height(1,1)==7);g.expose(0,0);assert(g.height(1,1)==4);g.expose(0,0,false);assert(g.height(1,1)==7);try{g.expose(2,0);assert(false);}catch(const std::out_of_range&){}std::cout<<cases<<" tile configurations passed across 512 neighborhoods\n";}
