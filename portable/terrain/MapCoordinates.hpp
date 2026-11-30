#pragma once
#include <cmath>
#include <cstdint>
#include <limits>
namespace lrr::portable {
struct MapCoordinates {
    std::int32_t width, height;
    float size;
    bool valid() const { return width > 0 && height > 0 && std::isfinite(size) && size > 0
            && (double(width) * size / 2) <= std::numeric_limits<float>::max()
            && (double(height) * size / 2) <= std::numeric_limits<float>::max(); }
    bool contains(int x,int y) const { return x>=0 && y>=0 && x<width && y<height; }
    float left() const { return static_cast<float>(-double(width)*size/2); }
    float top() const { return static_cast<float>(double(height)*size/2); }
    bool center(int bx,int by,float& x,float& y) const {
        if (!valid() || !contains(bx,by)) return false;
        x=static_cast<float>((double(bx)+0.5-double(width)/2)*size);
        y=static_cast<float>((double(height)/2-double(by)-0.5)*size);
        return true;
    }
    // Original x86 conversion truncates toward zero, including near negative edges.
    bool block(float x,float y,int& bx,int& by) const {
        if (!valid()) return false;
        double u=double(x)/size+double(width)/2, v=double(height)/2-double(y)/size;
        if (!std::isfinite(u)||!std::isfinite(v)||u<std::numeric_limits<int>::min()||u>std::numeric_limits<int>::max()||v<std::numeric_limits<int>::min()||v>std::numeric_limits<int>::max()) return false;
        bx=static_cast<int>(u); by=static_cast<int>(v); return contains(bx,by);
    }
};
}
