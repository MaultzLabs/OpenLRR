#if os(macOS)
import AppKit
import ImageIO
import SceneKit

/// Native Apple Silicon 3D inspection of real retail MAP terrain.
/// SceneKit is the first rendering bridge while the original renderer,
/// textures, objects and gameplay logic are being ported. The meshes are
/// derived exclusively from the user's original files.
final class NativeLevel3DView: SCNView {
    let world: LevelWorld
    private(set) var terrainMesh: NativeTerrainMesh
    let originalObjects: OriginalObjectList?
    let textureSummary: String
    var onExit: (() -> Void)?
    private let excavation: NativeExcavationState
    var excavationState: NativeExcavationState { excavation }
    private var blockedBuildingTiles = Set<NativeLevelNavigation.Position>()
    private var navigation: NativeLevelNavigation {
        NativeLevelNavigation(world: world, excavated: excavation.excavated,
                              revealed: excavation.revealed, blockedBuildingTiles: blockedBuildingTiles)
    }
    private var terrainNodes: [SCNNode] = []
    private var terrainMaterials: [NativeTerrainMesh.Material: SCNMaterial] = [:]
    var onTerrainChanged: (() -> Void)?
    private var selectedWall: NativeLevelNavigation.Position?
    private var selectedRubble: NativeLevelNavigation.Position?
    var hasSelectedWall: Bool { selectedWall != nil }
    var hasSelectedRubble: Bool { selectedRubble != nil }
    var hasSelectedRaider: Bool { selectedRaider != nil }
    var isInFirstPerson: Bool { firstPersonRaider != nil }
    var onSelectionChanged: (() -> Void)?

    func clearSelection() {
        leaveFirstPerson()
        selectedWall = nil
        selectedRubble = nil
        selectedRaider = nil
        selectedRaiders.removeAll()
        for marker in raiderMarkers.values {
            marker.geometry?.firstMaterial?.emission.contents = NSColor.black
            marker.enumerateChildNodes { node, _ in
                node.geometry?.materials.forEach { $0.emission.contents = NSColor.black }
            }
        }
        onSelectionChanged?()
    }

    func cancelSelectedOrder() {
        for id in selectedRaiders {
            guard let marker = raiderMarkers[id] else { continue }
            let position = marker.presentation.position
            motionGenerations[id] = UUID()
            manuallyHeldRaiders.insert(id)
            marker.removeAllActions()
            stopDrilling(id: id)
            stopClearing(id: id)
            stopResourceActivity(id: id)
            excavation.releaseCollectReservation(raiderID: id)
            marker.position = position
            raiderModels[id]?.setMoving(false)
        }
        onInteractionMessage?("Selected Rock Raider orders cancelled.")
    }

