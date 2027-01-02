import SwiftUI

/// A position on the board in millimeters: x to the right, y to the back, z up.
struct Place: Equatable, Sendable {
    var x: Double, y: Double, z = 0.0
    static func + (a: Place, b: Place) -> Place { Place(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func * (a: Place, b: Double) -> Place { Place(x: a.x * b, y: a.y * b, z: a.z * b) }
}
func mm(_ x: Double, _ y: Double, _ z: Double = 0) -> Place { Place(x: x, y: y, z: z) }

/// The space that a part takes up.
struct Box: Sendable {
    let x: ClosedRange<Double>, y: ClosedRange<Double>, z: ClosedRange<Double>
    init(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ z: ClosedRange<Double>) { (self.x, self.y, self.z) = (x, y, z) }
    var corners: [Place] {
        [x.lowerBound, x.upperBound].flatMap { x in [y.lowerBound, y.upperBound].flatMap { y in [z.lowerBound, z.upperBound].map { mm(x, y, $0) } } }
    }
}

/// A part of the board with its name, and the line between them.
struct Part: Identifiable, Sendable {
    let id: String, page: Page, side: Edge
    let lines: [[Place]]
    /// What reacts to a click.
    var boxes: [Box]
    /// Only there when the case is open.
    var isInside = false
}

/// One kind of Raspberry Pi: where its parts are, and from where the app shows them.
struct Model: Identifiable, Sendable {
    /// Also the name of its files.
    let id: String, name: String
    let parts: [Part]

    /// Where the pages see it from.
    let sides: [String: Direction]
    /// What the camera shows, and from which side.
    typealias View = (side: String, shot: Shot)
    /// The whole board, and what each page shows close up.
    let board: View
    let views: [Page: View]

    /// The 40 pins, or the contacts of a module.
    let header: Header40
    let sections: [(name: String, pages: [Page])]
    /// How bright the picture is.
    var exposure = 0.615
    /// The height of the table that it lies on. A module alone floats.
    var table: Double?
    /// The status light, where the app can show it.
    var light: Place?
    /// Whether every page shows pins. A module has no ports, all its signals go through its contacts.
    var hasPorts = true
    /// The room that the board takes up, if the pointer can turn it to other sides.
    var size: Box?
    /// The board that this module can go onto, or came from.
    var partner: String?

    /// What the names have to stay clear of: a case, or a board without the parts on it.
    var base: Box? { size.map { Box($0.x, $0.y, $0.z.lowerBound...(id.hasPrefix("pi500") ? $0.z.upperBound : $0.z.lowerBound + 1)) } }
    /// The corners of the board and the ends of the lines to the names.
    var outline: [Place] { size.map { $0.corners + parts.compactMap { $0.lines.last?.last } } ?? [] }

    /// Where the board comes to rest after turning it: straight at one of its six faces, or where the page began.
    /// The pins only have one face, because the names of their wires can’t be read from another one.
    func stops(for page: Page) -> [Direction] {
        let first = sides[view(for: page).side]!
        if showsPins(page) { return [first] + [header.straight].filter { $0.angle(to: first) > 10 } }
        return [first] + [Direction(yaw: 0, pitch: 90), Direction(yaw: 0, pitch: -90), Direction(yaw: 0, pitch: 0), Direction(yaw: 180, pitch: 0), Direction(yaw: -90, pitch: 0), Direction(yaw: 90, pitch: 0)].filter { $0.angle(to: first) > 20 }
    }
    func view(for page: Page) -> View { page.hasSmallBoard ? small.view : page.isWhole ? board : views[page] ?? views[.pins]! }
    func shot(for page: Page) -> Shot { shot(of: view(for: page)) }
    /// The shot of a view, from its side.
    func shot(of view: View) -> Shot {
        var shot = view.shot
        shot.direction = sides[view.side]!
        shot.open = view.side == "inside" ? 1 : 0
        return shot
    }
    /// The board as a small picture, and where the text next to it starts, from the middle of the window. Both together are in the middle.
    var small: (view: View, text: Double) {
        let direction = sides["small"]!, box = size ?? Self.module, gap = 32.0
        // One point for each millimeter, to measure it.
        var shot = Shot(center: box.middle, width: 1, height: 1, area: 1)
        shot.direction = direction
        let camera = Camera(shot: shot, area: CGSize(width: 1, height: 1)), whole = camera.outline(box.corners)
        let scale = min(Self.smallSize.width / whole.width, Self.smallSize.height / whole.height)
        shot = Shot(center: box.middle, width: 1, height: Self.smallArea / scale, area: Self.smallArea, top: 0.1, bottom: 0.1)
        shot.aside = (gap + Self.textWidth) / 2
        return (("small", shot), (whole.width * scale + gap - Self.textWidth) / 2)
    }
    static let smallArea = 176.0, textWidth = 230.0
    private static let smallSize = CGSize(width: 220, height: 132)
    /// The Compute Module where it floats.
    private static let module = Box(80...120, 35...90, 47...51)

    func showsPins(_ page: Page) -> Bool { !page.isWhole && (page.isOnHeader || !hasPorts) }
    /// Where the plug of a cable goes in.
    func port(for page: Page) -> View? { hasPorts && !page.isOnHeader && !page.isWhole ? views[page] : nil }

    static let all = [pi5, pi500, pi500plus, cm5, cm5io]
    static func named(_ id: String) -> Model? { all.first { $0.id == id } }
}

/// Where the pins are, and how lines go from them to the names of the wires.
struct Header40: Sendable {
    let pins: [HeaderPin]
    /// Where the pins point.
    let facing: SIMD3<Double>
    /// From where every pin is only its tip: from the top, or from behind a keyboard.
    var straight: Direction { Direction(yaw: 0, pitch: asin(facing.z) * 180 / .pi) }
    /// Between two neighbors.
    let pitch: Double
    /// How far a pin sticks out.
    var length = 0.0
    /// How much of the odd pins is behind the edge of a case, where no ring should go.
    var covered = 0.0
    /// From the end of a pin to the plastic around it.
    var foot = 0.0
    let place: @Sendable (Int) -> Place
    /// Side of the pins with the names.
    let side: Edge
    /// For each pin the points from the pin to its name, in the same order.
    let leads: @Sendable ([Int]) -> [[Place]]

    func pin(_ id: Int) -> HeaderPin? { pins.first { $0.id == id } }
    func pin(gpio: Int) -> HeaderPin? { pins.first { $0.gpio == gpio } }
    /// The contacts of a module have other numbers.
    func pin(of wire: Wire) -> HeaderPin? {
        if let gpio = wire.gpio { return pin(gpio: gpio) }
        return pins.first { length > 0 && $0.id == wire.pin }
    }

    /// Two rows of 20. The even pins are closer to the names. `out` points from the pins to the names.
    static func rows(first: Place, column: Double, out: Place, reach: Double, foot: Double, side: Edge, facing: SIMD3<Double> = [0, 0, 1], covered: Double = 0) -> Header40 {
        let place: @Sendable (Int) -> Place = { number in first + mm(Double((number - 1) / 2) * column, 0) + out * (number % 2 == 0 ? 2.54 : 0) }
        return Header40(pins: HeaderPin.all, facing: facing, pitch: 2.54, length: 8, covered: covered, foot: foot, place: place, side: side) { numbers in
            let ends = spread(numbers.map { place($0).x }, gap: 5.2)
            return zip(numbers, ends).map { number, end in
                let start = place(number), even = number % 2 == 0, row = even ? start : start + out * 2.54
                // The lower row passes between the pins of the upper one.
                let lane = even ? start.x : start.x + (end < start.x ? -1.27 : 1.27)
                func at(_ x: Double, _ distance: Double) -> Place { mm(x, row.y, row.z) + out * distance }
                return [start] + (even ? [] : [at(lane, -1.27)]) + [at(lane, 1.83), at(end, reach - 1), at(end, reach)]
            }
        }
    }

    /// The contacts of a module: two columns, names to the left and right of them.
    static func contacts(_ pins: [HeaderPin], place: @escaping @Sendable (Int) -> Place, middle: Double) -> Header40 {
        Header40(pins: pins, facing: [0, 0, -1], pitch: 0.4, place: place, side: .trailing) { numbers in
            numbers.map { number in
                let start = place(number), out = start.x < middle ? -1.0 : 1.0
                let column = numbers.filter { (place($0).x < middle) == (start.x < middle) }
                let end = spread(column.map { place($0).y }, gap: 0.75)[column.firstIndex(of: number)!]
                return [start, mm(start.x + out * 0.35, start.y, start.z), mm(start.x + out * 1.1, end, start.z), mm(start.x + out * 1.5, end, start.z)]
            }
        }
    }
}

/// Moves values apart until all of them have room. They stay in order, and as close as possible to where they were.
func spread(_ values: [Double], gap: Double, isSorted: Bool = false) -> [Double] {
    let order = isSorted ? Array(values.indices) : values.indices.sorted { (values[$0], $0) < (values[$1], $1) }
    // Groups of values that touch each other: how many, and where their middle is.
    var groups: [(count: Int, middle: Double)] = []
    for index in order {
        var group = (count: 1, middle: values[index])
        while let last = groups.last, group.middle - last.middle < gap * Double(group.count + last.count) / 2 {
            groups.removeLast()
            group = (group.count + last.count, (group.middle * Double(group.count) + last.middle * Double(last.count)) / Double(group.count + last.count))
        }
        groups.append(group)
    }
    let places = groups.flatMap { group in (0..<group.count).map { group.middle + (Double($0) - Double(group.count - 1) / 2) * gap } }
    var result = values
    for (place, index) in zip(places, order) { result[index] = place }
    return result
}
