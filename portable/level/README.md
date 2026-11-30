# C++ Level01 map boot

`openlrr_map_boot` is a read-only executable that resolves Level01 layer
settings in `Lego.cfg`, uses the existing WWAD reader (including RNC1/RNC2
dispatch), then validates the binary MAP header and equal grid geometry. It
reports playable dimensions and exposed and resource-marked tiles. Layer codes
are returned raw; seeing a crystal marker is not equivalent to collecting it.
Required layers: TerrainMap, PredugMap, SurfaceMap. Optional layers:
CryOreMap, PathMap, BlockPointersMap. The final vertex row/column is preserved
as elevation data but is not playable.

Format, config subset and dimension rules follow the existing
`MapFile.swift`, `LevelRuntimeResources.swift`, `LegoConfig.swift`,
`LevelWorld.swift`, and `GameResources.swift` prototype. These files were
used as references; no Swift files or commercial assets are included here.
The C++ loader supports the single-level section and these map fields, not a
full CFG engine or a faithful implementation of `Lego_LoadLevel`.

```sh
cmake -S portable -B build-portable
cmake --build build-portable --target openlrr_map_boot
build-portable/level/openlrr_map_boot Level01 /path/LegoRR0.wad /path/LegoRR1.wad
```

Supply only your own explicit archives. The higher-priority second archive
overrides the first. A malformed override fails instead of silently loading
an older entry. The CTest CLI and library tests generate synthetic fixtures
using the same file formats, not retail WADs. Success is map boot only:
there is no object spawning, simulation, rendering, victory or save here.
