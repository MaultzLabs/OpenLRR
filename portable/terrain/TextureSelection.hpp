#pragma once
#include "TextureAtlas.hpp"
namespace lrr::portable {
struct TextureSelection {
 enum class Surface { Ground, Wall, Crystal, Ore, Recharge, Water, Lava, ColdLava, SlugHole, Rubble, Erosion, Path, Foundation, Construction, Tunnel, Gap };
 struct Result { unsigned id, direction; };
 // N,E,S,W connection mask. Direction is clockwise from north.
 static Result select(Surface s,unsigned material,unsigned shape,unsigned direction,unsigned stage,unsigned mask,bool powered) {
 if(direction>3||mask>15) throw std::invalid_argument("orientation");
 switch(s){
 case Surface::Wall: if(shape>3)throw std::invalid_argument("shape");return {TextureAtlas::wall(material,static_cast<TextureAtlas::Wall>(shape)),direction};
 case Surface::Ground:return {0,direction};case Surface::Crystal:return {32,direction};case Surface::Ore:return {64,direction};case Surface::Recharge:return {103,direction};case Surface::Water:return {69,direction};case Surface::Lava:return {70,direction};case Surface::ColdLava:return {71,direction};case Surface::SlugHole:return {48,direction};case Surface::Tunnel:return {112,direction};case Surface::Gap:return {119,direction};case Surface::Construction:return {97,direction};case Surface::Foundation:return {powered?102u:118u,direction};
 case Surface::Rubble:if(stage>4)throw std::invalid_argument("rubble");return {stage?20-stage:0,direction};
 case Surface::Erosion:if(stage>4)throw std::invalid_argument("erosion");return {stage?6+16*(stage-1):0,direction};
 case Surface::Path: {unsigned id=96,rot=0; if(mask==0||mask==15)id=96;else for(unsigned r=0;r<4;++r){unsigned m=((mask>>r)|(mask<<(4-r)))&15; if(m==1){id=101;rot=r;break;}if(m==5){id=98;rot=r;break;}if(m==3){id=99;rot=r;break;}if(m==7){id=100;rot=r;break;}}return {powered?(id==96?113:id+16):id,rot};}
 }throw std::invalid_argument("surface");
 }
};
}
