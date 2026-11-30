#include "wave_pcm.hpp"

#include <cstdlib>
#include <iostream>
#include <vector>

namespace {
using Bytes = std::vector<std::uint8_t>;
void put(Bytes& bytes, std::uint32_t v, unsigned n) {
    for (unsigned i = 0; i < n; ++i)
        bytes.push_back(static_cast<std::uint8_t>(v >> (8 * i)));
}
void tag(Bytes& bytes, const char* id) { bytes.insert(bytes.end(), id, id + 4); }
void chunk(Bytes& bytes, const char* id, const Bytes& data) {
    tag(bytes, id);
    put(bytes, static_cast<std::uint32_t>(data.size()), 4);
    bytes.insert(bytes.end(), data.begin(), data.end());
    if (data.size() % 2) bytes.push_back(0);
}
Bytes format(unsigned channels, unsigned bits) {
    const unsigned align = channels * bits / 8;
    Bytes fmt;
    put(fmt, 1, 2); put(fmt, channels, 2); put(fmt, 22050, 4);
    put(fmt, align * 22050, 4); put(fmt, align, 2); put(fmt, bits, 2);
    return fmt;
}
Bytes file(const Bytes& chunks) {
    Bytes r;
    tag(r, "RIFF"); put(r, static_cast<std::uint32_t>(chunks.size() + 4), 4);
    tag(r, "WAVE"); r.insert(r.end(), chunks.begin(), chunks.end());
    return r;
}
auto parse(const Bytes& bytes) { return openlrr::audio::openWavePcm(bytes.data(), bytes.size()); }
void check(bool condition, const char* name) {
    if (!condition) {
        std::cerr << "Failed: " << name << '\n';
        std::exit(EXIT_FAILURE);
    }
}
}
int main() {
    Bytes stereo;
    chunk(stereo, "fmt ", format(2, 16));
    chunk(stereo, "JUNK", {1, 2, 3});
    chunk(stereo, "data", {0, 128, 255, 127, 0, 0, 255, 255});
    const auto stereoFile = file(stereo);
    const auto a = parse(stereoFile);
    check(a && a->frames == 2 && a->channels == 2 && a->sampleRate == 22050, "stereo format");
    check(a->sample(0, 0) == -1.0f && a->sample(0, 1) == 32767.0f/32768 &&
          a->sample(1, 0) == 0.0f && a->sample(1, 1) == -1.0f/32768, "16-bit channel order and signs");
    check(!a->sample(2, 0) && !a->sample(0, 2), "sample limits");
    for (std::size_t i = 0; i < stereoFile.size(); ++i)
        check(!openlrr::audio::openWavePcm(stereoFile.data(), i), "truncated RIFF envelope");

    Bytes mono;
    chunk(mono, "data", {0, 128, 255});  // data before fmt, with RIFF alignment.
    chunk(mono, "fmt ", format(1, 8));
    auto monoFile = file(mono);
    monoFile.push_back(123); // Outside declared RIFF payload.
    const auto b = parse(monoFile);
    check(b && b->frames == 3 && b->sample(0, 0) == -1.0f &&
          b->sample(1, 0) == 0.0f && b->sample(2, 0) == 127.0f/128, "8-bit unsigned and RIFF boundary");
    mono.pop_back();
    check(!parse(file(mono)), "truncated fmt");
    Bytes shortFrame, wrongRate, missingPad, duplicate;
    chunk(shortFrame, "fmt ", format(2, 16)); chunk(shortFrame, "data", {1, 2});
    check(!parse(file(shortFrame)), "incomplete stereo frame");
    auto badFormat = format(1, 8);
    badFormat[8] ^= 1;
    chunk(wrongRate, "fmt ", badFormat); chunk(wrongRate, "data", {1});
    check(!parse(file(wrongRate)), "inconsistent byte rate");
    chunk(missingPad, "fmt ", format(1, 8)); chunk(missingPad, "data", {1});
    missingPad.pop_back();
    check(!parse(file(missingPad)), "missing RIFF pad");
    duplicate = stereo;
    chunk(duplicate, "data", {1});
    check(!parse(file(duplicate)), "duplicate payload");
    check(!openlrr::audio::openWavePcm(nullptr, 48), "null buffer");
}