    var showObjectMarkers = false {
        didSet {
            for placement in originalObjects?.placements ?? [] where !placement.isRockRaider {
                updatePlacementVisibility(placement)
            }
        }
    }
    private var placementNodes: [String: SCNNode] = [:]
    private var raiderMarkers: [String: SCNNode] = [:]
    private var selectedRaider: String?
    private var selectedRaiders = Set<String>()
    private var drillingRaiders = Set<String>()
    private struct ActiveDrill {
        let order: NativeExcavationState.DrillOrder
        let duration: Double
        let generation: UUID
    }
    private var activeDrills: [String: ActiveDrill] = [:]
    private struct ActiveClear {
        let order: NativeExcavationState.ClearOrder
        let secondsPerLayer: Double
        let generation: UUID
    }
    private var activeClears: [String: ActiveClear] = [:]
    private var clearingRaiders = Set<String>()
    // Reserve the destination from route launch through four Clear stages.
    // Without this, another idle Raider can be sent to the same rubble
    // while the first is still walking and before activeClears is populated.
    private var pendingClearTargets: [String: NativeLevelNavigation.Position] = [:]
    // Original Object.cpp waits for Activity_Collect / Activity_Deposit.
    // No pickup or storage mutation until the authored animation has finished
    // and the exact order is revalidated against the live mission state.
    private enum ResourceStage {
        case collect(NativeExcavationState.CollectOrder)
        case deposit(NativeExcavationState.DepositOrder)
    }
    private struct ActiveResourceActivity {
        let stage: ResourceStage
        var clock: NativeResourceAnimationClock
        let generation: UUID
    }
    private var activeResourceActivities: [String: ActiveResourceActivity] = [:]
    // Dispatch idle original Raiders to separate exposed resource tiles.
    // Per-item reservations and live movement/activity state, rather than a
    // single global worker token, protect concurrent Collect/Deposit jobs.
    private var idleResourceDispatchSeconds = 0.0
    // An explicit manual move/cancel/F-mode takes precedence over idle AI
    // until a new player Collect/Drill/Clear order re-enables that Raider.
    private var manuallyHeldRaiders = Set<String>()
    private var drillAudio: OriginalDrillAudio?
    var selectionCount: Int32 { Int32(selectedRaiders.count) }
    private var raiderModels: [String: OriginalRaiderModel] = [:]
    private var objectModels: [String: OriginalMissionObjectModel] = [:]
    // No diagnostic/procedural resource stand-ins: spawned CryOreMap drops
    // use the owner's original MiscObjects LWOB meshes or remain invisible.
    private var cryOreAssets: [LevelWorld.CryOreDeposit.Kind: OriginalMissionObjectAsset] = [:]
    private var resourceDropNodes: [NativeLevelNavigation.Position: [SCNNode]] = [:]
    private struct ActiveRockFall {
        let asset: OriginalRockFallAsset
        let type: Int
        let clip: OriginalLightWaveRenderer.Clip
        let anchor: SCNNode
        var seconds = 0.0
    }
    private var rockFallAssets: [Int: OriginalRockFallAsset] = [:]
    private var activeRockFalls: [NativeLevelNavigation.Position: ActiveRockFall] = [:]
    private let originalResources: GameResources
    private let originalSharedTextures: String?
    private(set) var modelDiagnostics: [String] = []
    private var modelTimer: Timer?
    private let overheadCamera = SCNNode()
    private let fog: NativeFirstPersonFog?
    private var fogSeconds: Double = 0
    private let overheadMotion: NativeOverheadCamera
    private let nativeBlockSize: Double
    private let raiderClearance: Double
    private let drillStats: OriginalDrillStats?
    private let firstPersonCamera = SCNNode()
    private let firstPersonLight = SCNNode()
    private var firstPersonRaider: String?
    private var firstPersonController: NativeFirstPersonController?
    private var firstPersonCameraNeedsSnap = true
    private var heldKeys = Set<UInt16>()
    private var frameClock = OriginalMissionClock()
    private var pausedAt: TimeInterval?
    var missionTimePaused = false {
        didSet {
            guard missionTimePaused != oldValue else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if missionTimePaused { pausedAt = now; heldKeys.removeAll(); drillAudio?.pause() }
            else if let start = pausedAt {
                let duration = max(0, now - start)
                for model in raiderModels.values { model.rebaseTime(afterPausedFor: duration) }
                for model in objectModels.values { model.rebaseTime(afterPausedFor: duration) }
                pausedAt = nil
                drillAudio?.resume()
            }
            frameClock.reset()
            scene?.isPaused = missionTimePaused
            allowsCameraControl = !missionTimePaused && firstPersonRaider == nil && tutorialInputPolicy.canMoveCamera
        }
    }
    private(set) var modelSummary = "Original Raider models unavailable; diagnostic proxies"
    deinit { modelTimer?.invalidate(); drillAudio?.stopAll() }
    var tutorialInputPolicy = NativeTutorialInputPolicy.unrestricted {
        didSet {
            if !tutorialInputPolicy.canMoveCamera { leaveFirstPerson() }
            allowsCameraControl = !missionTimePaused && firstPersonRaider == nil && tutorialInputPolicy.canMoveCamera
        }
    }
    var onTileSelected: ((LevelWorld.Tile) -> Void)?
    var originalCursor: NSCursor? {
        didSet { if let window { window.invalidateCursorRects(for: self) } }
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: originalCursor ?? .arrow)
    }
    var onInteractionMessage: ((String) -> Void)?
    var onRockRaiderSelected: ((String) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    init(frame: NSRect, world: LevelWorld, objects: OriginalObjectList?,
         resources: GameResources, textureSet: String?, config: LegoConfig? = nil, blockSize: Double = 40,
         wadURL: URL? = nil, extraAudioRoot: URL? = nil) throws {
        self.fog = NativeFirstPersonFog(config: config, level: world.identifier)
        self.overheadMotion = NativeOverheadCamera(config: config, blockSize: blockSize)
        self.nativeBlockSize = blockSize
        self.raiderClearance = OriginalRaiderCollision.tileRadius(config: config, blockSize: blockSize)
        self.drillStats = config.map { OriginalDrillStats(config: $0) }
        self.originalResources = resources
        self.originalSharedTextures = config?.valueUnderGame(["Main", "SharedTextures"])
        self.world = world
        // Only pre-existing original OL Toolstations can accept a delivery.
        // No virtual store is created when an original mission has none.
        let toolStores = Set((objects?.placements ?? []).filter {
            $0.type.caseInsensitiveCompare("Toolstation") == .orderedSame
        }.map { NativeLevelNavigation.Position(x: Int(floor($0.x)), y: Int(floor($0.y))) })
        let excavationState = NativeExcavationState(world: world, originalToolStores: toolStores,
            originalResourcePlacements: objects?.placements ?? [])
        self.terrainMesh = try NativeTerrainMesh(world: world,
            rubbleTiles: excavationState.rubble, rubbleLayers: excavationState.rubbleLayers)
        self.originalObjects = objects
        self.excavation = excavationState

        let textureCatalog = OriginalTerrainTextureCatalog(
            textureSetSetting: textureSet, resources: resources)
        var imageCache: [UInt8: NSImage] = [:]
        func originalBitmap(_ id: UInt8) -> NSImage? {
            if let cached = imageCache[id] { return cached }
            guard let bytes = textureCatalog?.bytes(for: id, resources: resources),
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let bitmap = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  bitmap.width > 0, bitmap.height > 0 else { return nil }
            let result = NSImage(cgImage: bitmap,
                                 size: CGSize(width: bitmap.width, height: bitmap.height))
            imageCache[id] = result
            return result
        }
        // Validate a genuine ground texture before declaring the world textured.
        let groundTexture = originalBitmap(0)
        self.textureSummary = groundTexture == nil ?
            "Original terrain texture not found; showing diagnostic materials" :
            "Original \(textureCatalog?.family.rawValue ?? "world") BMP terrain textures"

        super.init(frame: frame, options: nil)
        if let config {
            for (kind, type) in [(LevelWorld.CryOreDeposit.Kind.crystal, "PowerCrystal"),
                                 (.ore, "Ore")] {
                do {
                    cryOreAssets[kind] = try OriginalMissionObjectAsset.load(
                        type: type, config: config, resources: resources)
                } catch {
                    modelDiagnostics.append("CryOreMap \(type) original mesh unavailable: \(error)")
                }
            }
        }
        if let config {
            for type in [0, 1] {
                do {
                    rockFallAssets[type] = try OriginalRockFallAsset.load(
                        config: config, level: world.identifier, typeIndex: type, resources: resources)
                } catch {
                    modelDiagnostics.append("Original rockfall type \(type) unavailable: \(error)")
                }
            }
            drillAudio = OriginalDrillAudio(config: config, resources: resources,
                                            wadURL: wadURL, extraRoot: extraAudioRoot)
        }
        // The retail Building_Load shape is stored in each building's AE,
        // not the OL. Apply original solid cells to both clicked paths and
        // first-person sweeps; paired Shape points remain open entrances.
        if let config, let objects {
            for placement in objects.placements where !placement.isCamera && !placement.isRockRaider {
                guard let configured = config.valueUnderGame(["BuildingTypes", placement.type]),
                      placement.x >= 0, placement.y >= 0,
                      placement.x < Double(world.width), placement.y < Double(world.height) else { continue }
                var directory = configured.replacingOccurrences(of: "\\", with: "/")
                while directory.hasSuffix("/") { directory.removeLast() }
                let origin = NativeBuildingFootprints.Tile(x: Int(floor(placement.x)),
                                                            y: Int(floor(placement.y)))
                var shape: String?
                if OriginalModelActivities.safe(directory),
                   let basename = directory.split(separator: "/").last {
                    let aePath = "\(directory)/\(basename).ae"
                    do {
                        let bytes = try resources.data(at: aePath, maximumBytes: 1_000_000)
                        shape = try LegoConfig(data: bytes).valueUnderGame(["Shape"])
                    } catch {
                        modelDiagnostics.append("\(placement.identifier): missing building Shape; using origin-only clearance (\(error))")
                    }
                } else {
                    modelDiagnostics.append("\(placement.identifier): unsafe building AE path; using origin-only clearance")
                }
                do {
                    let tiles = try NativeBuildingFootprints.occupiedTiles(
                        shape: shape, origin: origin, headingDegrees: placement.headingDegrees)
                    for tile in tiles where tile.x >= 0 && tile.y >= 0 &&
                        tile.x < world.width && tile.y < world.height {
                        blockedBuildingTiles.insert(.init(x: tile.x, y: tile.y))
                    }
                } catch {
                    // Malformed AE shape must not silently make the building
                    // origin traversable. Do not invent missing footprint cells.
                    blockedBuildingTiles.insert(.init(x: origin.x, y: origin.y))
                    modelDiagnostics.append("\(placement.identifier): invalid building Shape; blocked origin only")
                }
            }
        }
        backgroundColor = NSColor(calibratedRed: 0.06, green: 0.075, blue: 0.09, alpha: 1)
        autoenablesDefaultLighting = true
        allowsCameraControl = true
        preferredFramesPerSecond = 60
        rendersContinuously = false

        let scene = SCNScene()
        scene.background.contents = backgroundColor
        scene.fogColor = NSColor(calibratedRed: 0.06, green: 0.075, blue: 0.09, alpha: 1)
        scene.fogStartDistance = 18
        scene.fogEndDistance = 48

        // Cache every original material before excavation exposes new seams.
        for kind in NativeTerrainMesh.Material.allCases {
            let material = SCNMaterial()
            material.diffuse.contents = Self.color(kind)
            if textureCatalog != nil, let id = Self.textureID(for: kind),
               let image = originalBitmap(id) ?? groundTexture {
                material.diffuse.contents = image
                material.diffuse.wrapS = .repeat
                material.diffuse.wrapT = .repeat
                material.diffuse.magnificationFilter = .linear
                material.diffuse.minificationFilter = .linear
            }
            material.lightingModel = .blinn
            material.isDoubleSided = true
            material.specular.contents = NSColor(calibratedWhite: 0.14, alpha: 1)
            terrainMaterials[kind] = material
        }
        for surface in terrainMesh.surfaces {
            guard let geometry = makeGeometry(surface),
                  let material = terrainMaterials[surface.material] else { continue }
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.name = "Retail MAP / \(surface.material.rawValue)"
            terrainNodes.append(node)
            scene.rootNode.addChildNode(node)
        }

        // The original TVCamera placement overrides the first exposed-cavern
        // fallback. Its heading will be used when original camera semantics
        // are fully reproduced; do not invent a matching retail viewing angle.
        let start = world.initialCameraTile
        let cameraX = objects?.initialCamera?.x ?? Double(start.x) + 0.5
        let cameraZ = objects?.initialCamera?.y ?? Double(start.y) + 0.5
        let centerX = Float(cameraX) - Float(world.width) / 2
        let centerZ = Float(cameraZ) - Float(world.height) / 2
        let centerY = (world.elevation(atX: cameraX, y: cameraZ) ?? 0)
                      * NativeTerrainMesh.previewHeightScale
        let camera = overheadCamera
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = max(400, Double(max(world.width, world.height) * 3))
        camera.camera?.fieldOfView = 60
        camera.position = SCNVector3(centerX,
                                     centerY + 10,
                                     centerZ + 12)
        camera.look(at: SCNVector3(centerX, centerY, centerZ))
        scene.rootNode.addChildNode(camera)
        firstPersonCamera.camera = SCNCamera()
        firstPersonCamera.camera?.zNear = 0.03
        firstPersonCamera.camera?.zFar = fog?.distance ?? camera.camera?.zFar ?? 400
        scene.rootNode.addChildNode(firstPersonCamera)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        func lightColor(_ name: String) -> NSColor? {
            guard let raw = config?.valueUnderGame(["Main", name]) else { return nil }
            let rgb = raw.split(separator: ":").compactMap { Double($0) }
            guard rgb.count == 3, rgb.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 255 }) else { return nil }
            return NSColor(calibratedRed: rgb[0] / 255, green: rgb[1] / 255, blue: rgb[2] / 255, alpha: 1)
        }
        ambient.light?.color = lightColor("AmbientRGB") ?? NSColor(calibratedWhite: 0.40, alpha: 1)
        if let color = lightColor("FPLightRGB") {
            firstPersonLight.light = SCNLight()
            firstPersonLight.light?.type = .omni
            firstPersonLight.light?.color = color
            firstPersonLight.isHidden = true
            firstPersonCamera.addChildNode(firstPersonLight)
        }
        scene.rootNode.addChildNode(ambient)

        let sharedTextures = config?.valueUnderGame(["Main", "SharedTextures"])
        let activities: Result<OriginalRaiderActivities, Error> = Result {
            guard let config else { throw OriginalModelActivities.AssetError.invalid("missing Lego.cfg") }
            return try OriginalRaiderActivities.load(config: config, resources: resources)
        }
        var objectAssets: [String: Result<OriginalMissionObjectAsset, Error>] = [:]
        // Every anchor is an existing OL identifier at its original coordinates.
        // Successful original geometry is visible in normal play; only missing
        // or unsupported models use the opt-in diagnostic proxy path.
        if let objects {
            for placement in objects.placements where !placement.isCamera {
                guard placement.x >= 0, placement.y >= 0,
                      placement.x < Double(world.width),
                      placement.y < Double(world.height) else { continue }
                let marker = SCNNode()
                marker.name = "Original OL: \(placement.identifier) / \(placement.type)"
                marker.position = worldPosition(x: placement.x, z: placement.y)
                marker.eulerAngles = SCNVector3(0, Float(placement.headingDegrees * .pi / 180), 0)
                scene.rootNode.addChildNode(marker)
                placementNodes[placement.identifier] = marker
                do {
                    if placement.isRockRaider {
                        let model = try OriginalRaiderModel(activities: activities.get(), resources: resources,
                                                           blockSize: blockSize, sharedTextures: sharedTextures)
                        marker.addChildNode(model.root)
                        raiderModels[placement.identifier] = model
                        if let diagnostic = model.firstPersonMeshDiagnostic {
                            modelDiagnostics.append("\(placement.identifier) FPPoly: \(diagnostic)")
                        }
                    } else {
                        let key = placement.type.lowercased()
                        if objectAssets[key] == nil {
                            objectAssets[key] = Result {
                                guard let config else { throw OriginalModelActivities.AssetError.invalid("missing Lego.cfg") }
                                return try OriginalMissionObjectAsset.load(type: placement.type,
                                                                           config: config, resources: resources)
                            }
                        }
                        let model = try OriginalMissionObjectModel(asset: objectAssets[key]!.get(), resources: resources,
                                                                   blockSize: blockSize, sharedTextures: sharedTextures)
                        marker.addChildNode(model.root)
                        objectModels[placement.identifier] = model
                    }
                } catch {
                    modelDiagnostics.append("\(placement.identifier) / \(placement.type): \(error)")
                    let geometry: SCNGeometry = placement.isRockRaider ?
                        SCNCapsule(capRadius: 0.22, height: 0.80) : SCNSphere(radius: 0.24)
                    let material = SCNMaterial()
                    material.diffuse.contents = placement.isRockRaider ? NSColor.systemYellow : NSColor.systemTeal
                    material.lightingModel = .blinn
                    geometry.materials = [material]
                    let proxy = SCNNode(geometry: geometry)
                    proxy.name = "Diagnostic proxy only"
                    proxy.position.y = OriginalObjectPresentation.diagnosticCenterHeight
                    marker.addChildNode(proxy)
                }
                updatePlacementVisibility(placement)
            }
        }
        modelSummary = "\(raiderModels.count) original Raider models • \(objectModels.count) original building/resource models"
        if !modelDiagnostics.isEmpty { modelSummary += " • \(modelDiagnostics.count) missing/unsupported (details in diagnostic tooltip)" }
        self.scene = scene
        self.pointOfView = camera
        defaultCameraController.target = SCNVector3(centerX, centerY, centerZ)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        modelTimer?.invalidate()
        modelTimer = nil
        frameClock.reset()
        heldKeys.removeAll()
        guard window != nil else { return }
        modelTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.advanceFrame()
        }
    }

    func endSession() {
        missionTimePaused = true
        modelTimer?.invalidate()
        modelTimer = nil
        // Invalidate already-dispatched SceneKit completions as well as the
        // running actions; neither may mutate the departed mission later.
        for (id, marker) in raiderMarkers {
            motionGenerations[id] = UUID()
            marker.removeAllActions()
        }
        for id in Array(drillingRaiders) { stopDrilling(id: id, fade: false) }
        for id in Array(clearingRaiders) { stopClearing(id: id) }
        for id in Array(activeResourceActivities.keys) { stopResourceActivity(id: id) }
        drillAudio?.stopAll()
    }

    private func makeGeometry(_ surface: NativeTerrainMesh.Surface) -> SCNGeometry? {
            // A few material-grouped triangle meshes replace thousands of
            // SCNNode cubes, allowing normal level sizes to stay responsive.
            let vertices: [SCNVector3] = surface.vertices.map {
                SCNVector3($0.x, $0.y, $0.z)
            }
            let normals: [SCNVector3] = surface.normals.map {
                SCNVector3($0.x, $0.y, $0.z)
            }
            guard vertices.count <= Int(UInt32.max) else { return nil }
            let indices = (0..<vertices.count).map { UInt32($0) }
            // UVs repeat original wall/ground bitmaps once per tile. For
            // vertical walls use their horizontal axis and height rather
            // than projecting the same flat color over the entire level.
            let uv: [CGPoint] = zip(surface.vertices, surface.normals).map { pair in
                let p = pair.0
                let n = pair.1
                if abs(n.y) >= 0.5 {
                    return CGPoint(x: CGFloat(p.x) + CGFloat(world.width) / 2, y: CGFloat(p.z) + CGFloat(world.height) / 2)
                }
                let horizontal = abs(n.x) > abs(n.z) ? p.z : p.x
                return CGPoint(x: CGFloat(horizontal),
                               y: CGFloat(p.y) / CGFloat(NativeTerrainMesh.previewWallHeight))
            }
            let geometry = SCNGeometry(
                sources: [SCNGeometrySource(vertices: vertices),
                          SCNGeometrySource(normals: normals),
                          SCNGeometrySource(textureCoordinates: uv)],
                elements: [SCNGeometryElement(indices: indices,
                                              primitiveType: .triangles)])
        return geometry
    }

    private func updatePlacementVisibility(_ placement: OriginalObjectList.Placement) {
        guard let node = placementNodes[placement.identifier] else { return }
        let discovered = excavation.tile(x: Int(placement.x), y: Int(placement.y))?.excavation.isDiscoveredCavern == true
        node.isHidden = OriginalObjectVisibility.isHidden(discovered: discovered,
            isRockRaider: placement.isRockRaider,
            hasOriginalModel: raiderModels[placement.identifier] != nil || objectModels[placement.identifier] != nil,
            showObjectMarkers: showObjectMarkers, isFirstPersonBody: placement.identifier == firstPersonRaider &&
                !(raiderModels[placement.identifier]?.showingFirstPersonMeshes ?? false))
        if discovered && placement.isRockRaider { raiderMarkers[placement.identifier] = node }
    }

    private func refreshExcavatedTerrain() {
        guard let scene else { return }
        do {
            let updated = try NativeTerrainMesh(world: world, excavatedTiles: excavation.excavated,
                revealedTiles: excavation.revealed, rubbleTiles: excavation.rubble,
                rubbleLayers: excavation.rubbleLayers)
            let replacements = updated.surfaces.compactMap { surface -> SCNNode? in
                guard let geometry = makeGeometry(surface) else { return nil }
                // The opened floor reuses the existing original floor bitmap.
                if let material = terrainMaterials[surface.material] { geometry.materials = [material] }
                let node = SCNNode(geometry: geometry)
                node.name = "Retail MAP / \(surface.material.rawValue)"
                return node
            }
            terrainNodes.forEach { $0.removeFromParentNode() }
            replacements.forEach { scene.rootNode.addChildNode($0) }
            terrainNodes = replacements
            terrainMesh = updated
            for placement in originalObjects?.placements ?? [] { updatePlacementVisibility(placement) }
            renderOriginalCryOreDrops(in: scene)
            firstPersonController?.navigation = navigation
            onTerrainChanged?()
        } catch { onInteractionMessage?("Cave rebuild failed: \(error)") }
    }

    /// Spawn one owner-owned original LWOB model for each newly exposed
    /// CryOreMap item. Drop positions are deliberately provisional until
    /// original PTL tumble/distribution events are ported; no substitute
    /// mesh, generated texture, or stored-resource credit is introduced.
    private func renderOriginalCryOreDrops(in scene: SCNScene) {
        for (tile, deposit) in excavation.resourceDrops
            where resourceDropNodes[tile] == nil && !excavation.hasPlacedResource(at: tile) {
            guard let asset = cryOreAssets[deposit.kind] else { continue }
            do {
                let model = try OriginalMissionObjectModel(
                    asset: asset, resources: originalResources, blockSize: nativeBlockSize,
                    sharedTextures: originalSharedTextures)
                var nodes: [SCNNode] = []
                for point in excavation.mapDropPositions(at: tile) {
                    let anchor = SCNNode()
                    anchor.name = "Original CryOreMap \(deposit.kind.rawValue) L\(deposit.level)"
                    anchor.position = worldPosition(x: point.x, z: point.y)
                    anchor.addChildNode(model.root.clone())
                    scene.rootNode.addChildNode(anchor)
                    nodes.append(anchor)
                }
                resourceDropNodes[tile] = nodes
            } catch {
                modelDiagnostics.append("CryOreMap drop at \(tile.x),\(tile.y): \(error)")
            }
        }
    }

    /// Original rockfall animation, from RockFallStyles and genuine LWS/LWOB
    /// assets. Direction uses the current native drill-face heading; retail
    /// PTL corner/vertex events remain separate work.
    private func startOriginalRockFall(_ order: NativeExcavationState.DrillOrder) {
        // The original PTL event plays RockBreak before Effect_Spawn_RockFall.
        // Missing effect geometry must not suppress the original sound.
        drillAudio?.playRockBreak()
        let tile = order.wall
        let nav = NativeLevelNavigation(world: world, excavated: excavation.excavated,
                                        revealed: excavation.revealed)
        let neighbours = [(0, -1), (1, 0), (0, 1), (-1, 0)]
        let floorCount = neighbours.filter {
            nav.canWalk(.init(x: tile.x + $0.0, y: tile.y + $0.1))
        }.count
        let type = OriginalRockFallAsset.typeIndex(adjacentFloors: floorCount)
        // Game.cpp posts RockFallComplete immediately if no original effect
        // can spawn. Leave the newly exposed drops/rubble eligible in that case.
        guard let scene, let asset = rockFallAssets[type],
              OriginalRockFallAsset.hasFreeSlot(activeTypes: activeRockFalls.values.map { $0.type }, for: type),
              excavation.beginRockFall(at: tile) else { return }
        let clip = OriginalLightWaveRenderer.Clip(asset: asset.clip, resources: originalResources,
                                                   sharedTextures: originalSharedTextures)
        let anchor = SCNNode()
        anchor.name = "Original RockFall LWS"
        anchor.position = worldPosition(x: Double(tile.x) + 0.5, z: Double(tile.y) + 0.5)
        anchor.eulerAngles.y = CGFloat(atan2(Double(tile.x - order.approach.x),
                                            Double(tile.y - order.approach.y)))
        let scale = Float(1 / nativeBlockSize)
        clip.root.scale = SCNVector3(scale, scale, scale)
        clip.root.eulerAngles.x = CGFloat(OriginalModelCoordinateBasis.sceneKitRootPitchRadians)
        anchor.addChildNode(clip.root)
        scene.rootNode.addChildNode(anchor)
        activeRockFalls[tile] = ActiveRockFall(asset: asset, type: type, clip: clip, anchor: anchor)
        // Apply frame zero immediately, rather than flashing a grid of items.
        advanceRockFall(at: tile, elapsed: 0)
    }

    private func advanceRockFall(at tile: NativeLevelNavigation.Position, elapsed: Double) {
        guard var effect = activeRockFalls[tile], let scene else { return }
        effect.seconds += min(max(elapsed, 0), 0.25)
        effect.clip.update(elapsed: effect.asset.rendererElapsed(worldSeconds: effect.seconds))
        let nodes = resourceDropNodes[tile] ?? []
        // Resource settlement is gameplay state, not a consequence of a
        // successfully loaded resource mesh. Missing LWOBs must not change
        // the physical pickup position or prevent the effect from completing.
        let count = excavation.mapDropPositions(at: tile).count
        var positions = [NativeLevelNavigation.Point?](repeating: nil, count: count)
        for (index, partIndex) in effect.asset.tumbleIndices.enumerated() where index < count {
            let part = effect.clip.parts[partIndex]
            let position = part.convertPosition(SCNVector3Zero, to: scene.rootNode)
            guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { continue }
            if nodes.indices.contains(index) { nodes[index].position = position }
            positions[index] = .init(x: Double(position.x) + Double(world.width) / 2,
                                     y: Double(position.z) + Double(world.height) / 2)
        }
        if effect.asset.isFinished(worldSeconds: effect.seconds) {
            let settled = excavation.finishRockFall(at: tile, points: positions,
                                                     blockedBuildings: blockedBuildingTiles)
            // Move the original anchors, not copies, into the same landing
            // stacks used by Collect. Each stack preserves the source order.
            resourceDropNodes.removeValue(forKey: tile)
            for (node, point) in zip(nodes, settled) {
                let destination = NativeLevelNavigation.Position(
                    x: Int(floor(point.x)), y: Int(floor(point.y)))
                node.position = worldPosition(x: point.x, z: point.y)
                resourceDropNodes[destination, default: []].append(node)
            }
            // A prior source or destination might have failed to load its
            // original mesh. Never retain a partially populated anchor array:
            // rebuild only mismatched stacks from genuine original assets so
            // Collect's last-node ownership matches the logical positions.
            let affected = Set(settled.map {
                NativeLevelNavigation.Position(x: Int(floor($0.x)), y: Int(floor($0.y)))
            })
            for destination in affected {
                if let anchors = resourceDropNodes[destination],
                   anchors.count != excavation.mapDropPositions(at: destination).count {
                    anchors.forEach { $0.removeFromParentNode() }
                    resourceDropNodes.removeValue(forKey: destination)
                }
            }
            renderOriginalCryOreDrops(in: scene)
            effect.anchor.removeFromParentNode()
            activeRockFalls.removeValue(forKey: tile)
        } else {
            activeRockFalls[tile] = effect
        }
    }

    private func advanceRockFalls(elapsed: Double) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        // Stable order when two simultaneous effects target the same floor.
        let tiles = activeRockFalls.keys.sorted {
            $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y
        }
        for tile in tiles { advanceRockFall(at: tile, elapsed: elapsed) }
    }

    private func tileUnderRaider(_ marker: SCNNode) -> NativeLevelNavigation.Position {
        let point = marker.presentation.position
        return .init(x: Int(floor(Double(point.x) + Double(world.width) / 2)),
                     y: Int(floor(Double(point.z) + Double(world.height) / 2)))
    }

    /// Original AITask_Type_Collect: walk to a real CryOreMap drop with the
    /// existing swept wall + moving-unit clearance, then consume ONE object.
    /// Clicking a dropped resource tile is a temporary native command mapping.
    /// The completed Deposit task may continue collecting exposed resources
    /// without treating the tutorial's click restrictions as AI restrictions.
    private func collectResource(at tile: NativeLevelNavigation.Position, raiderID id: String,
                                 continuingTask: Bool = false) {
        guard !missionTimePaused,
              NativeAutonomousWorkPolicy.allowsCollectOrder(
                  raiderID: id, continuingTask: continuingTask,
                  firstPersonRaider: firstPersonRaider),
              (continuingTask || (tutorialInputPolicy.canClickMap && tutorialInputPolicy.canClickIcons)),
              let marker = raiderMarkers[id],
              originalObjects?.rockRaiders.first(where: { $0.identifier == id })?.drivingIdentifier == nil,
              excavation.pickupTargetAvailable(at: tile, for: id),
              let order = excavation.planCollect(from: tileUnderRaider(marker),
                  tile: tile, raiderID: id, blockedBuildings: blockedBuildingTiles) else {
            onInteractionMessage?("Cannot collect: select a free Raider and a reachable resource.")
            return
        }
        if !continuingTask { manuallyHeldRaiders.remove(id) }
        let previousGeneration = motionGenerations[id]
        commandMove(to: excavation.collectApproach(at: tile, clearance: raiderClearance,
                                                     blockedBuildings: blockedBuildingTiles),
                    raiderID: id) { [weak self] in
            guard let self else { return }
            let duration = self.raiderModels[id]?.beginCollecting()
            if let duration, let clock = NativeResourceAnimationClock(duration: duration),
               let generation = self.motionGenerations[id] {
                self.activeResourceActivities[id] = ActiveResourceActivity(
                    stage: .collect(order), clock: clock, generation: generation)
            } else {
                // Unsupported or absent retail activity retains legacy instant
                // completion instead of playing a fabricated animation.
                self.finishCollect(order, raiderID: id)
            }
        }
        // Own one real resource unit while travelling/animating. A rejected
        // move keeps the previous task; a successful move must claim an
        // available unit, without crediting the NERPs pickup counter.
        if motionGenerations[id] != previousGeneration &&
           !excavation.reserveCollect(tile: tile, raiderID: id) {
            motionGenerations[id] = UUID()
            marker.removeAllActions()
            raiderModels[id]?.setMoving(false)
            onInteractionMessage?("Resource Collect order cancelled: item already assigned.")
        }
    }

    /// The Toolstation is identified by an actual owner-supplied OL placement.
    /// Building collision is respected in route choice. Carrying persists
    /// when delivery cannot be completed; nothing is falsely stored.
    private func deliverCarriedResource(raiderID id: String) {
        guard !missionTimePaused, let marker = raiderMarkers[id],
              let order = excavation.planDeposit(from: tileUnderRaider(marker),
                  raiderID: id, blockedBuildings: blockedBuildingTiles) else {
            onInteractionMessage?("Raider holds resource; no reachable original Toolstation entrance.")
            return
        }
        commandMove(to: .init(x: Double(order.approach.x) + 0.5,
                              y: Double(order.approach.y) + 0.5),
                    raiderID: id) { [weak self] in
            guard let self else { return }
            let duration = self.raiderModels[id]?.beginDepositing()
            if let duration, let clock = NativeResourceAnimationClock(duration: duration),
               let generation = self.motionGenerations[id] {
                self.activeResourceActivities[id] = ActiveResourceActivity(
                    stage: .deposit(order), clock: clock, generation: generation)
            } else {
                self.finishDeposit(order, raiderID: id)
            }
        }
    }

    private func stopResourceActivity(id: String) {
        activeResourceActivities.removeValue(forKey: id)
        raiderModels[id]?.endResourceActivity()
    }

    private func finishCollect(_ order: NativeExcavationState.CollectOrder, raiderID id: String) {
        guard !missionTimePaused, let marker = raiderMarkers[id],
              let item = excavation.collect(order, raiderID: id,
                                            raiderAt: tileUnderRaider(marker)) else {
            excavation.releaseCollectReservation(raiderID: id)
            onInteractionMessage?("Resource was not collected; order interrupted or item unavailable.")
            return
        }
        // A starting OL ore/crystal keeps its EXACT authored world position
        // until collected. Carry its original mesh rather than spawning a
        // second CryOreMap copy or pulling an unrelated model from the tile.
        // Both sources use the same original Pilot CarryNull attachment.
        var heldOriginalMesh: SCNNode?
        if let placementID = excavation.takeCollectedOriginalPlacementID(raiderID: id) {
            // Never remove a different CryOreMap mesh if this original OL
            // model is missing or unsupported.
            if let marker = placementNodes.removeValue(forKey: placementID) {
                heldOriginalMesh = objectModels.removeValue(forKey: placementID)?.root
                heldOriginalMesh?.removeFromParentNode()
                marker.removeFromParentNode()
            }
        } else if var nodes = resourceDropNodes[order.tile], let node = nodes.popLast() {
            heldOriginalMesh = node.childNodes.first
            heldOriginalMesh?.removeFromParentNode()
            node.removeFromParentNode()
            if nodes.isEmpty { resourceDropNodes.removeValue(forKey: order.tile) }
            else { resourceDropNodes[order.tile] = nodes }
        }
        // When the last placed OL resource exposes a queued CryOreMap wall
        // drop, create its authentic asset once; no original model is copied
        // into the repository and no synthetic fallback is drawn.
        if let scene { renderOriginalCryOreDrops(in: scene) }
        raiderModels[id]?.setCarryingResource(true)
        raiderModels[id]?.setCarriedOriginalResource(heldOriginalMesh)
        onInteractionMessage?("Raider \(id) collected one original \(item.kind.rawValue); carrying to Toolstation.")
        deliverCarriedResource(raiderID: id)
    }

    private func finishDeposit(_ order: NativeExcavationState.DepositOrder, raiderID id: String) {
        guard !missionTimePaused, let marker = raiderMarkers[id],
              let item = excavation.deposit(order, raiderID: id,
                                            raiderAt: tileUnderRaider(marker)) else {
            onInteractionMessage?("Resource remains carried; Toolstation delivery not completed.")
            return
        }
        // Physical custody ends only after the original Deposit activity and
        // successful Toolstation storage. Cancelled orders retain the mesh.
        raiderModels[id]?.setCarriedOriginalResource(nil)
        raiderModels[id]?.setCarryingResource(false)
        let total = excavation.storedResources[item] ?? 0
        onInteractionMessage?("Stored one \(item.kind.rawValue) (level \(item.level)); \(total) of this type at Toolstation.")
        // Finishing one legitimate Collect/Deposit job may leave additional
        // original items in the cavern. Continue this Raider's task without
        // requiring a fresh click for every unit; an explicit player move
        // cancels via motionGenerations, as with all existing orders.
        // Idle-unit priority dispatch remains a separate unported feature.
        guard id != firstPersonRaider,
              let next = excavation.planNextCollect(from: tileUnderRaider(marker),
                  raiderID: id, blockedBuildings: blockedBuildingTiles,
                  excludedTargets: Set(excavation.collectReservations.values)) else { return }
        collectResource(at: next.tile, raiderID: id, continuingTask: true)
    }

    private func advanceResourceActivities(elapsed: Double) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        for (id, var task) in Array(activeResourceActivities) {
            guard motionGenerations[id] == task.generation,
                  raiderMarkers[id] != nil else {
                stopResourceActivity(id: id)
                excavation.releaseCollectReservation(raiderID: id)
                continue
            }
            if task.clock.advance(elapsed: elapsed) {
                stopResourceActivity(id: id)
                switch task.stage {
                case .collect(let order): finishCollect(order, raiderID: id)
                case .deposit(let order): finishDeposit(order, raiderID: id)
                }
            } else {
                activeResourceActivities[id] = task
            }
        }
    }

    /// The original AITask manager assigns exposed Collect tasks to idle
    /// workers. Dispatch one new job per bounded scan, allowing distinct
    /// free Raiders to collect concurrently at distinct reachable targets.
    /// A player order always takes priority; per-unit ownership protects real
    /// inventory and no credit is issued until Collect/Deposit complete.
    /// Full retail queue scheduling and building economy remain unported.
    private func dispatchIdleResourceCollection(elapsed: Double) {
        // First-person control locks only the controlled Pilot. Other original
        // Raiders continue carrying, collecting and clearing on unpaused ticks.
        // A Raider may hold the final item after its source stack vanishes.
        // Deposit retries must still run when there are NO ground drops.
        guard elapsed.isFinite, elapsed > 0, !missionTimePaused else { return }
        idleResourceDispatchSeconds += min(elapsed, 0.25)
        guard idleResourceDispatchSeconds >= 0.75 else { return }
        idleResourceDispatchSeconds = 0

        // Other Raiders may be moving, collecting or delivering in parallel.
        // Only the individual busy worker and its tile-centre pickup target
        // are excluded. Never interrupt existing manual/automatic jobs.
        var busy = NativeAutonomousWorkPolicy.busyRaiderIDs(
            manuallyHeld: manuallyHeldRaiders, firstPersonRaider: firstPersonRaider)
        busy.formUnion(excavation.collectReservations.keys)
        busy.formUnion(activeDrills.keys)
        busy.formUnion(activeClears.keys)
        busy.formUnion(pendingClearTargets.keys)
        busy.formUnion(activeResourceActivities.keys)
        for (id, marker) in raiderMarkers where marker.hasActions {
            busy.insert(id)
        }
        for placement in originalObjects?.rockRaiders ?? [] where placement.drivingIdentifier != nil {
            busy.insert(placement.identifier)
        }
        let candidates = raiderMarkers.map {
            NativeExcavationState.IdleRaider(identifier: $0.key,
                                            tile: tileUnderRaider($0.value))
        }
        // A previous Deposit may have been cancelled by a moving Raider or
        // blocked before reaching a real Toolstation. Retrying physical
        // delivery takes precedence over assigning a new Collect task; no
        // item becomes stored until its genuine Deposit activity completes.
        if let pending = excavation.planIdleDeposit(
            raiders: candidates, busyRaiderIDs: busy,
            blockedBuildings: blockedBuildingTiles) {
            let destination = NativeDynamicCollision.Point(
                x: Double(pending.order.approach.x) + 0.5,
                y: Double(pending.order.approach.y) + 0.5)
            if NativeDynamicCollision.sweepIsClear(
                from: destination, to: destination,
                obstacles: otherRaiderObstacles(excluding: pending.raiderID),
                movingRadius: raiderClearance) {
                deliverCarriedResource(raiderID: pending.raiderID)
                return
            }
        }
        // Carrying is not an eligibility for a fresh collection assignment.
        busy.formUnion(excavation.carrying.keys)
        if let assignment = excavation.planIdleCollection(
            raiders: candidates, busyRaiderIDs: busy,
            blockedBuildings: blockedBuildingTiles,
            excludedTargets: Set(excavation.collectReservations.values)) {
            let id = assignment.raiderID
            let pickup = excavation.collectApproach(at: assignment.order.tile,
                clearance: raiderClearance, blockedBuildings: blockedBuildingTiles)
            let destination = NativeDynamicCollision.Point(x: pickup.x, y: pickup.y)
            if NativeDynamicCollision.sweepIsClear(
                from: destination, to: destination,
                obstacles: otherRaiderObstacles(excluding: id),
                movingRadius: raiderClearance) {
                collectResource(at: assignment.order.tile, raiderID: id,
                                continuingTask: true)
                return
            }
        }

        // Source: AITask.cpp initialises Clearing at priority 20, below
        // Crystal (55) and Ore/DefaultCollect (49). Only after an available
        // Collect/Deposit job is considered, schedule an idle eligible
        // original Raider for the remaining authentic four-layer rubble task.
        // The per-Raider Spade inventory and full AI queue remain unported.
        guard drillStats?.config.pilotCanClearRubble() == true else { return }
        let occupiedClearTiles = Set(pendingClearTargets.values).union(
            activeClears.values.map { $0.order.tile })
        guard let clear = excavation.planIdleClear(
            raiders: candidates, busyRaiderIDs: busy,
            blockedBuildings: blockedBuildingTiles,
            excludedTargets: occupiedClearTiles) else { return }
        let clearID = clear.raiderID
        let clearTile = clear.order.tile
        let destination = NativeDynamicCollision.Point(
            x: Double(clearTile.x) + 0.5, y: Double(clearTile.y) + 0.5)
        guard NativeDynamicCollision.sweepIsClear(
            from: destination, to: destination,
            obstacles: otherRaiderObstacles(excluding: clearID),
            movingRadius: raiderClearance) else { return }
        let previousGeneration = motionGenerations[clearID]
        commandMove(to: .init(x: destination.x, y: destination.y),
                    raiderID: clearID) { [weak self] in
            self?.performClear(id: clearID, order: clear.order)
        }
        if motionGenerations[clearID] != previousGeneration {
            pendingClearTargets[clearID] = clearTile
        }
    }

    func dismissWallSelection() { selectedWall = nil }

    func drillSelectedWall() {
        guard !missionTimePaused else { return }
        guard firstPersonRaider == nil, tutorialInputPolicy.canClickIcons,
              let wall = selectedWall, let id = selectedRaider,
              let marker = raiderMarkers[id],
              originalObjects?.rockRaiders.first(where: { $0.identifier == id })?.drivingIdentifier == nil
        else { onInteractionMessage?("Select a Rock Raider and a mineable wall first."); return }
        let point = marker.presentation.position
        let from = NativeLevelNavigation.Position(
            x: Int(floor(Double(point.x) + Double(world.width) / 2)),
            y: Int(floor(Double(point.z) + Double(world.height) / 2)))
        guard let order = excavation.plan(from: from, wall: wall) else {
            onInteractionMessage?("No reachable drilling face."); return
        }
        manuallyHeldRaiders.remove(id)
        commandMove(to: .init(x: Double(order.approach.x) + 0.5,
                             y: Double(order.approach.y) + 0.5)) { [weak self, weak marker] in
            guard let self, marker != nil else { return }
            self.performDrill(id: id, order: order)

        }
    }

    func clearSelectedRubble() {
        // Original Stats_Initialise must grant STATS1_CANCLEARRUBBLE.
        // The HUD is gated as well, but runtime validates independently
        // against stale command events and direct method calls.
        guard drillStats?.config.pilotCanClearRubble() == true else {
            onInteractionMessage?("Original Pilot CanClearRubble ability is unavailable.")
            return
        }
        guard !missionTimePaused, firstPersonRaider == nil,
              tutorialInputPolicy.canClickIcons,
              let tile = selectedRubble, let id = selectedRaider,
              let marker = raiderMarkers[id],
              originalObjects?.rockRaiders.first(where: { $0.identifier == id })?.drivingIdentifier == nil
        else {
            onInteractionMessage?("Select a Rock Raider and a rubble tile to clear.")
            return
        }
        let point = marker.presentation.position
        let from = NativeLevelNavigation.Position(
            x: Int(floor(Double(point.x) + Double(world.width) / 2)),
            y: Int(floor(Double(point.z) + Double(world.height) / 2)))
        guard let order = excavation.planClear(from: from, tile: tile) else {
            onInteractionMessage?("No reachable rubble tile.")
            return
        }
        manuallyHeldRaiders.remove(id)
        let previousGeneration = motionGenerations[id]
        commandMove(to: .init(x: Double(tile.x) + 0.5, y: Double(tile.y) + 0.5),
                    raiderID: id) { [weak self] in
            self?.performClear(id: id, order: order)
        }
        if motionGenerations[id] != previousGeneration { pendingClearTargets[id] = tile }
    }

    private func stopClearing(id: String) {
        pendingClearTargets.removeValue(forKey: id)
        activeClears.removeValue(forKey: id)
        if clearingRaiders.remove(id) != nil {
            raiderModels[id]?.setMoving(false)
        }
    }

    private func performClear(id: String, order: NativeExcavationState.ClearOrder) {
        pendingClearTargets.removeValue(forKey: id)
        guard drillStats?.config.pilotCanClearRubble() == true,
              !missionTimePaused, !clearingRaiders.contains(id),
              let marker = raiderMarkers[id] else { return }
        let position = marker.presentation.position
        let at = NativeLevelNavigation.Position(
            x: Int(floor(Double(position.x) + Double(world.width) / 2)),
            y: Int(floor(Double(position.z) + Double(world.height) / 2)))
        guard excavation.validClear(order, raiderAt: at) else { return }
        // Source: AITask_Type_Clear / Activity_Clear / LEGO_RUBBLELAYERCOUNT.
        // Genuine LWS cycle time is preferred; fallback remains provisional.
        let cycle = raiderModels[id]?.beginClearing() ?? 0.75
        let seconds = cycle.isFinite && cycle > 0 ? cycle : 0.75
        let generation = motionGenerations[id] ?? UUID()
        motionGenerations[id] = generation
        clearingRaiders.insert(id)
        activeClears[id] = ActiveClear(order: order, secondsPerLayer: seconds,
                                        generation: generation)
    }

    private func advanceClearing(elapsed: Double) {
        guard drillStats?.config.pilotCanClearRubble() == true else {
            for id in Array(activeClears.keys) { stopClearing(id: id) }
            return
        }
        guard elapsed.isFinite, elapsed > 0 else { return }
        for (id, action) in Array(activeClears) {
            guard let marker = raiderMarkers[id],
                  motionGenerations[id] == action.generation else {
                stopClearing(id: id)
                continue
            }
            let position = marker.presentation.position
            let at = NativeLevelNavigation.Position(
                x: Int(floor(Double(position.x) + Double(world.width) / 2)),
                y: Int(floor(Double(position.z) + Double(world.height) / 2)))
            guard excavation.validClear(action.order, raiderAt: at) else {
                stopClearing(id: id)
                continue
            }
            let before = excavation.rubbleLayers[action.order.tile]
            let completed = excavation.applyClear(action.order, raiderAt: at,
                elapsedSeconds: min(elapsed, 0.25), secondsPerLayer: action.secondsPerLayer)
            if excavation.rubbleLayers[action.order.tile] != before {
                refreshExcavatedTerrain()
            }
            if completed {
                stopClearing(id: id)
                selectedRubble = nil
                onSelectionChanged?()
                onInteractionMessage?("Rubble cleared; original cavern floor exposed.")
            }
        }
    }

    private func stopDrilling(id: String, fade: Bool = true) {
        activeDrills.removeValue(forKey: id)
        if drillingRaiders.remove(id) != nil {
            drillAudio?.stop(raiderID: id, playFade: fade)
            raiderModels[id]?.setMoving(false)
        }
    }

    private func performDrill(id: String, order: NativeExcavationState.DrillOrder) {
        guard !missionTimePaused, !drillingRaiders.contains(id),
              let marker = raiderMarkers[id] else { return }
        let position = marker.presentation.position
        let raiderTile = NativeLevelNavigation.Position(
            x: Int(floor(Double(position.x) + Double(world.width) / 2)),
            y: Int(floor(Double(position.z) + Double(world.height) / 2)))
        guard excavation.validDrillFace(order, raiderAt: raiderTile) else { return }
        // Stats_Initialise / Level_Block_Damage specify total wall work in
        // seconds. One ACT animation cycle is NOT necessarily one whole wall.
        let animationDuration = raiderModels[id]?.beginDrilling()
        let terrainCode = world.tile(x: order.wall.x, y: order.wall.y)?.terrainCode ?? 0
        let proposed = drillStats?.seconds(forTerrainCode: terrainCode) ?? animationDuration ?? 0.75
        let duration = proposed.isFinite && proposed > 0 ? proposed : 0.75
        let generation = motionGenerations[id] ?? UUID()
        motionGenerations[id] = generation
        drillingRaiders.insert(id)
        activeDrills[id] = ActiveDrill(order: order, duration: duration, generation: generation)
        marker.eulerAngles = SCNVector3(
            0, Float(atan2(Double(order.wall.x - order.approach.x),
                           Double(order.wall.y - order.approach.y))), 0)
        drillAudio?.start(raiderID: id)
    }

    /// Advance wall damage from the same unpaused frame clock as player motion
    /// and animated LWS models. No SCNAction completion callback can excavate
    /// a stale wall after retargeting or after a tutorial pause. Damage remains
    /// attached to the wall when a Raider cancels and resumes drilling.
    private func advanceDrilling(elapsed: Double) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        for (id, action) in Array(activeDrills) {
            guard let marker = raiderMarkers[id],
                  motionGenerations[id] == action.generation else {
                stopDrilling(id: id)
                continue
            }
            let position = marker.presentation.position
            let at = NativeLevelNavigation.Position(
                x: Int(floor(Double(position.x) + Double(world.width) / 2)),
                y: Int(floor(Double(position.z) + Double(world.height) / 2)))
            guard excavation.validDrillFace(action.order, raiderAt: at) else {
                stopDrilling(id: id)
                continue
            }
            // Bound unobserved frame stalls; a sleeping window must not finish
            // several seconds of excavation in one synthetic catch-up tick.
            if excavation.applyDrill(action.order, raiderAt: at,
                                     elapsedSeconds: min(elapsed, 0.25),
                                     requiredSeconds: action.duration) {
                stopDrilling(id: id)
                selectedWall = nil
                refreshExcavatedTerrain()
                startOriginalRockFall(action.order)
                if let drop = excavation.resourceDrops[action.order.wall] {
                    onInteractionMessage?("Wall opened: \(drop.count) original \(drop.kind.rawValue) drop(s), level \(drop.level). Collection uses the original Collect activity when available.")
                } else {
                    onInteractionMessage?("Wall excavated; rubble remains and connected caverns are revealed.")
                }
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    /// These are the original SurfaceTexture identifiers, not arbitrary
    /// diagnostic colors (src/openlrr/game/GameCommon.h). Transition variants
    /// and wall orientation are still under development.
    private static func textureID(for material: NativeTerrainMesh.Material) -> UInt8? {
        switch material {
        case .rubble: return 0x10
        case .rubbleHigh: return 0x11
        case .rubbleMedium: return 0x12
        case .rubbleLow: return 0x13
        case .cavernFloor: return 0x00
        case .dirt, .wallFace: return 0x02
        case .mediumRock: return 0x03
        case .hardRock: return 0x04
        case .immovable, .hidden: return 0x05
        case .crystal: return 0x20
        case .ore: return 0x40
        case .water: return 0x45
        case .lava: return 0x46
        case .recharge: return 0x67
        }
    }

    private static func color(_ material: NativeTerrainMesh.Material) -> NSColor {
        switch material {
        case .rubble, .rubbleHigh, .rubbleMedium, .rubbleLow: return NSColor.darkGray
        case .cavernFloor: return NSColor(calibratedRed: 0.30, green: 0.39, blue: 0.35, alpha: 1)
        case .hardRock: return NSColor(calibratedRed: 0.46, green: 0.48, blue: 0.53, alpha: 1)
        case .mediumRock: return NSColor(calibratedRed: 0.60, green: 0.47, blue: 0.31, alpha: 1)
        case .dirt: return NSColor(calibratedRed: 0.52, green: 0.33, blue: 0.19, alpha: 1)
        case .immovable: return NSColor(calibratedRed: 0.24, green: 0.26, blue: 0.28, alpha: 1)
        case .water: return NSColor(calibratedRed: 0.14, green: 0.36, blue: 0.73, alpha: 1)
        case .lava: return NSColor(calibratedRed: 0.93, green: 0.25, blue: 0.09, alpha: 1)
        case .ore: return NSColor(calibratedRed: 0.55, green: 0.62, blue: 0.68, alpha: 1)
        case .crystal: return NSColor(calibratedRed: 0.12, green: 0.80, blue: 0.69, alpha: 1)
        case .recharge: return NSColor(calibratedRed: 0.40, green: 0.70, blue: 0.32, alpha: 1)
        case .hidden: return NSColor(calibratedRed: 0.13, green: 0.16, blue: 0.19, alpha: 1)
        case .wallFace: return NSColor(calibratedRed: 0.32, green: 0.28, blue: 0.26, alpha: 1)
        }
    }

    private static let overheadKeys: Set<UInt16> = [123, 124, 125, 126, 27, 24]
    private static let movementKeys: Set<UInt16> = [0, 1, 2, 13, 123, 124, 125, 126]

    override func keyDown(with event: NSEvent) {
        guard !missionTimePaused else { return }
        // F enters a selected original OL Raider's first-person view.
        // Key bindings are provisional until checked against original input.
        if event.keyCode == 3 {
            if !event.isARepeat {
                if firstPersonRaider == nil { enterFirstPerson() }
                else { leaveFirstPerson() }
            }
            return
        }
        if event.keyCode == 53 {
            if firstPersonRaider != nil { leaveFirstPerson() }
            else { onExit?() }
            return
        }
        if firstPersonRaider != nil {
            // Diagnostic-only original camera frame selection. Retail key
            // mapping has not been confirmed; these keys do not change assets.
            if !event.isARepeat && (event.keyCode == 33 || event.keyCode == 30) {
                cycleFirstPersonCameraFrame(step: event.keyCode == 33 ? -1 : 1)
                return
            }
            if Self.movementKeys.contains(event.keyCode) { heldKeys.insert(event.keyCode) }
            return
        }
        if Self.overheadKeys.contains(event.keyCode) { heldKeys.insert(event.keyCode); return }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if Self.movementKeys.contains(event.keyCode) || Self.overheadKeys.contains(event.keyCode) {
            heldKeys.remove(event.keyCode)
            return
        }
        super.keyUp(with: event)
    }

    override func resignFirstResponder() -> Bool {
        heldKeys.removeAll() // Never keep walking when the window loses focus.
        return super.resignFirstResponder()
    }

    /// Select the actual Pilot CameraN/null pair, not a fabricated camera
    /// offset. The next animation tick will snap to the selected authored
    /// frame (or the existing documented fallback if that null is absent).
    private func cycleFirstPersonCameraFrame(step: Int) {
        guard let id = firstPersonRaider, let model = raiderModels[id],
              model.cameraFrameCount > 1 else { return }
        let next = (model.selectedCameraFrame + step + model.cameraFrameCount) % model.cameraFrameCount
        guard model.selectFirstPersonCameraFrame(next) else { return }
        if let placement = originalObjects?.rockRaiders.first(where: { $0.identifier == id }) {
            updatePlacementVisibility(placement)
        }
        firstPersonCameraNeedsSnap = true
        let anchorStatus = model.firstPersonCameraAnchor() == nil
            ? " (original null unavailable; provisional camera fallback)"
            : ""
        onInteractionMessage?("Original Pilot camera frame \(next + 1)/\(model.cameraFrameCount)\(anchorStatus). [/] selection is provisional.")
    }

    func enterFirstPerson() {
        guard !missionTimePaused else { return }
        guard tutorialInputPolicy.canMoveCamera else {
            onInteractionMessage?("NERPs tutorial currently restricts camera control.")
            return
        }
        guard let id = selectedRaider, let marker = raiderMarkers[id] else {
            onInteractionMessage?("Select an original Rock Raider before pressing F.")
            return
        }
        if originalObjects?.rockRaiders.first(where: { $0.identifier == id })?.drivingIdentifier != nil {
            onInteractionMessage?("First-person vehicle controls are not yet ported.")
            return
        }
        let current = marker.presentation.position
        let position = NativeLevelNavigation.Point(
            x: Double(current.x) + Double(world.width) / 2,
            y: Double(current.z) + Double(world.height) / 2)
        guard let controller = NativeFirstPersonController(
            navigation: navigation, position: position, heading: Double(marker.eulerAngles.y),
            clearance: raiderClearance) else {
            onInteractionMessage?("Raider is outside the discovered walkable area.")
            return
        }
        motionGenerations[id] = UUID()
        manuallyHeldRaiders.insert(id)
        excavation.releaseCollectReservation(raiderID: id)
        marker.removeAllActions() // Cancel click routing before direct control.
        stopDrilling(id: id)
        // A queued automatic Clear can still own a destination while the
        // Raider is walking. Releasing that reservation also prevents a
        // background Clear/Collect animation from crediting the player unit.
        stopClearing(id: id)
        stopResourceActivity(id: id)
        marker.position = current
        raiderModels[id]?.setMoving(false)
        firstPersonRaider = id
        firstPersonController = controller
        firstPersonCameraNeedsSnap = true
        heldKeys.removeAll()
        // Hide the whole body only if the original Pilot has no supported
        // FPPoly mesh replacement. The original animation/null hierarchy must
        // stay visible when its authentic first-person hand/tool parts exist.
        marker.isHidden = !(raiderModels[id]?.setFirstPerson(true) ?? false)
        allowsCameraControl = false
        pointOfView = firstPersonCamera
        onSelectionChanged?()
        advanceFrame()
        onInteractionMessage?("First-person Raider \(id): W/S move, A/D turn, [/] change original camera frame, F/Esc return.")
    }

    func leaveFirstPerson() {
        guard let id = firstPersonRaider else { return }
        firstPersonRaider = nil
        firstPersonController = nil
        // Direct camera control has ended. Rejoin the source-asset task queue:
        // otherwise a Raider whose Deposit was cancelled on F entry remains
        // manually held forever and cannot retry delivering its actual cargo.
        manuallyHeldRaiders.remove(id)
        firstPersonCameraNeedsSnap = true
        heldKeys.removeAll()
        stopDrilling(id: id)
        raiderModels[id]?.setFirstPerson(false)
        raiderMarkers[id]?.isHidden = false
        raiderModels[id]?.setMoving(false)
        pointOfView = overheadCamera
        onSelectionChanged?()
        allowsCameraControl = !missionTimePaused && tutorialInputPolicy.canMoveCamera
        onInteractionMessage?("Returned to overhead view; click a Raider to select.")
    }

    /// Use live presentation positions, not the original static OL spawn:
    /// other Raiders can already be following clicked routes.
    private func otherRaiderObstacles(excluding id: String) -> [NativeDynamicCollision.Disc] {
        raiderMarkers.compactMap { entry -> NativeDynamicCollision.Disc? in
            guard entry.key != id else { return nil }
            let position = entry.value.presentation.position
            return NativeDynamicCollision.Disc(
                center: .init(x: Double(position.x) + Double(world.width) / 2,
                              y: Double(position.z) + Double(world.height) / 2),
                radius: raiderClearance)
        }
    }

    var rockRaiderCount: Int32 { Int32(raiderMarkers.count) }

    func gotoTutorialCamera(_ id: Int32) {
        guard let camera = pointOfView, firstPersonRaider == nil else { return }
        for tile in world.tutorialBlocks(id) {
            var target = worldPosition(x: Double(tile.x) + 0.5, z: Double(tile.y) + 0.5)
            target.y += 0.48 // Preserve the current tutorial camera's above-ground target.
            let previous = defaultCameraController.target
            let position = camera.position
            camera.position = SCNVector3(position.x + target.x - previous.x,
                                         position.y + target.y - previous.y,
                                         position.z + target.z - previous.z)
            defaultCameraController.target = target
            camera.look(at: target)
        }
    }

    func cameraAtTutorial(_ id: Int32) -> Int32 {
        let target = defaultCameraController.target
        let x = Int(floor(Double(target.x) + Double(world.width) / 2))
        let y = Int(floor(Double(target.z) + Double(world.height) / 2))
        return world.tutorialBlocks(id).contains { $0.x == x && $0.y == y } ? 1 : 0
    }

    func moveOverheadCamera(vector: CGPoint, zoom: Double = 0, seconds: Double) {
        guard !missionTimePaused, firstPersonRaider == nil, tutorialInputPolicy.canMoveCamera, let camera = pointOfView else { return }
        let target = defaultCameraController.target
        let position = camera.presentation.position
        let offset = NativeOverheadCamera.Offset(x: Double(position.x - target.x), y: Double(position.y - target.y), z: Double(position.z - target.z))
        let moved = overheadMotion.moved(offset: offset, horizontal: vector.x, vertical: vector.y, zoom: zoom, seconds: seconds)
        camera.position = SCNVector3(target.x + CGFloat(moved.x), target.y + CGFloat(moved.y), target.z + CGFloat(moved.z))
        camera.look(at: target)
    }

    /// Update first-person framing separately from movement. Original drill
    /// and idle ACT clips animate while direct controls are temporarily gated.
    private func synchronizeFirstPersonCamera(for id: String, marker: SCNNode,
                                              heading: Double, elapsedSeconds: Double) {
        NativeFirstPersonCameraTracking.synchronize(
            camera: firstPersonCamera,
            animatedAnchor: raiderModels[id]?.firstPersonCameraAnchor(),
            fallback: OriginalObjectPresentation.eyePosition(above: marker.position),
            heading: heading, cameraFlipDir: raiderModels[id]?.cameraFlipDirection ?? false,
            elapsedSeconds: elapsedSeconds, blockSize: nativeBlockSize,
            firstFrame: firstPersonCameraNeedsSnap)
        firstPersonCameraNeedsSnap = false
    }

    private func advanceFrame() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = frameClock.advance(now: now, paused: missionTimePaused)
        guard !missionTimePaused else { return }
        // Update the original LWS camera null once per unpaused frame, after
        // player movement; defer also handles drilling and input early returns.
        defer {
            if let id = firstPersonRaider, let marker = raiderMarkers[id],
               let controller = firstPersonController {
                // First-person hand/tool LOD is activity-specific. A route or
                // drill clip without the authored FPPoly parts must hide its
                // full-size Raider body; restore the authentic first-person
                // geometry as soon as a matching activity resumes. Never hide
                // the model's camera-null transform hierarchy itself.
                if let placement = originalObjects?.rockRaiders.first(where: { $0.identifier == id }) {
                    updatePlacementVisibility(placement)
                }
                synchronizeFirstPersonCamera(for: id, marker: marker,
                                             heading: controller.heading, elapsedSeconds: elapsed)
            }
        }
        firstPersonLight.isHidden = firstPersonRaider == nil
        if firstPersonRaider != nil, let fog {
            fogSeconds += min(elapsed, 0.1)
            let rgb = fog.color(seconds: fogSeconds)
            scene?.fogColor = NSColor(calibratedRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
            scene?.fogStartDistance = 0
            scene?.fogEndDistance = fog.distance
            scene?.fogDensityExponent = 1
        } else {
            scene?.fogStartDistance = 0
            scene?.fogEndDistance = 0
        }
        for model in raiderModels.values { model.update(time: now) }
        for model in objectModels.values { model.update(time: now) }
        advanceRockFalls(elapsed: elapsed)
        advanceDrilling(elapsed: elapsed)
        advanceClearing(elapsed: elapsed)
        advanceResourceActivities(elapsed: elapsed)
        dispatchIdleResourceCollection(elapsed: elapsed)
        if firstPersonRaider == nil, window?.isKeyWindow == true {
            let horizontal = (heldKeys.contains(124) ? 1.0 : 0) - (heldKeys.contains(123) ? 1.0 : 0)
            let vertical = (heldKeys.contains(125) ? 1.0 : 0) - (heldKeys.contains(126) ? 1.0 : 0)
            let zoom = (heldKeys.contains(27) ? 1.0 : 0) - (heldKeys.contains(24) ? 1.0 : 0)
            if horizontal != 0 || vertical != 0 || zoom != 0 {
                moveOverheadCamera(vector: CGPoint(x: horizontal, y: vertical), zoom: zoom, seconds: elapsed)
            }
        }
        guard let id = firstPersonRaider, let marker = raiderMarkers[id],
              var controller = firstPersonController, tutorialInputPolicy.canMoveCamera else { return }
        let forward = (heldKeys.contains(13) || heldKeys.contains(126) ? 1.0 : 0.0) -
                      (heldKeys.contains(1) || heldKeys.contains(125) ? 1.0 : 0.0)
        let turn = (heldKeys.contains(2) || heldKeys.contains(124) ? 1.0 : 0.0) -
                   (heldKeys.contains(0) || heldKeys.contains(123) ? 1.0 : 0.0)
        if drillingRaiders.contains(id) || clearingRaiders.contains(id) { return }
        let moved = controller.advance(
            forward: forward, turn: turn, elapsed: elapsed,
            obstacles: otherRaiderObstacles(excluding: id))
        firstPersonController = controller
        if moved { marker.position = worldPosition(x: controller.position.x, z: controller.position.y) }
        marker.eulerAngles = SCNVector3(0, Float(controller.heading), 0)
        raiderModels[id]?.setMoving(moved)
        if forward > 0 && !moved {
            let at = NativeLevelNavigation.Position(x: Int(floor(controller.position.x)), y: Int(floor(controller.position.y)))
            let target = NativeLevelNavigation.Position(
                x: Int(floor(controller.position.x + sin(controller.heading) * 0.65)),
                y: Int(floor(controller.position.y + cos(controller.heading) * 0.65)))
            if abs(target.x - at.x) + abs(target.y - at.y) == 1, excavation.canDrill(target) {
                performDrill(id: id, order: .init(wall: target, approach: at, route: [at]))
            }
        }
    }

    private func worldPosition(x: Double, z: Double) -> SCNVector3 {
        let elevation = world.elevation(atX: x, y: z) ?? 0
        return SCNVector3(Float(x) - Float(world.width) / 2,
                          elevation * NativeTerrainMesh.previewHeightScale,
                          Float(z) - Float(world.height) / 2)
    }

    private func selectRaider(_ id: String, extending: Bool = false) {
        if extending {
            if !selectedRaiders.insert(id).inserted { selectedRaiders.remove(id) }
        } else { selectedRaiders = [id] }
        selectedRaider = selectedRaiders.contains(id) ? id : selectedRaiders.sorted().first
        selectedWall = nil
        selectedRubble = nil
        onSelectionChanged?()
        onRockRaiderSelected?(id)
        for (identifier, marker) in raiderMarkers {
            let highlight = selectedRaiders.contains(identifier) ? NSColor(calibratedWhite: 0.15, alpha: 1) : NSColor.black
            marker.geometry?.firstMaterial?.emission.contents = highlight
            marker.enumerateChildNodes { part, _ in
                for material in part.geometry?.materials ?? [] { material.emission.contents = highlight }
            }
        }
        let placement = originalObjects?.rockRaiders.first(where: {
            $0.identifier == id
        })
        if let vehicle = placement?.drivingIdentifier {
            onInteractionMessage?("\(id) is driving \(vehicle); vehicle controls not yet ported.")
        } else {
            onInteractionMessage?("Selected original Rock Raider \(id). Click an exposed cavern tile to walk.")
        }
    }

    private var motionGenerations: [String: UUID] = [:]

    private func commandMove(to destination: NativeLevelNavigation.Point, raiderID: String? = nil, onArrival: (() -> Void)? = nil) {
        guard !missionTimePaused else { return }
        guard let id = raiderID ?? selectedRaider, let marker = raiderMarkers[id] else { return }
        if let placement = originalObjects?.rockRaiders.first(where: {
            $0.identifier == id
        }), placement.drivingIdentifier != nil {
            onInteractionMessage?("Cannot move a driver independently until vehicles are ported.")
            return
        }
        let current = marker.presentation.position
        let from = NativeLevelNavigation.Point(
            x: Double(current.x) + Double(world.width) / 2,
            y: Double(current.z) + Double(world.height) / 2)
        guard let route = navigation.continuousRoute(from: from, to: destination, clearance: raiderClearance) else {
            onInteractionMessage?("No route with enough clearance for the Rock Raider.")
            return
        }
        let goal = NativeDynamicCollision.Point(x: destination.x, y: destination.y)
        guard NativeDynamicCollision.sweepIsClear(
            from: goal, to: goal, obstacles: otherRaiderObstacles(excluding: id),
            movingRadius: raiderClearance) else {
            onInteractionMessage?("Another Rock Raider occupies that destination.")
            return
        }
        let generation = UUID()
        // Replacing a queued Collect job releases only this Raider's unit;
        // the actual original drop remains available to other workers.
        excavation.releaseCollectReservation(raiderID: id)
        motionGenerations[id] = generation
        marker.removeAllActions()
        stopDrilling(id: id)
        stopClearing(id: id)
        stopResourceActivity(id: id)
        marker.position = current // Retarget from the visible position without snapping.
        var previous = from
        let actions: [SCNAction] = route.dropFirst().map { target in
            let start = previous
            previous = target
            let distance = hypot(target.x - start.x, target.y - start.y)
            // Sample the original height field during motion, including slope
            // changes inside a segment. Planar motion follows a checked sweep.
            return SCNAction.customAction(duration: max(distance / 4.0, 0.001)) { [weak self] node, elapsed in
                let t = min(1.0, Double(elapsed) / max(distance / 4.0, 0.001))
                let x = start.x + (target.x - start.x) * t
                let y = start.y + (target.y - start.y) * t
                DispatchQueue.main.async { [weak self, weak node] in
                    guard let self, let node, !self.missionTimePaused, self.motionGenerations[id] == generation else { return }
                    let previous = NativeDynamicCollision.Point(
                        x: Double(node.position.x) + Double(self.world.width) / 2,
                        y: Double(node.position.z) + Double(self.world.height) / 2)
                    let next = NativeDynamicCollision.Point(x: x, y: y)
                    // A different Raider may have entered the planned route
                    // since it was clicked. Sweep each update to avoid passing
                    // through them; stopping is safer than a false auto-route.
                    if hypot(next.x - previous.x, next.y - previous.y) > 1e-8 &&
                       !NativeDynamicCollision.sweepIsClear(
                            from: previous, to: next,
                            obstacles: self.otherRaiderObstacles(excluding: id), movingRadius: self.raiderClearance) {
                        self.motionGenerations[id] = UUID()
                        self.excavation.releaseCollectReservation(raiderID: id)
                        self.pendingClearTargets.removeValue(forKey: id)
                        node.removeAllActions()
                        self.raiderModels[id]?.setMoving(false)
                        self.onInteractionMessage?("Rock Raider \(id): path blocked by another Raider.")
                        return
                    }
                    node.position = self.worldPosition(x: x, z: y)
                    if distance > 0.0001 { node.eulerAngles = SCNVector3(0, Float(atan2(target.x - start.x, target.y - start.y)), 0) }
                }
            }
        }
        raiderModels[id]?.setMoving(true)
        marker.runAction(SCNAction.sequence(actions)) { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.missionTimePaused, self.motionGenerations[id] == generation else { return }
                self.raiderModels[id]?.setMoving(false)
                onArrival?()
            }
        }
        onInteractionMessage?("Rock Raider \(id): walking to the clicked position with wall clearance.")
    }

    override func mouseDown(with event: NSEvent) {
        guard !missionTimePaused else { return }
        if firstPersonRaider != nil { return } // Do not send first-person clicks to orbit controls.
        let location = convert(event.locationInWindow, from: nil)
        let hits = hitTest(location, options: [.firstFoundOnly: false])
        // Select a real OL Pilot proxy first, but still permit terrain picks
        // through other objects such as building or ore markers.
        let pickedRaider = hits.compactMap { hit -> String? in
            OriginalObjectPresentation.placementIdentifier(containing: hit.node, anchors: raiderMarkers)
        }.first
        if let id = pickedRaider {
            if tutorialInputPolicy.canSelectObjects { selectRaider(id, extending: event.modifierFlags.contains(.shift)) }
        } else if tutorialInputPolicy.canClickMap,
                  let terrainHit = hits.first(where: {
            $0.node.name?.hasPrefix("Retail MAP /") == true
        }) {
            let point = terrainHit.worldCoordinates
            let normal = terrainHit.worldNormal
            let x = Int(floor(Double(point.x - normal.x * 0.01) + Double(world.width) / 2))
            let z = Int(floor(Double(point.z - normal.z * 0.01) + Double(world.height) / 2))
            let tilePosition = NativeLevelNavigation.Position(x: x, y: z)
            selectedWall = excavation.canDrill(tilePosition) ? tilePosition : nil
            selectedRubble = selectedWall == nil && excavation.canClearRubble(tilePosition) ? tilePosition : nil
            if let tile = excavation.tile(x: x, y: z) {
                onTileSelected?(tile)
                if let id = selectedRaider,
                   selectedWall == nil && selectedRubble == nil,
                   excavation.resourceDrops[tilePosition] != nil {
                    collectResource(at: tilePosition, raiderID: id)
                } else if selectedRaider != nil && selectedWall == nil && selectedRubble == nil {
                    let ids = selectedRaiders.sorted()
                    for (index, id) in ids.enumerated() {
                        let angle = Double(index) * 2 * .pi / Double(max(1, ids.count))
                        let radius = ids.count > 1 ? max(0.5, Double(ids.count) * 0.12) : 0
                        manuallyHeldRaiders.insert(id)
                                    commandMove(to: .init(x: Double(point.x) + Double(world.width) / 2 + cos(angle) * radius,
                                              y: Double(point.z) + Double(world.height) / 2 + sin(angle) * radius), raiderID: id)
                    }
                }
            }
        }
        if tutorialInputPolicy.canMoveCamera { super.mouseDown(with: event) }
    }
}

