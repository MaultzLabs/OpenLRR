#pragma once
#include "TerrainGeometry.hpp"
#include <vector>
#include "texture_transitions.hpp"
#include <cstddef>
#include <stdexcept>
namespace lrr::portable {
// Portable terrain state; renderer-independent, not a binary layout replica.
class TerrainState {
 struct Tile { unsigned texture=0, direction=0; bool hidden=false; std::array<float,3> colour{1,1,1}; };
 unsigned w,h; std::vector<float> heights; std::vector<Tile> tiles;
 openlrr::terrain::TextureRules rules;
 std::size_t vertex(unsigned x,unsigned y) const {if(x>w||y>h) throw std::out_of_range("vertex"); return std::size_t(y)*(w+1)+x;}
 std::size_t tile(unsigned x,unsigned y) const {if(x>=w||y>=h) throw std::out_of_range("tile"); return std::size_t(y)*w+x;}
 static openlrr::terrain::TextureId checkedTexture(unsigned t){
  if(t>=openlrr::terrain::invalid_texture) throw std::out_of_range("texture");
  return static_cast<openlrr::terrain::TextureId>(t);
 }
public:
 TerrainState(unsigned width,unsigned height):w(width),h(height){if(!w||!h||w>4096||h>4096) throw std::invalid_argument("dimensions"); heights.resize(std::size_t(w+1)*(h+1));tiles.resize(std::size_t(w)*h);}
 float elevation(unsigned x,unsigned y) const{return heights[vertex(x,y)];}
 void moveVertex(unsigned x,unsigned y,float delta){auto &v=heights[vertex(x,y)];if(!std::isfinite(delta)||!std::isfinite(v+delta))throw std::invalid_argument("height");v+=delta;}
 void flatten(unsigned x,unsigned y,unsigned width,unsigned height,float z){if(x>w||y>h||width>w-x||height>h-y||!std::isfinite(z))throw std::invalid_argument("foundation");for(unsigned j=y;j<=y+height;++j)for(unsigned i=x;i<=x+width;++i)heights[vertex(i,j)]=z;}
 TerrainQuad quad(unsigned x,unsigned y) const{tile(x,y);std::array<float,4> a{elevation(x,y),elevation(x+1,y),elevation(x,y+1),elevation(x+1,y+1)};return {a,TerrainQuad::alternate(a)};}
 void addMapping(unsigned a,unsigned b){rules.add_mapping(checkedTexture(a),checkedTexture(b));}
 bool compatible(unsigned a,unsigned b)const{return rules.matches(checkedTexture(a),checkedTexture(b));}
 void setNoFade(unsigned t){rules.mark_no_fade(checkedTexture(t));}
 bool canFade(unsigned t)const{return rules.fades_from(checkedTexture(t));}
 void setTexture(unsigned x,unsigned y,unsigned t,unsigned d){auto &v=tiles[tile(x,y)];v.texture=checkedTexture(t);v.direction=d%4;}
 unsigned texture(unsigned x,unsigned y)const{return tiles[tile(x,y)].texture;}
 unsigned direction(unsigned x,unsigned y)const{return tiles[tile(x,y)].direction;}
 void hide(unsigned x,unsigned y,bool value){tiles[tile(x,y)].hidden=value;}
 bool hidden(unsigned x,unsigned y)const{return tiles[tile(x,y)].hidden;}
 void colour(unsigned x,unsigned y,std::array<float,3> rgb){for(float c:rgb)if(!std::isfinite(c)||c<0||c>1)throw std::invalid_argument("colour");tiles[tile(x,y)].colour=rgb;}
 std::array<float,3> colour(unsigned x,unsigned y)const{return tiles[tile(x,y)].colour;}
 void clearHighlight(unsigned x,unsigned y){colour(x,y,{1,1,1});}
};
}
