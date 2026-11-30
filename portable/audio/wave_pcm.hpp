#pragma once

#include <cstddef>
#include <cstdint>
#include <optional>

namespace openlrr::audio {

/// Borrowed view of interleaved PCM; the input buffer must outlive the view.
struct WavePcm {
    const std::uint8_t* pcm;
    std::size_t frames;
    std::uint32_t sampleRate;
    std::uint16_t channels;
    std::uint16_t bitsPerSample;

    std::optional<float> sample(std::size_t frame, std::size_t channel) const noexcept;
};

/// Open the original Sound3D PCM asset without WinMM, file IO, or allocation.
/// Supports mono/stereo 8- and 16-bit PCM. Ignores non-audio RIFF chunks.
std::optional<WavePcm> openWavePcm(const std::uint8_t* bytes, std::size_t size) noexcept;

}
