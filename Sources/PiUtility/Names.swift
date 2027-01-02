import AppKit
import Metal
import simd
import SwiftUI
import Synchronization

/// Names, lines, outlines and rings. They are part of the picture of the board, so they can’t be late or early.
struct Marks {
    /// One shape: a line through points, a word, or a round rectangle. All measures are in pixels.
    struct Shape {
        enum Kind: Float { case line, word, plate }
        /// The rectangle that it is in: left, top, right, bottom.
        var box: SIMD4<Float>
        /// The first point and how many there are, or where the word is in the texture.
        var part: SIMD4<Float>
        var color: SIMD4<Float>
        /// The kind, and half the width of a line or the radius of the corners.
        var kind: SIMD4<Float>
    }
    var shapes: [Shape] = [], points: [SIMD2<Float>] = [], words: MTLTexture?
}

/// Decides where the names go, and keeps every word as a small picture. Only used while drawing.
final class Names {
    struct Colors {
        var label = SIMD4<Float>(0, 0, 0, 1), secondary = SIMD4<Float>(0, 0, 0, 0.5), tertiary = SIMD4<Float>(0, 0, 0, 0.25), tint = SIMD4<Float>(0, 0.48, 1, 1), background = SIMD4<Float>(repeating: 1)

        @MainActor static func of(_ view: NSView) -> Colors {
            var colors = Colors()
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                func parts(_ color: NSColor) -> SIMD4<Float> {
                    let c = color.usingColorSpace(.sRGB) ?? .black
                    return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), Float(c.alphaComponent))
                }
                colors = Colors(label: parts(.labelColor), secondary: parts(.secondaryLabelColor), tertiary: parts(.tertiaryLabelColor), tint: parts(.controlAccentColor), background: parts(.windowBackgroundColor))
            }
            return colors
        }
    }

    // MARK: Words

    enum Style { case name, strong, small
        var font: NSFont {
            switch self {
            case .name: Self.fonts[0]
            case .strong: Self.fonts[1]
            case .small: Self.fonts[2]
            }
        }
        private static nonisolated(unsafe) let fonts = [NSFont.preferredFont(forTextStyle: .callout), .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .semibold), .preferredFont(forTextStyle: .subheadline)]
    }

    /// In points.
    static func size(of text: String, _ style: Style) -> CGSize {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: style.font])), font = style.font
        return CGSize(width: CTLineGetTypographicBounds(line, nil, nil, nil), height: (font.ascender - font.descender).rounded(.up))
    }

    private struct Word: Hashable { let text: String, style: Style }
    private struct Spot { let place: SIMD4<Float>, size: CGSize }
    private var spots: [Word: Spot] = [:], words: MTLTexture?, scale = 0.0, next = (x: 1, y: 1, height: 0)
    private static let room = 1024
    /// How far each name is from the end of its line.
    private var shifts: [String: SIMD2<Double>] = [:]

    /// The word as a picture. Each one is drawn once.
    private func spot(_ text: String, _ style: Style) -> Spot? {
        let word = Word(text: text, style: style)
        if let spot = spots[word] { return spot }
        guard let device = Painter.shared?.device else { return nil }
        let size = Self.size(of: text, style), width = Int((size.width * scale).rounded(.up)) + 2, height = Int((size.height * scale).rounded(.up)) + 2
        if next.x + width >= Self.room { next = (1, next.y + next.height + 1, 0) }
        if words == nil || next.y + height >= Self.room {
            // Pictures that are still being drawn keep the old one.
            let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Self.room, height: Self.room, mipmapped: false)
            guard let new = device.makeTexture(descriptor: what) else { return nil }
            new.replace(region: MTLRegionMake2D(0, 0, Self.room, Self.room), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: Self.room * Self.room), bytesPerRow: Self.room)
            (words, spots, next) = (new, [:], (1, 1, 0))
        }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.setShouldSmoothFonts(false)
        context.textPosition = CGPoint(x: 1 / scale, y: 1 / scale - style.font.descender)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: style.font, .foregroundColor: NSColor(white: 1, alpha: 1)])), context)
        words!.replace(region: MTLRegionMake2D(next.x, next.y, width, height), mipmapLevel: 0, withBytes: context.data!, bytesPerRow: width)
        let spot = Spot(place: SIMD4(Float(next.x), Float(next.y), Float(next.x + width), Float(next.y + height)), size: size)
        spots[word] = spot
        next = (next.x + width + 1, next.y, max(next.height, height))
        return spot
    }

    // MARK: Marks

    private static let mostRings = 10

    /// Everything around the board for one position of the camera.
    func marks(_ scene: Scene3D, _ shot: Shot, _ camera: Camera, rings: [Int: Double], found: [FoundPin], frames: [String: Double], wires: [Page: Double], calm: Double, scale: Double, colors: Colors) -> Marks {
        if self.scale != scale { (self.scale, words, spots) = (scale, nil, [:]) }
        var marks = Marks()

        func line(_ points: [CGPoint], _ width: Double, _ color: SIMD4<Float>, _ strength: Double, closed: Bool = false) {
            guard points.count > 1, strength > 0 else { return }
            let all = (closed ? points + [points[0]] : points).map { SIMD2(Float($0.x * scale), Float($0.y * scale)) }, half = Float(width * scale / 2)
            let low = all.reduce(all[0], simd_min) - half - 1, high = all.reduce(all[0], simd_max) + half + 1
            marks.shapes.append(Marks.Shape(box: SIMD4(low.x, low.y, high.x, high.y), part: [Float(marks.points.count), Float(all.count), 0, 0], color: color.faded(strength), kind: [Marks.Shape.Kind.line.rawValue, half, 0, 0]))
            marks.points += all
        }
        func plate(_ box: CGRect, _ radius: Double, _ color: SIMD4<Float>, _ strength: Double) {
            guard strength > 0 else { return }
            marks.shapes.append(Marks.Shape(box: SIMD4(Float(box.minX * scale), Float(box.minY * scale), Float(box.maxX * scale), Float(box.maxY * scale)), part: .zero, color: color.faded(strength),
                                            kind: [Marks.Shape.Kind.plate.rawValue, Float(min(radius, box.width / 2, box.height / 2) * scale), 0, 0]))
        }
        func word(_ text: String, _ style: Style, middle: CGPoint, _ color: SIMD4<Float>, _ strength: Double) {
            guard strength > 0, let spot = spot(text, style) else { return }
            var x = (middle.x - spot.size.width / 2) * scale - 1, y = (middle.y - spot.size.height / 2) * scale - 1
            (x, y) = (x + (x.rounded() - x) * calm, y + (y.rounded() - y) * calm)
            marks.shapes.append(Marks.Shape(box: SIMD4(Float(x), Float(y), Float(x) + spot.place.z - spot.place.x, Float(y) + spot.place.w - spot.place.y), part: spot.place, color: color.faded(strength), kind: [Marks.Shape.Kind.word.rawValue, 0, 0, 0]))
        }

        let model = scene.model, labels = max(0, (shot.labels - 0.4) / 0.6), parts = model.parts.filter { $0.isInside == (shot.open > 0.5) }
        var taken: [(area: CGRect, strength: Double)] = []
        for part in parts {
            let frame = frames[part.id] ?? 0
            for box in part.boxes where frame > 0 { line(hull(box.corners.map(camera.place)), 2, colors.tint, scene.litParts.contains(part.id) ? frame * labels : frame, closed: true) }
        }
        for socket in model.sockets(for: scene.page) { line(hull(socket.box.corners.map(camera.place)), 2, colors.tint, frames[socket.name] ?? 0, closed: true) }
        if labels <= 0 { shifts = [:] }
        for spot in labels > 0 ? model.names(parts, camera) : [] {
            let part = spot.part, frame = frames[part.id] ?? 0
            // If a name has to make way for something, it glides there.
            var spot = spot
            let anchor = camera.place(part.lines.last!.last!), shift = SIMD2(spot.end.x - anchor.x, spot.end.y - anchor.y), old = shifts[part.id] ?? shift
            let new = calm == 1 ? shift : old + (shift - old) * 0.35
            shifts[part.id] = new
            (spot.end.x, spot.end.y) = (anchor.x + new.x, anchor.y + new.y)
            spot.area = spot.area.offsetBy(dx: new.x - shift.x, dy: new.y - shift.y)
            // Where two names meet, the later one steps back.
            let covered = taken.map { other in
                let both = other.area.insetBy(dx: -4, dy: -1).intersection(spot.area)
                return both.isNull ? 0 : min(1, min(both.width, both.height) / 5) * other.strength
            }.max() ?? 0
            let strength = spot.strength * (1 - covered)
            taken.append((spot.area, strength))
            let color = simd_mix(colors.tertiary, colors.tint, SIMD4(repeating: Float(frame)))
            for (index, points) in part.lines.enumerated() { line(points.map(camera.place) + (index == part.lines.count - 1 ? [spot.end] : []), 1, color, labels * strength) }
            word(tr(part.id), .name, middle: CGPoint(x: spot.area.midX, y: spot.area.midY), simd_mix(colors.secondary, colors.label, SIMD4(repeating: Float(frame))), labels * strength)
        }

        // Nothing shines through the board.
        let header = model.header, facing = max(0, min(1, camera.faces(header.facing) * 6 - 0.3)), reach = header.pitch / 2.54 * camera.scale
        guard facing > 0 else { marks.words = words; return marks }
        for (page, strength) in wires where shot.pins > 0.5 { draw(page, strength * facing * (shot.pins * 2 - 1)) }
        // Real pins light up themselves. Contacts are flat, so they get a ring, and so does a pin when only its tip can be seen.
        let flat = header.length > 0 ? max(0, min(1, (camera.faces(header.facing) - 0.96) / 0.035)) : 1
        let paint = Dictionary(wires.filter { $0.value > 0.5 }.flatMap { $0.key.colors(at: header) }.map { ($0.pin, $0.color) }) { $1 }
        for (pin, share) in flat > 0 ? rings.sorted(by: { $0.key < $1.key }) : [] {
            let strength = share * flat
            let place = camera.place(header.place(pin))
            plate(CGRect(x: place.x - reach, y: place.y - reach, width: 2 * reach, height: 2 * reach), reach, paint[pin] ?? colors.tint, strength * facing)
            plate(CGRect(x: place.x - 0.33 * reach, y: place.y - 0.33 * reach, width: 0.66 * reach, height: 0.66 * reach), 0.14 * reach, [1, 0.85, 0.5, 1], strength * facing)
        }

        // Around many pins next to each other, rings are harder to see than the pins.
        for pin in found.count <= Self.mostRings ? found : [] {
            let way = atan2(pin.end.y - pin.tip.y, pin.end.x - pin.tip.x)
            let ring = [(pin.tip, way + .pi / 2), (pin.end, way - .pi / 2)].flatMap { middle, start in
                (0...12).map { step in
                    let angle = start + Double(step) * .pi / 12
                    return CGPoint(x: middle.x + cos(angle) * pin.reach, y: middle.y + sin(angle) * pin.reach)
                }
            }
            line(ring, 4, colors.tint, pin.strength, closed: true)
        }

        /// Names next to the header, far enough apart to read.
        func draw(_ page: Page, _ strength: Double) {
            let wires = page.wires.compactMap { wire in header.pin(of: wire).map { (pin: $0, name: tr(wire.name), number: wire.gpio == nil ? tr("Pin {value}", String($0.id)) : $0.name, color: wire.color?.parts) } }
            let leads = header.leads(wires.map(\.pin.id)), beside = header.side == .trailing, board = Outline(points: model.size?.corners.map(camera.place) ?? []).path(in: .zero)
            for (index, wire) in wires.enumerated() {
                let points = leads[index].map(camera.place), end = points.last!, up = header.side == .top
                let isOnBoard = beside || board.contains(CGPoint(x: end.x, y: end.y + (up ? -20 : 20)))
                if isOnBoard, !beside { line(points, 4, colors.background, strength * 0.9) }
                // In the color of the wire or the pin, or gray.
                let share = SIMD4(repeating: Float(rings[wire.pin.id] ?? 0)), text = simd_mix(colors.secondary, colors.label, share)
                if wire.color != nil {
                    // The edge keeps black visible on black, and yellow on white.
                    line(points, 3.5, simd_mix(colors.background, SIMD4(colors.label.x, colors.label.y, colors.label.z, 1), SIMD4(repeating: wire.color == Wire.Color.black.parts ? 0.75 : 0.45)), strength * Double(share.x))
                }
                line(points, wire.color == nil ? 1.5 : 1.5 + Double(share.x), simd_mix(colors.tertiary, wire.color ?? colors.tint, share), strength)
                let name = Self.size(of: wire.name, .strong), pin = Self.size(of: wire.number, .small)
                // On the board itself a name needs its own background.
                if beside {
                    let size = CGSize(width: name.width + 5 + pin.width + 14, height: max(name.height, pin.height) + 3), left = points[0].x > end.x ? end.x - size.width : end.x
                    let middle = end.y
                    plate(CGRect(x: left, y: middle - size.height / 2, width: size.width, height: size.height), 20, colors.background, strength * 0.9)
                    word(wire.name, .strong, middle: CGPoint(x: left + 7 + name.width / 2, y: middle), text, strength)
                    word(wire.number, .small, middle: CGPoint(x: left + 12 + name.width + pin.width / 2, y: middle), colors.secondary, strength)
                } else {
                    let size = CGSize(width: max(name.width, pin.width) + (isOnBoard ? 10 : 0), height: name.height + pin.height + (isOnBoard ? 3 : 0)), top = up ? end.y - 3 - size.height : end.y + 3
                    if isOnBoard { plate(CGRect(x: end.x - size.width / 2, y: top, width: size.width, height: size.height), 6, colors.background, strength * 0.9) }
                    let first = top + (isOnBoard ? 1.5 : 0)
                    word(wire.name, .strong, middle: CGPoint(x: end.x, y: first + name.height / 2), text, strength)
                    word(wire.number, .small, middle: CGPoint(x: end.x, y: first + name.height + pin.height / 2), colors.secondary, strength)
                }
            }
        }
        marks.words = words
        return marks
    }
}

