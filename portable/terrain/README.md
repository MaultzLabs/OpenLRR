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
