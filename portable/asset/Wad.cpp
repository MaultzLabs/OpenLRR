#include "Wad.h"

#include <algorithm>

namespace openlrr::asset {
namespace {
uint32_t little_endian(std::span<const uint8_t> data, size_t at) noexcept {
    return uint32_t(data[at]) | (uint32_t(data[at + 1]) << 8) |
        (uint32_t(data[at + 2]) << 16) | (uint32_t(data[at + 3]) << 24);
}
char folded(char c) noexcept {
    if (c >= 'A' && c <= 'Z') return static_cast<char>(c - 'A' + 'a');
    return c == '\\' ? '/' : c;
}
std::string_view trim(std::string_view path) noexcept {
    while (!path.empty() && folded(path.front()) == '/') path.remove_prefix(1);
    while (!path.empty() && folded(path.back()) == '/') path.remove_suffix(1);
    return path;
}
} // namespace

std::optional<WadView> WadView::open(std::span<const uint8_t> bytes) {
    if (bytes.size() < 8 || bytes[0] != 'W' || bytes[1] != 'W' || bytes[2] != 'A' || bytes[3] != 'D')
        return std::nullopt;
    const size_t count = little_endian(bytes, 4);
    // Each entry takes sixteen bytes and at least two terminating NULs.
    if (count > 100'000 || count > (bytes.size() - 8) / 18) return std::nullopt;
    size_t cursor = 8;
    auto name = [&](std::string* out) {
        constexpr size_t maximum_name = 8192;
        const auto remaining = bytes.subspan(cursor);
        const auto scan = remaining.first(std::min(remaining.size(), maximum_name + 1));
        const auto nul = std::find(scan.begin(), scan.end(), 0);
        if (nul == scan.end() || (out && nul == scan.begin())) return false;
        const auto length = static_cast<size_t>(nul - scan.begin());
        if (out) out->assign(reinterpret_cast<const char*>(scan.data()), length);
        cursor += length + 1;
        return true;
    };
    WadView view;
    view.bytes_ = bytes;
    view.entries_.resize(count);
    for (auto& entry : view.entries_)
        if (!name(&entry.path)) return std::nullopt;
    for (size_t i = 0; i < count; ++i)
        if (!name(nullptr)) return std::nullopt;
    if (count > (bytes.size() - cursor) / 16) return std::nullopt;
    const auto payload_start = cursor + 16 * count;
    for (auto& entry : view.entries_) {
        entry.flags = little_endian(bytes, cursor);
        entry.packed_size = little_endian(bytes, cursor + 4);
        entry.unpacked_size = little_endian(bytes, cursor + 8);
        entry.offset = little_endian(bytes, cursor + 12);
        cursor += 16;
        if (entry.offset < payload_start || entry.offset > bytes.size() ||
            entry.packed_size > bytes.size() - entry.offset ||
            (!entry.compressed() && entry.packed_size != entry.unpacked_size))
            return std::nullopt;
    }
    return view;
}

std::optional<size_t> WadView::find(std::string_view path) const noexcept {
    path = trim(path);
    for (size_t i = 0; i < entries_.size(); ++i) {
        const auto entry = trim(entries_[i].path);
        if (entry.size() == path.size() && std::equal(entry.begin(), entry.end(), path.begin(),
                [](char a, char b) { return folded(a) == folded(b); }))
            return i;
    }
    return std::nullopt;
}

WadStatus WadView::read(size_t index, std::span<uint8_t> out, RncStatus* codec_error) const noexcept {
    if (codec_error) *codec_error = RncStatus::ok;
    if (index >= entries_.size()) return WadStatus::not_found;
    const auto& entry = entries_[index];
    if (out.size() != entry.unpacked_size) return WadStatus::size_mismatch;
    const auto payload = bytes_.subspan(entry.offset, entry.packed_size);
    if (!entry.compressed()) {
        std::copy(payload.begin(), payload.end(), out.begin());
        return WadStatus::ok;
    }
    const auto status = decode_rnc(payload, out);
    if (codec_error) *codec_error = status;
    return status == RncStatus::ok ? WadStatus::ok : WadStatus::invalid_resource;
}
} // namespace openlrr::asset