private extension SIMD4<Float> {
    func faded(_ strength: Double) -> SIMD4<Float> { SIMD4(x, y, z, w * Float(min(1, strength))) }
}

/// The corners of the line around all points.
func hull(_ points: [CGPoint]) -> [CGPoint] {
    let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    func half(_ points: [CGPoint]) -> [CGPoint] {
        var line: [CGPoint] = []
        for p in points {
            while line.count > 1, let a = line.dropLast().last, let b = line.last, (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) <= 0 { line.removeLast() }
            line.append(p)
        }
        return line.dropLast()
    }
    return half(sorted) + half(sorted.reversed())
}

struct Outline: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path { Path { $0.addLines(hull(points)); $0.closeSubpath() } }
}

/// What a box covers in the picture, as the lines around it.
private struct Shadow {
    private let sides: [(x: Double, y: Double, reach: Double)]

    init(_ points: [CGPoint]) {
        var ways = [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)]
        for (index, p) in points.enumerated() {
            let q = points[(index + 1) % points.count], length = hypot(q.x - p.x, q.y - p.y)
            if length > 0.001 { ways.append(((q.y - p.y) / length, (p.x - q.x) / length)) }
        }
        sides = ways.map { way in (way.0, way.1, points.map { $0.x * way.0 + $0.y * way.1 }.max() ?? 0) }
    }

    /// How far a name has to go in one direction to leave the box. It starts to move a little before it touches the box, so that it never jumps.
    func exit(for middle: CGPoint, _ size: CGSize, _ x: Double, _ y: Double) -> Double {
        let margin = 5.0
        var way = 90.0, depth = Double.infinity
        for side in sides {
            let inside = side.reach + abs(side.x) * size.width / 2 + abs(side.y) * size.height / 2 + margin - middle.x * side.x - middle.y * side.y
            guard inside > 0 else { return 0 }
            depth = min(depth, inside)
            let speed = x * side.x + y * side.y
            if speed > 0.001 { way = min(way, inside / speed) }
        }
        return way * min(1, depth / margin)
    }
}

