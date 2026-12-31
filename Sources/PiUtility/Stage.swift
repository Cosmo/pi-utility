import SwiftUI

/// Tells the camera where to go, and the cable of the port it looks at. `Motion` moves them.
@MainActor @Observable final class Stage {
    private(set) var model: Model
    @ObservationIgnored let motion: Motion
    /// Where the camera is, or where it goes.
    private(set) var shot: Shot
    /// Whether the camera is there. Only then the pointer can choose something on the board.
    private(set) var isResting = true
    /// How high the board is. The content below slides with it.
    private(set) var area: Double
    /// Whether the board is small, or almost, so that there is room for its name.
    private(set) var isSmall: Bool

    @ObservationIgnored private var cable: Page?
    /// The page that the camera shows, or goes to.
    @ObservationIgnored private var shown: Page?
    private var canTurn: Bool { shown.map { model.stops(for: $0).count > 1 } ?? false }
    /// Whether you turned the header so that you look straight at the pins. The other pages of the header then do the same.
    @ObservationIgnored private var isStraight = false
    /// The cable of this page, and how far each of its plugs goes in.
    private(set) var port: Moves.Cable?
    private(set) var plugs: [Int: Double] = [:]
    /// What the app knows about the ports of this page, and the one that you chose.
    @ObservationIgnored private var use = Use()
    @ObservationIgnored private var chosen: Int?
    /// The port that you clicked before its page is there.
    @ObservationIgnored private var aimed: (page: Page, socket: Int)?
    @ObservationIgnored private var mount = 0.0
    /// Counts the ways of the camera, so that only the last one ends in a rest.
    @ObservationIgnored private var flight = 0

    static let glide = 0.9

    /// Reads the board in the background, so that the current one can keep moving. The module and its IO Board come together, because one turns into the other.
    static func load(model: Model, page: Page) async -> Stage {
        let names = switch model.id {
        case "cm5", "cm5io": ["cm5", "cm5io"]
        case "pi500plus": ["pi500plus", "pi500plus-lid", "pi500plus-inside"]
        default: [model.id]
        }
        let loading = names.map { name in Task { (name, await Piece.named(name)) } }
        var pieces: [String: Piece] = [:]
        for piece in loading { let (name, piece) = await piece.value; pieces[name] = piece }
        return Stage(model: model, shot: model.shot(for: page), pieces: pieces)
    }

    private init(model: Model, shot: Shot, pieces: [String: Piece]) {
        (self.model, self.shot, area, isSmall, mount) = (model, shot, shot.area, shot.area == Model.smallArea, model.hasPorts ? 1 : 0)
        motion = Motion(scene: Scene3D(model: model, pieces: pieces), shot: shot, mount: mount)
    }

    // MARK: Moving

    /// If the app can’t know what is connected, the cable shows how it would connect.
    func show(_ page: Page, use: () -> Use) async {
        let port = model.port(for: page)
        if aimed?.page != page { aimed = nil }
        if cable != page || port == nil { await unplug() }
        // Someone changed their mind while the module was in the air.
        if model.hasPorts, mount == 0 { await assemble() }
        guard !Task.isCancelled else { return }
        shown = page
        if !model.showsPins(page) { isStraight = false }
        let target = target(for: page)
        if target.open != shot.open { await open(target) } else if target != shot || !isResting { await turn(to: target) }
        guard !Task.isCancelled, port != nil else { return }
        if cable != page {
            let name = "\(model.id)\(shot.open == 1 ? "-inside" : "")-\(page.cable)"
            guard let cables = await Piece.cables(name), !Task.isCancelled else { return }
            (cable, self.port, self.use, chosen) = (page, cables.first.port, use(), nil)
            motion.update { $0.cable = cables }
        }
        if let aimed { (chosen, self.aimed) = (aimed.socket, nil) }
        plug()
    }

    private func target(for page: Page) -> Shot {
        var shot = model.shot(for: page)
        if isStraight, model.showsPins(page), let straight = model.stops(for: page).dropFirst().first { shot.direction = straight }
        return shot
    }

    /// Starts to move at once, while the window still prepares the new page. `show` or `change` then does the rest.
    func hurry(to page: Page, of model: Model? = nil) {
        guard !isFolding else { return }
        if model.map({ $0.id != self.model.id }) ?? false {
            let target = self.model.shot(of: Self.above)
            if self.model.hasPorts { motion.mount(to: 0, seconds: 1.6) }
            motion.fly(to: target, self.model.hasPorts ? Spring(duration: 1.6, bounce: 0) : spring(to: target))
            return
        }
        let target = target(for: page)
        guard target.open == shot.open, target != shot else { return }
        motion.plug([:])
        motion.fly(to: target, spring(to: target))
    }
    private var isFolding: Bool { shot.open != motion.shot.open || mount != (model.hasPorts ? 1 : 0) }

