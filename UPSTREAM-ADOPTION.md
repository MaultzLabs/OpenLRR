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
