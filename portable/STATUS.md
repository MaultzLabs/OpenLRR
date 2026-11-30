# OpenLRR standalone C++ development board

**Milestone:** portable libraries share a Linux build and test suite. There is
no native game executable yet. Release and ASan/UBSan results below are
synthetic Linux checks, not original-game comparisons or ARM64 verification.

| Workstream | Implemented and tested | Next integration or verification |
| --- | --- | --- |
| RNC and WWAD | Methods 1 and 2, CRC and bounds checks, WWAD dispatch, C ABI; 20 byte-for-byte ProPack comparisons ([#112](https://github.com/MaultzLabs/OpenLRR/pull/112)) | Run both original WADs and wire asset lookup into the C++ game |
| Terrain | Texture compatibility, static UV rotation and 10-slot fade pool ([#108](https://github.com/MaultzLabs/OpenLRR/pull/108)) | C++ geometry and atlas archives located; review/import them and connect the renderer |
| Construction and power | Cardinal power propagation and ordered generator drain ([#105](https://github.com/MaultzLabs/OpenLRR/pull/105)) | Connect simulation map, place buildings, deliver resources and complete upgrades |
| AI and Raiders | 27 priority IDs, defaults, level overrides, reorder and toggles ([#109](https://github.com/MaultzLabs/OpenLRR/pull/109)) | Use priorities in job polling, pathfinding and assignment |
| Vehicles and creatures | Terrain alignment, suspension and wheel roll ([#110](https://github.com/MaultzLabs/OpenLRR/pull/110)) | Wire terrain/scene interfaces; port interactions, animation and creatures |
| Missions and scripting | First-match single-hop PTL translation ([#106](https://github.com/MaultzLabs/OpenLRR/pull/106)) | Connect retail PTL input and events; NERPs, mission loop and saves |
| Graphics, audio and platform | RIFF/WAVE PCM input ([#107](https://github.com/MaultzLabs/OpenLRR/pull/107)) | Connect asset reader and mixer, build standalone platform/render entry point |
| Integration and QA | CMake, deterministic C ABI for RNG, generated function inventory; Linux Release and ASan/UBSan passed in the integration checkout | Integrate modules into a simulation; check CI and real ARM64/retail behavior |

## Evidence rules

The [full address-level board](README.md#master-function-board) generates
2,764 annotated function addresses; the 563 unclassified annotations are
retained for audit. The [verification ledger](function-evidence.csv) tracks
which entries have actual portable evidence. Source coverage is not game
completion. Linux compilation, regression checks, ARM64 compilation,
live integration, and retail parity are tracked separately. No existing
Swift application, retail assets, or save data is changed by this branch.