/// Offers a 3D view by default and an original 2D MAP debug view as fallback.
/// The parent holds strong references so the original game world remains
/// alive while the window is open; neither viewer modifies the source data.
final class NativeMissionWorkspace: NSView {
    private let level3D: NativeLevel3DView
    private let level2D: NativeLevelView
    private let mode: NSSegmentedControl
    private let status: NSTextField
    private let nerpsInfo: NSTextField
    private let missionHUD: OriginalMissionMessageUI
    private let briefing: OriginalMissionBriefingUI?
    /// The same owner-owned ObjectiveText drives briefing, success and failure.
    private let objectiveAssets: GameResources
    private let objectiveConfig: LegoConfig?
    private let objectiveData: Data
    private let objectiveIdentifier: String
    private var outcomeOverlay: OriginalMissionBriefingUI?
    private let briefingAudio = OriginalMissionBriefingAudio()
    private var startBriefingAudio: (() -> String)?
    private var startup = OriginalMissionStartupGate()
    private(set) var startupStatus = "Preparing original mission briefing"
    var isBriefingActive: Bool { briefing?.isActive == true }
    var onGameplayStart: (() -> Void)?
    /// Allows the existing menu audio controller to stop the mission track.
    var onMissionOutcome: ((NativeNERPsGameState.MissionOutcome) -> Void)?
    var onStartupStatus: ((String) -> Void)?
    private let panels: OriginalMissionPanels
    private let commands: OriginalMissionCommands
    private var commandPage = OriginalMissionCommandCatalog.Page.main
    private let optionsButton = NSButton(title: "Mission options ▾", target: nil, action: nil)
    private let optionsPanel = NSVisualEffectView()
    private var toastGeneration = 0
    private let scriptButton = NSButton(checkboxWithTitle: "Run NERPs", target: nil, action: nil)
    private let diagnosticsButton = NSButton(checkboxWithTitle: "Diagnostics", target: nil, action: nil)
    private let nerpsState: NativeNERPsGameState?
    private let nerpsAudio = OriginalNERPsAudio()
    private let caveAudio = OriginalMenuAudio()
    private var startCaveAudio: (() -> Void)?
    private var nerpsTimer: Timer?
    private var scriptClock = OriginalMissionClock()
    private var nerpsHalted = false
    var originalCursor: NSCursor? {
        didSet {
            level3D.originalCursor = originalCursor
            level2D.originalCursor = originalCursor
            missionHUD.originalCursor = originalCursor
            commands.originalCursor = originalCursor
            panels.originalCursor = originalCursor
            briefing?.originalCursor = originalCursor
            outcomeOverlay?.originalCursor = originalCursor
        }
    }
    var onBack: (() -> Void)? {
        didSet {
            level3D.onExit = { [weak self] in self?.onBack?() }
            level2D.onExit = { [weak self] in self?.onBack?() }
            briefing?.onExit = { [weak self] in self?.onBack?() }
            outcomeOverlay?.onExit = { [weak self] in self?.onBack?() }
        }
    }

