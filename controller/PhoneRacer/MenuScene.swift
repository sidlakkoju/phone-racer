import SceneKit
import SwiftUI
import UIKit

enum MenuBackdrop: Equatable {
    case car(file: String, paint: [Double]?)
    case track(file: String, lighting: Int, start: [Double]?, dimmed: Bool)
    case grid(track: String, lighting: Int, car: String, paints: [[Double]], layout: GridLayout)
}

struct MenuSceneView: UIViewRepresentable {
    let backdrop: MenuBackdrop
    let focusShift: CGFloat
    let fallbackCar: String?

    func makeUIView(context: Context) -> SCNView {
        context.coordinator.view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.focusShift = Float(focusShift)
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

final class MenuSceneController: NSObject, SCNSceneRendererDelegate, UIGestureRecognizerDelegate {
    let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    private let scene = SCNScene()
    private let stage = SCNNode()
    private let spinner = SCNNode()
    private let slot = SCNNode()
    private let cameraNode = SCNNode()
    private let keyLight = SCNNode()
    private let fillLight = SCNNode()
    private let studioFloor = SCNNode()
    private let shadowCatcher = SCNNode()
    private let beacon = SCNNode()
    private let gridNode = SCNNode()
    private var grid: GridLayout?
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

    override init() {
        super.init()
        view.scene = scene
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isJitteringEnabled = false
        view.delegate = self
        view.isPlaying = true

        let camera = SCNCamera()
        camera.fieldOfView = 30
        camera.zNear = 0.1
        camera.zFar = 400
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0
        camera.minimumExposure = -2
        camera.maximumExposure = 2
        camera.bloomIntensity = 0
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        scene.rootNode.addChildNode(stage)
        stage.addChildNode(spinner)
        spinner.addChildNode(slot)

        let key = SCNLight()
        key.type = .directional
        key.intensity = 900
        key.castsShadow = false
        keyLight.light = key
        keyLight.position = SCNVector3(1.5, 9, 2.5)
        keyLight.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(keyLight)

        let fill = SCNLight()
        fill.type = .directional
        fill.intensity = 250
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
        beacon.castsShadow = false
        beacon.isHidden = true
        beacon.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.35, duration: 0.9), .fadeOpacity(to: 1, duration: 0.9)])))
        scene.rootNode.addChildNode(beacon)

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
        view.isPlaying = false
        slot.childNodes.forEach { $0.removeFromParentNode() }
    }

    func show(_ backdrop: MenuBackdrop, fallbackCar: String?) {
        guard backdrop != current else { return }
        let previous = current
        current = backdrop
        if case .grid = backdrop {} else { clearGrid() }
        switch backdrop {
        case let .grid(file, lighting, carFile, paints, layout):
            dimmed = false
            let place = { [weak self] in
                guard let self else { return }
                self.grid = layout
                self.applySky(lighting)
                self.beacon.isHidden = true
                self.applyDim()
                self.placeGrid(car: carFile, paints: paints, layout: layout)
            }
            if case let .grid(oldFile, _, _, _, _) = previous, oldFile == file, currentFile == file {
                place()
                return
            }
            load(file: file, track: true) { _ in place() }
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
                    self?.applyDim()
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
                    self.attach(node, file: file, track: track)
                    ready(node)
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
            radius = max(extent * (road == nil ? 0.75 : 1.4), 40)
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
        scene.background.intensity = 1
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
        let golden = lighting == 1
        if skyImages[lighting] == nil {
            skyImages[lighting] = (Self.skyImage(golden: golden, background: false), Self.skyImage(golden: golden, background: true))
        }
        scene.lightingEnvironment.contents = skyImages[lighting]?.0
        scene.lightingEnvironment.intensity = golden ? 1.7 : 1.4
        scene.background.contents = skyImages[lighting]?.1
        scene.background.intensity = 1
        keyLight.light?.color = golden ? UIColor(red: 1, green: 0.72, blue: 0.45, alpha: 1) : UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        keyLight.light?.intensity = golden ? 2400 : 1800
        keyLight.position = golden ? SCNVector3(-300, 90, -200) : SCNVector3(200, 500, 150)
        keyLight.look(at: SCNVector3(0, 0, 0))
        fillLight.light?.intensity = golden ? 120 : 200
        scene.fogStartDistance = CGFloat(radius * 1.4)
        scene.fogEndDistance = CGFloat(radius * 6)
        scene.fogColor = golden ? UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1) : UIColor(red: 0.7, green: 0.8, blue: 0.92, alpha: 1)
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
        gridRequest += 1
        grid = nil
        gridNode.childNodes.forEach { $0.removeFromParentNode() }
        gridNode.removeFromParentNode()
        cameraNode.camera?.fieldOfView = 30
    }

    private func placeGrid(car: String, paints: [[Double]], layout: GridLayout) {
        gridRequest += 1
        let ticket = gridRequest
        ModelCache.shared.node(car) { [weak self] source in
            DispatchQueue.main.async {
                guard let self, let source, ticket == self.gridRequest, let model = self.slot.childNodes.first(where: { $0 !== self.gridNode }) else { return }
                self.gridNode.childNodes.forEach { $0.removeFromParentNode() }
                self.gridNode.position = model.position
                if self.gridNode.parent == nil { self.slot.addChildNode(self.gridNode) }
                for (k, paint) in paints.enumerated() where k < layout.slots.count {
                    let s = layout.slots[k]
                    guard s.count >= 5 else { continue }
                    let c = Self.paintableClone(source)
                    c.position = SCNVector3(Float(s[0]), Float(s[1]), Float(s[2]))
                    c.eulerAngles = SCNVector3(0, atan2(-Float(s[3]), -Float(s[4])), 0)
                    self.tuneCarMaterials(c)
                    self.applyPaint(paint, to: c)
                    self.gridNode.addChildNode(c)
                }
                self.cameraNode.camera?.fieldOfView = CGFloat(layout.fov)
                self.cameraNode.camera?.zNear = 0.1
            }
        }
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
        if !touching {
            let idle = Float(CACurrentMediaTime() - idleSince)
            let auto = autoSpeed * min(max((idle - 1.5) / 1.5, 0), 1)
            yawVelocity += (auto - yawVelocity) * min(dt * 1.8, 1)
            yaw += yawVelocity * dt
        }
        if let g = grid, isTrack, let model = slot.childNodes.first(where: { $0 !== gridNode }) {
            spinner.simdEulerAngles = .zero
            let off = SIMD3<Float>(model.simdPosition.x, 0, model.simdPosition.z)
            let look = SIMD3<Float>(Float(g.look[0]), Float(g.look[1]), Float(g.look[2])) + off
            var eye = SIMD3<Float>(Float(g.eye[0]), Float(g.eye[1]), Float(g.eye[2])) + off
            let side = simd_normalize(simd_cross(simd_normalize(look - eye), SIMD3<Float>(0, 1, 0)))
            eye -= side * sin(Float(time) * 0.15) * 0.8
            cameraNode.simdPosition = eye
            cameraNode.simdLook(at: look, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
            return
        }
        spinner.simdEulerAngles = SIMD3<Float>(0, yaw, 0)
        let distance = isTrack ? radius * zoom : radius / sin(Float(15).degreesToRadians) * 0.95 * zoom
        let p = pitch
        let eye = target + SIMD3<Float>(0, sin(p), cos(p)) * distance
        cameraNode.simdPosition = eye
        let forward = simd_normalize(target - eye)
        let right = simd_normalize(simd_cross(forward, SIMD3<Float>(0, 1, 0)))
        let up = simd_cross(right, forward)
        let aim = target - right * (focusShift * distance * 0.27) - up * (isTrack ? 0 : distance * 0.015)
        cameraNode.simdLook(at: aim, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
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
            yaw += dx * 0.009
            let lo: Float = isTrack ? 0.25 : 0.02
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
        let w: CGFloat = background ? 1024 : 1024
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

    static func skyImage(golden: Bool, background: Bool) -> UIImage {
        let w: CGFloat = 1024
        let h: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            let c = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let colors: [CGColor]
            if golden {
                colors = [UIColor(red: 0.22, green: 0.3, blue: 0.5, alpha: 1), UIColor(red: 0.95, green: 0.62, blue: 0.38, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.55, alpha: 1), UIColor(red: 0.2, green: 0.17, blue: 0.14, alpha: 1)].map(\.cgColor)
            } else {
                colors = [UIColor(red: 0.2, green: 0.42, blue: 0.78, alpha: 1), UIColor(red: 0.55, green: 0.72, blue: 0.92, alpha: 1), UIColor(red: 0.82, green: 0.88, blue: 0.95, alpha: 1), UIColor(red: 0.22, green: 0.24, blue: 0.2, alpha: 1)].map(\.cgColor)
            }
            let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.32, 0.5, 0.56])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            let sun = golden ? CGPoint(x: w * 0.12, y: h * 0.44) : CGPoint(x: w * 0.62, y: h * 0.14)
            let glow = CGGradient(colorsSpace: space, colors: [UIColor(red: 1, green: golden ? 0.85 : 0.98, blue: golden ? 0.6 : 0.9, alpha: 1).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            c.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: background ? 60 : 90, options: [])
        }
    }
}

private extension Float {
    var degreesToRadians: Float { self * .pi / 180 }
}