    /// Longer ways take a little longer.
    private func spring(to target: Shot) -> Spring { Spring(duration: Self.glide + min(motion.shot.direction.angle(to: target.direction) / 200, 0.6), bounce: 0) }
    private func turn(to target: Shot) async {
        await fly(to: target, spring(to: target))
    }

    /// Comes back when the camera is there.
    private func fly(to target: Shot, _ spring: Spring) async {
        flight += 1
        let mine = flight
        (shot, isResting, isSmall) = (target, false, false)
        motion.fly(to: target, spring)
        if target.area == Model.smallArea {
            Task {
                try? await Task.sleep(for: .seconds(spring.duration * 0.5))
                if mine == flight { isSmall = true }
            }
        }
        if area != target.area { withAnimation(.smooth(duration: spring.duration)) { area = target.area } }
        await motion.arrive(limit: spring.duration * 2 + 2)
        // Whoever moves it now decides when it rests.
        if mine == flight { isResting = true }
    }

    /// Lifts the key half off, or puts it back. For that, the whole keyboard is in view.
    private func open(_ target: Shot) async {
        var whole = model.shot(for: .overview)
        whole.labels = 0
        if target.open == 1 {
            if shot != model.shot(for: .overview) { await fly(to: whole, Spring(duration: 0.7, bounce: 0)) }
            guard !Task.isCancelled else { return }
            await fly(to: target, Spring(duration: 1.6, bounce: 0))
        } else {
            await fly(to: whole, Spring(duration: 1.3, bounce: 0))
            guard !Task.isCancelled else { return }
            await fly(to: target, Spring(duration: 0.7, bounce: 0))
        }
    }

    /// Follows the real cables.
    func connect(_ use: Use, _ page: Page) {
        // On the way to another port, the cable of the last one stays away.
        guard cable == page else { return }
        // What really happens counts more than what you chose before.
        if self.use.isConnected != nil, self.use != use { chosen = use.new(since: self.use) }
        self.use = use
        plug()
    }

    /// Plugs in at this port. If its page isn’t there yet, it happens as soon as it is.
    func choose(_ socket: Int, _ page: Page) {
        guard cable == page else { return aimed = (page, socket) }
        chosen = socket
        plug()
    }
    private func plug() {
        guard let cable else { return }
        plugs = model.plugs(for: cable, in: use.plugged(chosen: chosen))
        motion.plug(plugs, at: model.sockets(for: cable), isStack: cable == .poe)
    }

    private func unplug() async {
        guard cable != nil else { return }
        (cable, port, plugs, chosen) = (nil, nil, [:], nil)
        motion.plug([:])
        try? await Task.sleep(for: .seconds(0.25))
    }

    // MARK: Assembly

    /// Where the module floats above the IO Board, and the whole board with room for the module above it. Both models use the same place.
    private static let above = ("home", Shot(center: mm(100, 62.5, 49), width: 80, height: 62, top: 0, bottom: 0))
    private static let around = ("home", Shot(center: mm(77, 58, 3), width: 206, height: 130, top: 0, bottom: 0))

    /// The module turns over and goes onto its IO Board, or comes off it.
    func change(to model: Model) async {
        await unplug()
        guard !Task.isCancelled else { return }
        if self.model.hasPorts { await move(to: Self.above, mount: 0) } else { await turn(to: model.shot(of: Self.above)) }
        guard !Task.isCancelled else { return }
        // At this moment both look the same.
        self.model = model
        motion.update { $0.model = model }
        if model.hasPorts { await assemble() }
    }

    private func assemble() async { await move(to: Self.around, mount: 1) }

    private func move(to view: Model.View, mount: Double) async {
        self.mount = mount
        let time = mount == 1 ? 1 : 1.6
        if mount == 1 {
            // The camera gives the board room before it comes.
            Task {
                try? await Task.sleep(for: .seconds(0.3))
                if self.mount == 1 { motion.mount(to: 1, seconds: 1.6) }
            }
        } else { motion.mount(to: 0, seconds: 1.6) }
        await fly(to: model.shot(of: view), Spring(duration: time, bounce: 0))
        await motion.arrive(limit: 3)
    }

    // MARK: Turning by hand

    @ObservationIgnored private var grabbed: (goal: Shot, start: Shot)?

    /// Turns the board with the pointer, as if you held it. All the way around, and also to see it from below.
    func drag(by distance: CGSize) {
        if grabbed == nil {
            let now = motion.shot
            // Not while a case opens, or while the module is in the air.
            guard now.open == shot.open, zoomed == nil, mount == (model.hasPorts ? 1 : 0), isResting || canTurn else { return }
            grabbed = (shot, now)
            flight += 1
            isResting = false
        }
        var held = grabbed!.start
        held.direction = Self.pull(held.direction, by: distance)
        motion.hold(held)
    }