    init(frame: NSRect, world: LevelWorld, objects: OriginalObjectList?,
         resources: GameResources, textureSet: String?,
         nerpsState: NativeNERPsGameState? = nil, config: LegoConfig? = nil, blockSize: Double = 40,
         wadURL: URL? = nil, extraAudioRoot: URL? = nil,
         openingInput: OriginalMissionBriefingInput = OriginalMissionBriefingUI.heldInput()) throws {
        self.nerpsState = nerpsState
        let definition = try OriginalMissionBriefingDefinition(config: config, levelIdentifier: world.identifier)
        // ObjectiveText is optional in Objective_LoadLevel (568–573). Keep
        // its blank initial state and normal dismissal/latch, not a skip to
        // gameplay. A configured unreadable/malformed file is an honest error.
        let bytes = try definition.objectiveTextPath.map {
            try resources.data(at: $0, maximumBytes: OriginalMissionBriefingText.maximumFileBytes)
        } ?? Data()
        let text = try OriginalMissionBriefingText(data: bytes, levelIdentifier: world.identifier)
        self.objectiveAssets = resources
        self.objectiveConfig = config
        self.objectiveData = bytes
        self.objectiveIdentifier = world.identifier
        briefing = try OriginalMissionBriefingUI(definition: definition, text: text,
                                                resources: resources, openingInput: openingInput)
        self.nerpsInfo = NSTextField(labelWithString:
            nerpsState == nil ? "Original NERPs script unavailable" : "NERPs script loaded; preparing native callbacks")
        self.missionHUD = OriginalMissionMessageUI(resources: resources, config: config)
        self.panels = OriginalMissionPanels(resources: resources, config: config)
        self.commands = OriginalMissionCommands(resources: resources, config: config)
        self.level3D = try NativeLevel3DView(
            frame: frame, world: world, objects: objects,
            resources: resources, textureSet: textureSet, config: config, blockSize: blockSize,
            wadURL: wadURL, extraAudioRoot: extraAudioRoot)
        self.level2D = NativeLevelView(frame: frame, world: world)
        self.mode = NSSegmentedControl(labels: ["3D Terrain", "2D MAP"],
                                       trackingMode: .selectOne, target: nil, action: nil)
        self.status = NSTextField(labelWithString:
            "Original \(world.width)×\(world.height) tiles · Drag to orbit · Scroll to zoom · Click a tile")
        super.init(frame: frame)
        level3D.missionTimePaused = isBriefingActive
        level2D.missionInputBlocked = isBriefingActive
        nerpsState?.objectiveShowing = { [weak self] in
            self?.briefing?.objectiveShowing == true || self?.outcomeOverlay?.objectiveShowing == true
        }
        briefing?.onDismiss = { [weak self] in self?.dismissInitialBriefing() }
        if let briefing {
            startBriefingAudio = { [weak self] in
                self?.briefingAudio.start(definition: briefing.definition, config: config,
                    resources: resources, wadURL: wadURL, extraRoot: extraAudioRoot) ?? "Briefing speech stopped"
            }
            startupStatus = (["Original mission briefing"] + briefing.diagnostics).joined(separator: " · ")
        }
        nerpsState?.tutorialGroundValue = { [weak self] id in self?.level3D.excavationState.tutorialGroundValue(id) ?? 0 }
        nerpsState?.gotoTutorialCamera = { [weak self] id in self?.level3D.gotoTutorialCamera(id) }
        nerpsState?.cameraAtTutorial = { [weak self] id in self?.level3D.cameraAtTutorial(id) ?? 0 }
        nerpsState?.rockRaidersOnLevel = { [weak self] in self?.level3D.rockRaiderCount ?? 0 }
        // Read the actual resource state each VM tick rather than generating
        // a counter event for failed navigation or duplicated callbacks.
        nerpsState?.crystalsPickedUp = { [weak self] in
            self?.level3D.excavationState.pickedUpCount(.crystal) ?? 0
        }
        nerpsState?.crystalsCurrentlyStored = { [weak self] in
            self?.level3D.excavationState.storedCount(.crystal) ?? 0
        }
        nerpsState?.orePickedUp = { [weak self] in
            self?.level3D.excavationState.pickedUpCount(.ore) ?? 0
        }
        nerpsState?.oreCurrentlyStored = { [weak self] in
            self?.level3D.excavationState.storedCount(.ore) ?? 0
        }
        if let config, let wadURL {
            startCaveAudio = { [weak self] in
                _ = self?.caveAudio.start(config: config, resources: resources, beside: wadURL,
                    additionalAudioRoot: extraAudioRoot, sampleName: "SFX_AmbientLoop")
            }
        }
        let soundFlag = config?.valueUnderGame(["Main", "SoundOn"])?.uppercased() ?? "TRUE"
        nerpsState?.playMessageSound = { [weak self] path in
            self?.nerpsAudio.start(path: path, resources: resources, wadURL: wadURL,
                                  extraRoot: extraAudioRoot,
                                  soundEnabled: !["FALSE", "NO", "OFF", "0"].contains(soundFlag))
        }
        level2D.excavationState = level3D.excavationState
        level3D.onTerrainChanged = { [weak self] in
            self?.level2D.needsDisplay = true
            self?.refreshWallControls()
        }
        wantsLayer = true
        level2D.isHidden = true
        addSubview(level3D)
        addSubview(level2D)
        mode.selectedSegment = 0
        mode.target = self
        mode.action = #selector(changeMode(_:))
        addSubview(mode)
        status.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        status.textColor = .white
        status.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.85)
        status.drawsBackground = true
        status.lineBreakMode = .byTruncatingTail
        addSubview(status)
        nerpsInfo.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        nerpsInfo.textColor = .systemYellow
        nerpsInfo.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 0.85)
        nerpsInfo.drawsBackground = true
        nerpsInfo.lineBreakMode = .byTruncatingTail
        addSubview(nerpsInfo)
        addSubview(panels)
        panels.onCameraControl = { [weak self] vector, elapsed in
            self?.level3D.moveOverheadCamera(vector: vector, seconds: elapsed)
        }
        addSubview(missionHUD)
        addSubview(commands)
        commands.onCommand = { [weak self] action in self?.performCommand(action) }
        commands.onBack = { [weak self] in self?.returnToCommands() }
        level3D.onSelectionChanged = { [weak self] in
            guard let self else { return }
            self.nerpsState?.reportRockRaiderSelection(count: self.level3D.selectionCount)
            self.commandPage = self.level3D.isInFirstPerson ? .firstPerson : self.level3D.hasSelectedRaider ? .raider : .main
            self.refreshWallControls()
        }
        optionsPanel.material = .hudWindow
        optionsPanel.blendingMode = .withinWindow
        optionsPanel.state = .active
        optionsPanel.isHidden = true
        addSubview(optionsPanel)
        optionsButton.target = self
        optionsButton.action = #selector(toggleOptions)
        optionsButton.isHidden = !ProcessInfo.processInfo.arguments.contains("--native-diagnostics")
        addSubview(optionsButton)
        refreshWallControls()
        missionHUD.onAdvance = { [weak self] in self?.advanceTutorialMessage() }
        diagnosticsButton.target = self
        diagnosticsButton.action = #selector(toggleDiagnostics(_:))
        optionsPanel.addSubview(diagnosticsButton)
        scriptButton.state = .on
        scriptButton.isEnabled = nerpsState != nil
        scriptButton.toolTip = "Pause or resume the original mission script without resetting its registers or timers."
        scriptButton.target = self
        scriptButton.action = #selector(toggleScript(_:))
        optionsPanel.addSubview(scriptButton)
        setDiagnosticsVisible(false)
        level3D.onTileSelected = { [weak self] tile in
            if let self {
                self.commandPage = self.level3D.hasSelectedWall ? .wall :
                    (self.level3D.hasSelectedRubble ? .rubble :
                     (self.level3D.hasSelectedRaider ? .raider : .main))
                self.refreshWallControls()
            }
            self?.status.stringValue =
                "Original (\(tile.x), \(tile.y)) · \(tile.terrain.rawValue) · \(tile.excavation.rawValue) · Height \(tile.heightCode)"
        }
        level3D.onInteractionMessage = { [weak self] message in
            self?.showActionMessage(message)
        }
        // A real click on an original OL Pilot marker changes the script's
        // GetMiniFigureSelected result during the next NERPs VM tick.
        level3D.onRockRaiderSelected = { [weak self] _ in
            if let self { self.nerpsState?.reportRockRaiderSelection(count: self.level3D.selectionCount) }
        }
        if let briefing { addSubview(briefing) }
        refreshTutorialMessage()
        status.toolTip = level3D.modelDiagnostics.joined(separator: "\n")
        if let objects {
            status.stringValue = "\(objects.rockRaiders.count) Rock Raiders • \(level3D.textureSummary) • \(level3D.modelSummary) • click a Raider to select"
        } else {
            status.stringValue = "\(level3D.textureSummary) • original OL objects unavailable"
        }
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        nerpsTimer?.invalidate()
        nerpsTimer = nil
        scriptClock.reset()
        guard window != nil else {
            if startup.isAttached { endSession() }
            return
        }
        startup.attach()
        updateStartup()
        guard !startup.hasExited else { return }
        // This clock also drains the opening gesture and starts the speech in
        // missions lacking NERPs, or after a correctly halted unsupported call.
        nerpsTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0,
                                          repeats: true) { [weak self] _ in
            self?.advanceNERPs()
        }
    }

    deinit { nerpsTimer?.invalidate() }

    func endSession() {
        startup.exit()
        nerpsTimer?.invalidate()
        nerpsTimer = nil
        briefing?.cancel()
        outcomeOverlay?.cancel()
        outcomeOverlay = nil
        briefingAudio.stop()
        nerpsAudio.stop()
        caveAudio.stop()
        level3D.endSession()
        level2D.missionInputBlocked = true
        scriptClock.reset()
    }

    private func updateStartup() {
        guard startup.isAttached, !startup.hasExited else { return }
        briefing?.drainOpeningInput()
        if startup.claimSpeechStart(briefingShowing: briefing?.objectiveShowing == true) {
            startupStatus = ([startBriefingAudio?() ?? "Original briefing speech unavailable"] +
                             (briefing?.diagnostics ?? [])).joined(separator: " · ")
            onStartupStatus?(startupStatus)
        }
        if startup.claimGameplayStart(briefingActive: isBriefingActive) {
            startCaveAudio?()
            onGameplayStart?()
        }
    }

    private func dismissInitialBriefing() {
        guard startup.isAttached, !startup.hasExited else { return }
        briefingAudio.stop()
        nerpsState?.reportInitialBriefingDismissed()
        scriptClock.reset()
        level3D.missionTimePaused = false
        level2D.missionInputBlocked = false
        refreshWallControls()
        refreshTutorialMessage()
        updateStartup()
        focusActiveView()
    }

    /// Show only the source-authored result, never a fabricated victory panel.
    /// Original Objective_SetStatus ends the level and stops further normal play.
    private func showMissionOutcome(_ outcome: NativeNERPsGameState.MissionOutcome) {
        guard outcomeOverlay == nil, !startup.hasExited else { return }
        level3D.missionTimePaused = true
        level2D.missionInputBlocked = true
        caveAudio.stop()
        nerpsAudio.stop()
        onMissionOutcome?(outcome)
        scriptClock.reset()
        nerpsTimer?.invalidate()
        nerpsTimer = nil
        let phase: OriginalMissionObjectivePhase = outcome == .completed ? .completed : .failed
        do {
            let definition = try OriginalMissionBriefingDefinition(
                config: objectiveConfig, levelIdentifier: objectiveIdentifier, phase: phase)
            let text = try OriginalMissionBriefingText(
                data: objectiveData, levelIdentifier: objectiveIdentifier, phase: phase)
            let overlay = try OriginalMissionBriefingUI(
                definition: definition, text: text, resources: objectiveAssets,
                openingInput: OriginalMissionBriefingUI.heldInput())
            overlay.originalCursor = originalCursor
            overlay.onDismiss = { [weak self] in self?.onBack?() }
            overlay.onExit = { [weak self] in self?.onBack?() }
            outcomeOverlay = overlay
            overlay.frame = bounds
            addSubview(overlay)
            refreshWallControls()
            window?.makeFirstResponder(overlay)
        } catch {
            // Do not resume gameplay or claim that a malformed original result
            // was shown. Leave the mission paused with a visible diagnostic.
            nerpsHalted = true
            nerpsInfo.stringValue = "Original mission result unavailable: \(error)"
            nerpsInfo.toolTip = nerpsInfo.stringValue
            diagnosticsButton.state = .on
            setDiagnosticsVisible(true)
        }
    }

    private func advanceNERPs() {
        guard startup.isAttached, !startup.hasExited, outcomeOverlay == nil else { return }
        updateStartup()
        let elapsed = scriptClock.advance(now: ProcessInfo.processInfo.systemUptime,
                                          paused: isBriefingActive || nerpsState?.isPaused == true)
        // The launch-click drain happens before entering the original game
        // loop. Do not let !GetObjectiveShowing bypass the pending briefing.
        guard briefing?.state.permitsScriptTick != false,
              let nerpsState, !nerpsHalted, !nerpsState.isPaused else { return }
        do {
            let result = try nerpsState.tick(elapsedMilliseconds: Float(elapsed * 1000))
            if let outcome = nerpsState.missionOutcome {
                showMissionOutcome(outcome)
                return
            }
            // Original tutorial script flags now gate both actual mission views.
            let policy = nerpsState.inputPolicy
            level3D.tutorialInputPolicy = policy
            level2D.tutorialInputPolicy = policy
            refreshWallControls()
            // Original message text and one-shot acknowledgement.
            refreshTutorialMessage()
            nerpsInfo.stringValue =
                "Original NERPs: \(nerpsState.completedTicks) ticks · " +
                "\(result.functionCalls) calls this tick · tutorial flags \(nerpsState.tutorialFlags)"
        } catch {
            nerpsHalted = true
            nerpsInfo.stringValue = "NERPs halted (unsupported original call): \(error)"
            nerpsInfo.toolTip = nerpsInfo.stringValue
            diagnosticsButton.state = .on
            setDiagnosticsVisible(true)
            refreshTutorialMessage()
        }
    }

    @objc private func toggleScript(_ sender: NSButton) {
        guard let state = nerpsState else { return }
        state.isPaused = sender.state != .on
        scriptClock.reset() // Do not charge diagnostic pause time on resume.
        let policy = state.isPaused ? NativeTutorialInputPolicy.unrestricted : state.inputPolicy
        level3D.tutorialInputPolicy = policy
        level2D.tutorialInputPolicy = policy
        refreshWallControls()
        if state.isPaused {
            missionHUD.update(text: nil, canAdvance: false, hideArrow: true)
        } else { refreshTutorialMessage() }
        if nerpsHalted {
            nerpsInfo.toolTip = "The script stopped on an unsupported callback. Pausing releases tutorial input restrictions; resuming requires that callback to be implemented."
        }
        focusActiveView()
    }

    private func refreshWallControls() {
        if outcomeOverlay != nil {
            commands.isHidden = true
            panels.isHidden = true
            return
        }
        if (commandPage == .wall && !level3D.hasSelectedWall) ||
           (commandPage == .rubble && !level3D.hasSelectedRubble) {
            commandPage = level3D.hasSelectedRaider ? .raider : .main
        }
        commands.isHidden = mode.selectedSegment != 0
        panels.isHidden = mode.selectedSegment != 0
        panels.cameraPermitted = !isBriefingActive && !level3D.isInFirstPerson && level3D.tutorialInputPolicy.canMoveCamera
        let permitted = !isBriefingActive && (nerpsState == nil || nerpsState!.isPaused || nerpsState!.inputPolicy.canClickIcons)
        commands.update(page: commandPage, hasRaider: level3D.hasSelectedRaider, permitted: permitted)
    }

    private func performCommand(_ action: String) {
        guard !isBriefingActive, !startup.hasExited, outcomeOverlay == nil else { return }
        switch action {
        case "Dig":
            nerpsState?.reportDigIconClick()
            level3D.drillSelectedWall()
        case "DeselectDig": level3D.cancelSelectedOrder()
        case "ClearRubble": level3D.clearSelectedRubble()
        case "BuildBuilding":
            nerpsState?.reportBuildIconClick()
            commandPage = .buildings
        case "GotoFirstPerson": level3D.enterFirstPerson()
        case "GotoTopView": level3D.leaveFirstPerson()
        default: return
        }
        refreshWallControls()
        focusActiveView()
    }

    private func returnToCommands() {
        guard !isBriefingActive, !startup.hasExited, outcomeOverlay == nil else { return }
        nerpsState?.reportBackIconClick()
        level3D.clearSelection()
        commandPage = .main
        refreshWallControls()
        focusActiveView()
    }

    private func showActionMessage(_ message: String) {
        toastGeneration += 1
        let generation = toastGeneration
        status.stringValue = message
        status.toolTip = message
        status.isHidden = diagnosticsButton.state != .on
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.toastGeneration == generation,
                  self.diagnosticsButton.state != .on else { return }
            self.status.isHidden = true
        }
    }

    @objc private func toggleOptions() {
        optionsPanel.isHidden.toggle()
        optionsButton.title = optionsPanel.isHidden ? "Mission options ▾" : "Mission options ▴"
        if optionsPanel.isHidden { focusActiveView() }
    }

    private func refreshTutorialMessage() {
        if outcomeOverlay != nil {
            missionHUD.update(text: nil, canAdvance: false, hideArrow: true)
            return
        }
        if isBriefingActive {
            // Objective_Update displays the configured Space prompt through
            // the ordinary bottom panel; NERP messages retain precedence.
            let text = briefing?.definition.messageText(briefingActive: true,
                nerpsText: nerpsState?.messageText, messagePermit: nerpsState?.messagePermit ?? true)
            missionHUD.update(text: text, canAdvance: false, hideArrow: true)
            return
        }
        missionHUD.update(text: nerpsState?.messageText,
                          canAdvance: nerpsState?.messageNeedsAdvance ?? false,
                          hideArrow: (nerpsState?.nextArrowDisabled ?? true) ||
                                     (nerpsState?.suppressMessageArrow ?? true))
    }

    private func advanceTutorialMessage() {
        guard !isBriefingActive else { return }
        guard let state = nerpsState, state.messageNeedsAdvance,
              !state.nextArrowDisabled, !state.suppressMessageArrow else { return }
        state.advanceMessage()
        refreshTutorialMessage()
        focusActiveView()
    }

    private func setDiagnosticsVisible(_ visible: Bool) {
        level3D.showObjectMarkers = visible && ProcessInfo.processInfo.arguments.contains("--native-diagnostics")
        mode.isHidden = !visible
        status.isHidden = !visible
        nerpsInfo.isHidden = !visible
    }

    @objc private func toggleDiagnostics(_ sender: NSButton) {
        setDiagnosticsVisible(sender.state == .on)
        focusActiveView()
    }

    override func layout() {
        super.layout()
        level3D.frame = bounds
        level2D.frame = bounds
        mode.frame = NSRect(x: 174,
                            y: max(10, bounds.height - 51),
                            width: 212, height: 34)
        status.frame = NSRect(x: 12, y: 12, width: max(0, bounds.width - 150),
                              height: 26)
        nerpsInfo.frame = NSRect(x: 12, y: 42, width: max(0, bounds.width - 24),
                                height: 19)
        missionHUD.frame = bounds
        briefing?.frame = bounds
        outcomeOverlay?.frame = bounds
        panels.frame = bounds
        // A full-canvas flipped overlay shares the panels' HUD transform.
        // Surround art can extend left/up of the fixed (565,18) icon origin.
        commands.frame = bounds
        optionsButton.frame = NSRect(x: 12, y: max(0, bounds.height - 34), width: 150, height: 26)
        optionsPanel.frame = NSRect(x: 12, y: max(0, bounds.height - 106), width: 240, height: 68)
        diagnosticsButton.frame = NSRect(x: 12, y: 8, width: 210, height: 24)
        scriptButton.frame = NSRect(x: 12, y: 36, width: 210, height: 24)
        // Diagnostics sit above the message panel when explicitly enabled.
        status.frame.origin.y = 150
        nerpsInfo.frame.origin.y = 180
    }

    func focusActiveView() {
        if let outcomeOverlay, outcomeOverlay.isActive {
            window?.makeFirstResponder(outcomeOverlay)
        } else if let briefing, briefing.isActive { window?.makeFirstResponder(briefing) }
        else { window?.makeFirstResponder(mode.selectedSegment == 0 ? level3D : level2D) }
    }

    @objc private func changeMode(_ sender: NSSegmentedControl) {
        if sender.selectedSegment != 0 { level3D.leaveFirstPerson() }
        level3D.isHidden = sender.selectedSegment != 0
        level2D.isHidden = sender.selectedSegment == 0
        refreshWallControls()
        status.stringValue = sender.selectedSegment == 0 ?
            "Original 3D MAP terrain · Drag to orbit · Scroll to zoom · Click a tile" :
            "Original 2D MAP terrain · Drag to pan · Scroll to zoom · Click a tile"
        focusActiveView()
    }
}
#endif