/// Where a name is, where the line to it ends, and how well it can be seen.
struct Spot { let part: Part; var end: CGPoint, area: CGRect, strength: Double }

extension Model {
    /// The places of all names. Every step of the camera moves them only a little.
    func names(_ parts: [Part], _ camera: Camera) -> [Spot] {
        let solid = ([base].compactMap { $0 } + parts.flatMap(\.boxes)).map { Shadow(hull($0.corners.map(camera.place))) }
        var spots = parts.filter { !$0.lines.isEmpty }.map { $0.nameSpot(camera, clearOf: solid) }
        // A case hides its ports from the other side.
        if id.hasPrefix("pi500") { for index in spots.indices { spots[index].strength *= max(0, min(1, (0.35 - camera.back.y) * 4)) } }
        // The names along one edge of the board push each other apart, sideways or up and down, whichever is less.
        for side in Edge.allCases {
            let edge = side == .top || side == .bottom ? CGPoint(x: camera.right.x, y: -camera.up.x) : CGPoint(x: camera.right.y, y: -camera.up.y), length = hypot(edge.x, edge.y)
            // Seen from its end, an edge has no room for names.
            for index in spots.indices where spots[index].part.side == side { spots[index].strength *= max(0, min(1, (length - 0.3) * 5)) }
            guard length > 0.05 else { continue }
            let x = edge.x / length, y = edge.y / length
            func at(_ index: Int) -> Double { spots[index].area.midX * x + spots[index].area.midY * y }
            let row = spots.indices.filter { spots[$0].part.side == side }.sorted { at($0) < at($1) }
            var rooms = [0.0]
            for (a, b) in zip(row, row.dropFirst()) {
                let wide = (spots[a].area.width + spots[b].area.width) / 2 + 8, high = (spots[a].area.height + spots[b].area.height) / 2 + 1
                // What is between them across the edge stays the same.
                let dx = spots[b].area.midX - spots[a].area.midX, dy = spots[b].area.midY - spots[a].area.midY, along = dx * x + dy * y
                let across = (x: (dx - along * x) * (x < 0 ? -1 : 1), y: (dy - along * y) * (y < 0 ? -1 : 1))
                rooms.append(rooms.last! + max(0, min((wide - across.x) / max(abs(x), 0.001), (high - across.y) / max(abs(y), 0.001))))
            }
            let places = zip(spread(zip(row, rooms).map { at($0) - $1 }, gap: 0, isSorted: true), rooms).map(+)
            for (index, place) in zip(row, places) {
                let way = place - at(index)
                spots[index].area = spots[index].area.offsetBy(dx: x * way, dy: y * way)
                spots[index].end = CGPoint(x: spots[index].end.x + x * way, y: spots[index].end.y + y * way)
            }
        }
        return spots
    }
}

