#include "wave_pcm.hpp"

#include <cstring>

namespace openlrr::audio {
namespace {
std::uint16_t read16(const std::uint8_t* p) noexcept {
    return static_cast<std::uint16_t>(p[0] | (std::uint16_t{p[1]} << 8));
}
std::uint32_t read32(const std::uint8_t* p) noexcept {
    return read16(p) | (std::uint32_t{read16(p + 2)} << 16);
}
bool tag(const std::uint8_t* p, const char* id) noexcept {
    return std::memcmp(p, id, 4) == 0;
}
}

std::optional<WavePcm> openWavePcm(const std::uint8_t* bytes, std::size_t size) noexcept {
    if (!bytes || size < 12 || !tag(bytes, "RIFF") || !tag(bytes + 8, "WAVE"))
        return std::nullopt;
    const auto riffSize = read32(bytes + 4);
    if (riffSize < 4 || riffSize > size - 8)
        return std::nullopt;
    const std::size_t end = std::size_t{riffSize} + 8;
    WavePcm wave{};
    std::size_t dataSize = 0;
    std::size_t stride = 0;
    for (std::size_t at = 12; at < end;) {
        if (end - at < 8)
            return std::nullopt;
        const auto chunk = bytes + at;
        const std::size_t length = read32(chunk + 4);
        at += 8;
        if (length > end - at || (length & 1u) > end - at - length)
            return std::nullopt;
        const auto payload = bytes + at;
        if (tag(chunk, "fmt ")) {
            if (stride || length < 16 || read16(payload) != 1)
                return std::nullopt;
            wave.channels = read16(payload + 2);
            wave.sampleRate = read32(payload + 4);
            wave.bitsPerSample = read16(payload + 14);
            if ((wave.channels != 1 && wave.channels != 2) || !wave.sampleRate ||
                (wave.bitsPerSample != 8 && wave.bitsPerSample != 16))
                return std::nullopt;
            stride = wave.channels * (wave.bitsPerSample / 8);
            if (read16(payload + 12) != stride ||
                read32(payload + 8) != std::uint64_t{wave.sampleRate} * stride)
                return std::nullopt;
        } else if (tag(chunk, "data")) {
            if (wave.pcm || !length)
                return std::nullopt;
            wave.pcm = payload;
            dataSize = length;
        }
        at += length + (length & 1u);
    }
    if (!stride || !wave.pcm || dataSize % stride)
        return std::nullopt;
    wave.frames = dataSize / stride;
    return wave;
}

std::optional<float> WavePcm::sample(std::size_t frame, std::size_t channel) const noexcept {
    if (frame >= frames || channel >= channels)
        return std::nullopt;
    const auto index = frame * channels + channel;
    if (bitsPerSample == 8)
        return (static_cast<int>(pcm[index]) - 128) / 128.0f;
    const auto word = read16(pcm + 2 * index);
    const int value = word < 32768 ? word : static_cast<int>(word) - 65536;
    return value / 32768.0f;
}
}
