import Foundation

private func word(_ v: UInt32) -> [UInt8] {
    [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8),
     UInt8(truncatingIfNeeded: v >> 16), UInt8(truncatingIfNeeded: v >> 24)]
}
private func syntheticWad(_ files: [(String, [UInt8])]) -> Data {
    var bytes = [UInt8]([87, 87, 65, 68]) + word(UInt32(files.count))
    for (name, _) in files { bytes += Array(name.utf8) + [0] }
    for (name, _) in files { bytes += Array(("C:\\Original\\" + name).utf8) + [0] }
    var offset = bytes.count + files.count * 16
    for (_, payload) in files {
        bytes += word(1) + word(UInt32(payload.count)) +
                 word(UInt32(payload.count)) + word(UInt32(offset))
        offset += payload.count
    }
    for (_, payload) in files { bytes += payload }
    return Data(bytes)
}
private func syntheticMap(_ values: [UInt16], width: UInt32, height: UInt32) -> [UInt8] {
    var bytes: [UInt8] = [77, 65, 80, 32]
    bytes += word(8 + UInt32(values.count * 2))
    bytes += word(width)
    bytes += word(height)
    for value in values {
        bytes += [UInt8(truncatingIfNeeded: value),
                  UInt8(truncatingIfNeeded: value >> 8)]
    }
    return bytes
}

