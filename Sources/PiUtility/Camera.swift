import SwiftUI

/// What the camera shows. SwiftUI moves smoothly from one shot to the next.
struct Shot: VectorArithmetic {
    private var values: SIMD16<Double>

    /// `width` and `height` in millimeters have to fit into the area, which is `area` points high.
    /// `labels` shows the names of the parts, `pins` the pins and the names of their wires. The picture fades out over the shares `top` and `bottom` of the area.
    init(center: Place, width: Double, height: Double, area: Double = tallest, labels: Double = 0, pins: Double = 0, top: Double = 0.2, bottom: Double = 0.26) {
        values = SIMD16(center.x, center.y, center.z, width, height, area, labels, pins, 0, top, bottom, 0, 0, 0, 0, 0)
    }
    private init(_ values: SIMD16<Double>) { self.values = values }

    var center: Place { mm(values[0], values[1], values[2]) }
    var width: Double { values[3] }
    var height: Double { values[4] }
    var area: Double { get { values[5] } set { values[5] = newValue } }
    var labels: Double { get { values[6] } set { values[6] = newValue } }
    var pins: Double { get { values[7] } set { values[7] = newValue } }
    /// From where the camera looks.
    var direction: Direction { get { Direction(yaw: values[8], pitch: values[11]) } set { (values[8], values[11]) = (newValue.yaw, newValue.pitch) } }
    /// How far a case is open.
    var open: Double { get { values[12] } set { values[12] = newValue } }
    /// How far the picture is to the left of the middle, in points, so that it stays in view while its size changes.
    var aside: Double { get { values[13] } set { values[13] = newValue } }
    var top: Double { values[9] }
    var bottom: Double { values[10] }

    /// No shot is higher than this.
    static let tallest = 430.0
    static var zero: Shot { Shot(SIMD16(repeating: 0)) }
    static func + (a: Shot, b: Shot) -> Shot { Shot(a.values + b.values) }
    static func - (a: Shot, b: Shot) -> Shot { Shot(a.values - b.values) }
    mutating func scale(by factor: Double) { values *= factor }
    func scaled(by factor: Double) -> Shot { Shot(values * factor) }
    /// The same picture, but larger.
    func zoomed(by factor: Double) -> Shot { var new = values; (new[3], new[4]) = (new[3] / factor, new[4] / factor); return Shot(new) }
    var magnitudeSquared: Double { (values * values).sum() }
}

/// Turns millimeters on the board into points on the screen. It looks from far away, so distances don’t change the size.
struct Camera {
    let center: Place, scale: Double, area: CGSize, direction: Direction
    let right: SIMD3<Double>, up: SIMD3<Double>, back: SIMD3<Double>

    /// `whole` is what has to fit from every side while the names are there, and the direction that the shot is made for.
    init(shot: Shot, area: CGSize, whole: (points: [Place], home: Direction)? = nil) {
        let scale = min(area.width / shot.width, shot.area / shot.height), camera = Camera(center: shot.center, scale: scale, area: area, direction: shot.direction)
        guard let whole, !whole.points.isEmpty, shot.labels > 0 else { self = camera.moved(shot.aside); return }
        // The board stays in the middle, and gets smaller where it is wider or higher than from its usual side.
        let usual = Camera(center: shot.center, scale: scale, area: area, direction: whole.home).outline(whole.points), now = camera.outline(whole.points)
        let fitting = min(1, area.width / (shot.width * scale + now.width - usual.width), shot.area / (shot.height * scale + now.height - usual.height))
        // The names need their room on the same side of the board, also from behind.
        let middle = area.width / 2 + (usual.midX - area.width / 2) * cos((shot.direction.yaw - whole.home.yaw) * .pi / 180)
        let move = (camera.right * (now.midX - middle) - camera.up * (now.midY - usual.midY)) / scale * shot.labels
        self = Camera(center: mm(shot.center.x + move.x, shot.center.y + move.y, shot.center.z + move.z), scale: scale * (1 + (fitting - 1) * shot.labels), area: area, direction: shot.direction).moved(shot.aside)
    }

    /// The same view, some points further to the left.
    private func moved(_ aside: Double) -> Camera {
        let way = right * (aside / scale)
        return Camera(center: center + mm(way.x, way.y, way.z), scale: scale, area: area, direction: direction)
    }

    private init(center: Place, scale: Double, area: CGSize, direction: Direction) {
        (self.center, self.scale, self.area, self.direction) = (center, scale, area, direction)
        let yaw = direction.yaw * .pi / 180, pitch = direction.pitch * .pi / 180
        right = [cos(yaw), sin(yaw), 0]
        up = [-sin(yaw) * sin(pitch), cos(yaw) * sin(pitch), cos(pitch)]
        back = [sin(yaw) * cos(pitch), -cos(yaw) * cos(pitch), sin(pitch)]
    }

    /// The same view on a higher area. The new room is at the bottom.
    func tall(_ height: Double) -> Camera {
        let down = up * (height - area.height) / 2 / scale
        return Camera(center: mm(center.x - down.x, center.y - down.y, center.z - down.z), scale: scale, area: CGSize(width: area.width, height: height), direction: direction)
    }

    /// The smallest rectangle around the points.
    func outline(_ points: [Place]) -> CGRect {
        points.map { CGRect(origin: place($0), size: .zero) }.reduce(.null) { $0.union($1) }
    }

    func place(_ p: Place) -> CGPoint {
        let d = SIMD3(p.x - center.x, p.y - center.y, p.z - center.z)
        return CGPoint(x: area.width / 2 + (d * right).sum() * scale, y: area.height / 2 - (d * up).sum() * scale)
    }

    /// 1 for something that points straight at the camera, 0 if it points to the side or away.
    func faces(_ normal: SIMD3<Double>) -> Double { max(0, (normal * back).sum()) }
}

/// From where to look at the board on the table. Yaw goes around it, 0 is from the front. Pitch is the height, 90° is from the top.
struct Direction: Equatable { var yaw = 0.0, pitch = 90.0 }
