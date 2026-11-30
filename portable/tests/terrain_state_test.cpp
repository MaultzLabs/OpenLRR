#include "../terrain/TerrainState.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <iostream>
using namespace lrr::portable;
int main(){TerrainState m(8,8);m.moveVertex(4,4,7);assert(m.quad(3,3).h[3]==7);assert(m.quad(4,4).h[0]==7);m.flatten(3,3,2,2,2);for(unsigned y=3;y<=5;y++)for(unsigned x=3;x<=5;x++)assert(m.elevation(x,y)==2);assert(m.elevation(2,2)==0);for(unsigned a=0;a<128;a++)for(unsigned b=0;b<128;b++){m.addMapping(a,b);assert(m.compatible(a,b)&&m.compatible(b,a));}assert(!m.compatible(254,254));m.addMapping(254,254);assert(m.compatible(254,254));m.setNoFade(4);assert(!m.canFade(4)&&m.canFade(5));m.setTexture(1,2,127,5);assert(m.texture(1,2)==127&&m.direction(1,2)==1);m.hide(1,2,true);assert(m.hidden(1,2));m.colour(1,2,{0,0.5,1});assert(m.colour(1,2)[1]==0.5);m.clearHighlight(1,2);assert(m.colour(1,2)[1]==1);try{m.flatten(7,7,2,2,0);assert(false);}catch(const std::invalid_argument&){} std::cout<<"Terrain state tests passed; 16384 texture pairs checked\n";}
