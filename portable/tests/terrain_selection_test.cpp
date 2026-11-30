#include "../terrain/TextureSelection.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
using namespace lrr::portable;
int main(){for(unsigned s=0;s<16;++s)for(unsigned m=1;m<=5;++m)for(unsigned sh=0;sh<4;++sh)for(unsigned d=0;d<4;++d)for(unsigned st=0;st<=4;++st)for(unsigned mask=0;mask<16;++mask)for(int p=0;p<2;++p){auto result=TextureSelection::select(static_cast<TextureSelection::Surface>(s),m,sh,d,st,mask,p);assert(TextureAtlas::known(result.id)&&result.direction<4);}using Surface=TextureSelection::Surface;
 assert(TextureSelection::select(Surface::Path,0,0,0,0,3,true).id==115);
 assert(TextureSelection::select(Surface::Path,0,0,0,0,12,true).direction==2);
 assert(TextureSelection::select(Surface::Foundation,0,0,0,0,0,false).id==118);
 assert(TextureSelection::select(Surface::Rubble,0,0,0,4,0,false).id==16);
 assert(TextureSelection::select(Surface::Erosion,0,0,0,4,0,false).id==54);}
