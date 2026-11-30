# Portable WWAD asset intake

The independent C++20 decoder follows the recovered Windows behavior and
format layout in `src/openlrr/engine/util/Compress.cpp` and `Compress.h`.
Method 2 uses the marker's explicit continue/end bit in addition to output
length. ScummVM's RNC Method 2 implementation corroborates that interpretation;
no third-party decoder source is incorporated. The byte readers, CRC,
Huffman machinery and bounds contracts are portable and independent of the
legacy executable addresses. Encrypted streams are not supported.

The asset module reads stored and RNC-compressed WWAD entries. The caller
controls all output allocations and should enforce a per-resource size cap.
`RncBridge.h` exposes a C ABI for callers with an already parsed RNC entry;
it is not wired into the existing Swift application in this change. It also
preserves the archived `lrr_rnc_decode` entry point, which reports boolean
success, leaves output untouched on failure and keeps the original 4MB cap.
The tests consolidate the archived Method 1 match/overlap matrix against the
new bounded decoder rather than maintaining a second production implementation.

From the repository root (requires a C++20 compiler):

```bash
g++ -std=c++20 -Wall -Wextra -Wpedantic -Werror portable/asset/{AssetTest,Rnc,RncBridge,Wad}.cpp -o /tmp/openlrr_asset_test
/tmp/openlrr_asset_test
/tmp/openlrr_asset_test --wad /path/to/your/LegoRR0.wad
```

The optional WWAD check reads the user's local retail files, prints method
counts and verifies the compressed entries' checksums without writing any
assets. Repeat for `LegoRR1.wad`. Passing archive tests with no RNC2 entries
does not establish retail RNC2 parity.

To compare against the independently maintained ProPackED v1.8 command-line
tool (lab313ru/rnc_propack_source, revision `499e8128f9a3890cb4d287a11608b3ae1e0df440`),
supply a locally compiled executable; the script does not download or bundle it:

```bash
python3 portable/asset/differential.py /tmp/openlrr_asset_test /path/to/propack
```

`TerrainTexture.h` also joins the recovered terrain atlas path mapping to
`WadView`: material IDs resolve to archived BMPs and produce cached, top-down
RGBA8. The decoder retains the recovered archive tool's opaque 8/24/32-bit
uncompressed BMP behavior. Retail color-key/alpha policy and rendering still
require verification. CTest checks stored and RNC2 BMPs, palette and row
orientation, truncation, malformed dimensions, resource budget, and cache reuse.
