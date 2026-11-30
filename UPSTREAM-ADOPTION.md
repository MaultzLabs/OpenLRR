# lrr-portable adoption lane

Use the full upstream port rather than silently dropping overlapping snippets
into the standalone prototype. The exact upstream source snapshot is tracked
as a Git submodule. The main branch, existing OpenLRR integration and Swift
playtest remain separate and unchanged.

- **Engine:** [robbert229/lrr-portable beta3](https://github.com/robbert229/lrr-portable/releases/tag/v1.0.0-beta3),
  commit `bc4c3800589a84a7aa32d1c450b11046f298840c`. Includes native platform entry, miniwin/SDL3,
  AI, terrain, objectives, saving, asset readers, tests, and packaging.
- **Binary-comparison reference:** upstream decomp branch commit
  `08578fb3d04ea4bc64c3c1f067f3fcf82d0e83b0`. Its separate executable
  inventory is not interchangeable with the integration dashboard's
  Masterpiece address coverage.
- **Reuse:** preserve upstream history, attribution, LGPL-3.0-or-later
  license and third-party notices. Follow the conditions on redistribution
  and any resulting changes. Keep the code separate until source provenance
  and applicable component terms have been reviewed.
- **Game data:** never commit or redistribute WADs, original program, retail
  graphics, or saves. For a test, point a separate launch directory at the
  owner's data and direct writes to an isolated game profile.

```sh
git submodule update --init -- upstream/lrr-portable
cd upstream/lrr-portable
test "$(git rev-parse HEAD)" = "bc4c3800589a84a7aa32d1c450b11046f298840c"
```

See [upstream build instructions](https://github.com/robbert229/lrr-portable/blob/bc4c3800589a84a7aa32d1c450b11046f298840c/docs/building.md).
Initialize the pinned miniwin checkout with their supplied setup tool rather
than fetching the unrelated LEGO Island game sources. Test the equivalent
Linux baseline, then Apple Silicon with owned assets: Driller Night load,
drill, deposit, victory, save, restart, reload, next mission, and inspect
beta crash reproducibility. A native release artifact is available from
upstream; it has not been installed over any existing user build.

## Primary development track

Start native product work in the pinned upstream tree, not by reimplementing
game systems one file at a time in the old prototype. Keep OpenLRR’s recovered
comparisons, original-address board, and isolated C++/Swift regression tests
as references where they can catch discrepancies. Carry changes as small
reviewable patches, retaining the source notices and using upstream
contribution channels when appropriate. Do not copy retail assets, Windows
toolchains or original executables into Git.

### Verified locally

Linux x86-64 Release built the native executable and it reports
`lrr-portable 1.0.0-beta3`. Its CTest run had 247 passing, 12 unavailable
GPU/OpenGL checks skipped, and 0 failures; tools unittest ran 91 passing.
These are not Apple Silicon or retail mission results.

### Tools to reuse

| Tool | Use | Limit |
| --- | --- | --- |
| `tools/setup-miniwin.sh` and `patches/miniwin` | Pinned SDL3 platform/rendering stack | Build only the miniwin subset, not LEGO Island game code |
| Upstream CTest and package checks | AI, terrain, radar, save, audio, format and packaging regressions | Synthetic fixtures do not prove retail gameplay |
| `tools/rrwad.py`, `rrae.py`, `rrlwo.py` | Read-only archive verification, activity tables and model/UV parity | Stock samples are stored; the Python tool is not a compressed-WAD field-order oracle |
| `tools/seamrec` | Compare boot/menu/first-training-level DX6 trace to original | Does not establish Driller Night victory or save parity |
| Decomp branch Reccmp and ReproBit | Recompiled x86 vs original, per-function similarity | Original-version fingerprints and addresses differ; never add these counts to the OpenLRR progress bars |

### Owned-data acceptance gate

Use only the owner's local `LegoRR0.wad`, `LegoRR1.wad`, and matching
`Data/`. Inventory the assets, app architecture, and any legally held
original executable with local hashes. Keep the matching executable's hash
separate from unrelated reports and from the patched OpenLRR executable.

When running the beta, use `--game` with separate staged assets, `--data`
with an isolated writable folder, and an explicit nonempty scratch
`savepath` in `--ini`. Do not use the upstream package launch verifier on a
real profile; it writes normal macOS preferences. Do not use `-testlevels` to
prove an unlock. Verify normal Driller Night selection, physical collection
and deposit, reward, save, cold restart, and the next mission being selectable.
Do not overwrite any installed app or live save.
