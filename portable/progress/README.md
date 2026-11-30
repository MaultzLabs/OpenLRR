# OpenLRR: Game-to-C++ progress

One row per documented original executable address. Use a system link to inspect its functions and evidence.
Missing evidence means **unverified**, not necessarily that no prototype exists.

The active native base is now [lrr-portable beta3](../../UPSTREAM-ADOPTION.md). The counts below are for OpenLRR’s earlier independent C++ work; upstream evidence uses a different original executable and is tracked separately.

## Current coverage

| Game system / function list | Indexed | Recovered bodies | C++ implemented | C++ partial | Linux compiled | ARM64 verified | In C++ game | Retail verified |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [Asset loading & formats](functions/assets.csv) | 253 | 240 | 3 | 3 | 6 | 0 | 0 | 0 |
| [Terrain, fog & resources](functions/terrain.csv) | 120 | 59 | 1 | 15 | 16 | 0 | 0 | 0 |
| [Raiders, simulation & jobs](functions/raiders.csv) | 529 | 220 | 1 | 6 | 7 | 0 | 0 | 0 |
| [Buildings, power & upgrades](functions/buildings.csv) | 101 | 82 | 3 | 0 | 3 | 0 | 0 | 0 |
| [Vehicles, creatures & combat](functions/vehicles.csv) | 135 | 96 | 0 | 1 | 1 | 0 | 0 | 0 |
| [Levels, scripts & campaign](functions/missions.csv) | 598 | 420 | 1 | 1 | 2 | 0 | 0 | 0 |
| [Menus, HUD, controls & radar](functions/interface.csv) | 499 | 226 | 0 | 0 | 0 | 0 | 0 | 0 |
| [Camera, graphics & audio](functions/presentation.csv) | 383 | 381 | 0 | 0 | 0 | 0 | 0 | 0 |
| [Engine, platform & utilities](functions/core.csv) | 99 | 95 | 2 | 0 | 2 | 0 | 0 | 0 |
| [Other / not yet classified](functions/unclassified.csv) | 74 | 2 | 0 | 0 | 0 | 0 | 0 | 0 |
| **Total** | 2791 | 1821 | 11 | 26 | 37 | 0 | 0 | 0 |

**Source recovery:** 1,821/2,791 (65.2%). **Standalone operation coverage:** 11/2,791 implemented (0.4%), plus 26 partial.
Neither number represents how much of the game is playable. Only tested whole-game milestones count below.

## What the C++ build can do

- **Asset loading & formats:** WWAD/RNC, WAV and atlas BMP loading/caching tested on Linux; original archive parity and live rendering still need proof.
- **Terrain, fog & resources:** Coordinate, height, wall, foundation, texture and water math tested; retail mesh and rendering not wired.
- **Raiders, simulation & jobs:** AI priorities and an isolated drill/collect/deposit loop tested. Autonomous scheduling and the retail map connection are not integrated.
- **Buildings, power & upgrades:** Power-grid traversal tested; placement, build queues, upgrades and production not integrated.
- **Vehicles, creatures & combat:** Vehicle pose and wheel math tested; vehicles, monsters and combat not integrated.
- **Levels, scripts & campaign:** PTL and standalone Level01 map loading tested on synthetic archives; retail startup, NERPs and saves are not connected.
- **Menus, HUD, controls & radar:** Swift reference only for tested UI pieces. No standalone C++ player interface.
- **Camera, graphics & audio:** PCM parsing tested; no standalone Apple Silicon renderer, mixer or interactive camera.
- **Engine, platform & utilities:** Portable CMake, deterministic random and isolated test harnesses; Mac application boot not verified.
- **Other / not yet classified:** All remaining names stay visible. A missing mapping is not a completed feature.

## Playable milestones

All four still require owned-data acceptance on Apple Silicon. The beta’s Linux fixture tests and the separate Swift playtest are reference evidence only.

- [ ] **Original archives and level:** Boot the adopted native beta with owned retail resources and reach Driller Night without Wine.
- [ ] **Playable mission loop:** Display the level and HUD, accept controls, drill, collect, deposit and reach the real mission objective.
- [ ] **Victory, save and next mission:** Save to an isolated profile, restart, reload, and confirm actual unlock without scripted completion shortcuts.
- [ ] **Full campaign and game systems:** Verify every mission and supported game system on Apple Silicon, including menus, creatures, vehicles, construction, audio and saves.

## Daily ledger (New York time)

### 2026-11-29

- Established the integrated Linux C++ build; added scoped terrain, AI, power, mission scripting, vehicle and audio prototypes.
- Consolidated both RNC codecs and WWAD in [#112](https://github.com/MaultzLabs/OpenLRR/pull/112) and recovered terrain/atlas prototypes in [#113](https://github.com/MaultzLabs/OpenLRR/pull/113).
- [Baseline `d7c139a`](https://github.com/MaultzLabs/OpenLRR/commit/d7c139ac48944b0a3b9f3a97781f55720598ab23): 18/18 Release and 18/18 ASan/UBSan Linux checks, 20 ProPack differential examples. ARM64 and retail parity unverified.
- This week's focus (Nov 30–Dec 6): connect a standalone Driller Night mission from original assets through controls, victory and an isolated save. A complete retail-faithful port by Dec 6 is not established.
- Integrated [#115](https://github.com/MaultzLabs/OpenLRR/pull/115): a standalone CLI reads the Level01 configuration and six map layers from prioritized WWADs in a synthetic test.
- Integrated [#114](https://github.com/MaultzLabs/OpenLRR/pull/114): a separate synthetic C++ loop drills two walls, collects and deposits five crystals, and wins deterministically. The retail level and this loop are not wired together.
- Added a tested terrain BMP reader and cache that resolves atlas material IDs through stored and RNC2 WWAD entries.
- Adopted the full LGPL lrr-portable beta3 source as the native development base on the integration branch. Existing OpenLRR prototype counts remain separate.
- Upstream beta3 built natively on Linux x86-64: 247 CTests passed, 12 graphics checks skipped, 0 failures; 91 tool tests passed.
- Next: check the owned asset sets and run the separate beta on Apple Silicon using scratch saves. Both connected Macs were offline at the last check.

## Sources and history

- [Published original index](../original-functions.csv) and [per-function C++ evidence](../function-evidence.csv).
- [October-to-now history](../HISTORY.md) and [pull request register](../history-prs.csv).
- [Reproduce the complete comparison](../README.md#master-function-board) and [active integration draft](https://github.com/MaultzLabs/OpenLRR/pull/111).

System assignment uses original names and recovered source locations. The published upstream Masterpiece index is a fixed documented baseline, not proof that every executable entry point was discovered.
