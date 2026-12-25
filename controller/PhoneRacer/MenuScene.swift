import SceneKit
import SwiftUI
import UIKit

enum MenuBackdrop: Equatable {
    case car(file: String, paint: [Double]?)
    case track(file: String, lighting: Int, start: [Double]?, dimmed: Bool)
    case grid(Venue)
    case drawn(id: String, outline: [SIMD2<Double>], crossings: [TrackCrossing], lighting: Int, dimmed: Bool)
}

struct MenuSceneView: UIViewRepresentable {
    let backdrop: MenuBackdrop
    let focusShift: CGFloat
    let fallbackCar: String?
    var detail = ""
    var preview: TuningPreview?
    var hinges: [Hinge] = []
    var onPick: ((String) -> Void)?

    func makeUIView(context: Context) -> SCNView {
        context.coordinator.view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.focusShift = Float(focusShift)
        context.coordinator.onPick = onPick
        context.coordinator.focus(detail)
        context.coordinator.hinges = hinges
        context.coordinator.preview = preview
        context.coordinator.show(backdrop, fallbackCar: fallbackCar)
    }

    func makeCoordinator() -> MenuSceneController { MenuSceneController() }

    static func dismantleUIView(_ view: SCNView, coordinator: MenuSceneController) {
        coordinator.teardown()
    }
}

final class ModelCache: @unchecked Sendable {
    static let shared = ModelCache()
    private let lock = NSLock()
    private var nodes: [String: SCNNode] = [:]
    private var order: [String] = []
    private var loading: [String: [(SCNNode?) -> Void]] = [:]
    private let limit = 4
    private let queue = DispatchQueue(label: "menu.models", qos: .userInitiated)

    init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in
            self?.purge()
        }
    }

    func purge() {
        lock.lock()
        nodes.removeAll()
        order.removeAll()
        lock.unlock()
    }

    func node(_ file: String, completion: @escaping (SCNNode?) -> Void) {
        lock.lock()
        if let hit = nodes[file] {
            order.removeAll { $0 == file }
            order.append(file)
            lock.unlock()
            completion(hit)
            return
        }
        if loading[file] != nil {
            loading[file]?.append(completion)
            lock.unlock()
            return
        }
        loading[file] = [completion]
        lock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            var root: SCNNode?
            if let url = Catalog.modelURL(file), let scene = try? SCNScene(url: url, options: [.checkConsistency: false]) {
                let holder = SCNNode()
                holder.name = file
                for child in scene.rootNode.childNodes { holder.addChildNode(child) }
                root = holder
            }
            self.lock.lock()
            if let root {
                self.nodes[file] = root
                self.order.removeAll { $0 == file }
                self.order.append(file)
                while self.order.count > self.limit {
                    self.nodes.removeValue(forKey: self.order.removeFirst())
                }
            }
            let waiting = self.loading.removeValue(forKey: file) ?? []
            self.lock.unlock()
            DispatchQueue.main.async {
                for done in waiting { done(root) }
            }
        }
    }
}

/// A value the main thread sets while SceneKit's render thread reads it.
@propertyWrapper
private final class Locked<Value> {
    private let lock = NSLock()
    private var value: Value

    init(wrappedValue: Value) {
        value = wrappedValue
    }

    var wrappedValue: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            value = newValue
        }
    }
}

final class MenuSceneController: NSObject, SCNSceneRendererDelegate, UIGestureRecognizerDelegate {
    let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    private let scene = SCNScene()
    private let spinner = SCNNode()
    private let slot = SCNNode()
    private let cameraNode = SCNNode()
    private let keyLight = SCNNode()
    private let fillLight = SCNNode()
    private let studioFloor = SCNNode()
    private let shadowCatcher = SCNNode()
    private let beacon = SCNNode()
    private let gridNode = SCNNode()
    @Locked private var grid: Venue? = nil
    var onPick: ((String) -> Void)?
    @Locked private var detail = ""
    var hinges: [Hinge] = []
    var preview: TuningPreview? {
        didSet { applyPreview() }
    }
    private var firstCar: SCNNode?
    private var rig: PreviewRig?
    private var turn: Float = 0
    private var gridRequest = 0
    private var studioEnvironment: UIImage?
    private var studioBackground: UIImage?
    private var skyImages: [Int: (UIImage, UIImage)] = [:]

    private var current: MenuBackdrop?
    private var currentFile = ""
    private var request = 0
    private var isTrack = false
    private var dimmed = false

    var focusShift: Float = 0
    private var yaw: Float = 0.6
    private var yawVelocity: Float = 0
    private var pitch: Float = 0.2
    private var zoom: Float = 1
    private var pinchStart: Float = 1
    private var lastPanX: CGFloat = 0
    private var lastPanY: CGFloat = 0
    private var touching = false
    private var idleSince = CACurrentMediaTime()
    private var lastTime: TimeInterval = 0
    private var radius: Float = 3
    private var target = SIMD3<Float>(0, 0.55, 0)
    private var autoSpeed: Float = 0.18
    private var shownLook = SIMD3<Float>(0, 0.55, 0)
    private var shownDir = SIMD3<Float>(0, 0.2, 1)
    private var shownLogDistance: Float = 0
    private var shownFov: Float = 30
    private var shownFocus: Float = 0
    private var cameraPrimed = false
    private var settleUntil: TimeInterval = 0

