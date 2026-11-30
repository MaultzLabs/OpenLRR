#pragma once
#include <array>
#include <vector>
#include <cmath>
#include <stdexcept>
#include <algorithm>
#include <cstddef>
namespace lrr {
struct UV { float u=0,v=0; };
class WaterUV {
 struct Tile { bool active=false,rotated=false; std::array<UV,4> uv{}; };
 std::size_t w,h; std::vector<Tile> tiles; std::vector<UV> targets; std::vector<std::size_t> active;
 static constexpr std::array<UV,4> base{{{0,1},{1,1},{1,0},{0,0}}};
 static std::size_t checked(std::size_t w,std::size_t h){if(!w||!h||w>4096||h>4096)throw std::invalid_argument("dimensions");return w*h;}
 std::size_t index(std::size_t x,std::size_t y) const {if(x>=w||y>=h)throw std::out_of_range("tile");return y*w+x;}
 public:
 WaterUV(std::size_t width,std::size_t height):w(width),h(height),tiles(checked(w,h)),targets((w+1)*(h+1)){for(auto& t:tiles)t.uv=base;}
 bool enable(std::size_t x,std::size_t y,bool on=true){auto i=index(x,y);auto& t=tiles[i];if(t.active==on)return true;if(on){if(active.size()==2500)return false;active.push_back(i);}else{active.erase(std::find(active.begin(),active.end(),i));}t.active=on;return true;}
 void rotate(std::size_t x,std::size_t y,bool r){auto& t=tiles[index(x,y)];if(t.rotated!=r){if(r)std::rotate(t.uv.begin(),t.uv.end()-1,t.uv.end());else std::rotate(t.uv.begin(),t.uv.begin()+1,t.uv.end());t.rotated=r;}}
 const std::array<UV,4>& coordinates(std::size_t x,std::size_t y)const{return tiles[index(x,y)].uv;}
 std::size_t count()const{return active.size();}
 template<class Random> void update(float elapsed,Random&& random){if(!std::isfinite(elapsed)||elapsed<=0.001f)return;float a=50.f/elapsed,b=1.f/(a+1.f);for(auto i:active){auto& t=tiles[i];std::size_t x=i%w,y=i/w;for(std::size_t j=0;j<4;++j){std::size_t dx=(j==1||j==2),dy=(j>=2);auto& target=targets[(y+dy)*(w+1)+x+dx];auto& current=t.uv[(j+std::size_t(t.rotated))%4];UV goal{target.u+base[j].u,target.v+base[j].v};float d=std::hypot(current.u-goal.u,current.v-goal.v);UV start=goal;if(d<=.36f){start=current;if(d<.05f){float r1=random(),r2=random();float n=std::hypot(r1,r2);if(std::isfinite(n)&&n>0){target={(target.u+r1/n)*.3f,(target.v+r2/n)*.3f};goal={target.u+base[j].u,target.v+base[j].v};}}}current={b*(a*start.u+goal.u),b*(a*start.v+goal.v)};}}}
};
}
