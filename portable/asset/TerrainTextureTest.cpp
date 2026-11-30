#include "TerrainTexture.h"
#include <cstdlib>
#include <span>
#include <string_view>
#include <vector>

using namespace openlrr::asset;
using Bytes = std::vector<uint8_t>;
void check(bool b) { if (!b) std::abort(); }
void le(Bytes& data, size_t at, uint32_t value, unsigned n = 4) {
    for (unsigned i = 0; i < n; ++i) data[at+i] = uint8_t(value >> (8*i));
}
void append(Bytes& to, uint32_t value, unsigned n, bool little) {
    const auto at = to.size();
    to.resize(at+n);
    for (unsigned i = 0; i < n; ++i)
        to[at+i] = uint8_t(value >> (8*(little ? i : n-i-1)));
}
Bytes bmp(unsigned bits, bool top_down = false) {
    const unsigned off = bits == 8 ? 62 : 54;
    Bytes out(off+8, 0);
    out[0]='B'; out[1]='M';
    le(out, 2, out.size()); le(out, 10, off); le(out, 14, 40); le(out, 18, 1);
    le(out, 22, top_down ? 0xfffffffeu : 2u); le(out, 26, 1, 2); le(out, 28, bits, 2);
    if (bits == 8) {
        le(out, 46, 2); out[56] = 255; out[59] = 255; out[62] = 1; out[66] = 0;
    } else {
        out[55] = 255; out[60] = 255;
    }
    return out;
}
uint16_t crc(std::span<const uint8_t> data) {
    uint16_t state = 0;
    for (auto n : data) {
        state ^= n;
        for (unsigned i=0; i<8; ++i) state=uint16_t((state >> 1) ^ ((state & 1) ? 0xa001 : 0));
    }
    return state;
}
Bytes rnc_literals(const Bytes& raw) {
    Bytes body;
    unsigned used=8;
    size_t control=0;
    auto bit=[&](bool b) {
        if (used==8) { control=body.size(); body.push_back(0); used=0; }
        if (b) body[control]|=uint8_t(0x80u>>used);
        ++used;
    };
    bit(false); bit(false);
    for (auto byte : raw) { bit(false); body.push_back(byte); }
    for (unsigned i=0; i<4; ++i) bit(true);
    body.push_back(0); bit(false);
    Bytes encoded{'R','N','C',2};
    append(encoded, raw.size(), 4, false); append(encoded, body.size(), 4, false);
    append(encoded, crc(raw), 2, false); append(encoded, crc(body), 2, false);
    encoded.push_back(0); encoded.push_back(1);
    encoded.insert(encoded.end(),body.begin(),body.end());
    return encoded;
}
Bytes wad(const Bytes& raw, bool packed) {
    const auto res = packed ? rnc_literals(raw) : raw;
    Bytes archive{'W','W','A','D',1,0,0,0};
    constexpr auto name="World\\WorldTextures\\RockSplit\\Rock00.BMP";
    const std::string_view key(name);
    archive.reserve(archive.size()+key.size()+18+res.size());
    archive.insert(archive.end(), key.begin(), key.end());
    archive.push_back(0); archive.push_back(0);
    append(archive, packed ? 2 : 0, 4, true);
    append(archive, res.size(), 4, true);
    append(archive, raw.size(), 4, true);
    append(archive, archive.size()+4, 4, true);
    archive.insert(archive.end(),res.begin(),res.end());
    return archive;
}

int main() {
    const Bytes expected{255,0,0,255,0,255,0,255};
    const Bytes reversed{0,255,0,255,255,0,0,255};
    for (unsigned b : {8u,24u,32u}) {
        const auto src=bmp(b);
        const auto first=read_terrain_bmp(src), second=read_terrain_bmp(bmp(b,true));
        check(first && first->width==1 && first->height==2 && first->rgba==expected);
        check(second && second->rgba==reversed);
        for (size_t i=0;i<src.size();++i) check(!read_terrain_bmp(std::span<const uint8_t>(src).first(i)));
    }
    auto bad=bmp(8); bad[62]=2; check(!read_terrain_bmp(bad));
    bad=bmp(24); le(bad,18,0xffffffff); check(!read_terrain_bmp(bad));
    for (bool packed : {false,true}) {
        const auto data=wad(bmp(24),packed);
        const auto view=WadView::open(data); check(view.has_value());
        TerrainTextureCache cache(*view,TerrainTextureCache::Family::Rock);
        const auto got=cache.get(0);
        check(got.status==TextureStatus::ok && got.image && got.image->rgba==expected);
        check(cache.get(0).image==got.image);
        check(cache.get(1).status==TextureStatus::missing);
        check(cache.get(255).status==TextureStatus::invalid_id);
        TerrainTextureCache limited(*view,TerrainTextureCache::Family::Rock,7);
        check(limited.get(0).status==TextureStatus::resource_limit);
    }
    auto broken=wad(bmp(24),true); broken.back()^=1;
    const auto view=WadView::open(broken); check(view.has_value());
    TerrainTextureCache cache(*view,TerrainTextureCache::Family::Rock);
    check(cache.get(0).status==TextureStatus::wad_error);
}
