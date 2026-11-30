#include "../terrain/TextureAtlas.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <set>
#include <iostream>
using A=lrr::portable::TextureAtlas;
int main(){unsigned count=0;for(unsigned id=0;id<256;++id){for(auto f:{A::Family::Rock,A::Family::Ice,A::Family::Lava}){try{auto p=A::path(f,id);assert(A::known(id));assert(p.substr(p.size()-4)==".BMP");++count;}catch(const std::invalid_argument&){assert(!A::known(id));}}}assert(A::path(A::Family::Ice,69)=="World/WorldTextures/IceSplit/Ice45.BMP");for(unsigned d=0;d<4;++d)for(bool r:{false,true}){auto a=A::corners(d,r);assert((std::set<A::UV>(a.begin(),a.end()).size()==4));assert(a==A::corners((d+unsigned(r))%4,false));}for(unsigned m=1;m<=5;++m){assert(A::wall(m,A::Wall::Flat)==m);assert(A::wall(m,A::Wall::Roof)==32+m);assert(A::wall(m,A::Wall::Corner)==48+m);assert(A::wall(m,A::Wall::Outer)==80+m);}std::cout<<count<<" valid texture paths; 768 family/ID checks, 8 UV orientations, 20 wall mappings passed\n";}
