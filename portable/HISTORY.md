# OpenLRR development record, October–November 2026

This ledger separates the inherited Windows-hook recovery, MaultzLabs project
activity, native Swift reference work, and the standalone C++ port. A merged
pull request can target a development branch; it does not imply a main-branch
merge or an installed game. Synthetic tests do not establish retail parity.

## Inherited recovery (before October)

The fork started from trigger-segfault's reverse-engineering/OpenLRR work,
not from an empty engine. The bundled `OpenLRR.exe` is a patched Masterpiece
executable; see [MakeExe](../src/openlrr-makeexe/README.md). The upstream
[function-address export](https://github.com/trigger-segfault/legorockraiders-analysis/blob/f206b92c470a7fd1a4b21edc1ea05c3d12229a19/data/source_dump/source.h)
is the auditable function inventory, separate from MaultzLabs implementation.

## October: Wine instrumentation and the native reference

- **October 17–18:** Opt-in DirectDraw/FLIC/menu timing probes
  (`6660b2d`, `20f6397`) and isolated Windows x86 builds. [PR #1](https://github.com/MaultzLabs/OpenLRR/pull/1)
  documented an isolated Mac/Wine baseline: 3.052 logical flips/s, not visual
  FPS, and 196.194 s of window presentation in 212.985 s logged. Work began
  on GDI presentation, telemetry, rollback and runner safeguards; A/B
  experiments did not establish a retail performance win across the game.
- **October 19–21:** Opt-in research controls and read-only evidence routing;
  [#31](https://github.com/MaultzLabs/OpenLRR/pull/31) merged to `main`
  (`e2b595b`), while [#34](https://github.com/MaultzLabs/OpenLRR/pull/34)
  and [#37](https://github.com/MaultzLabs/OpenLRR/pull/37) merged to
  `agent-loop-v1`. Separate native Swift/AppKit work added original WWAD,
  fonts, menus and MAP reading, a read-only retail save, the mission graph
  and MAP viewer (`a542cef`, `b54d9ae`, `6d1f381`, `5d1496a`, `cbc7dae`).
  Adaptive triangulation, Boulder LWS/LWO RockWipe, Quit Yes/No and window
  capture work followed (`2898018`, `2e40b70`, `6d71241`, `d1a2031`).
- **October 22–31:** Native menu/map checks [#51](https://github.com/MaultzLabs/OpenLRR/pull/51)
  and [#60](https://github.com/MaultzLabs/OpenLRR/pull/60) merged to the
  Swift development branch. Excavation and gameplay drafts
  [#58](https://github.com/MaultzLabs/OpenLRR/pull/58),
  [#59](https://github.com/MaultzLabs/OpenLRR/pull/59) and
  [#66](https://github.com/MaultzLabs/OpenLRR/pull/66)
  covered terrain/atmosphere, original models/music, HUD, first person,
  briefing and tutorial work. These are reference features, not C++ ports.

## November: gameplay parity work and C++ consolidation

- **November 1–9, Swift:** Tutorial acknowledgments, foundations, camera
  modes/damping, model axis correction, original FPPoly and Drill behavior,
  and collision work (drafts #67–79). Swift and the C++ builds are tracked
  separately; e.g. [#73](https://github.com/MaultzLabs/OpenLRR/pull/73)
  has an exact-head hosted Linux/ARM64 synthetic compilation result.
- **November 10–21, Swift:** Persistent drill damage, Spade/rubble
  capability and clearing, CryOre maps, real collection and deposit counts
  (#80–87); NERPs outcomes (#88), autonomous collection/priorities and
  interrupted tasks (#89–93), linked mission unlock and separate
  opt-in saves (#94–95), authored resources, idle rubble, first-person
  idle AI and per-mesh camera targeting (#96–99).
- **November 25–29, Swift:** Rockfall effects, RockBreak audio, slot
  lifetime, destination cells and compatible stacks (#100–104). These are
  draft branches. In separate local testing, the existing Mac playtest
  passed a headless original-asset Driller Night run with five actual
  deposits and a next-mission unlock after reopening an isolated save;
  this is one mission path, not full graphical or game parity.
- **November 29 ET / November 30 UTC, standalone C++:** [Integration #111](https://github.com/MaultzLabs/OpenLRR/pull/111)
  established CMake, function evidence and one branch for AI priority
  state, construction power, PTL, WAV, vehicle pose, terrain texture
  rules and recovered RNG. [#112](https://github.com/MaultzLabs/OpenLRR/pull/112)
  adds RNC1/2, WWAD and the recovered compatibility ABI.
  [#113](https://github.com/MaultzLabs/OpenLRR/pull/113) consolidates
  the cumulative recovered C++ archive: coordinates, geometry, normals,
  terrain state, wall corners, water UVs, atlas and material selection.
  Renderer, retail end-to-end behavior and ARM64 for the combined C++ build
  are not yet established.

## Full repository snapshot

[Pull request register](history-prs.csv): #1–#113, 41 merged (to any branch),
69 open drafts, 3 closed unmerged as captured November 30 UTC. See each PR
for its exact base, head and evidence. The ref scan found 1,213 unique
reachable October–November commits (959 with October author dates and 254
with November author dates at the snapshot). This includes alternate
branches, QA, documentation, corrections and merge commits; it is not a
feature count. Enumerate individual commits on a freshly fetched checkout:

```sh
git fetch --all
git log --all --since=2026-10-01 --until=2026-12-01 \
  --date=iso-strict --format='%ad%x09%H%x09%s' > openlrr-history.tsv
```

This snapshot cannot account for deleted/unfetched branches, changes only
on the owner’s Mac, or unpublished chat artifacts. Recovered sources
from the Library are included only where inspected and integrated.
