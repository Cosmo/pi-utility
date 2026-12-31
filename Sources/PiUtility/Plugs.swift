import SwiftUI

/// One of the ports on a page that takes the same plug.
struct Socket: Sendable {
    let name: String
    /// How far it is from the port that the cable was made for.
    let move: Place
    let box: Box
    /// How much further away its plug waits, because there is another one right above it.
    var room = 0.0
}

extension Model {
    /// All ports of a page, the one that the cable was made for first. Empty if there is only one.
    func sockets(for page: Page) -> [Socket] {
        guard hasPorts, shot(for: page).open == 0 else { return [] }
        let parts = parts.filter { $0.page == page }
        func all(_ boxes: [(name: String, box: Box)]) -> [Socket] {
            guard let first = boxes.first?.box.middle, boxes.count > 1 else { return [] }
            return boxes.map { let middle = $0.box.middle; return Socket(name: $0.name, move: mm(middle.x - first.x, middle.y - first.y, middle.z - first.z), box: $0.box, room: $0.name.hasPrefix("Lower") ? 14 : 0) }
        }
        switch page {
        case .usb where id.hasPrefix("pi500"):
            guard let usb2 = parts.first(where: { $0.id == "USB 2" }), let usb3 = parts.first(where: { $0.id == "USB 3" }) else { return [] }
            return all([("Left USB 3 Port", usb3.boxes[0]), ("Right USB 3 Port", usb3.boxes[1]), ("USB 2 Port", usb2.boxes[0])])
        case .usb:
            // Two on top of each other.
            return all(["USB 3", "USB 2"].compactMap { name in parts.first { $0.id == name } }.flatMap { part in
                let box = part.boxes[0], half = (box.z.lowerBound + box.z.upperBound) / 2
                return [("Upper \(part.id) Port", Box(box.x, box.y, half...half + Self.stack)), ("Lower \(part.id) Port", Box(box.x, box.y, half - Self.stack...half))]
            })
        case .hdmi: return all(zip(["HDMI 0 Port", "HDMI 1 Port"], parts.flatMap(\.boxes)).map { ($0, $1) })
        // On the Raspberry Pi 5, port 0 is the right one.
        case .camera: return all(zip(["CAM/DISP 0", "CAM/DISP 1"], id == "pi5" ? parts.flatMap(\.boxes).reversed() : parts.flatMap(\.boxes)).map { ($0, $1) })
        default: return []
        }
    }
    /// Between two USB ports on top of each other.
    private static let stack = 8.5
}

extension Box {
    var middle: Place { mm((x.lowerBound + x.upperBound) / 2, (y.lowerBound + y.upperBound) / 2, (z.lowerBound + z.upperBound) / 2) }
}

extension Model {
    /// Which of the ports of a part you mean: the one at this point in front of all others, or its first one.
    func socket(of part: Part, at point: CGPoint?, _ camera: Camera) -> Int? {
        let all = sockets(for: part.page).enumerated().filter { _, socket in
            let middle = socket.box.middle
            return part.boxes.contains { $0.x.contains(middle.x) && $0.y.contains(middle.y) && $0.z.contains(middle.z) }
        }
        func front(_ socket: Socket) -> Double { let middle = socket.box.middle; return (SIMD3(middle.x, middle.y, middle.z) * camera.back).sum() }
        let hit = point.flatMap { point in all.filter { Outline(points: $0.element.box.corners.map(camera.place)).path(in: .zero).contains(point) }.max { front($0.element) < front($1.element) } }
        return (hit ?? all.first)?.offset
    }
}

extension Model {
    /// How far the plugs of a page go in: one is in its port, the others wait. Right above the one that is in there is none, because it would hide it.
    func plugs(for page: Page, in plugged: Int?) -> [Int: Double] {
        // The HAT and its network cable.
        if page == .poe { return [0: 1, 1: 1] }
        let moves = sockets(for: page).map(\.move)
        guard !moves.isEmpty else { return [0: plugged == nil ? Moves.Cable.waiting : 1] }
        let own = plugged.flatMap { moves.indices.contains($0) ? moves[$0] : nil }
        var plugs: [Int: Double] = [:]
        for (socket, move) in moves.enumerated() {
            if let own, move.x == own.x, move.y == own.y, move.z > own.z { continue }
            plugs[socket] = socket == plugged ? 1 : Moves.Cable.waiting
        }
        return plugs
    }
}

/// What the app knows about the plugs of a page.
struct Use: Equatable, Sendable {
    /// Nothing if there is no way to tell.
    var isConnected: Bool?
    /// Which ports are in use, by their place in `sockets`. Nothing if there is no way to tell.
    var sockets: Set<Int>?

    /// The one port with a plug in it: the one that you chose, or else the first one in use. Nothing if nothing is connected.
    func plugged(chosen: Int?) -> Int? { chosen ?? (isConnected == false ? nil : sockets?.min() ?? 0) }

    /// The port where something was connected since then.
    func new(since old: Use) -> Int? { sockets?.subtracting(old.sockets ?? []).min() }
}

/// The plugs of a page. Each port has its own, on its way in or out.
struct Plugs: Sendable {
    struct Plug: Sendable {
        let socket: Int
        /// Beside the port that the cable was made for.
        let place: Place
        let room: Double
        /// 0 is far away, 1 is in the port.
        var depth = 0.0, goal: Double, seconds: Double
        /// Before it moves.
        var pause = 0.0
        fileprivate var isDone: Bool { depth == goal }

        fileprivate mutating func step(_ time: Double) {
            if pause > 0 { pause -= time; return }
            depth = depth < goal ? min(goal, depth + time / seconds) : max(goal, depth - time / seconds)
        }
    }
    private(set) var list: [Plug] = []
    /// What comes first in a stack is larger, and takes its time.
    private static let first = 1.2
    var isDone: Bool { list.allSatisfy(\.isDone) }

    /// How far each plug goes in. Without a goal it leaves. In a stack, each one waits until the one before is in.
    mutating func set(_ goals: [Int: Double], at sockets: [Socket], seconds: Double? = nil, isStack: Bool = false) {
        // One comes out before the next one goes in.
        let isChange = list.contains { $0.goal == 1 && (goals[$0.socket] ?? 0) < 1 && $0.depth > 0 }
        // On another page they are gone quickly.
        let leaving = goals.isEmpty ? 0.25 : 0.8, deepest = list.map(\.depth).max() ?? 0
        for index in list.indices {
            let goal = goals[list[index].socket] ?? 0
            guard goal != list[index].goal else { continue }
            (list[index].goal, list[index].seconds) = (goal, seconds ?? (goal == 0 ? leaving : 1.3))
            // They leave together, so that no cable goes through another one.
            list[index].pause = goals.isEmpty ? (deepest - list[index].depth) * leaving : isChange && goal == 1 ? 0.25 : 0
        }
        for (socket, goal) in goals.sorted(by: { $0.key < $1.key }) where !list.contains(where: { $0.socket == socket }) {
            let port = sockets.indices.contains(socket) ? sockets[socket] : nil
            list.append(Plug(socket: socket, place: port?.move ?? mm(0, 0), room: port?.room ?? 0, goal: goal, seconds: seconds ?? (isStack && socket == 0 ? Self.first : 0.75), pause: isStack && socket > 0 ? Self.first : 0))
        }
    }

    mutating func step(_ time: Double) {
        for index in list.indices { list[index].step(time) }
        list.removeAll { $0.goal == 0 && $0.depth == 0 }
    }
}