    override init() {
        super.init()
        view.scene = scene
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 120
        view.rendersContinuously = true
        view.isJitteringEnabled = false
        view.delegate = self
        view.isPlaying = true
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true

        let camera = SCNCamera()
        camera.fieldOfView = 30
        camera.zNear = 0.1
        camera.zFar = 400
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.minimumExposure = -2
        camera.maximumExposure = 2
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        scene.rootNode.addChildNode(spinner)
        spinner.addChildNode(slot)

        let key = SCNLight()
        key.type = .directional
        key.castsShadow = false
        keyLight.light = key
        scene.rootNode.addChildNode(keyLight)

        let fill = SCNLight()
        fill.type = .directional
        fill.color = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)
        fillLight.light = fill
        fillLight.position = SCNVector3(-6, 2.5, -4)
        fillLight.look(at: SCNVector3(0, 0.5, 0))
        scene.rootNode.addChildNode(fillLight)

        let floor = SCNPlane(width: 160, height: 160)
        let floorMaterial = SCNMaterial()
        floorMaterial.lightingModel = .constant
        floorMaterial.diffuse.contents = Self.radialImage(size: 1024, inner: UIColor(white: 0.26, alpha: 1), outer: UIColor(white: 0.012, alpha: 1), falloff: 0.1)
        floorMaterial.diffuse.mipFilter = .linear
        floorMaterial.diffuse.minificationFilter = .linear
        floorMaterial.writesToDepthBuffer = true
        floor.materials = [floorMaterial]
        studioFloor.geometry = floor
        studioFloor.eulerAngles.x = -.pi / 2
        studioFloor.position.y = -0.002
        studioFloor.renderingOrder = -10
        scene.rootNode.addChildNode(studioFloor)

        let blob = SCNPlane(width: 1, height: 1)
        let blobMaterial = SCNMaterial()
        blobMaterial.lightingModel = .constant
        blobMaterial.diffuse.contents = UIColor.black
        blobMaterial.transparent.contents = Self.radialImage(size: 256, inner: UIColor(white: 0, alpha: 1), outer: UIColor(white: 1, alpha: 1), falloff: 1)
        blobMaterial.transparencyMode = .rgbZero
        blobMaterial.writesToDepthBuffer = false
        blob.materials = [blobMaterial]
        shadowCatcher.geometry = blob
        shadowCatcher.categoryBitMask = 2
        shadowCatcher.eulerAngles.x = -.pi / 2
        shadowCatcher.position.y = 0.004
        shadowCatcher.renderingOrder = -5
        shadowCatcher.opacity = 0.92

