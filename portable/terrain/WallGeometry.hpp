#pragma once
#include "TerrainGeometry.hpp"
#include <vector>
#include <stdexcept>
#include <cstdint>
namespace lrr::portable {
// Shared corner topology for the existing native renderer's cavern model.
// A corner is lowered if any incident tile is exposed. Not a retail binary replica.
class WallGeometry {
 unsigned w,h; float rise; std::vector<uint8_t> open; std::vector<float> base;
 std::size_t tile(unsigned x,unsigned y) const {if(x>=w||y>=h)throw std::out_of_range("tile");return std::size_t(y)*w+x;}
 std::size_t vertex(unsigned x,unsigned y) const {if(x>w||y>h)throw std::out_of_range("vertex");return std::size_t(y)*(w+1)+x;}
public:
 WallGeometry(unsigned width,unsigned height,float wallRise):w(width),h(height),rise(wallRise){if(!w||!h||w>4096||h>4096||!std::isfinite(rise)||rise<=0)throw std::invalid_argument("geometry");open.resize(std::size_t(w)*h);base.resize(std::size_t(w+1)*(h+1));}
 void expose(unsigned x,unsigned y,bool value=true){open[tile(x,y)]=value;}
 bool exposed(unsigned x,unsigned y)const{return open[tile(x,y)]!=0;}
 void setBase(unsigned x,unsigned y,float z){if(!std::isfinite(z)||!std::isfinite(z+rise))throw std::invalid_argument("height");base[vertex(x,y)]=z;}
 bool lowered(unsigned x,unsigned y)const{vertex(x,y);for(int dy=-1;dy<=0;++dy)for(int dx=-1;dx<=0;++dx){int a=int(x)+dx,b=int(y)+dy;if(a>=0&&b>=0&&a<int(w)&&b<int(h)&&exposed(a,b))return true;}return false;}
 float height(unsigned x,unsigned y)const{return base[vertex(x,y)]+(lowered(x,y)?0:rise);}
 unsigned mask(unsigned x,unsigned y)const{tile(x,y);return unsigned(lowered(x,y))|unsigned(lowered(x+1,y))<<1|unsigned(lowered(x,y+1))<<2|unsigned(lowered(x+1,y+1))<<3;}
 TerrainQuad quad(unsigned x,unsigned y)const{tile(x,y);std::array<float,4> a{height(x,y),height(x+1,y),height(x,y+1),height(x+1,y+1)};return {a,TerrainQuad::alternate(a)};}
 std::array<Vec3,6> mesh(unsigned x,unsigned y,float size)const{if(!std::isfinite(size)||size<=0||!std::isfinite(size*float(std::max(w,h))))throw std::invalid_argument("size");auto v=quad(x,y).vertices(size);for(auto &p:v){p.x+=float(x)*size;p.z+=float(y)*size;}return v;}
};
}
