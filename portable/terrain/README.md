# Portable Map3D texture state

This module independently implements material matching, quad UV rotation, and
old-material fade overlays as renderer-neutral C++20. It does not load assets
or mutate the base mesh. Bind the new material immediately; draw each active
overlay with its saved texture and UVs plus the current block positions.

Original function addresses: `Map3D_SetTextureNoFade` (0x0044e970),
`Map3D_SetBlockFadeInTexture` (0x0044e990), `Map3D_AddTextureMapping`
(0x0044f460), `Map3D_SetBlockTexture` (0x0044f4f0, static UV portion),
`Map3D_UpdateFadeInTransitions` (0x0044f350), and
`Map3D_BlockPairHasTextureMatch` (0x00451440). Original retail behavior for
direction rotation, pair mapping, slot count and tick order was cross-checked
against [Project Reversio's publicly viewable Map3D analysis](https://github.com/ProjectReversio/LegoRockRaiders/blob/master/src/LegoRR/map3d.c) as behavioral
evidence only; no third-party implementation code is included. Visual parity,
water UVs and automatic level material selection are not claimed here.

## Recovered standalone prototypes

Seven headers and six synthetic test programs were recovered from the cumulative
OpenLRR-AtlasRNCValidation.zip development export (SHA-256
26fd6bbf27f27d4d987a82d71a908d569fb59a0e25490592f45cda9708326da0).
The coordinate regression was rewritten from its bridge smoke test.
Earlier OpenLRR-portable-engine, terrain-state, WaterUV, WallGeometry and
AtlasSelection exports were inspected for overlap; superseded copies are not
published. No archive, compiled binary, graphics or retail assets are checked in.

These are prototypes, not recovered retail function bodies. Behavioral scope:

- Map coordinates: center and x86-style truncating inverse; bounds and overflow
  checked. Related original symbols: Map3D_BlockToWorldPos (0x0044f900) and
  Map3D_WorldToBlockPos_NoZ (0x0044f990).
- Terrain mesh: both diagonals, piecewise height sampling and geometric normals;
  related Map3D_GetWorldZ (0x0044fc00), Map3D_GetBlockVertexPositions
  (0x00450390), Map3D_GenerateBlockPlaneNormals (0x004517b0).
- Terrain state: shared vertices, rectangle flattening, visibility, tint and
  texture rules. Rectangle flattening is not the retail arbitrary shape function
  Map3D_FlattenShapeVertices (0x0044ed90); that remains open.
- Wall corners: incident-open-cell height model shared with the native
  prototype, not claimed to reproduce every original wall configuration.
- Water: renderer-neutral active tile list and per-vertex target wobble;
  related Map3D_SetBlockUVWobbles (0x00450c20) and Map3D_UpdateTextureUVs
  (0x00450e20). Original random stream and render parity unverified.
- Atlas and automatic selection: recovered terrain-material IDs checked against
  the original SurfaceTexture enum; selection uses explicit terrain state and
  path connection masks, not a full level-state adapter. The recovered 0x07 and
  unnamed 0x36 allow-list IDs are retained, but not interpreted beyond existing
  selection behavior. Native material/resource resolution is pending.

Recovery also removes duplicate UV/mapping implementations, fixes 8-bit material
range and explicit self-matching, uses double intermediates for coordinate
overflow, height interpolation and normals, and keeps test assertions alive in
Release builds. Neither native nor retail visual verification is claimed.
