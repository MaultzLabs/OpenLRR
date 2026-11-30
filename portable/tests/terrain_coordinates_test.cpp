#include "../terrain/MapCoordinates.hpp"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cassert>
#include <limits>
#include <cstdio>
using lrr::portable::MapCoordinates;
int main() {
    unsigned count=0;
    for(int w=1;w<=19;++w) for(int h=1;h<=19;++h) {
        const MapCoordinates map{w,h,40};
        for(int y=0;y<h;++y) for(int x=0;x<w;++x) {
            float u=0,v=0;
            int xx=-1,yy=-1;
            assert(map.center(x,y,u,v) && map.block(u,v,xx,yy));
            assert(xx==x && yy==y);
            ++count;
        }
    }
    float u=0,v=0;
    int x=-1,y=-1;
    const MapCoordinates m{2,2,40};
    assert(m.block(-41,41,x,y) && x==0 && y==0);
    assert(!m.block(-80,80,x,y));
    assert(!m.block(40,0,x,y));
    assert(!m.block(std::numeric_limits<float>::infinity(),0,x,y));
    assert((!MapCoordinates{3,1,std::numeric_limits<float>::max()}.center(0,0,u,v)));
    const MapCoordinates huge{2,2,std::numeric_limits<float>::max()};
    assert(huge.center(1,1,u,v) && huge.block(u,v,x,y) && x==1 && y==1);
    std::printf("%u centered world/block round trips, plus edge and overflow tests\n",count);
}
