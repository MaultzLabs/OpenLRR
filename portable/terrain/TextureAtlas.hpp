#pragma once
#include "texture_transitions.hpp"
#include <array>
#include <string>
#include <stdexcept>
namespace lrr::portable {
struct TextureAtlas {
 enum class Family { Rock, Ice, Lava };
 enum class Wall { Flat, Roof, Corner, Outer };
 using UV = std::array<float,2>;
 static bool known(unsigned id) { switch(id) {
 case 0:case 1:case 2:case 3:case 4:case 5:case 6:case 7:case 16:case 17:case 18:case 19:case 22:case 32:case 33:case 34:case 35:case 36:case 37:case 38:case 48:case 49:case 50:case 51:case 52:case 53:case 54:case 64:case 69:case 70:case 71:case 81:case 82:case 83:case 84:case 85:case 96:case 97:case 98:case 99:case 100:case 101:case 102:case 103:case 112:case 113:case 114:case 115:case 116:case 117:case 118:case 119:return true;default:return false;}}
 static std::string path(Family family,unsigned id) {if(!known(id))throw std::invalid_argument("texture ID"); const char* f=nullptr;switch(family){case Family::Rock:f="Rock";break;case Family::Ice:f="Ice";break;case Family::Lava:f="Lava";break;}if(!f)throw std::invalid_argument("family"); const char* hex="0123456789ABCDEF";return std::string("World/WorldTextures/")+f+"Split/"+f+hex[id>>4]+hex[id&15]+".BMP";}
 static unsigned wall(unsigned material,Wall shape){if(material<1||material>5)throw std::invalid_argument("wall material");switch(shape){case Wall::Flat:return material;case Wall::Roof:return 32+material;case Wall::Corner:return 48+material;case Wall::Outer:return 80+material;}throw std::invalid_argument("wall shape");}
 // Recovered SetBlockTexture order: right,left,down,up (1,3,2,0).
 static std::array<UV,4> corners(unsigned direction,bool rotated){if(direction>3)throw std::invalid_argument("direction");const auto quad=openlrr::terrain::static_uv(static_cast<std::uint8_t>(direction),rotated);std::array<UV,4> out{};for(unsigned i=0;i<4;++i)out[i]={quad[i].u,quad[i].v};return out;}
};
}