extension Part {
    /// From an angle this is the outline of the whole box, not only of its top.
    func outlines(_ camera: Camera) -> [Path] { boxes.map { Outline(points: $0.corners.map(camera.place)).path(in: .zero) } }

    /// The name goes away from the board in the direction of its line, until it is clear of the part.
    /// It fades where there is no good place for it: if its line points at the camera, if the board is seen from its edge, or if the board is in the way.
    fileprivate func nameSpot(_ camera: Camera, clearOf solid: [Shadow]) -> Spot {
        let size = Names.sizes.size(of: tr(id)), last = lines.last!.suffix(2), a = last.first!, b = last.last!, start = camera.place(a), from = camera.place(b)
        let length = max(hypot(from.x - start.x, from.y - start.y), 0.001), x = (from.x - start.x) / length, y = (from.y - start.y) / length
        let real = hypot(hypot(b.x - a.x, b.y - a.y), b.z - a.z) * camera.scale
        let gap = 6 + abs(x) * size.width / 2 + abs(y) * size.height / 2
        let middle = CGPoint(x: from.x + x * gap, y: from.y + y * gap)
        let ways = solid.map { $0.exit(for: middle, size, x, y) }
        let way = ways.max() ?? 0
        func seen(_ value: Double, _ from: Double, _ to: Double) -> Double { max(0, min(1, (value - from) / (to - from))) }
        let end = CGPoint(x: from.x + x * way, y: from.y + y * way)
        return Spot(part: self, end: end, area: CGRect(x: middle.x + x * way - size.width / 2, y: middle.y + y * way - size.height / 2, width: size.width, height: size.height), strength: seen(length / max(real, 0.001), 0.25, 0.42) * seen(abs(camera.back.z), 0.1, 0.24) * (1 - seen(way, 38, 52)))
    }
}

extension Names {
    /// Measured once, because the camera asks for it at every step.
    static let sizes = Sizes()
    final class Sizes: Sendable {
        private let known = Mutex<[String: CGSize]>([:])
        func size(of name: String) -> CGSize {
            known.withLock { known in
                if let size = known[name] { return size }
                let size = Names.size(of: name, .name)
                known[name] = size
                return size
            }
        }
    }
}
