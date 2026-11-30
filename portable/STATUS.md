# OpenLRR standalone C++ development board

[Open the live game-to-C++ dashboard →](progress/README.md)

**Milestone:** portable libraries share a Linux build and test suite. There is
no native game executable yet. Release and ASan/UBSan results below are
synthetic Linux checks, not original-game comparisons or ARM64 verification.

| Workstream | Implemented and tested | Next integration or verification |
| --- | --- | --- |
| RNC and WWAD | Methods 1 and 2, CRC and bounds checks, WWAD dispatch, C ABI; 20 byte-for-byte ProPack comparisons ([#112](https://github.com/MaultzLabs/OpenLRR/pull/112)) | Run both original WADs and wire asset lookup into the C++ game |
| Terrain | Texture transitions ([#108](https://github.com/MaultzLabs/OpenLRR/pull/108)); recovered coordinates, terrain geometry, normals, walls, foundation, water, atlas and selection prototypes ([#113](https://github.com/MaultzLabs/OpenLRR/pull/113)) | Connect the original map, lighting, material reader and renderer |
| Construction and power | Cardinal power propagation and ordered generator drain ([#105](https://github.com/MaultzLabs/OpenLRR/pull/105)) | Connect simulation map, place buildings, deliver resources and complete upgrades |
| AI and Raiders | 27 priority IDs, defaults, level overrides, reorder and toggles ([#109](https://github.com/MaultzLabs/OpenLRR/pull/109)) | Use priorities in job polling, pathfinding and assignment |
| Vehicles and creatures | Terrain alignment, suspension and wheel roll ([#110](https://github.com/MaultzLabs/OpenLRR/pull/110)) | Wire terrain/scene interfaces; port interactions, animation and creatures |
| Missions and scripting | First-match single-hop PTL translation ([#106](https://github.com/MaultzLabs/OpenLRR/pull/106)) | Connect retail PTL input and events; NERPs, mission loop and saves |
| Graphics, audio and platform | RIFF/WAVE PCM input ([#107](https://github.com/MaultzLabs/OpenLRR/pull/107)) | Connect asset reader and mixer, build standalone platform/render entry point |
| Integration and QA | CMake, deterministic C ABI for RNG, generated function inventory; Linux Release and ASan/UBSan passed in the integration checkout | Integrate modules into a simulation; check CI and real ARM64/retail behavior |

## Progress against the original executable

Source: upstream's pinned [Ghidra-derived Masterpiece symbol inventory](https://github.com/trigger-segfault/legorockraiders-analysis/blob/f206b92c470a7fd1a4b21edc1ea05c3d12229a19/data/source_dump/source.h). All **2,791** documented addresses are in the [original index](original-functions.csv). The join compares exact virtual addresses, not similarity of names.

| Local C++ recovery against original index | Count |
| --- | ---: |
| Annotated C++ body present | 1,821 (65.2% of the documented inventory) |
| Fixed-address executable binding, no local body | 914 |
| Declaration only | 12 |
| No matching local function annotation | 44 |
| **Total** | **2,791** |

**Native C++ is a separate measure:** 11 addresses have an implemented portable
operation, 18 have partial counterparts, and all 29 have Linux compile evidence.
28 have regression coverage marked yes; one is partial. None of these 29
records is marked integrated into the full C++ game or verified against retail
gameplay. Some assets and modules do not map one-to-one to executable functions.

The 65.2% is **inherited plus current recovered source coverage**, not port
completion. A body can still contain dependencies or have incorrect behavior.
The denominator is the full published symbol inventory, not proof that static
analysis discovered every possible entry point. The executable shipped in the
fork is a patched derivative, not a pristine retail sample.

- [Generate the full function-by-function join](README.md#master-function-board)
- [October-to-now milestones and all 113 pull requests](HISTORY.md)
- [Evidence for individual portable functions](function-evidence.csv)
