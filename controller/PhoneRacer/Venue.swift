import simd

struct GridCar: Equatable {
    let id: String
    let file: String
    let paint: [Double]?
}

enum GridView: Equatable {
    case orbit, lineup, race
}

struct Venue: Equatable {
    let track: CatalogTrack
    let layout: GridLayout
    let cars: [GridCar]
    let view: GridView
    let lighting: Int
    let focus: Int
}

extension MenuStore {
    func venue(lineup: Bool = false, inspecting: Bool = false, liveCar: CatalogCar? = nil) -> MenuBackdrop {
        guard let car = liveCar ?? car else { return .car(file: "car_\(state.car).usdz", paint: paintRGB) }
        let player = GridCar(id: car.id, file: car.model, paint: car.id == state.car ? paintRGB : car.paints.first?.rgb)
        guard let track = track ?? catalog.tracks.first, let layout = track.startingGrid(runway: state.mode == "topspeed"),
              !layout.slots.isEmpty else { return .car(file: car.model, paint: paintRGB) }
        var cars = [player]
        var view = GridView.orbit
        if !inspecting && state.screen == "car" {
            cars = catalog.cars.filter(\.available).map {
                $0.id == car.id ? player : GridCar(id: $0.id, file: $0.model, paint: $0.paints.first?.rgb)
            }
            view = lineup ? .lineup : .orbit
        } else if !inspecting && state.screen == "mode" && state.mode == "race" {
            cars += gridPaints.dropFirst().map { GridCar(id: car.id, file: car.model, paint: $0) }
            view = .race
        }
        let focus = view == .orbit ? cars.firstIndex(of: player) ?? 0 : 0
        return .grid(Venue(track: track, layout: layout, cars: cars, view: view, lighting: state.lighting, focus: focus))
    }
}

extension CatalogTrack {
    func startingGrid(runway: Bool) -> GridLayout? {
        if hasModel { return runway ? self.runway ?? grid : grid }
        guard outline.count >= 3 else { return nil }
        let path = MenuSceneController.smoothLoop(outline, perSegment: 6)
        let lift = MenuSceneController.drawnLift(path, crossings: crossings)
        // Walk backwards from the start by road distance, including on tight curves.
        var slots: [[Double]] = []
        var distance = 0.0
        for i in path.indices.reversed() {
            let j = (i + 1) % path.count
            let length = simd_distance(path[i], path[j])
            guard length > 0.001 else { continue }
            let f = (path[j] - path[i]) / length
            while distance <= length && slots.count < 12 {
                let p = path[j] - f * distance
                let y = lift[j] + (lift[i] - lift[j]) * distance / length
                slots.append([p.x, y + 0.1, p.y, f.x, f.y])
                distance += 7.5
            }
            if slots.count == 12 { break }
            distance -= length
        }
        guard let s = slots.first else { return nil }
        let eye = [s[0] + 8*s[3] - 5*s[4], s[1] + 3, s[2] + 8*s[4] + 5*s[3]]
        return GridLayout(slots: slots, eye: eye, look: [s[0], s[1]+0.5, s[2]], fov: 39)
    }
}

extension Venue {
    func slot(_ index: Int) -> [Double]? {
        guard var s = layout.slots.first, s.count >= 5 else { return nil }
        if layout.slots.indices.contains(index) {
            let box = layout.slots[index]
            return box.count >= 5 ? box : nil
        }
        // A single-car venue has no racing grid. Park the lineup on the run-up.
        s[0] -= Double(index) * 7 * s[3]
        s[2] -= Double(index) * 7 * s[4]
        return s
    }

    func camera(slot s: [Double], turn: Float, pitch: Float, zoom: Float, detail: String)
        -> (eye: SIMD3<Float>, look: SIMD3<Float>, fov: Float) {
        func point(_ p: [Double]) -> SIMD3<Float> { SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }
        let up = SIMD3<Float>(0, 1, 0)
        let forward = SIMD3<Float>(Float(s[3]), 0, Float(s[4]))
        let right = simd_cross(forward, up)
        var aim = point(s) + up * 0.65
        var distance: Float = 7.55
        var angle: Float = 0.77
        var elevation = pitch
        switch view {
        case .race:
            return (point(layout.eye), point(layout.look), Float(layout.fov))
        case .lineup:
            var lo = point(s)
            var hi = lo
            for i in cars.indices {
                let p = point(slot(i) ?? s)
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            aim = (lo + hi) / 2 + up * 0.55
            distance = max(12, simd_distance(lo, hi) * 1.1)
            angle = -.pi / 2
            elevation = min(pitch + 0.48, 1.45)
        case .orbit:
            if cars.count > 1 && focus == 0 {
                angle = 0.25
                distance = 7.9
                elevation = max(0.04, pitch - 0.1)
            }
            let wide = min(1, abs(turn) * 0.7)
            var target = aim
            switch detail {
            case "downforce_rear", "fan_downforce":
                target += up * (detail == "fan_downforce" ? -0.23 : 0.38) - forward * 1.85
                angle = 2.68
            case "downforce_front":
                target += forward * 1.72
                angle = 0.62
            case "rear_steer_low", "rear_steer_high", "torque_vectoring", "rear_grip_scale", "spring_rear", "anti_roll_rear":
                target += right * 0.84 - forward * 1.36 - up * 0.2
                angle = 2.1
            case "max_steer_deg", "high_speed_steer_deg", "spring_front", "anti_roll_front", "tire_grip", "brake_torque", "brake_bias_front", "peak_slip_ratio", "peak_slip_angle_deg", "tire_falloff", "load_sensitivity":
                target += right * 0.84 + forward * 1.36 - up * 0.2
                angle = 1.06
            default: break
            }
            if target != aim {
                aim += (target - aim) * (1 - wide)
                distance = 3.4 + 3.8 * wide
            }
        }
        let horizontal = forward * cos(angle + turn) + right * sin(angle + turn)
        let direction = horizontal * cos(elevation) + up * sin(elevation)
        return (aim + direction * (distance * zoom), aim, view == .lineup ? 45 : 34)
    }
}