@main struct LevelRuntimeResourcesTests {
    static func main() throws {
        // Object.cpp waits for the authentic Collect/Deposit activity.
        // Neither a queued route nor a paused/invalid frame may complete it.
        precondition(NativeResourceAnimationClock(duration: 0) == nil)
        precondition(NativeResourceAnimationClock(duration: .infinity) == nil)
        var resourceWork = NativeResourceAnimationClock(duration: 1)!
        precondition(!resourceWork.advance(elapsed: 0))
        precondition(!resourceWork.advance(elapsed: -.infinity))
        precondition(!resourceWork.advance(elapsed: 50),
                     "Unobserved frame stalls cannot instantly credit resources")
        precondition(resourceWork.progress == 0.25)
        precondition(!resourceWork.advance(elapsed: 0.25))
        precondition(!resourceWork.advance(elapsed: 0.25))
        precondition(resourceWork.advance(elapsed: 0.25))
        precondition(resourceWork.progress == 1)
        let referenced = try LegoConfig(text: """
        Lego* {
          Textures {
            Rock {
              TextureBaseName World\\WorldTextures\\RockSplit\\Rock
            }
          }
          Levels {
            Level01 {
              TextureSet Textures::Rock
            }
          }
        }
        """)
        let referencedLevel = try LevelRuntimeResources(config: referenced, identifier: "Levels::Level01")
        precondition(referencedLevel.textureSetSetting == "World\\WorldTextures\\RockSplit\\Rock")
        let missingReference = try LegoConfig(text: """
        Lego* {
          Levels {
            Level01 {
              TextureSet Textures::Missing
            }
          }
        }
        """)
        do {
            _ = try LevelRuntimeResources(config: missingReference, identifier: "Levels::Level01")
            preconditionFailure("Missing reference must not choose a different biome")
        } catch LevelRuntimeResources.RuntimeError.invalid { }
        let cfg = try LegoConfig(text: """
        Lego* {
          Levels {
            Level01 {
              FullName Driller_Night
              TextureSet World\\WorldTextures\\RockSplit\\Rock:0:0
              TerrainMap Levels\\GameLevels\\Level01\\Surf.map
              PredugMap Levels\\GameLevels\\Level01\\Dugg.map
              SurfaceMap Levels\\GameLevels\\Level01\\High.map
              OListFile Levels\\GameLevels\\Level01\\Objects.ol
              NERPFile Levels\\GameLevels\\Level01\\Level01.npl
              ObjectiveText Levels\\ObjectiveText.txt
              NextLevel Levels::Level02
            }
          }
        }
        """)
        let manifest = try LevelRuntimeResources(config: cfg, identifier: "Levels::Level01")
        precondition(manifest.title == "Driller Night")
        // TextureSet contains retail ':' fields and must never pass through
        // relative-file path validation (regression: mission loading crash).
        precondition(manifest.textureSetSetting?.contains(":0:0") == true)
        precondition(manifest.mapPaths.count == 3)
        precondition(manifest.objectListPath?.hasSuffix("Objects.ol") == true)
        precondition(manifest.scriptPath?.hasSuffix("Level01.npl") == true)
        precondition(manifest.objectiveTextPath == "Levels\\ObjectiveText.txt")
        precondition(manifest.nextLevel == "Levels::Level02")

        let first = syntheticMap([0, 4, 9, 5], width: 2, height: 2)
        let exposed = syntheticMap([0, 1, 2, 1], width: 2, height: 2)
        let height = syntheticMap([1, 1, 2, 2], width: 2, height: 2)
        let wad = syntheticWad([
            ("Levels\\GameLevels\\Level01\\Surf.map", first),
            ("Levels\\GameLevels\\Level01\\Dugg.map", exposed),
            ("Levels\\GameLevels\\Level01\\High.map", height)
        ])
        let archive = try GameResources(archives: [(0, wad)])
        let maps = try manifest.loadMaps(resources: archive)
        precondition(maps.count == 3)
        precondition(maps["TerrainMap"]?.value(x: 1, y: 0) == 4)
        precondition(maps["PredugMap"]?.value(x: 0, y: 1) == 2)
        precondition(maps["SurfaceMap"]?.value(x: 1, y: 1) == 2)

        // Native level scene: MAP dimensions include a border vertex.
        let world = try LevelWorld(manifest: manifest, resources: archive)
        precondition(world.identifier == "Levels::Level01")
        precondition(world.width == 1 && world.height == 1)
        precondition(world.tile(x: 0, y: 0)?.terrain.rawValue == "Tunnel")
        precondition(world.tile(x: 0, y: 0)?.excavation.rawValue == "Wall")
        precondition(world.tile(x: 1, y: 0) == nil)
        precondition(world.tile(x: -1, y: 0) == nil)

        // Multi-tile map with an exposed cavern and a crystal wall.
        let nativeTerrain = syntheticMap([1, 4, 2,
                                          2, 10, 3,
                                          1, 2, 4], width: 3, height: 3)
        let nativePredug = syntheticMap([0, 1, 0,
                                         0, 2, 0,
                                         0, 0, 0], width: 3, height: 3)
        let nativeSurface = syntheticMap([1, 3, 3,
                                          1, 1, 5,
                                          1, 1, 2], width: 3, height: 3)
        let nativeWad = syntheticWad([
            ("Levels\\GameLevels\\Level01\\Surf.map", nativeTerrain),
            ("Levels\\GameLevels\\Level01\\Dugg.map", nativePredug),
            ("Levels\\GameLevels\\Level01\\High.map", nativeSurface)
        ])
        let nativeResources = try GameResources(archives: [(0, nativeWad)])
        let nativeWorld = try LevelWorld(manifest: manifest, resources: nativeResources)
        precondition(nativeWorld.width == 2 && nativeWorld.height == 2)
        precondition(nativeWorld.tile(x: 1, y: 0)?.terrain.rawValue == "Dirt")
        precondition(nativeWorld.tile(x: 1, y: 0)?.excavation.isCavern == true)
        precondition(nativeWorld.tile(x: 1, y: 1)?.terrain.rawValue == "Energy crystal seam")
        precondition(nativeWorld.tile(x: 1, y: 1)?.excavation.rawValue == "Hidden cavern")
        precondition(nativeWorld.initialCameraTile.x == 1 &&
                     nativeWorld.initialCameraTile.y == 0)
        // Genuine MAP-derived 3D geometry with no external assets or game
        // semantics invented by a renderer.
        let mesh = try NativeTerrainMesh(world: nativeWorld)
        precondition(mesh.tileCount == 4)
        // The original Map3D chooses the least-distorted diagonal from
        // four height samples, rather than using one diagonal for all tiles.
        precondition(NativeTerrainMesh.usesUpperLeftDiagonal(
            topLeft: 1, topRight: 9, bottomLeft: 2, bottomRight: 1))
        precondition(!NativeTerrainMesh.usesUpperLeftDiagonal(
            topLeft: 1, topRight: 1, bottomLeft: 2, bottomRight: 2))
        precondition(!NativeTerrainMesh.usesUpperLeftDiagonal(
            topLeft: 4, topRight: 4, bottomLeft: 4, bottomRight: 4))

        let triangleWad = syntheticWad([
            ("Levels\\GameLevels\\Level01\\Surf.map",
             syntheticMap([0, 0, 0, 0], width: 2, height: 2)),
            ("Levels\\GameLevels\\Level01\\Dugg.map",
             syntheticMap([1, 1, 1, 1], width: 2, height: 2)),
            ("Levels\\GameLevels\\Level01\\High.map",
             syntheticMap([1, 9, 2, 1], width: 2, height: 2))
        ])
        let triangleWorld = try LevelWorld(
            manifest: manifest,
            resources: GameResources(archives: [(0, triangleWad)]))
        let triangleMesh = try NativeTerrainMesh(world: triangleWorld)
        guard let floor = triangleMesh.surfaces.first(where: {
            $0.material == .cavernFloor
        }) else {
            preconditionFailure("Missing original cave floor triangles")
        }
        precondition(floor.vertices.count == 6)
        // Adaptive diagonal spans a(-0.5,-0.5) to d(+0.5,+0.5).
        precondition(floor.vertices[0].x == floor.vertices[3].x &&
                     floor.vertices[0].z == floor.vertices[3].z)
        precondition(floor.vertices[2].x == floor.vertices[4].x &&
                     floor.vertices[2].z == floor.vertices[4].z)
        precondition(floor.normals.allSatisfy { $0.y > 0.5 })

        // Original high.map triangulation must also govern object and camera
        // elevations: bilinear sampling diverges on non-coplanar quads.
        // This synthetic tile selects the upper-left/lower-right diagonal.
        precondition(abs((triangleWorld.elevation(atX: 0.75, y: 0.25) ?? -1)
                         - 5.0) < 0.0001)
        precondition(abs((triangleWorld.elevation(atX: 0.25, y: 0.75) ?? -1)
                         - 1.5) < 0.0001)
        precondition(triangleWorld.elevation(atX: 0.5, y: 0.5) == 1)
        precondition(triangleWorld.elevation(atX: 1, y: 1) == 1)
        precondition(triangleWorld.elevation(atX: -0.1, y: 0.5) == nil)
        precondition(triangleWorld.elevation(atX: .infinity, y: 0.5) == nil)

        // Opposite diagonal (b--c), including both triangle halves and
        // the right/bottom MAP border vertices.
        let defaultDiagonalWad = syntheticWad([
            ("Levels\\GameLevels\\Level01\\Surf.map",
             syntheticMap([0, 0, 0, 0], width: 2, height: 2)),
            ("Levels\\GameLevels\\Level01\\Dugg.map",
             syntheticMap([1, 1, 1, 1], width: 2, height: 2)),
            ("Levels\\GameLevels\\Level01\\High.map",
             syntheticMap([1, 1, 2, 9], width: 2, height: 2))
        ])
        let defaultWorld = try LevelWorld(
            manifest: manifest,
            resources: GameResources(archives: [(0, defaultDiagonalWad)]))
        precondition(defaultWorld.elevation(atX: 0.25, y: 0.25) == 1.25)
        precondition(defaultWorld.elevation(atX: 0.75, y: 0.75) == 5.25)
        precondition(defaultWorld.elevation(atX: 1, y: 0) == 1)
        precondition(defaultWorld.elevation(atX: 0, y: 1) == 2)


        precondition(mesh.triangleCount == 8) // four shared-vertex tiles, no cube side faces
        precondition(mesh.surfaces.contains { $0.material == .crystal })
        precondition(!mesh.surfaces.contains { $0.material == .wallFace })
        precondition(mesh.surfaces.contains { surface in
            surface.material == .crystal && surface.normals.contains { $0.y > 0 && $0.y < 0.99 }
        })
        precondition(mesh.surfaces.allSatisfy {
            $0.vertices.count == $0.normals.count && $0.vertices.count % 3 == 0
        })
        precondition(mesh.surfaces.flatMap(\.normals).allSatisfy {
            $0.x.isFinite && $0.y.isFinite && $0.z.isFinite
        })
        precondition(mesh.surfaces.flatMap(\.vertices).contains {
            $0.y > NativeTerrainMesh.previewWallHeight
        })
        do {
            _ = try NativeTerrainMesh(world: nativeWorld, maxTiles: 3)
            preconditionFailure("Tile-count memory guard was bypassed")
        } catch is NativeTerrainMesh.MeshError {}

        // Hidden areas reveal through the original eight-neighbour flood,
        // while separated cavities and liquid collision remain intact.
        var hiddenPredug = [UInt16](repeating: 0, count: 25)
        hiddenPredug[7] = 1
        hiddenPredug[5] = 2
        hiddenPredug[10] = 2
        hiddenPredug[18] = 2
        let hiddenResources = try GameResources(archives: [(0, syntheticWad([
            ("Levels/GameLevels/Level01/Surf.map", syntheticMap([UInt16](repeating: 4, count: 25), width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Dugg.map", syntheticMap(hiddenPredug, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/High.map", syntheticMap([UInt16](repeating: 0, count: 25), width: 5, height: 5))
        ]))])
        let hiddenWorld = try LevelWorld(manifest: manifest, resources: hiddenResources)
        let discovery = NativeExcavationState(world: hiddenWorld)
        let dig = discovery.plan(from: .init(x: 2, y: 1), wall: .init(x: 1, y: 1))!
        precondition(discovery.finish(dig, raiderAt: dig.approach))
        precondition(discovery.revealed == [.init(x: 0, y: 1), .init(x: 0, y: 2)])
        let revealedNav = NativeLevelNavigation(world: hiddenWorld, excavated: discovery.excavated, revealed: discovery.revealed)
        precondition(revealedNav.canWalk(.init(x: 0, y: 2)))
        precondition(!revealedNav.canWalk(.init(x: 3, y: 3)))
        let revealedMesh = try NativeTerrainMesh(world: hiddenWorld, excavatedTiles: discovery.excavated,
            revealedTiles: discovery.revealed, rubbleTiles: discovery.rubble)
        precondition(revealedMesh.surfaces.contains { $0.material == .rubble })

        // Correctness of raw terrain IDs is anchored in
        // game/GameCommon.h::Lego_SurfaceType.
        precondition(LevelWorld.Terrain(code: 1) == .immovable)
        precondition(LevelWorld.Terrain(code: 3) == .medium)
        precondition(LevelWorld.Terrain(code: 7) == .water)
        precondition(LevelWorld.Terrain(code: 9) == .lake)
        precondition(LevelWorld.Terrain(code: 10) == .crystalSeam)
        precondition(LevelWorld.Terrain(code: 18) == .unknown)
        // A corridor around original predug walls, with lava impassable.
        let corridor: [UInt16] = [
            1, 1, 1, 0, 0,
            0, 0, 1, 0, 0,
            1, 1, 1, 0, 0,
            1, 0, 1, 1, 0,
            0, 0, 0, 0, 0
        ]
        var surfaces = [UInt16](repeating: 4, count: 25)
        surfaces[1] = 6  // Lava blocks the shortcut east of (0,0).
        let terrainData = syntheticMap(surfaces, width: 5, height: 5)
        let predugData = syntheticMap(corridor, width: 5, height: 5)
        let highData = syntheticMap([UInt16](repeating: 2, count: 25),
                                    width: 5, height: 5)
        var pointerCells = [UInt16](repeating: 0, count: 25)
        pointerCells[6] = 1 // wall (1,1)
        pointerCells[7] = 1 // exposed (2,1)
        pointerCells[24] = 1 // border vertex must not be enumerated
        let pointerConfig = try LegoConfig(text: """
        Lego* {
          Levels {
            Level01 {
              TerrainMap Levels/GameLevels/Level01/Surf.map
              PredugMap Levels/GameLevels/Level01/Dugg.map
              SurfaceMap Levels/GameLevels/Level01/High.map
              BlockPointersMap Tuto.map
            }
          }
        }
        """)
        let pointerManifest = try LevelRuntimeResources(config: pointerConfig, identifier: "Levels::Level01")
        let pathWad = syntheticWad([
            ("Tuto.map", syntheticMap(pointerCells, width: 5, height: 5)),
            ("Levels\\GameLevels\\Level01\\Surf.map", terrainData),
            ("Levels\\GameLevels\\Level01\\Dugg.map", predugData),
            ("Levels\\GameLevels\\Level01\\High.map", highData)
        ])
        let corridorWorld = try LevelWorld(
            manifest: pointerManifest, resources: GameResources(archives: [(0, pathWad)]))
        precondition(corridorWorld.tutorialBlocks(1).count == 2)
        precondition(corridorWorld.tutorialBlocks(0).isEmpty)
        precondition(corridorWorld.tutorialBlocks(-1).isEmpty)
        precondition(corridorWorld.tutorialBlocks(256).isEmpty)
        let routing = NativeLevelNavigation(world: corridorWorld)
        let origin = NativeLevelNavigation.Position(x: 2, y: 0)
        let destination = NativeLevelNavigation.Position(x: 0, y: 2)
        // GameCommon.h Lego_CryOreType: 0 = none; five quantity groups
        // (1, 3, 5, 10, 25), each in crystal/ore level-zero/one order.
        for (group, quantity) in [1, 3, 5, 10, 25].enumerated() {
            for variant in 0..<4 {
                let code = UInt16(1 + group * 4 + variant)
                let deposit = LevelWorld.CryOreDeposit(rawCode: code)!
                precondition(deposit.kind == (variant.isMultiple(of: 2) ? .crystal : .ore))
                precondition(deposit.level == variant / 2)
                precondition(deposit.count == quantity)
            }
        }
        precondition(LevelWorld.CryOreDeposit(rawCode: 0) == nil)
        precondition(LevelWorld.CryOreDeposit(rawCode: 21) == nil)
        precondition(LevelWorld.CryOreDeposit(rawCode: UInt16.max) == nil)
        precondition(corridorWorld.cryOreDeposit(x: 1, y: 1) == nil)
        var cryOreCells = [UInt16](repeating: 0, count: 25)
        cryOreCells[6] = 17 // 25 original level-zero crystals at (1,1)
        cryOreCells[7] = 20 // 25 level-one ore at (2,1)
        cryOreCells[12] = 21 // unsupported map value
        let cryOreConfig = try LegoConfig(text: """
        Lego* { Levels { Level01 {
          TerrainMap Levels/GameLevels/Level01/Surf.map
          PredugMap Levels/GameLevels/Level01/Dugg.map
          SurfaceMap Levels/GameLevels/Level01/High.map
          CryOreMap Ore.map
        } } }
        """)
        let cryOreManifest = try LevelRuntimeResources(
            config: cryOreConfig, identifier: "Levels::Level01")
        let cryOreWad = syntheticWad([
            ("Ore.map", syntheticMap(cryOreCells, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Surf.map", terrainData),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        let cryOreResources = try GameResources(archives: [(0, cryOreWad)])
        let cryOreWorld = try LevelWorld(manifest: cryOreManifest, resources: cryOreResources)
        let crystalTile = NativeLevelNavigation.Position(x: 1, y: 1)
        precondition(cryOreWorld.cryOreDeposit(x: 1, y: 1)?.count == 25)
        precondition(cryOreWorld.cryOreDeposit(x: 1, y: 1)?.kind == .crystal)
        precondition(cryOreWorld.cryOreDeposit(x: 2, y: 1)?.level == 1)
        precondition(cryOreWorld.cryOreDeposit(x: 2, y: 1)?.kind == .ore)
        precondition(cryOreWorld.cryOreDeposit(x: 2, y: 2) == nil)
        precondition(cryOreWorld.cryOreDeposit(x: 4, y: 4) == nil)
        let dropState = NativeExcavationState(world: cryOreWorld)
        let dropOrder = dropState.plan(from: origin, wall: crystalTile)!
        precondition(dropState.resourceDrops.isEmpty)
        precondition(!dropState.finish(dropOrder, raiderAt: origin))
        precondition(dropState.resourceDrops.isEmpty)
        precondition(dropState.finish(dropOrder, raiderAt: dropOrder.approach))
        precondition(dropState.resourceDrops[crystalTile]?.count == 25)
        precondition(dropState.resourceDrops[crystalTile]?.kind == .crystal)
        precondition(!dropState.finish(dropOrder, raiderAt: dropOrder.approach))
        precondition(dropState.resourceDrops.count == 1)
        precondition(cryOreWorld.tile(x: 1, y: 1)?.excavation == .wall)

        // A collect/deposit order consumes ONE genuine dropped item after
        // reaching the correct tile, then credits it only on actual delivery
        // at a pre-placed original Toolstation. No synthetic building is made.
        let originalStore = NativeLevelNavigation.Position(x: 1, y: 2)

        // AITask.cpp initializes Crystal=55, Ore=49. When both exposed
        // resource jobs can reach an original store, choose the crystal even
        // when the Raider is standing on the nearer ore tile. No job plan
        // may credit NERPs inventory or erase the unchosen original item.
        // The base fixture's (2,1) ore code sits on an already-open floor;
        // resource drops spawn only when an actual wall is broken. Create
        // a second valid wall at (1,3) so both types become collectible.
        var priorityCells = cryOreCells
        priorityCells[7] = 0
        priorityCells[16] = 20 // 25 original ore, level one, in a mineable wall
        let priorityWad = syntheticWad([
            ("Ore.map", syntheticMap(priorityCells, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Surf.map", terrainData),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        let priorityWorld = try LevelWorld(manifest: cryOreManifest,
            resources: GameResources(archives: [(0, priorityWad)]))
        let oreTile = NativeLevelNavigation.Position(x: 1, y: 3)
        let priorityState = NativeExcavationState(
            world: priorityWorld, originalToolStores: [originalStore])
        let crystalDrill = priorityState.plan(from: origin, wall: crystalTile)!
        precondition(priorityState.finish(crystalDrill, raiderAt: crystalDrill.approach))
        let oreDrill = priorityState.plan(from: origin, wall: oreTile)!
        precondition(priorityState.finish(oreDrill, raiderAt: oreDrill.approach))
        precondition(priorityState.resourceDrops[oreTile]?.kind == .ore)
        precondition(priorityState.planNextCollect(
            from: oreTile, raiderID: "PriorityRaider")?.tile == crystalTile,
            "Original crystal priority must outrank a nearer ore pickup")
        // After a delivery, a second worker may pursue another physical
        // resource instead of routing into an already-assigned pickup centre.
        precondition(priorityState.planNextCollect(
            from: oreTile, raiderID: "PriorityRaider",
            excludedTargets: [crystalTile])?.tile == oreTile)
        precondition(priorityState.planNextCollect(
            from: oreTile, raiderID: "PriorityRaider",
            excludedTargets: [crystalTile, oreTile]) == nil)
        let prioritizedJob = priorityState.planIdleCollection(
            raiders: [.init(identifier: "PriorityRaider", tile: oreTile)],
            busyRaiderIDs: [], blockedBuildings: [originalStore])
        precondition(prioritizedJob?.order.tile == crystalTile)
        // A second idle worker should not be sent to the same occupied
        // tile-centre while the first Collect route owns an item there.
        // It may concurrently work the other physically reachable ore tile.
        let parallelJob = priorityState.planIdleCollection(
            raiders: [.init(identifier: "SecondRaider", tile: oreTile)],
            busyRaiderIDs: ["PriorityRaider"],
            blockedBuildings: [originalStore],
            excludedTargets: [crystalTile])
        precondition(parallelJob?.raiderID == "SecondRaider")
        precondition(parallelJob?.order.tile == oreTile)
        precondition(priorityState.planIdleCollection(
            raiders: [.init(identifier: "SecondRaider", tile: oreTile)],
            busyRaiderIDs: ["PriorityRaider"],
            blockedBuildings: [originalStore],
            excludedTargets: [crystalTile, oreTile]) == nil)
        precondition(priorityState.resourceDrops[crystalTile]?.count == 25)
        precondition(priorityState.resourceDrops[oreTile]?.count == 25)
        precondition(priorityState.collectReservations.isEmpty)
        precondition(priorityState.storedResources.isEmpty)
        precondition(priorityState.pickedUpCount(.crystal) == 0)
        precondition(priorityState.pickedUpCount(.ore) == 0)

        // Original Collect tasks own individual objects, not a tile.
        // Reserve one real unit of a stack for each Raider: a 25-item
        // stack still permits other assignments, but a one-item stack
        // cannot be stolen, double-reserved, or credited before arrival.
        precondition(priorityState.reserveCollect(
            tile: crystalTile, raiderID: "PriorityRaider"))
        precondition(priorityState.reserveCollect(
            tile: crystalTile, raiderID: "PriorityRaider"))
        precondition(!priorityState.reserveCollect(tile: oreTile,
                                                    raiderID: "PriorityRaider"))
        precondition(priorityState.planCollect(
            from: oreTile, tile: crystalTile, raiderID: "SecondRaider") != nil)
        priorityState.releaseCollectReservation(raiderID: "PriorityRaider")
        precondition(priorityState.collectReservations.isEmpty)

        var oneUnitCells = cryOreCells
        oneUnitCells[6] = 1 // A single real level-zero crystal
        let oneUnitWad = syntheticWad([
            ("Ore.map", syntheticMap(oneUnitCells, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Surf.map", terrainData),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        let oneUnitWorld = try LevelWorld(manifest: cryOreManifest,
            resources: GameResources(archives: [(0, oneUnitWad)]))
        let reservedState = NativeExcavationState(
            world: oneUnitWorld, originalToolStores: [originalStore])
        let reservedDrill = reservedState.plan(from: origin, wall: crystalTile)!
        precondition(reservedState.finish(reservedDrill, raiderAt: reservedDrill.approach))
        precondition(reservedState.reserveCollect(
            tile: crystalTile, raiderID: "Owner"))
        precondition(!reservedState.reserveCollect(
            tile: crystalTile, raiderID: "Other"))
        precondition(reservedState.planCollect(
            from: origin, tile: crystalTile, raiderID: "Other") == nil)
        let unowned = NativeExcavationState.CollectOrder(
            tile: crystalTile, route: [origin, crystalTile])
        precondition(reservedState.collect(
            unowned, raiderID: "Other", raiderAt: crystalTile) == nil)
        precondition(reservedState.resourceDrops[crystalTile]?.count == 1)
        precondition(reservedState.storedResources.isEmpty)
        precondition(reservedState.pickedUpCount(.crystal) == 0)
        // An interrupted task releases ownership; another Raider can then
        // collect that same physical item without altering owner saves/maps.
        reservedState.releaseCollectReservation(raiderID: "Owner")
        precondition(reservedState.reserveCollect(
            tile: crystalTile, raiderID: "Other"))
        precondition(reservedState.collect(
            unowned, raiderID: "Other", raiderAt: origin) == nil)
        precondition(reservedState.collectReservations["Other"] == crystalTile)
        precondition(reservedState.collect(
            unowned, raiderID: "Other", raiderAt: crystalTile)?.kind == .crystal)
        precondition(reservedState.collectReservations.isEmpty)
        precondition(reservedState.resourceDrops[crystalTile] == nil)
        precondition(reservedState.pickedUpCount(.crystal) == 1)
        precondition(reservedState.storedCount(.crystal) == 0)

        // Original tumble nulls may end on a different floor tile.
        // Split a counted map source without manufacturing or losing items.
        let landingState = NativeExcavationState(world: cryOreWorld)
        precondition(landingState.finish(dropOrder, raiderAt: dropOrder.approach))
        let landingTile = dropOrder.approach
        precondition(landingTile != crystalTile)
        let landingA = NativeLevelNavigation.Point(x: Double(landingTile.x) + 0.4,
                                                    y: Double(landingTile.y) + 0.4)
        let landingB = NativeLevelNavigation.Point(x: Double(landingTile.x) + 0.6,
                                                    y: Double(landingTile.y) + 0.6)
        let beforeLanding = landingState.mapDropPositions(at: crystalTile)
        var landingPoints = beforeLanding.map { Optional($0) }
        landingPoints[0] = landingA
        landingPoints[24] = landingB
        landingPoints[1] = .init(x: .infinity, y: 0)
        precondition(landingState.beginRockFall(at: crystalTile))
        let landingResult = landingState.finishRockFall(at: crystalTile, points: landingPoints)
        precondition(landingResult.count == 25 && landingResult[0] == landingA &&
                     landingResult[24] == landingB && landingResult[1] == beforeLanding[1])
        precondition(landingState.resourceDrops[crystalTile]?.count == 23)
        precondition(landingState.resourceDrops[landingTile]?.count == 2)
        precondition(landingState.mapDropPositions(at: landingTile) == [landingA, landingB])
        precondition(landingState.collectDestination(at: landingTile) == landingB)
        precondition(landingState.pickedUpCount(.crystal) == 0)
        precondition(landingState.finishRockFall(at: crystalTile, points: landingPoints).isEmpty)
        let landingCollect = landingState.planCollect(from: landingTile, tile: landingTile,
                                                       raiderID: "LandingRaider")!
        precondition(landingState.collect(landingCollect, raiderID: "LandingRaider",
                                          raiderAt: crystalTile) == nil)
        precondition(landingState.collect(landingCollect, raiderID: "LandingRaider",
                                          raiderAt: landingTile)?.kind == .crystal)
        precondition(landingState.mapDropPositions(at: landingTile) == [landingA])
        precondition(landingState.pickedUpCount(.crystal) == 1 &&
                     landingState.storedCount(.crystal) == 0)
        let blockedLanding = NativeExcavationState(world: cryOreWorld)
        precondition(blockedLanding.finish(dropOrder, raiderAt: dropOrder.approach))
        precondition(blockedLanding.beginRockFall(at: crystalTile))
        let blockedResult = blockedLanding.finishRockFall(at: crystalTile, points: landingPoints,
                                                           blockedBuildings: [landingTile])
        precondition(blockedResult == beforeLanding &&
                     blockedLanding.resourceDrops[landingTile] == nil)
        let occupiedLanding = NativeExcavationState(world: cryOreWorld,
            originalResourcePlacements: [.init(identifier: "ExistingOre", type: "Ore",
                x: landingA.x, y: landingA.y, headingDegrees: 0, health: nil,
                drivingIdentifier: nil)])
        precondition(occupiedLanding.resourceDrops[landingTile]?.kind == .ore)
        precondition(occupiedLanding.finish(dropOrder, raiderAt: dropOrder.approach))
        precondition(occupiedLanding.reserveCollect(tile: landingTile, raiderID: "OreRaider"))
        precondition(occupiedLanding.beginRockFall(at: crystalTile))
        precondition(occupiedLanding.finishRockFall(at: crystalTile,
                                                   points: landingPoints) == beforeLanding)
        precondition(occupiedLanding.resourceDrops[landingTile]?.count == 1 &&
                     occupiedLanding.resourceDrops[landingTile]?.kind == .ore)
        precondition(occupiedLanding.collectReservations["OreRaider"] == landingTile)
        let wholeLanding = NativeExcavationState(world: cryOreWorld)
        precondition(wholeLanding.finish(dropOrder, raiderAt: dropOrder.approach))
        precondition(wholeLanding.beginRockFall(at: crystalTile))
        wholeLanding.finishRockFall(at: crystalTile,
                                     points: Array(repeating: Optional(landingA), count: 25))
        precondition(wholeLanding.resourceDrops[crystalTile] == nil &&
                     wholeLanding.resourceDrops[landingTile]?.count == 25)
        precondition(wholeLanding.canClearRubble(crystalTile))

        // Two independently excavated walls can tumble compatible map
        // objects onto the same floor. Preserve the older position list,
        // append new arrivals, and collect the last physical object.
        var compatibleCells = priorityCells
        compatibleCells[16] = 5 // three level-zero crystals
        let compatibleWad = syntheticWad([
            ("Ore.map", syntheticMap(compatibleCells, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Surf.map", terrainData),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        let compatibleWorld = try LevelWorld(manifest: cryOreManifest,
            resources: GameResources(archives: [(0, compatibleWad)]))
        let compatible = NativeExcavationState(world: compatibleWorld)
        let firstDrill = compatible.plan(from: origin, wall: crystalTile)!
        precondition(compatible.finish(firstDrill, raiderAt: firstDrill.approach))
        let secondDrill = compatible.plan(from: origin, wall: oreTile)!
        precondition(compatible.finish(secondDrill, raiderAt: secondDrill.approach))
        let oldPositions = compatible.mapDropPositions(at: crystalTile)
        let newPoint = NativeLevelNavigation.Point(x: Double(crystalTile.x) + 0.42,
                                                    y: Double(crystalTile.y) + 0.58)
        precondition(compatible.beginRockFall(at: oreTile))
        precondition(compatible.finishRockFall(at: oreTile,
            points: [newPoint, nil, newPoint]).count == 3)
        precondition(compatible.resourceDrops[crystalTile]?.count == 27)
        precondition(compatible.resourceDrops[oreTile]?.count == 1)
        precondition(compatible.mapDropPositions(at: crystalTile) == oldPositions + [newPoint, newPoint])
        precondition(compatible.collectDestination(at: crystalTile) == newPoint)
        precondition(compatible.pickedUpCount(.crystal) == 0)
        let mergedPickup = compatible.planCollect(from: crystalTile, tile: crystalTile,
                                                  raiderID: "MergedRaider")!
        precondition(compatible.collect(mergedPickup, raiderID: "MergedRaider",
                                         raiderAt: crystalTile)?.kind == .crystal)
        precondition(compatible.mapDropPositions(at: crystalTile) == oldPositions + [newPoint])
        precondition(compatible.storedCount(.crystal) == 0)

        // Even compatible stacks cannot retarget an in-flight reservation
        // or merge into a currently animating rockfall source.
        for reserved in [true, false] {
            let protected = NativeExcavationState(world: compatibleWorld)
            precondition(protected.finish(firstDrill, raiderAt: firstDrill.approach))
            precondition(protected.finish(secondDrill, raiderAt: secondDrill.approach))
            if reserved {
                precondition(protected.reserveCollect(tile: crystalTile, raiderID: "Existing"))
            } else {
                precondition(protected.beginRockFall(at: crystalTile))
            }
            precondition(protected.beginRockFall(at: oreTile))
            let previous = protected.mapDropPositions(at: oreTile)
            precondition(protected.finishRockFall(at: oreTile,
                points: [newPoint, newPoint, newPoint]) == previous)
            precondition(protected.mapDropPositions(at: crystalTile) == oldPositions)
            precondition(protected.resourceDrops[oreTile]?.count == 3)
        }
        // The original level-one ore cannot merge with level-zero crystals.
        precondition(priorityState.beginRockFall(at: oreTile))
        let incompatibleBefore = priorityState.mapDropPositions(at: oreTile)
        precondition(priorityState.finishRockFall(at: oreTile,
            points: Array(repeating: Optional(newPoint), count: 25)) == incompatibleBefore)
        precondition(priorityState.resourceDrops[crystalTile]?.count == 25)
        precondition(priorityState.resourceDrops[oreTile]?.kind == .ore)

        let pickupState = NativeExcavationState(
            world: cryOreWorld, originalToolStores: [originalStore])
        precondition(pickupState.finish(dropOrder, raiderAt: dropOrder.approach))
        // Follow-up jobs must find an exposed source without stealing items,
        // crossing an original building footprint or inventing a pickup.
        precondition(pickupState.planNextCollect(from: origin, raiderID: "Raider1")?.tile == crystalTile)
        precondition(pickupState.planNextCollect(from: origin, raiderID: "") == nil)
        precondition(pickupState.planNextCollect(from: origin, raiderID: "Raider1",
                      blockedBuildings: [crystalTile]) == nil)
        precondition(pickupState.planCollect(from: origin, tile: crystalTile,
                      raiderID: "Raider1", blockedBuildings: [crystalTile]) == nil)
        // The first idle task is assigned without clicking a Raider, but a
        // plan cannot collect anything. It must have a genuine reachable
        // Toolstation, a free Raider, and an exposed resource.
        let idleRaiders = [
            NativeExcavationState.IdleRaider(identifier: "Raider2", tile: origin),
            NativeExcavationState.IdleRaider(identifier: "Raider1", tile: crystalTile)
        ]
        let idleJob = pickupState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: [],
            blockedBuildings: [originalStore])
        precondition(idleJob?.raiderID == "Raider1" && idleJob?.order.tile == crystalTile,
                     "The nearest idle Raider should receive the first real Collect order")
        // Entering first-person takes control of only the selected Pilot.
        // While Raider1 is steered with F/WASD, another idle unit may still
        // claim a real crystal and complete its own Collect/Deposit chain.
        let cameraBusy = NativeAutonomousWorkPolicy.busyRaiderIDs(
            manuallyHeld: [], firstPersonRaider: "Raider1")
        precondition(cameraBusy == ["Raider1"])
        precondition(NativeAutonomousWorkPolicy.busyRaiderIDs(
            manuallyHeld: ["Raider2"], firstPersonRaider: "Raider1") ==
                     ["Raider1", "Raider2"])
        precondition(NativeAutonomousWorkPolicy.busyRaiderIDs(
            manuallyHeld: ["Raider2"], firstPersonRaider: nil) == ["Raider2"])
        precondition(!NativeAutonomousWorkPolicy.allowsCollectOrder(
            raiderID: "Raider1", continuingTask: true, firstPersonRaider: "Raider1"))
        precondition(!NativeAutonomousWorkPolicy.allowsCollectOrder(
            raiderID: "Raider2", continuingTask: false, firstPersonRaider: "Raider1"))
        precondition(NativeAutonomousWorkPolicy.allowsCollectOrder(
            raiderID: "Raider2", continuingTask: true, firstPersonRaider: "Raider1"))
        precondition(NativeAutonomousWorkPolicy.allowsCollectOrder(
            raiderID: "Raider1", continuingTask: false, firstPersonRaider: nil))
        precondition(pickupState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: cameraBusy,
            blockedBuildings: [originalStore])?.raiderID == "Raider2",
            "First-person Pilot must not freeze AI collection by another Raider")
        precondition(pickupState.pickedUpCount(.crystal) == 0 &&
                     pickupState.storedCount(.crystal) == 0,
                     "A camera takeover and background assignment cannot credit inventory")
        precondition(pickupState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: ["Raider1"],
            blockedBuildings: [originalStore])?.raiderID == "Raider2")
        precondition(pickupState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: ["Raider1", "Raider2"],
            blockedBuildings: [originalStore]) == nil)
        precondition(pickupState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: [],
            blockedBuildings: [crystalTile]) == nil)
        precondition(dropState.planIdleCollection(
            raiders: idleRaiders, busyRaiderIDs: []) == nil,
            "A mission without an original Toolstation must not assign storage work")
        precondition(pickupState.pickedUpCount(.crystal) == 0 &&
                     pickupState.storedCount(.crystal) == 0,
                     "Idle task planning cannot credit resources")
        precondition(pickupState.resourceDrops[crystalTile]?.count == 25)
        precondition(pickupState.storedResources.isEmpty)
        let gridPoints = pickupState.mapDropPositions(at: crystalTile)
        precondition(gridPoints.count == 25)
        precondition(pickupState.beginRockFall(at: crystalTile))
        precondition(!pickupState.beginRockFall(at: crystalTile))
        precondition(pickupState.planCollect(from: origin, tile: crystalTile, raiderID: "Raider1") == nil)
        precondition(!pickupState.reserveCollect(tile: crystalTile, raiderID: "Raider1"))
        precondition(!pickupState.canClearRubble(crystalTile))
        var settled = gridPoints.map { Optional($0) }
        let authored = NativeLevelNavigation.Point(x: Double(crystalTile.x) + 0.7,
                                                   y: Double(crystalTile.y) + 0.6)
        settled[24] = authored
        settled[0] = .init(x: -1, y: -1)
        pickupState.finishRockFall(at: crystalTile, points: settled)
        let initialDropPoints = pickupState.mapDropPositions(at: crystalTile)
        precondition(initialDropPoints.count == 25 && initialDropPoints.last == authored)
        precondition(initialDropPoints.first == gridPoints.first)
        precondition(pickupState.canClearRubble(crystalTile))
        precondition(pickupState.storedResources.isEmpty)
        precondition(pickupState.resourceDrops[crystalTile]?.count == 25)
        let lastDropPoint = initialDropPoints.last!
        let destinationPoint = pickupState.collectDestination(at: crystalTile)
        precondition(destinationPoint.x == lastDropPoint.x &&
                     destinationPoint.y == lastDropPoint.y,
                     "Collect must target the original mesh that will be removed")
        precondition(destinationPoint.x != Double(crystalTile.x) + 0.5)
        precondition(pickupState.reserveCollect(tile: crystalTile, raiderID: "Raider1"))
        precondition(pickupState.pickupTargetAvailable(at: crystalTile, for: "Raider1"))
        precondition(!pickupState.pickupTargetAvailable(at: crystalTile, for: "Raider2"),
                     "Two scene tasks must not target the same physical mesh")
        pickupState.releaseCollectReservation(raiderID: "Raider1")
        precondition(pickupState.pickupTargetAvailable(at: crystalTile, for: "Raider2"))
        let pickup = pickupState.planCollect(from: origin, tile: crystalTile, raiderID: "Raider1")!
        precondition(pickup.route.first == origin && pickup.route.last == crystalTile)
        precondition(pickupState.collect(pickup, raiderID: "Raider1", raiderAt: origin) == nil)
        precondition(pickupState.resourceDrops[crystalTile]?.count == 25)
        precondition(pickupState.storedResources.isEmpty)
        // The authored Collect activity must finish before the source stack
        // disappears or the pickup callback can observe the crystal.
        var collectClock = NativeResourceAnimationClock(duration: 1)!
        for _ in 0..<3 {
            precondition(!collectClock.advance(elapsed: 0.25))
            precondition(pickupState.pickedUpCount(.crystal) == 0)
            precondition(pickupState.resourceDrops[crystalTile]?.count == 25)
        }
        precondition(collectClock.advance(elapsed: 0.25))
        let carried = pickupState.collect(pickup, raiderID: "Raider1", raiderAt: crystalTile)!
        precondition(carried.kind == .crystal && carried.level == 0)
        precondition(pickupState.carrying["Raider1"] == carried)
        precondition(pickupState.pickedUpCount(.crystal) == 1)
        precondition(pickupState.pickedUpCount(.ore) == 0)
        precondition(pickupState.storedCount(.crystal) == 0,
                     "A carried crystal is not a stored crystal")
        precondition(pickupState.resourceDrops[crystalTile]?.count == 24)
        let remainingDropPoints = pickupState.mapDropPositions(at: crystalTile)
        precondition(remainingDropPoints.count == 24)
        for (remaining, original) in zip(remainingDropPoints, initialDropPoints) {
            precondition(remaining.x == original.x && remaining.y == original.y,
                         "Removing one resource must not rearrange its neighbours")
        }
        let secondDestination = pickupState.collectDestination(at: crystalTile)
        precondition(secondDestination.x == remainingDropPoints.last!.x &&
                     secondDestination.y == remainingDropPoints.last!.y)
        precondition(pickupState.collect(pickup, raiderID: "Raider1", raiderAt: crystalTile) == nil)
        precondition(pickupState.planCollect(from: crystalTile, tile: crystalTile,
                                             raiderID: "Raider1") == nil)
        precondition(pickupState.planNextCollect(from: crystalTile,
                                                raiderID: "Raider1") == nil,
                     "Carrying Raider cannot take another automatic pickup")
        precondition(pickupState.storedResources.isEmpty)
        // A real item already in the Raider's hands must be recoverable if
        // its original Toolstation route failed or was temporarily blocked.
        // Idle delivery never invents a duplicate pickup or credits storage.
        let carryingRaiders = [
            NativeExcavationState.IdleRaider(identifier: "Raider2", tile: crystalTile),
            NativeExcavationState.IdleRaider(identifier: "Raider1", tile: crystalTile)
        ]
        let recovery = pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: [],
            blockedBuildings: [originalStore])
        precondition(recovery?.raiderID == "Raider1")
        precondition(recovery?.order.store == originalStore)
        // After leaving F-mode the released Pilot must be eligible for
        // autonomous Deposit recovery of an already carried original item.
        // A camera takeover cancels the unfinished animation, not custody.
        let afterFirstPerson = NativeAutonomousWorkPolicy.busyRaiderIDs(
            manuallyHeld: [], firstPersonRaider: nil)
        precondition(pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: afterFirstPerson,
            blockedBuildings: [originalStore])?.raiderID == "Raider1")
        precondition(pickupState.carrying["Raider1"] == carried &&
                     pickupState.storedCount(.crystal) == 0,
                     "Releasing first-person control cannot silently deposit cargo")
        precondition(pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: ["Raider1"],
            blockedBuildings: [originalStore]) == nil)
        precondition(pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: [],
            blockedBuildings: [originalStore, crystalTile]) == nil)
        precondition(pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: [],
            blockedBuildings: [originalStore])?.raiderID == "Raider1",
            "A recovered Toolstation path must not consume a carried resource")
        precondition(pickupState.carrying["Raider1"] == carried)
        precondition(pickupState.storedCount(.crystal) == 0)
        let delivery = pickupState.planDeposit(
            from: crystalTile, raiderID: "Raider1", blockedBuildings: [originalStore])!
        precondition(delivery.store == originalStore && delivery.approach == crystalTile)
        precondition(pickupState.deposit(delivery, raiderID: "Raider2",
                                         raiderAt: crystalTile) == nil)
        precondition(pickupState.deposit(delivery, raiderID: "Raider1", raiderAt: origin) == nil)
        precondition(pickupState.storedResources.isEmpty)
        // The authored Deposit activity must complete before NERPs sees
        // banked inventory; carry possession survives all intermediate ticks.
        var depositClock = NativeResourceAnimationClock(duration: 1)!
        for _ in 0..<3 {
            precondition(!depositClock.advance(elapsed: 0.25))
            precondition(pickupState.carrying["Raider1"] == carried)
            precondition(pickupState.storedCount(.crystal) == 0)
        }
        precondition(depositClock.advance(elapsed: 0.25))
        precondition(pickupState.deposit(delivery, raiderID: "Raider1",
                                         raiderAt: crystalTile) == carried)
        precondition(pickupState.storedResources[carried] == 1)
        precondition(pickupState.pickedUpCount(.crystal) == 1)
        precondition(pickupState.storedCount(.crystal) == 1)
        precondition(pickupState.storedCount(.ore) == 0)
        precondition(pickupState.carrying.isEmpty)
        precondition(pickupState.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: [],
            blockedBuildings: [originalStore]) == nil,
            "A completed Deposit cannot be reappointed or counted twice")
        precondition(pickupState.planNextCollect(from: crystalTile,
                      raiderID: "Raider1")?.tile == crystalTile,
                     "Completed deposit should expose the next real Collect task")
        precondition(pickupState.deposit(delivery, raiderID: "Raider1",
                                         raiderAt: crystalTile) == nil)
        precondition(pickupState.planDeposit(from: crystalTile, raiderID: "Raider1") == nil)
        // Multiple source items are separate trips: depletion reaches zero
        // exactly once and creates neither negative stacks nor duplicate ore.
        for _ in 0..<24 {
            let next = pickupState.planCollect(from: crystalTile,
                tile: crystalTile, raiderID: "Raider1")!
            precondition(pickupState.collect(next, raiderID: "Raider1",
                                            raiderAt: crystalTile) == carried)
            // The last physical source unit is now in a Raider's hands.
            // With no drops left, interrupted Deposit must remain retryable.
            if pickupState.resourceDrops.isEmpty {
                precondition(pickupState.planIdleDeposit(
                    raiders: carryingRaiders, busyRaiderIDs: [],
                    blockedBuildings: [originalStore])?.raiderID == "Raider1")
                precondition(pickupState.storedCount(.crystal) == 24,
                             "The last pickup must not count as storage")
            }
            let toStore = pickupState.planDeposit(from: crystalTile,
                raiderID: "Raider1", blockedBuildings: [originalStore])!
            precondition(pickupState.deposit(toStore, raiderID: "Raider1",
                                            raiderAt: toStore.approach) == carried)
        }
        precondition(pickupState.resourceDrops[crystalTile] == nil)
        precondition(pickupState.mapDropPositions(at: crystalTile).isEmpty)
        precondition(pickupState.storedResources[carried] == 25)
        precondition(pickupState.pickedUpCount(.crystal) == 25)
        precondition(pickupState.storedCount(.crystal) == 25)
        precondition(pickupState.pickedUpCount(.ore) == 0)
        precondition(pickupState.storedCount(.ore) == 0)
        precondition(pickupState.planCollect(from: crystalTile,
            tile: crystalTile, raiderID: "Raider1") == nil)
        precondition(pickupState.planNextCollect(from: crystalTile,
            raiderID: "Raider1") == nil,
            "A depleted stack must stop the follow-up task chain")
        let noStore = NativeExcavationState(world: cryOreWorld)
        precondition(noStore.finish(dropOrder, raiderAt: dropOrder.approach))
        let unbanked = noStore.planCollect(from: crystalTile, tile: crystalTile,
                                          raiderID: "Raider1")!
        precondition(noStore.collect(unbanked, raiderID: "Raider1",
                                    raiderAt: crystalTile) != nil)
        precondition(noStore.planDeposit(from: crystalTile, raiderID: "Raider1") == nil)
        precondition(noStore.planIdleDeposit(
            raiders: carryingRaiders, busyRaiderIDs: []) == nil,
            "A carried resource cannot be virtually stored without a real Toolstation")
        precondition(noStore.storedResources.isEmpty)
        precondition(noStore.pickedUpCount(.crystal) == 1)
        precondition(noStore.storedCount(.crystal) == 0)
        print("PASS: one-piece original Collect/Carry/Toolstation Deposit, stale arrival and no virtual storage")
        // The retail OL may place individual resources on discovered floors
        // before any wall is drilled. They are genuine collectible physical
        // objects, in original author order and at unchanged fractional world
        // positions, not automatically credited starting inventory.
        let placedOL = try OriginalObjectList(data: Data("""
        Lego* {
          Crystal01 {
            type PowerCrystal
            xPos 2.25
            yPos 0.75
            heading 0
          }
          Ore01 {
            type Ore
            xPos 2.75
            yPos 0.25
            heading 0
          }
          Crystal02 {
            type PowerCrystal
            xPos 2.50
            yPos 0.50
            heading 0
          }
          UnsupportedProcessed {
            type ProcessedOre
            xPos 2.50
            yPos 0.50
            heading 0
          }
          HiddenWall {
            type PowerCrystal
            xPos 1.50
            yPos 1.50
            heading 0
          }
          Outside {
            type Ore
            xPos 40.00
            yPos 40.00
            heading 0
          }
        }
        """.utf8))
        let placedState = NativeExcavationState(
            world: corridorWorld, originalToolStores: [originalStore],
            originalResourcePlacements: placedOL.placements)
        precondition(placedOL.placements.count == 6)
        precondition(placedState.resourceDrops.count == 1)
        precondition(placedState.resourceDrops[origin]?.kind == .crystal)
        precondition(placedState.resourceDrops[origin]?.count == 1)
        precondition(placedState.hasPlacedResource(at: origin))
        precondition(placedState.collectDestination(at: origin).x == 2.25 &&
                     placedState.collectDestination(at: origin).y == 0.75,
                     "Use the first genuine OL resource position, not the tile centre")
        precondition(placedState.collectDestination(at: destination).x == 0.5 &&
                     placedState.collectDestination(at: destination).y == 2.5,
                     "Unplaced CryOreMap destinations retain the provisional centre")
        precondition(!placedState.hasPlacedResource(at: .init(x: 1, y: 1)))
        precondition(placedState.pickedUpCount(.crystal) == 0 &&
                     placedState.storedCount(.crystal) == 0)
        precondition(placedState.reserveCollect(tile: origin, raiderID: "Owner"))
        precondition(!placedState.reserveCollect(tile: origin, raiderID: "Other"),
                     "A single original OL object cannot be double reserved")
        placedState.releaseCollectReservation(raiderID: "Owner")
        let olCollect = placedState.planCollect(
            from: origin, tile: origin, raiderID: "Owner")!
        precondition(placedState.collect(olCollect, raiderID: "Owner",
                                        raiderAt: destination) == nil)
        precondition(placedState.takeCollectedOriginalPlacementID(raiderID: "Owner") == nil)
        let expectedKinds: [LevelWorld.CryOreDeposit.Kind] = [.crystal, .ore, .crystal]
        let expectedIDs = ["Crystal01", "Ore01", "Crystal02"]
        let authoredPositions: [(Double, Double)] = [
            (2.25, 0.75), (2.75, 0.25), (2.5, 0.5)
        ]
        for index in expectedKinds.indices {
            let sourcePoint = placedState.collectDestination(at: origin)
            precondition(sourcePoint.x == authoredPositions[index].0 &&
                         sourcePoint.y == authoredPositions[index].1,
                         "Each OL pickup must target its own exact fractional location")
            let order = placedState.planCollect(
                from: origin, tile: origin, raiderID: "Owner")!
            let collected = placedState.collect(order, raiderID: "Owner",
                                                raiderAt: origin)!
            precondition(collected.kind == expectedKinds[index] && collected.level == 0)
            precondition(placedState.takeCollectedOriginalPlacementID(raiderID: "Owner")
                         == expectedIDs[index])
            precondition(placedState.takeCollectedOriginalPlacementID(raiderID: "Owner") == nil,
                         "A physical OL model cannot be removed twice")
            precondition(placedState.storedCount(.crystal) + placedState.storedCount(.ore)
                         == Int32(index))
            let toStore = placedState.planDeposit(
                from: origin, raiderID: "Owner")!
            precondition(placedState.deposit(toStore, raiderID: "Owner",
                                             raiderAt: toStore.approach) == collected)
        }
        precondition(!placedState.hasPlacedResource(at: origin))
        precondition(placedState.resourceDrops.isEmpty)
        precondition(placedState.pickedUpCount(.crystal) == 2)
        precondition(placedState.pickedUpCount(.ore) == 1)
        precondition(placedState.storedCount(.crystal) == 2)
        precondition(placedState.storedCount(.ore) == 1)
        precondition(placedState.planNextCollect(from: origin, raiderID: "Owner") == nil)
        precondition(placedState.collect(olCollect, raiderID: "Owner",
                                        raiderAt: origin) == nil)
        print("PASS: original OL fractional resource positions, mixed same-tile sources, no double-pickup, real Toolstation credit")

        let sourceCryOreBytes = try cryOreResources.data(at: "Ore.map", maximumBytes: 10000)
        precondition(sourceCryOreBytes == Data(syntheticMap(cryOreCells, width: 5, height: 5)))
        let malformedCryOreWad = syntheticWad([
            ("Ore.map", syntheticMap([1, 2, 3, 4], width: 2, height: 2)),
            ("Levels/GameLevels/Level01/Surf.map", terrainData),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        do {
            _ = try LevelWorld(manifest: cryOreManifest, resources:
                GameResources(archives: [(0, malformedCryOreWad)]))
            preconditionFailure("CryOreMap with mismatched dimensions accepted")
        } catch LevelWorld.WorldError.invalidDimensions { }
        print("PASS: original CryOreMap counts/levels, pending drops, map immutability and dimension guards")
        precondition(routing.route(from: origin, to: destination) == [
            origin,
            NativeLevelNavigation.Position(x: 2, y: 1),
            NativeLevelNavigation.Position(x: 2, y: 2),
            NativeLevelNavigation.Position(x: 1, y: 2),
            destination
        ])
        // An original AE building's solid cell blocks pathfinding and the
        // same continuous clearance used by first-person input.
        let buildingCell = NativeLevelNavigation.Position(x: 2, y: 1)
        let withBuilding = NativeLevelNavigation(world: corridorWorld,
                                                  blockedBuildingTiles: [buildingCell])
        precondition(!withBuilding.canWalk(buildingCell))
        precondition(withBuilding.route(from: origin, to: buildingCell) == nil)
        precondition(!withBuilding.segmentIsClear(from: .init(x: 2.5, y: 0.5),
                                                 to: .init(x: 2.5, y: 1.5)))
        precondition(withBuilding.continuousRoute(from: .init(x: 2.5, y: 0.5),
                                                 to: .init(x: 2.5, y: 1.5)) == nil)
        precondition(routing.route(from: origin, to: origin) == [origin])
        precondition(routing.route(from: NativeLevelNavigation.Position(x: 0, y: 0),
                                   to: destination) == nil)
        precondition(!routing.canWalk(NativeLevelNavigation.Position(x: 1, y: 0)))
        precondition(!routing.canWalk(NativeLevelNavigation.Position(x: -1, y: 0)))
        precondition(routing.route(from: origin,
                                   to: NativeLevelNavigation.Position(x: 1, y: 0)) == nil)
        precondition(NativeLevelNavigation(world: corridorWorld, maximumTiles: 10)
                      .route(from: origin, to: destination) == nil)

        let preciseStart = NativeLevelNavigation.Point(x: 2.45, y: 0.55)
        let preciseGoal = NativeLevelNavigation.Point(x: 0.65, y: 2.6)
        let continuous = routing.continuousRoute(from: preciseStart, to: preciseGoal)!
        precondition(continuous.first == preciseStart && continuous.last == preciseGoal)
        precondition(continuous.count > 2) // A direct line would cut through rock.
        precondition(!routing.segmentIsClear(from: preciseStart, to: preciseGoal))
        for pair in zip(continuous, continuous.dropFirst()) {
            precondition(routing.segmentIsClear(from: pair.0, to: pair.1))
        }
        precondition(routing.continuousRoute(from: preciseStart,
            to: .init(x: 2.65, y: 0.65)) == [preciseStart, .init(x: 2.65, y: 0.65)])
        precondition(routing.continuousRoute(from: preciseStart,
            to: .init(x: 2.95, y: 1.5)) == nil) // Center fits; body would clip wall.
        precondition(!routing.segmentIsClear(from: .init(x: .nan, y: 1), to: preciseGoal))
        precondition(!routing.segmentIsClear(from: .init(x: 0.1, y: 2.5), to: preciseGoal))

        // First-person control uses the same discovered-cavern swept clearance
        // as click routing. These are synthetic map fixtures, not retail footage.
        let fpStart = NativeLevelNavigation.Point(x: 2.5, y: 0.5)
        var fp = NativeFirstPersonController(
            navigation: routing, position: fpStart, heading: 0)!
        precondition(fp.advance(forward: 1, turn: 0, elapsed: 0.1))
        precondition(abs(fp.position.y - 0.75) < 0.00001)
        precondition(fp.advance(forward: -1, turn: 0, elapsed: 0.1))
        precondition(abs(fp.position.y - fpStart.y) < 0.00001)
        precondition(!fp.advance(forward: 0, turn: 1, elapsed: 0.1))
        precondition(abs(fp.heading - 0.24) < 0.00001)
        let beforeInvalid = fp.heading
        precondition(!fp.advance(forward: 1, turn: 1, elapsed: .nan))
        precondition(fp.heading == beforeInvalid)
        precondition(!fp.advance(forward: .infinity, turn: 1, elapsed: 0.1))
        precondition(fp.heading == beforeInvalid)

        var wall = NativeFirstPersonController(
            navigation: routing, position: fpStart, heading: .pi / 2)!
        precondition(wall.advance(forward: 1, turn: 0, elapsed: 0.1))
        precondition(abs(wall.position.x - 2.75) < 0.00001)
        for _ in 0..<20 {
            precondition(!wall.advance(forward: 1, turn: 0, elapsed: 0.1))
        }
        precondition(wall.position.x < 2.77) // Expanded solid wall starts here.
        precondition(wall.advance(forward: -1, turn: 0, elapsed: 0.1))
        precondition(abs(wall.position.x - 2.5) < 0.00001)
        precondition(NativeFirstPersonController(
            navigation: routing, position: .init(x: 1.5, y: 0.5),
            heading: 0) == nil)
        precondition(NativeFirstPersonController(
            navigation: routing, position: fpStart, heading: .nan) == nil)
        var paused = NativeFirstPersonController(
            navigation: routing, position: fpStart, heading: 0)!
        precondition(paused.advance(forward: 1, turn: 0, elapsed: 50))
        precondition(abs(paused.position.y - 0.75) < 0.00001) // 100 ms cap

        // A second original OL Raider may stand on an otherwise open tile.
        // The static MAP clearance must not allow direct-control overlap.
        var occupied = NativeFirstPersonController(
            navigation: routing, position: fpStart, heading: 0)!
        let otherRaider = NativeDynamicCollision.Disc(
            center: .init(x: 2.5, y: 1.0),
            radius: NativeDynamicCollision.otherRaiderRadius)
        precondition(!occupied.advance(forward: 1, turn: 0, elapsed: 0.1,
                                       obstacles: [otherRaider]))
        precondition(occupied.position == fpStart)
        // Live positions are refreshed every frame; when the other Raider
        // moves away the identical input is no longer blocked.
        let movedAway = NativeDynamicCollision.Disc(
            center: .init(x: 2.5, y: 2.0),
            radius: NativeDynamicCollision.otherRaiderRadius)
        precondition(occupied.advance(forward: 1, turn: 0, elapsed: 0.1,
                                      obstacles: [movedAway]))
        precondition(abs(occupied.position.y - 0.75) < 0.00001)
        print("PASS: first-person steering, swept wall and live Raider clearance, reverse, turn and pause bounds")

        // Native mining orders must reach a real cardinally adjacent cavern
        // before a mineable wall becomes floor. WAD and MAP bytes stay intact.
        do {
        // Original Level_Block_Damage persists partial wall work when a
        // Raider cancels or retargets. Invalid, remote and paused-time
        // updates cannot charge progress. Only enough real drill time breaks
        // the wall, creates rubble and opens new script-visible floor.
        let incremental = NativeExcavationState(world: corridorWorld)
        let testWall = NativeLevelNavigation.Position(x: 1, y: 1)
        let testOrder = incremental.plan(from: origin, wall: testWall)!
        precondition(!incremental.applyDrill(testOrder, raiderAt: origin,
                                              elapsedSeconds: 1, requiredSeconds: 4))
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: 0, requiredSeconds: 4))
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: .nan, requiredSeconds: 4))
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: 1, requiredSeconds: 0))
        precondition(incremental.drillDamage.isEmpty)
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: 1, requiredSeconds: 4))
        precondition(abs((incremental.drillDamage[testWall] ?? 0) - 0.25) < 0.00001)
        // No per-action reset: the first 25% remains after a cancelled order.
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: 1.5, requiredSeconds: 4))
        precondition(abs((incremental.drillDamage[testWall] ?? 0) - 0.625) < 0.00001)
        precondition(!incremental.canDrill(.init(x: -1, y: 1)))
        precondition(incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                             elapsedSeconds: 1.5, requiredSeconds: 4))
        precondition(incremental.drillDamage[testWall] == nil)
        precondition(incremental.excavated.contains(testWall))
        precondition(incremental.rubble.contains(testWall))
        precondition(incremental.rubbleLayers[testWall] == 4)
        let clear = incremental.planClear(from: origin, tile: testWall)!
        precondition(clear.route.first == origin && clear.route.last == testWall)
        precondition(!incremental.validClear(clear, raiderAt: origin))
        precondition(!incremental.applyClear(clear, raiderAt: origin,
                                              elapsedSeconds: 2, secondsPerLayer: 2))
        precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                              elapsedSeconds: .nan, secondsPerLayer: 2))
        precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                              elapsedSeconds: 2, secondsPerLayer: 0))
        precondition(incremental.rubbleLayers[testWall] == 4)
        precondition(incremental.clearWork.isEmpty)
        precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                              elapsedSeconds: 0.5, secondsPerLayer: 2))
        precondition(abs((incremental.clearWork[testWall] ?? 0) - 0.25) < 0.00001)
        // A new frame/order continues the same layer, not a reset.
        precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                              elapsedSeconds: 1.5, secondsPerLayer: 2))
        precondition(incremental.rubbleLayers[testWall] == 3)
        precondition(incremental.clearWork[testWall] == nil)
        for expected in [2, 1] {
            precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                                  elapsedSeconds: 2, secondsPerLayer: 2))
            precondition(incremental.rubbleLayers[testWall] == expected)
        }
        precondition(incremental.applyClear(clear, raiderAt: testWall,
                                             elapsedSeconds: 2, secondsPerLayer: 2))
        precondition(incremental.rubbleLayers[testWall] == nil)
        precondition(!incremental.rubble.contains(testWall))
        precondition(incremental.planClear(from: origin, tile: testWall) == nil)
        precondition(!incremental.applyClear(clear, raiderAt: testWall,
                                              elapsedSeconds: 2, secondsPerLayer: 2))
        precondition(incremental.tile(x: testWall.x, y: testWall.y)?.terrain == .tunnel)
        precondition(incremental.tutorialGroundValue(1) == 16)
        // Each stage must choose an original Rock atlas ID, not a generated
        // colour or permanent full-rubble texture after clearing a layer.
        for (layers, material) in [(4, NativeTerrainMesh.Material.rubble),
                                   (3, .rubbleHigh), (2, .rubbleMedium), (1, .rubbleLow)] {
            let stage = try NativeTerrainMesh(world: corridorWorld, excavatedTiles: [testWall],
                rubbleTiles: [testWall], rubbleLayers: [testWall: layers])
            precondition(stage.surfaces.contains { $0.material == material })
        }
        let clearMesh = try NativeTerrainMesh(world: corridorWorld,
            excavatedTiles: incremental.excavated, rubbleTiles: incremental.rubble,
            rubbleLayers: incremental.rubbleLayers)
        precondition(!clearMesh.surfaces.contains { $0.material == .rubble })
        precondition(!clearMesh.surfaces.contains { $0.material == .rubbleLow })
        precondition(!incremental.applyDrill(testOrder, raiderAt: testOrder.approach,
                                              elapsedSeconds: 1, requiredSeconds: 4))
        precondition(corridorWorld.tile(x: testWall.x, y: testWall.y)?.excavation == .wall)
        // Already-authored exposed rubble must be loaded as four layers and
        // clear back to floor without changing its original retail MAP byte.
        var originalRubbleSurf = surfaces
        originalRubbleSurf[7] = 12 // original LevelWorld.Terrain.rubble at (2,1)
        let originalRubbleWad = syntheticWad([
            ("Tuto.map", syntheticMap(pointerCells, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Surf.map", syntheticMap(originalRubbleSurf, width: 5, height: 5)),
            ("Levels/GameLevels/Level01/Dugg.map", predugData),
            ("Levels/GameLevels/Level01/High.map", highData)
        ])
        let originalRubbleWorld = try LevelWorld(manifest: pointerManifest,
            resources: GameResources(archives: [(0, originalRubbleWad)]))
        let originalRubbleState = NativeExcavationState(world: originalRubbleWorld)
        let originalPile = NativeLevelNavigation.Position(x: 2, y: 1)
        precondition(originalRubbleState.rubbleLayers[originalPile] == 4)
        // Idle AI must assign an authentic reachable rubble pile only to a
        // free Raider, never a manually held worker, a carrying worker, or a
        // second worker already targeting this pile. Planning cannot alter
        // MAP bytes, rubble layers or the original NERPs inventory.
        let idleClearWorkers = [
            NativeExcavationState.IdleRaider(identifier: "RaiderB", tile: origin),
            NativeExcavationState.IdleRaider(identifier: "RaiderA", tile: origin)
        ]
        let idleClear = originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: [])!
        precondition(idleClear.raiderID == "RaiderA" &&
                     idleClear.order.tile == originalPile,
                     "Nearest accessible rubble must be reserved by one stable idle Raider")
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers,
            busyRaiderIDs: NativeAutonomousWorkPolicy.busyRaiderIDs(
                manuallyHeld: [], firstPersonRaider: "RaiderA"))?.raiderID == "RaiderB",
            "Other Raiders must still clear rubble while Pilot A is in first person")
        precondition(originalRubbleState.rubbleLayers[originalPile] == 4)
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: ["RaiderA"])?.raiderID == "RaiderB")
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: ["RaiderA", "RaiderB"]) == nil)
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: [],
            excludedTargets: [originalPile]) == nil,
            "One pending Clear destination cannot be assigned twice")
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: [],
            blockedBuildings: [originalPile]) == nil,
            "An original building footprint blocks rubble clearing route")
        precondition(originalRubbleState.pickedUpCount(.crystal) == 0 &&
                     originalRubbleState.storedCount(.crystal) == 0)
        let originalClear = originalRubbleState.planClear(from: origin, tile: originalPile)!
        // A clear frame crossing a layer boundary must apply its extra work
        // to the next layer. Previously each such remainder was discarded,
        // making total clear time depend on frame alignment.
        let carriedState = NativeExcavationState(world: originalRubbleWorld)
        let carriedOrder = carriedState.planClear(from: origin, tile: originalPile)!
        precondition(!carriedState.applyClear(carriedOrder, raiderAt: originalPile,
                                              elapsedSeconds: 0.75, secondsPerLayer: 1))
        precondition(!carriedState.applyClear(carriedOrder, raiderAt: originalPile,
                                              elapsedSeconds: 0.75, secondsPerLayer: 1))
        precondition(carriedState.rubbleLayers[originalPile] == 3)
        precondition(abs((carriedState.clearWork[originalPile] ?? 0) - 0.5) < 0.00001)
        precondition(!carriedState.applyClear(carriedOrder, raiderAt: originalPile,
                                              elapsedSeconds: 0.5, secondsPerLayer: 1))
        precondition(carriedState.rubbleLayers[originalPile] == 2)
        precondition(carriedState.clearWork[originalPile] == nil)
        for index in 1...4 {
            let complete = originalRubbleState.applyClear(originalClear, raiderAt: originalPile,
                elapsedSeconds: 1, secondsPerLayer: 1)
            precondition(complete == (index == 4))
        }
        precondition(originalRubbleState.tile(x: 2, y: 1)?.terrain == .tunnel)
        precondition(originalRubbleState.planIdleClear(
            raiders: idleClearWorkers, busyRaiderIDs: []) == nil,
            "Completed rubble cannot be re-issued as an automatic task")
        precondition(originalRubbleWorld.tile(x: 2, y: 1)?.terrain == .rubble)
        print("PASS: original and newly drilled four-layer Spade clearance, atlas stages, remote/invalid frames and MAP safety")

        let mining = NativeExcavationState(world: corridorWorld)
        precondition(mining.tutorialGroundValue(1) == 8)
        precondition(mining.tutorialGroundValue(2) == 0)
        let wall = NativeLevelNavigation.Position(x: 1, y: 1)
        precondition(mining.canDrill(wall))
        precondition(!mining.canDrill(origin)) // exposed cavern is not a wall
        precondition(!mining.canDrill(.init(x: -1, y: 1)))
        guard let order = mining.plan(from: origin, wall: wall) else {
            preconditionFailure("Expected accessible drilling face")
        }
        precondition(order.approach == .init(x: 2, y: 1))
        precondition(order.route == [origin, order.approach])
        precondition(!mining.finish(order, raiderAt: origin))
        precondition(mining.excavated.isEmpty)
        precondition(mining.finish(order, raiderAt: order.approach))
        precondition(mining.tutorialGroundValue(1) == 16)
        precondition(mining.rubble.contains(order.wall))
        precondition(!mining.finish(order, raiderAt: order.approach))
        precondition(!mining.canDrill(wall))
        precondition(mining.tile(x: 1, y: 1)?.terrain == .tunnel)
        precondition(mining.tile(x: 1, y: 1)?.excavation == .exposed)
        precondition(corridorWorld.tile(x: 1, y: 1)?.excavation == .wall)
        precondition(NativeLevelNavigation(world: corridorWorld,
                     excavated: mining.excavated).canWalk(wall))
        precondition(NativeLevelNavigation(world: corridorWorld).route(
                     from: order.approach, to: wall) == nil)
        precondition(NativeLevelNavigation(world: corridorWorld,
                     excavated: mining.excavated).route(
                     from: order.approach, to: wall) == [order.approach, wall])
        let dugMesh = try NativeTerrainMesh(world: corridorWorld,
                                            excavatedTiles: mining.excavated)
        precondition(dugMesh.triangleCount > 0)
        precondition(dugMesh.surfaces.contains { $0.material == .cavernFloor })
        precondition(mining.plan(from: origin, wall: wall) == nil)
        let openedNavigation = NativeLevelNavigation(world: corridorWorld, excavated: mining.excavated)
        let beforeMining = NativeLevelNavigation.Point(x: 2.5, y: 1.5)
        let openedFloor = NativeLevelNavigation.Point(x: 1.5, y: 1.5)
        precondition(!routing.segmentIsClear(from: beforeMining, to: openedFloor))
        precondition(openedNavigation.segmentIsClear(from: beforeMining, to: openedFloor))
        var minerFP = NativeFirstPersonController(navigation: routing, position: beforeMining, heading: -.pi / 2)!
        minerFP.navigation = openedNavigation
        for _ in 0..<4 { _ = minerFP.advance(forward: 1, turn: 0, elapsed: 0.1) }
        precondition(abs(minerFP.position.x - openedFloor.x) < 0.0001)
        let illegalOverlay = NativeLevelNavigation(world: corridorWorld, excavated: [.init(x: 1, y: 0)])
        precondition(!illegalOverlay.canWalk(.init(x: 1, y: 0)), "Excavation cannot turn lava into floor")
        }

        // Source-grounded original BMP world atlas paths. A synthetic WAD
        // tests lookup without redistributing a copyrighted actual image.
        let textureWad = syntheticWad([
            ("World\\WorldTextures\\RockSplit\\Rock00.BMP", [66,77,1,1]),
            ("World\\WorldTextures\\RockSplit\\Rock02.BMP", [66,77,2,2]),
            ("World\\WorldTextures\\RockSplit\\Rock40.BMP", [66,77,3,3]),
            ("World\\WorldTextures\\IceSplit\\ICE00.BMP", [66,77,4,4])
        ])
        let textureResources = try GameResources(archives: [(0,textureWad)])
        guard let rockTextures = OriginalTerrainTextureCatalog(
            textureSetSetting: "Rock", resources: textureResources) else {
            preconditionFailure("Original Rock atlas was not discovered")
        }
        precondition(rockTextures.family == .rock)
        precondition(rockTextures.path(for: 0, resources: textureResources)?
            .lowercased().hasSuffix("rock00.bmp") == true)
        precondition(rockTextures.bytes(for: 0x40, resources: textureResources) ==
                     Data([66,77,3,3]))
        precondition(rockTextures.path(for: 0x45, resources: textureResources) == nil)
        precondition(OriginalTerrainTextureCatalog(
            textureSetSetting: "Ice", resources: textureResources)?.family == .ice)
        precondition(OriginalTerrainTextureCatalog(
            textureSetSetting: "Lava", resources: textureResources) == nil)
        precondition(OriginalTerrainTextureCatalog.representativeID(
            for: .crystalSeam) == 0x20)

        let wrongHeight = syntheticMap([1, 2, 3, 4], width: 2, height: 2)
        let inconsistentWad = syntheticWad([
            ("Levels\\GameLevels\\Level01\\Surf.map", nativeTerrain),
            ("Levels\\GameLevels\\Level01\\Dugg.map", nativePredug),
            ("Levels\\GameLevels\\Level01\\High.map", wrongHeight)
        ])
        do {
            _ = try LevelWorld(manifest: manifest,
                               resources: GameResources(archives: [(0, inconsistentWad)]))
            preconditionFailure("Mismatched map dimensions were accepted")
        } catch is LevelWorld.WorldError {}

        do {
            _ = try LevelRuntimeResources(config: cfg, identifier: "Main::Other")
            preconditionFailure("non-level identifier was accepted")
        } catch is LevelRuntimeResources.RuntimeError {}
        let unsafe = try LegoConfig(text: """
        Lego* {
          Levels {
            Level01 {
              TerrainMap ..\\secret.map
            }
          }
        }
        """)
        do {
            _ = try LevelRuntimeResources(config: unsafe, identifier: "Levels::Level01")
            preconditionFailure("unsafe original level resource path was accepted")
        } catch is LevelRuntimeResources.RuntimeError {}

        print("PASS: authentic level map paths, native 16-bit decoding, and unsafe path rejection")
    }
}
