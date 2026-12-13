import SceneKit

struct Hinge: Decodable, Equatable {
    let name: String
    let group: String
    let low, high, start: Float
    let axis: [Float]
}

struct TuningPreview: Equatable {
    let field: String
    let value: Float
    let limit: Float
    let replay: Int

    init(_ row: TuningRow, replay: Int) {
        field = row.name
        value = Float(row.value)
        limit = Float(row.max)
        self.replay = replay
    }

    var group: String {
        switch field {
        case "downforce_front": "flap"
        case "downforce_rear": "wing"
        case "fan_downforce": "fans"
        default: ""
        }
    }
}

// Only manipulate the display clone. USDZ node transforms are in Blender's
// local Z-up coordinates, under the file's Y-up conversion at the root.
final class PreviewRig {
    private var joints: [(SCNNode, simd_quatf, Hinge)] = []
    private var fans: [SCNNode] = []
    private var last: TuningPreview?

    init(car: SCNNode, hinges: [Hinge]) {
        for h in hinges where h.axis.count == 3 {
            if let node = car.childNode(withName: h.name, recursively: true) {
                joints.append((node, node.simdOrientation, h))
            }
        }
        for end in ["f", "r"] {
            for side in ["l", "r"] {
                if let wheel = car.childNode(withName: "wheel_\(end)\(side)", recursively: true)?.parent?.parent {
                    let joint = Hinge(name: "wheel", group: end, low: 0, high: 0, start: 0, axis: [0, 0, 1])
                    joints.append((wheel, wheel.simdOrientation, joint))
                }
            }
        }
        fans = (1...4).compactMap { car.childNode(withName: "fan_\($0)", recursively: true) }
    }

    func apply(_ preview: TuningPreview) {
        guard preview != last else { return }
        let replay = last?.field != preview.field || last?.replay != preview.replay
        last = preview
        let travel = sqrt(max(0, min(1, preview.value / max(1, preview.limit))))
        for (node, rest, h) in joints {
            var angle: Float = 0
            var initial: Float = 0
            if h.group == "f" && ["max_steer_deg", "high_speed_steer_deg"].contains(preview.field) {
                angle = -preview.value * .pi / 180
            } else if h.group == "r" && preview.field.hasPrefix("rear_steer_") {
                angle = -preview.value * 6.5 * .pi / 180
            } else if h.group == preview.group || (h.group == "aero" && ["wing", "flap"].contains(preview.group)) {
                let t = max(0, (travel - h.start) / max(0.001, 1 - h.start))
                initial = h.low
                angle = h.low + (h.high - h.low) * (h.start > 0 ? t*t*(3-2*t) : t)
            }
            let axis = SIMD3(h.axis[0], h.axis[1], h.axis[2])
            node.removeAction(forKey: "preview")
            let from = replay ? rest * simd_quatf(angle: initial, axis: axis) : node.simdOrientation
            let to = rest * simd_quatf(angle: angle, axis: axis)
            let duration = replay ? 0.65 : 0.09
            let change = SCNAction.customAction(duration: duration) { part, elapsed in
                part.simdOrientation = simd_slerp(from, to, min(1, Float(elapsed) / Float(duration)))
            }
            node.runAction(change, forKey: "preview")
        }
        for fan in fans {
            fan.removeAction(forKey: "spin")
            if preview.group == "fans" && travel > 0 {
                let spin = SCNAction.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 0.25 / Double(travel))
                fan.runAction(.repeatForever(spin), forKey: "spin")
            }
        }
    }
}