    /// The board goes on to the closest side where this page can be seen well.
    func drop() {
        guard let (goal, _) = grabbed else { return }
        grabbed = nil
        var target = goal
        if canTurn, let page = shown {
            target.direction = Self.stop(from: target.direction, to: motion.shot.direction, sides: model.stops(for: page))
            isStraight = model.showsPins(page) && target.direction != model.shot(for: page).direction
        }
        Task { await fly(to: target, Spring(duration: 0.6, bounce: 0.12)) }
    }

    // MARK: Zooming

    /// Where the wheel or two fingers want to go, and how far they are: 1 is there, -1 is back to the whole board.
    @ObservationIgnored private var zoomed: (way: Double, near: Page?, start: Shot)?
    /// Went to another page. What is left of the movement doesn’t count.
    @ObservationIgnored private var hasZoomed = false

    /// There are no steps in between: the camera leans towards the closest port, or back to the whole board, and then goes there. Too little, and it springs back.
    func zoom(by step: Double, at point: CGPoint, page: Page, go: (Page) -> Void) {
        if hasZoomed { return }
        if zoomed == nil {
            guard isResting, grabbed == nil else { return }
            zoomed = (0, page.isWhole ? closest(to: point)?.page : nil, shot)
            flight += 1
            isResting = false
        }
        zoomed!.way = max(-1, min(1, zoomed!.way + step))
        let (way, near, start) = zoomed!, target = way > 0 ? near : page.isWhole ? nil : .overview
        if let target, abs(way) == 1 {
            (zoomed, hasZoomed) = (nil, true)
            motion.update { $0.hoveredPart = nil }
            if way > 0, let part = closest(to: point), part.page == target, let socket = model.socket(of: part, at: point, camera) { choose(socket, target) }
            return go(target)
        }
        motion.fly(to: Self.lean(from: start, to: target.map(model.shot), by: way), Spring(duration: 0.25, bounce: 0))
        if page.isWhole { motion.update { $0.hoveredPart = way > 0 ? self.model.parts.first { $0.page == near }?.id : nil } }
    }

    func endZoom() {
        hasZoomed = false
        guard zoomed != nil else { return }
        zoomed = nil
        motion.update { $0.hoveredPart = nil }
        Task { await fly(to: shot, Spring(duration: 0.5, bounce: 0.1)) }
    }

    private var camera: Camera { Camera(shot: motion.shot, area: CGSize(width: motion.width, height: shot.area), whole: (model.outline, model.shot(for: .overview).direction)) }
    private func closest(to point: CGPoint) -> Part? {
        let camera = camera
        func far(_ part: Part) -> Double {
            part.boxes.map { box in
                let area = box.corners.map(camera.place).reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
                return hypot(max(area.minX - point.x, 0, point.x - area.maxX), max(area.minY - point.y, 0, point.y - area.maxY))
            }.min() ?? .infinity
        }
        return model.parts.filter { !$0.isInside }.min { far($0) < far($1) }
    }

    /// A little on the way to another shot, or just closer if there is none. The board keeps its height, and a case stays closed.
    nonisolated static func lean(from start: Shot, to target: Shot?, by way: Double) -> Shot {
        let soft = abs(way) * (1 - abs(way) / 3)
        guard let target, target.open == start.open else { return start.zoomed(by: 1 + soft * (way > 0 ? 0.15 : -0.1)) }
        var shot = start + (target - start).scaled(by: soft * 0.35)
        (shot.area, shot.pins) = (start.area, start.pins)
        return shot
    }

    nonisolated static func pull(_ start: Direction, by distance: CGSize) -> Direction {
        Direction(yaw: start.yaw - distance.width * 0.4, pitch: max(-90, min(90, start.pitch + distance.height * 0.4)))
    }

    /// A third of the way is enough to leave the current side.
    nonisolated static func stop(from start: Direction, to end: Direction, sides: [Direction]) -> Direction {
        func far(_ side: Direction) -> Double { side.angle(to: end) * (side == start ? 2 : 1) }
        return sides.min { far($0) < far($1) } ?? start
    }
}

extension Direction {
    /// Between where the camera stands for one and for the other.
    func angle(to other: Direction) -> Double {
        func place(_ d: Direction) -> SIMD3<Double> { let yaw = d.yaw * .pi / 180, pitch = d.pitch * .pi / 180; return [sin(yaw) * cos(pitch), -cos(yaw) * cos(pitch), sin(pitch)] }
        return acos(max(-1, min(1, (place(self) * place(other)).sum()))) * 180 / .pi
    }
}
