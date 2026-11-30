#include "../terrain/WaterUV.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <iostream>
int main(){lrr::WaterUV m(51,51);for(size_t i=0;i<2500;++i)assert(m.enable(i%51,i/51));assert(!m.enable(50,50));assert(m.enable(0,0));assert(m.count()==2500);m.enable(0,0,false);assert(m.enable(50,50));m.rotate(50,50,true);auto before=m.coordinates(50,50);m.update(.001f,[]{return .5f;});assert(before[0].u==m.coordinates(50,50)[0].u);for(int k=0;k<100;++k)m.update(1.f,[]{return .5f;});for(size_t y=0;y<51;++y)for(size_t x=0;x<51;++x)for(auto uv:m.coordinates(x,y)){assert(std::isfinite(uv.u)&&std::isfinite(uv.v));assert(uv.u>=0&&uv.u<1.5f&&uv.v>=0&&uv.v<1.5f);}lrr::WaterUV z(1,1);z.enable(0,0);z.update(1,[]{return 0.f;});assert(z.coordinates(0,0)[0].v==1.f);std::cout<<"Water UV tests passed\n";}