        let beam = SCNCylinder(radius: 2.5, height: 60)
        let beamMaterial = SCNMaterial()
        beamMaterial.lightingModel = .constant
        beamMaterial.diffuse.contents = UIColor(red: 1, green: 0.23, blue: 0.19, alpha: 1)
        beamMaterial.transparency = 0.55
        beamMaterial.blendMode = .add
        beamMaterial.writesToDepthBuffer = false
        beam.materials = [beamMaterial]
        beacon.geometry = beam
        beacon.pivot = SCNMatrix4MakeTranslation(0, -30, 0)
        beacon.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.35, duration: 0.9), .fadeOpacity(to: 1, duration: 0.9)])))
        scene.rootNode.addChildNode(beacon)

        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pick(_:))))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:)))
        pinch.delegate = self
        view.addGestureRecognizer(pinch)
        applyStudio()
    }

    func teardown() {
        request += 1
        clearGrid()
        view.isPlaying = false
        slot.childNodes.forEach { $0.removeFromParentNode() }
    }

    func show(_ backdrop: MenuBackdrop, fallbackCar: String?) {
        guard backdrop != current else { return }
        let previous = current
        current = backdrop
        if case .grid = backdrop {} else { clearGrid() }
        switch backdrop {
        case let .grid(venue):
            dimmed = false
            let track = venue.track
            let file = track.hasModel ? track.model : "drawn:\(track.id)"
            let place: (SCNNode) -> Void = { [weak self] model in
                guard let self else { return }
                self.applySky(venue.lighting)
                self.beacon.isHidden = true
                self.applyDim()
                self.placeGrid(venue, on: model)
            }
            if currentFile != file { clearGrid() }
            if !track.hasModel && currentFile != file {
                request += 1
                let node = Self.drawnTrack(outline: track.outline, crossings: track.crossings)
                attach(node, file: file, track: true)
                place(node)
            } else {
                load(file: file, track: true, ready: place)
            }
        case let .car(file, paint):
            if case let .car(oldFile, _) = previous, oldFile == file, currentFile == file {
                applyPaint(paint)
                return
            }
            load(file: file, track: false) { [weak self] node in
                guard let self else { return }
                self.applyStudio()
                self.applyPaint(paint, to: node)
            }
        case let .drawn(id, outline, crossings, lighting, dim):
            dimmed = dim
            let key = "drawn:\(id):\(outline.count):\(outline.first.map { "\($0.x),\($0.y)" } ?? "")"
            if currentFile == key {
                applySky(lighting)
                placeBeacon(Self.drawnStart(outline))
                applyDim()
                return
            }
            request += 1
            let ticket = request
            let node = Self.drawnTrack(outline: outline, crossings: crossings)
            view.prepare([node]) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, ticket == self.request else { return }
                    self.attach(node, file: key, track: true)
                    self.applySky(lighting)
                    self.placeBeacon(Self.drawnStart(outline))
                    self.applyDim()
                }
            }
        case let .track(file, lighting, start, dim):
            dimmed = dim
            if case let .track(oldFile, _, _, _) = previous, oldFile == file, currentFile == file {
                applySky(lighting)
                placeBeacon(start)
                applyDim()
                return
            }
            if Catalog.modelURL(file) == nil, let fallbackCar {
                load(file: fallbackCar, track: false) { [weak self] _ in
                    self?.applyStudio()
                }
                return
            }
            load(file: file, track: true) { [weak self] _ in
                guard let self else { return }
                self.applySky(lighting)
                self.placeBeacon(start)
                self.applyDim()
            }
        }
    }

    private func load(file: String, track: Bool, ready: @escaping (SCNNode) -> Void) {
        request += 1
        let ticket = request
        if file == currentFile, let node = slot.childNodes.first {
            isTrack = track
            ready(node)
            return
        }
        ModelCache.shared.node(file) { [weak self] node in
            guard let self, ticket == self.request else { return }
            guard let node else {
                self.slot.childNodes.forEach { $0.removeFromParentNode() }
                self.currentFile = ""
                return
            }
            self.view.prepare([node]) { _ in
                DispatchQueue.main.async {
                    guard ticket == self.request else { return }
                    let instance = track ? node.clone() : Self.paintableClone(node)
                    self.attach(instance, file: file, track: track)
                    ready(instance)
                }
            }
        }
    }

    private func attach(_ node: SCNNode, file: String, track: Bool) {
        let switchingKind = track != isTrack || currentFile.isEmpty
        slot.childNodes.forEach { $0.removeFromParentNode() }
        node.removeFromParentNode()
        node.position = SCNVector3Zero
        let (lo, hi) = node.boundingBox
        let lower = SIMD3<Float>(Float(lo.x), Float(lo.y), Float(lo.z))
        let upper = SIMD3<Float>(Float(hi.x), Float(hi.y), Float(hi.z))
        let center = (lower + upper) / 2
        let size = upper - lower
        isTrack = track
        if track {
            let road = Self.bounds(of: node) { ($0.name ?? "").lowercased().hasPrefix("road") }
            let focus = road ?? (lower, upper)
            let focusCenter = (focus.0 + focus.1) / 2
            let focusSize = focus.1 - focus.0
            node.position = SCNVector3(-focusCenter.x, 0, -focusCenter.z)
            let extent = max(focusSize.x, focusSize.z)
            radius = max(extent * (road == nil ? 0.75 : (file.hasPrefix("drawn:") ? 2.1 : 1.4)), 40)
            target = SIMD3<Float>(0, 0, 0)
            autoSpeed = 0.05
            if switchingKind {
                pitch = 0.78
                zoom = 1
            }
        } else {
            node.position = SCNVector3(-center.x, -lower.y, -center.z)
            radius = max(simd_length(size) * 0.5, 1)
            target = SIMD3<Float>(0, size.y * 0.4, 0)
            autoSpeed = 0.18
            if switchingKind {
                pitch = 0.2
                zoom = 1
            }
            tuneCarMaterials(node)
            shadowCatcher.removeFromParentNode()
            shadowCatcher.scale = SCNVector3(size.x * 1.45, size.z * 1.22, 1)
            spinner.addChildNode(shadowCatcher)
        }
        let camera = cameraNode.camera
        camera?.zFar = track ? Double(radius * 12) : 120
        camera?.zNear = track ? 1 : 0.05
        settleUntil = CACurrentMediaTime() + 2.2
        node.opacity = 0
        slot.addChildNode(node)
        node.runAction(.fadeIn(duration: 0.25))
        currentFile = file
        studioFloor.isHidden = track
        shadowCatcher.isHidden = track
    }

    private static func bounds(of root: SCNNode, where match: (SCNNode) -> Bool) -> (SIMD3<Float>, SIMD3<Float>)? {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var found = false
        root.enumerateHierarchy { n, _ in
            guard n.geometry != nil, match(n) else { return }
            let (a, b) = n.boundingBox
            for x in [a.x, b.x] {
                for y in [a.y, b.y] {
                    for z in [a.z, b.z] {
                        let p = root.convertPosition(SCNVector3(x, y, z), from: n)
                        let v = SIMD3<Float>(Float(p.x), Float(p.y), Float(p.z))
                        lo = simd_min(lo, v)
                        hi = simd_max(hi, v)
                    }
                }
            }
            found = true
        }
        return found ? (lo, hi) : nil
    }

    private func tuneCarMaterials(_ node: SCNNode) {
        node.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] {
                let name = (m.name ?? "").lowercased()
                if name.hasPrefix("glass") || name == "lens" {
                    m.transparencyMode = .dualLayer
                    m.blendMode = .alpha
                    m.isDoubleSided = false
                    m.writesToDepthBuffer = false
                }
            }
        }
    }

    private func applyPaint(_ rgb: [Double]?, to node: SCNNode? = nil) {
        guard let rgb, rgb.count >= 3, let root = node ?? slot.childNodes.first else { return }
        let color = UIColor(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
        root.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where (m.name ?? "").lowercased().hasPrefix("paint") {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.3
                m.lightingModel = .physicallyBased
                m.diffuse.contents = color
                m.metalness.contents = 0.45
                m.roughness.contents = 0.28
                m.clearCoat.contents = 1.0
                m.clearCoatRoughness.contents = 0.04
                SCNTransaction.commit()
            }
        }
    }

    private func applyStudio() {
        if studioEnvironment == nil {
            studioEnvironment = Self.studioImage(background: false)
            studioBackground = Self.studioImage(background: true)
        }
        scene.lightingEnvironment.contents = studioEnvironment
        scene.lightingEnvironment.intensity = 2.2
        scene.background.contents = studioBackground
        scene.fogDensityExponent = 0
        scene.fogEndDistance = 0
        scene.fogStartDistance = 0
        keyLight.light?.color = UIColor.white
        keyLight.light?.intensity = 900
        keyLight.position = SCNVector3(1.5, 9, 2.5)
        keyLight.look(at: SCNVector3(0, 0, 0))
        fillLight.light?.intensity = 250
        beacon.isHidden = true
        dimmed = false
        applyDim()
    }

    private func applySky(_ lighting: Int) {
        let preset = min(max(lighting, 0), 2)
        if skyImages[preset] == nil {
            skyImages[preset] = (Self.skyImage(preset: preset, background: false), Self.skyImage(preset: preset, background: true))
        }
        scene.lightingEnvironment.contents = skyImages[preset]?.0
        scene.background.contents = skyImages[preset]?.1
        switch preset {
        case 1:
            scene.lightingEnvironment.intensity = 1.7
            keyLight.light?.color = UIColor(red: 1, green: 0.72, blue: 0.45, alpha: 1)
            keyLight.light?.intensity = 2400
            keyLight.position = SCNVector3(-300, 90, -200)
            fillLight.light?.intensity = 120
            scene.fogColor = UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1)
        case 2:
            scene.lightingEnvironment.intensity = 0.55
            keyLight.light?.color = UIColor(red: 0.62, green: 0.72, blue: 1, alpha: 1)
            keyLight.light?.intensity = 520
            keyLight.position = SCNVector3(-220, 380, 160)
            fillLight.light?.intensity = 240
            scene.fogColor = UIColor(red: 0.03, green: 0.045, blue: 0.09, alpha: 1)
        default:
            scene.lightingEnvironment.intensity = 1.4
            keyLight.light?.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
            keyLight.light?.intensity = 1800
            keyLight.position = SCNVector3(200, 500, 150)
            fillLight.light?.intensity = 200
            scene.fogColor = UIColor(red: 0.7, green: 0.8, blue: 0.92, alpha: 1)
        }
        keyLight.look(at: SCNVector3(0, 0, 0))
        scene.fogStartDistance = CGFloat(radius * (preset == 2 ? 1.1 : 1.4))
        scene.fogEndDistance = CGFloat(radius * (preset == 2 ? 4.5 : 6))
        scene.fogDensityExponent = 1.4
    }

    private func applyDim() {
        let camera = cameraNode.camera
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.35
        camera?.exposureOffset = dimmed ? -1.1 : 0
        camera?.saturation = dimmed ? 0.75 : 1
        SCNTransaction.commit()
    }

    private func clearGrid() {
        firstCar = nil
        rig = nil
        gridRequest += 1
        let had = grid != nil
        grid = nil
        gridNode.childNodes.forEach { $0.removeFromParentNode() }
        gridNode.removeFromParentNode()
        if had { settleUntil = CACurrentMediaTime() + 1.6 }
    }

    func focus(_ field: String) {
        guard field != detail else { return }
        detail = field
        turn = 0
        zoom = 1
        pitch = 0.22
    }

    @objc private func pick(_ gesture: UITapGestureRecognizer) {
        guard let grid, let onPick else { return }
        for hit in view.hitTest(gesture.location(in: view), options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .categoryBitMask: 1]) {
            var root = hit.node
            while let parent = root.parent, parent !== gridNode { root = parent }
            guard root.parent === gridNode, let id = root.name else { continue }
            if grid.view == .lineup { onPick(id); return }
            let p = root.convertPosition(hit.worldCoordinates, from: nil)
            if abs(p.x) > 0.65 && p.y < 0.75 {
                onPick(p.z > 0 ? "rear_steer_low" : "max_steer_deg")
            } else if p.z > 0.7 {
                onPick(p.y < 0.55 && id == "roadster" ? "fan_downforce" : "downforce_rear")
            } else {
                onPick(p.z < -0.55 ? "downforce_front" : "spring_front")
            }
            return
        }
    }

    private func placeGrid(_ venue: Venue, on model: SCNNode) {
        let old = grid
        if old?.track.id != venue.track.id || old?.view != venue.view || old?.focus != venue.focus {
            turn = 0
            zoom = 1
            pitch = 0.22
            if old?.track.id != venue.track.id || old?.view != venue.view { cameraPrimed = false }
        }
        grid = venue
        cameraNode.camera?.zNear = 0.08
        if old?.cars == venue.cars && old?.layout == venue.layout && gridNode.parent != nil { return }
        firstCar = nil
        rig = nil
        gridRequest += 1
        let ticket = gridRequest
        gridNode.childNodes.forEach { $0.removeFromParentNode() }
        gridNode.position = model.position
        if gridNode.parent == nil { slot.addChildNode(gridNode) }
        for (k, car) in venue.cars.enumerated() {
            guard let s = venue.slot(k) else { continue }
            ModelCache.shared.node(car.file) { [weak self] source in
                guard let self, let source, ticket == self.gridRequest else { return }
                let c = Self.paintableClone(source)
                c.name = car.id
                c.position = SCNVector3(Float(s[0]), Float(s[1]), Float(s[2]))
                c.eulerAngles.y = atan2(-Float(s[3]), -Float(s[4]))
                self.tuneCarMaterials(c)
                self.applyPaint(car.paint, to: c)
                let shadow = self.shadowCatcher.clone()
                shadow.isHidden = false
                shadow.scale = SCNVector3(2.9, 5.9, 1)
                shadow.position.y = 0.035
                c.addChildNode(shadow)
                self.gridNode.addChildNode(c)
                if k == 0 {
                    self.firstCar = c
                    self.applyPreview()
                }
            }
        }
    }

    // The car and the selected tuning row can arrive in either order.
    private func applyPreview() {
        guard let preview, let firstCar else { return }
        if rig == nil { rig = PreviewRig(car: firstCar, hinges: hinges) }
        rig?.apply(preview)
    }

    private static func paintableClone(_ source: SCNNode) -> SCNNode {
        let c = source.clone()
        c.enumerateHierarchy { n, _ in
            guard let g = n.geometry, g.materials.contains(where: { ($0.name ?? "").lowercased().hasPrefix("paint") }),
                  let copy = g.copy() as? SCNGeometry else { return }
            copy.materials = g.materials.map { m in
                (m.name ?? "").lowercased().hasPrefix("paint") ? (m.copy() as? SCNMaterial ?? m) : m
            }
            n.geometry = copy
        }
        return c
    }

    private func placeBeacon(_ start: [Double]?) {
        guard isTrack, let start, start.count >= 3, let model = slot.childNodes.first else {
            beacon.isHidden = true
            return
        }
        beacon.removeFromParentNode()
        spinner.addChildNode(beacon)
        beacon.position = SCNVector3(Float(start[0]) + model.position.x, Float(start[1]), Float(start[2]) + model.position.z)
        beacon.scale = SCNVector3(radius / 400, 1, radius / 400)
        beacon.isHidden = false
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = Float(lastTime == 0 ? 0 : min(time - lastTime, 0.1))
        lastTime = time
        if !touching && grid == nil {
            let idle = Float(CACurrentMediaTime() - idleSince)
            let auto = autoSpeed * min(max((idle - 1.5) / 1.5, 0), 1)
            yawVelocity += (auto - yawVelocity) * min(dt * 1.8, 1)
            yaw += yawVelocity * dt
        }
        spinner.simdEulerAngles = SIMD3<Float>(0, yaw, 0)
        shownFocus += (focusShift - shownFocus) * (1 - exp(-dt * 5))
        let wantEye: SIMD3<Float>
        let wantLook: SIMD3<Float>
        let wantFov: Float
        if let grid, isTrack, let s = grid.slot(grid.focus) {
            let pose = grid.camera(slot: s, turn: turn, pitch: pitch, zoom: zoom, detail: detail)
            let world = gridNode.simdWorldTransform
            let side = simd_normalize(simd_cross(pose.look - pose.eye, SIMD3<Float>(0, 1, 0)))
            let offset = side * (shownFocus * simd_distance(pose.eye, pose.look) * 0.29)
            wantEye = Self.apply(world, pose.eye - offset)
            wantLook = Self.apply(world, pose.look - offset)
            wantFov = pose.fov
        } else {
            let distance = isTrack ? radius * zoom : radius / sin(Float(15).degreesToRadians) * 0.95 * zoom
            let p = pitch
            let eye = target + SIMD3<Float>(0, sin(p), cos(p)) * distance
            let forward = simd_normalize(target - eye)
            let right = simd_normalize(simd_cross(forward, SIMD3<Float>(0, 1, 0)))
            let up = simd_cross(right, forward)
            wantEye = eye
            wantLook = target - right * (shownFocus * distance * 0.27) - up * (isTrack ? 0 : distance * 0.015)
            wantFov = 30
        }
        let wantOffset = wantEye - wantLook
        let wantDistance = max(simd_length(wantOffset), 0.01)
        let wantDir = wantOffset / wantDistance
        if !cameraPrimed || dt == 0 {
            shownLook = wantLook
            shownDir = wantDir
            shownLogDistance = log(wantDistance)
            shownFov = wantFov
            cameraPrimed = true
        } else {
            let settling = CACurrentMediaTime() < settleUntil && !touching
            let k = 1 - exp(-dt * (settling ? 2.6 : 18))
            shownLook += (wantLook - shownLook) * k
            let blended = shownDir + (wantDir - shownDir) * k
            shownDir = simd_length(blended) > 1e-4 ? simd_normalize(blended) : wantDir
            shownLogDistance += (log(wantDistance) - shownLogDistance) * k
            shownFov += (wantFov - shownFov) * k
        }
        cameraNode.camera?.fieldOfView = CGFloat(shownFov)
        cameraNode.simdPosition = shownLook + shownDir * exp(shownLogDistance)
        cameraNode.simdLook(at: shownLook, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
    }

    private static func apply(_ m: simd_float4x4, _ p: SIMD3<Float>) -> SIMD3<Float> {
        let v = m * SIMD4<Float>(p.x, p.y, p.z, 1)
        return SIMD3<Float>(v.x, v.y, v.z)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: view)
        switch g.state {
        case .began:
            touching = true
            lastPanX = t.x
            lastPanY = t.y
        case .changed:
            let dx = Float(t.x - lastPanX)
            let dy = Float(t.y - lastPanY)
            lastPanX = t.x
            lastPanY = t.y
            if grid != nil { turn += dx * 0.009 } else { yaw += dx * 0.009 }
            let lo: Float = isTrack && grid == nil ? 0.25 : 0.02
            let hi: Float = isTrack ? 1.35 : 0.75
            pitch = min(max(pitch + dy * 0.004, lo), hi)
        default:
            touching = false
            idleSince = CACurrentMediaTime()
            yawVelocity = max(min(Float(g.velocity(in: view).x) * 0.009, 6), -6)
        }
    }

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began:
            pinchStart = zoom
            touching = true
        case .changed:
            let lo: Float = isTrack ? 0.35 : 0.55
            let hi: Float = isTrack ? 1.8 : 1.7
            zoom = min(max(pinchStart / Float(max(g.scale, 0.01)), lo), hi)
        default:
            touching = false
            idleSince = CACurrentMediaTime()
        }
    }

    static func radialImage(size: Int, inner: UIColor, outer: UIColor, falloff: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { ctx in
            let c = ctx.cgContext
            outer.setFill()
            c.fill(CGRect(x: 0, y: 0, width: size, height: size))
            let colors = [inner.cgColor, outer.cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            let mid = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
            c.drawRadialGradient(gradient, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: CGFloat(size) / 2 * falloff, options: [.drawsAfterEndLocation])
        }
    }

    static func studioImage(background: Bool) -> UIImage {
        let w: CGFloat = 1024
        let h: CGFloat = w / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            let c = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let top = UIColor(white: background ? 0.012 : 0.08, alpha: 1).cgColor
            let horizon = UIColor(white: background ? 0.014 : 0.3, alpha: 1).cgColor
            let ground = UIColor(white: background ? 0.012 : 0.05, alpha: 1).cgColor
            let g = CGGradient(colorsSpace: space, colors: [top, horizon, ground] as CFArray, locations: [0, 0.5, 0.56])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            guard !background else { return }
            UIColor(white: 1, alpha: 1).setFill()
            c.fill(CGRect(x: w * 0.3, y: h * 0.02, width: w * 0.4, height: h * 0.12))
            UIColor(white: 0.85, alpha: 1).setFill()
            c.fill(CGRect(x: w * 0.06, y: h * 0.28, width: w * 0.035, height: h * 0.2))
            c.fill(CGRect(x: w * 0.56, y: h * 0.28, width: w * 0.035, height: h * 0.2))
            UIColor(red: 1, green: 0.85, blue: 0.7, alpha: 1).setFill()
            c.fill(CGRect(x: w * 0.3, y: h * 0.33, width: w * 0.12, height: h * 0.1))
            UIColor(red: 0.7, green: 0.82, blue: 1, alpha: 1).setFill()
            c.fill(CGRect(x: w * 0.8, y: h * 0.3, width: w * 0.12, height: h * 0.14))
        }
    }

    static func skyImage(preset: Int, background: Bool) -> UIImage {
        let w: CGFloat = 1024
        let h: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            let c = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let colors: [CGColor]
            switch preset {
            case 1:
                colors = [UIColor(red: 0.22, green: 0.3, blue: 0.5, alpha: 1), UIColor(red: 0.95, green: 0.62, blue: 0.38, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.55, alpha: 1), UIColor(red: 0.2, green: 0.17, blue: 0.14, alpha: 1)].map(\.cgColor)
            case 2:
                colors = [UIColor(red: 0.008, green: 0.012, blue: 0.035, alpha: 1), UIColor(red: 0.025, green: 0.04, blue: 0.09, alpha: 1), UIColor(red: 0.07, green: 0.09, blue: 0.16, alpha: 1), UIColor(red: 0.012, green: 0.014, blue: 0.02, alpha: 1)].map(\.cgColor)
            default:
                colors = [UIColor(red: 0.2, green: 0.42, blue: 0.78, alpha: 1), UIColor(red: 0.55, green: 0.72, blue: 0.92, alpha: 1), UIColor(red: 0.82, green: 0.88, blue: 0.95, alpha: 1), UIColor(red: 0.22, green: 0.24, blue: 0.2, alpha: 1)].map(\.cgColor)
            }
            let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.32, 0.5, 0.56])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            if preset == 2 {
                if background {
                    var rng = SplitMix(seed: 7)
                    for _ in 0..<700 {
                        let x = CGFloat(rng.next()) * w
                        let y = pow(CGFloat(rng.next()), 1.4) * h * 0.48
                        let r = CGFloat(rng.next()) < 0.06 ? 1.3 : 0.7
                        let a = 0.35 + CGFloat(rng.next()) * 0.6
                        UIColor(red: 0.85, green: 0.9, blue: 1, alpha: a).setFill()
                        c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    }
                }
                let moon = CGPoint(x: w * 0.7, y: h * 0.17)
                let glow = CGGradient(colorsSpace: space, colors: [UIColor(red: 0.75, green: 0.82, blue: 1, alpha: 0.5).cgColor, UIColor(red: 0.4, green: 0.5, blue: 0.8, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
                c.drawRadialGradient(glow, startCenter: moon, startRadius: 0, endCenter: moon, endRadius: background ? 70 : 110, options: [])
                UIColor(red: 0.93, green: 0.95, blue: 1, alpha: 1).setFill()
                c.fillEllipse(in: CGRect(x: moon.x - 9, y: moon.y - 9, width: 18, height: 18))
                let haze = CGGradient(colorsSpace: space, colors: [UIColor(red: 0.12, green: 0.16, blue: 0.28, alpha: 0).cgColor, UIColor(red: 0.16, green: 0.2, blue: 0.32, alpha: 0.55).cgColor] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(haze, start: CGPoint(x: 0, y: h * 0.36), end: CGPoint(x: 0, y: h * 0.5), options: [])
                return
            }
            let golden = preset == 1
            let sun = golden ? CGPoint(x: w * 0.12, y: h * 0.44) : CGPoint(x: w * 0.62, y: h * 0.14)
            let glow = CGGradient(colorsSpace: space, colors: [UIColor(red: 1, green: golden ? 0.85 : 0.98, blue: golden ? 0.6 : 0.9, alpha: 1).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            c.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: background ? 60 : 90, options: [])
        }
    }

    static func drawnStart(_ outline: [SIMD2<Double>]) -> [Double]? {
        outline.first.map { [$0.x, 0, $0.y] }
    }

    static func smoothLoop(_ points: [SIMD2<Double>], perSegment: Int) -> [SIMD2<Double>] {
        let n = points.count
        guard n >= 3 else { return points }
        var out: [SIMD2<Double>] = []
        out.reserveCapacity(n * perSegment)
        for i in 0..<n {
            let p0 = points[(i - 1 + n) % n]
            let p1 = points[i]
            let p2 = points[(i + 1) % n]
            let p3 = points[(i + 2) % n]
            for k in 0..<perSegment {
                let t = Double(k) / Double(perSegment)
                let t2 = t * t
                let t3 = t2 * t
                let a = 2.0 * p1
                let b = (p2 - p0) * t
                let c = (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                let d = (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3
                out.append(0.5 * (a + b + c + d))
            }
        }
        return out
    }

    static func drawnLift(_ path: [SIMD2<Double>], crossings: [TrackCrossing]) -> [Double] {
        var lift = [Double](repeating: 0, count: path.count)
        let n = path.count
        guard n > 3 else { return lift }
        for cross in crossings {
            let c = SIMD2(cross.x, cross.y)
            var best: [(Int, Double)] = []
            for (i, p) in path.enumerated() {
                let d = simd_distance(p, c)
                if d < 40 { best.append((i, d)) }
            }
            best.sort { $0.1 < $1.1 }
            guard let first = best.first else { continue }
            guard let second = best.first(where: { abs($0.0 - first.0) > n / 8 && n - abs($0.0 - first.0) > n / 8 }) else { continue }
            let upper = max(first.0, second.0)
            let height = cross.tunnel ? 0.0 : 7.0
            let lower = min(first.0, second.0)
            let dip = cross.tunnel ? -6.0 : 0.0
            for (center, amount) in [(upper, height), (lower, dip)] where amount != 0 {
                for j in 0..<n {
                    var d = Double(abs(j - center))
                    d = min(d, Double(n) - d)
                    let span = Double(n) / 14
                    if d < span {
                        let s = 0.5 + 0.5 * cos(.pi * d / span)
                        lift[j] += amount * s
                    }
                }
            }
        }
        return lift
    }

    static func drawnTrack(outline: [SIMD2<Double>], crossings: [TrackCrossing]) -> SCNNode {
        let root = SCNNode()
        let path = smoothLoop(outline, perSegment: 6)
        let lift = drawnLift(path, crossings: crossings)
        let n = path.count
        var lo = path.first ?? .zero
        var hi = lo
        for p in path {
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        let mid = (lo + hi) / 2
        let extent = max(hi.x - lo.x, hi.y - lo.y)

        func ribbon(width: Double, raise: Double, color: UIColor, name: String, emission: UIColor? = nil) -> SCNNode {
            var verts: [SCNVector3] = []
            var normals: [SCNVector3] = []
            var idx: [Int32] = []
            for i in 0...n {
                let k = i % n
                let a = path[(k - 1 + n) % n]
                let b = path[(k + 1) % n]
                let t = simd_normalize(b - a)
                let side = SIMD2(-t.y, t.x) * width / 2
                let p = path[k]
                let y = Float(lift[k] + raise)
                verts.append(SCNVector3(Float(p.x + side.x), y, Float(p.y + side.y)))
                verts.append(SCNVector3(Float(p.x - side.x), y, Float(p.y - side.y)))
                normals.append(SCNVector3(0, 1, 0))
                normals.append(SCNVector3(0, 1, 0))
                if i < n {
                    let v = Int32(i * 2)
                    idx += [v, v + 2, v + 1, v + 1, v + 2, v + 3]
                }
            }
            let geo = SCNGeometry(
                sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: normals)],
                elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)]
            )
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = color
            m.roughness.contents = 0.85
            m.metalness.contents = 0
            m.isDoubleSided = true
            if let emission { m.emission.contents = emission }
            geo.materials = [m]
            let node = SCNNode(geometry: geo)
            node.name = name
            return node
        }

        let ground = SCNPlane(width: CGFloat(extent * 3 + 400), height: CGFloat(extent * 3 + 400))
        let gm = SCNMaterial()
        gm.lightingModel = .physicallyBased
        gm.diffuse.contents = MenuSceneController.radialImage(size: 512, inner: UIColor(red: 0.3, green: 0.42, blue: 0.2, alpha: 1), outer: UIColor(red: 0.16, green: 0.24, blue: 0.12, alpha: 1), falloff: 0.9)
        gm.roughness.contents = 1
        ground.materials = [gm]
        let groundNode = SCNNode(geometry: ground)
        groundNode.eulerAngles.x = -.pi / 2
        groundNode.position = SCNVector3(Float(mid.x), -0.05, Float(mid.y))
        root.addChildNode(groundNode)

        let scale = max(1, extent / 600)
        root.addChildNode(ribbon(width: 26 * scale, raise: 0.02, color: UIColor(red: 0.62, green: 0.58, blue: 0.5, alpha: 1), name: "verge"))
        root.addChildNode(ribbon(width: 18 * scale, raise: 0.06, color: UIColor(white: 0.26, alpha: 1), name: "road", emission: UIColor(white: 0.035, alpha: 1)))
        let line = ribbon(width: 0.16 * scale, raise: 0.09, color: UIColor(white: 0.92, alpha: 1), name: "line", emission: UIColor(white: 0.25, alpha: 1))
        root.addChildNode(line)

        for i in stride(from: 0, to: n, by: 2) where lift[i] > 1.5 {
            let p = path[i]
            let h = CGFloat(lift[i])
            let pier = SCNBox(width: 2.2, height: h, length: 2.2, chamferRadius: 0)
            let pm = SCNMaterial()
            pm.lightingModel = .physicallyBased
            pm.diffuse.contents = UIColor(white: 0.55, alpha: 1)
            pm.roughness.contents = 0.9
            pier.materials = [pm]
            let node = SCNNode(geometry: pier)
            node.position = SCNVector3(Float(p.x), Float(h / 2), Float(p.y))
            root.addChildNode(node)
        }

        if path.count >= 2 {
            let a = path[0]
            let b = path[1]
            let t = simd_normalize(b - a)
            let start = SCNBox(width: CGFloat(18 * scale), height: 0.05, length: CGFloat(0.35 * scale), chamferRadius: 0)
            let sm = SCNMaterial()
            sm.lightingModel = .constant
            sm.diffuse.contents = UIColor.white
            start.materials = [sm]
            let node = SCNNode(geometry: start)
            node.position = SCNVector3(Float(a.x), Float(lift[0] + 0.1), Float(a.y))
            node.eulerAngles.y = Float(atan2(t.x, t.y))
            root.addChildNode(node)
        }
        return root
    }
}

private struct SplitMix {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

private extension Float {
    var degreesToRadians: Float { self * .pi / 180 }
}
