import AppKit
import QuartzCore
import simd
import SwiftUI
import Synchronization

/// What there is to see, apart from where the camera is.
struct Scene3D: Sendable {
    var model: Model
    /// The parts by name: the board, and what can move on it.
    var pieces: [String: Piece]
    var cable: Cables?
    var page = Page.overview
    /// Pins with a ring, parts with an outline.
    var lit: Set<Int> = [], litParts: Set<String> = []
    /// The one of these pins that you selected. Then only this one lights up.
    var chosen: Int?
    /// The pins that the search found. They get a ring, and everything else gets darker.
    var found: Set<Int> = []
    var hovered: Int?, hoveredPart: String?
    /// Whether the board is this computer, so that its light is on.
    var isOn = false

    /// How much a pin lights up.
    func light(of pin: Int) -> Double {
        let isBehind = chosen.map { $0 != pin && lit.contains($0) } ?? false
        return max(lit.contains(pin) && !isBehind ? 1 : 0, pin == hovered ? 0.6 : 0)
    }
}

/// How things move, from moves.json.
struct Moves: Decodable {
    struct Cable: Decodable {
        let at: [Double], direction: [Double], from: Double, to: Double
        /// How far the plug goes in.
        let deep: Double
        var port: Place { mm(at[0], at[1], at[2]) }
        /// Here the plug waits right in front of the port.
        static let waiting = 0.62
        /// All of its metal is outside, and there is clear space in front of the port. `room` is for a plug behind another one.
        private func gap(_ room: Double) -> Double { max(5, deep + 1.5) + Self.space + room }
        private static let space = 5.0

        /// Comes in from where nothing of it can be seen, waits a moment in front of the port, then goes in.
        func move(at plug: Double, room: Double = 0) -> Place { mm(direction[0], direction[1], direction[2]) * distance(at: plug, room) }
        private func distance(at plug: Double, _ room: Double) -> Double {
            let gap = gap(room), far = to + gap + deep + 2, last = (plug - Self.waiting) / (1 - Self.waiting)
            return plug < Self.waiting ? gap + (far - gap) * pow(1 - plug / Self.waiting, 2.2) : gap * (1 - last * last * (3 - 2 * last))
        }
        /// Where the cable fades out. While it waits, that is further away, so that as much of it is visible.
        /// If it comes straight at the camera, it doesn’t fade, because there would be a hole in its plug.
        func fade(at plug: Double, room: Double, _ camera: Camera) -> (from: Double, to: Double) {
            let straight = abs(direction[2]) > 0.5 ? 0 : max(0, min(1, (camera.faces([direction[0], direction[1], direction[2]]) - 0.88) / 0.1))
            let shift = min(distance(at: plug, room), gap(room)) + straight * 100
            return (from + shift, to + shift)
        }

        /// About where the plug itself is, in or in front of the port in this box.
        func body(at box: Box, isIn: Bool, room: Double) -> Box {
            let out = isIn ? 0 : gap(room), middle = box.middle
            func range(_ way: Double, _ port: Double, _ side: ClosedRange<Double>) -> ClosedRange<Double> {
                guard abs(way) > 0.5 else { return side }
                let a = port + way * out, b = port + way * (out + Self.length)
                return min(a, b)...max(a, b)
            }
            // Along its way it starts at the face of the port.
            return Box(range(direction[0], abs(direction[0]) > 0.5 ? at[0] : middle.x, box.x), range(direction[1], abs(direction[1]) > 0.5 ? at[1] : middle.y, box.y), range(direction[2], abs(direction[2]) > 0.5 ? at[2] : middle.z, box.z))
        }
        private static let length = 22.0
    }
    let cables: [String: Cable]
    /// The key half of the Raspberry Pi 500+: y and z of its axis, by how much it turns, and by how much it moves.
    let lid: [Double]
    static let all = try! JSONDecoder().decode(Moves.self, from: Data(contentsOf: Bundle.main.resourceURL!.appending(path: "Boards/moves.json")))
}

/// Moves the camera and everything on the board, and draws it, on a thread of its own.
/// Whatever the rest of the window is busy with, the board moves on: a late picture never skips a part of the way.
final class Motion: @unchecked Sendable {
    /// Something that goes to its goal at an even speed.
    private struct Way {
        var value = 0.0, goal = 0.0, seconds = 1.0
        var isDone: Bool { value == goal }
        mutating func step(_ time: Double) { value = value < goal ? min(goal, value + time / seconds) : max(goal, value - time / seconds) }
    }
    private struct State {
        var scene: Scene3D
        var shot: Shot, goal: Shot, speed = Shot.zero, spring = Spring(duration: 1, bounce: 0)
        var plugs = Plugs(), mount = Way(value: 1, goal: 1)
        /// How visible rings and outlines are. They come and go softly.
        var rings: [Int: Double] = [:], found: [Int: Double] = [:], frames: [String: Double] = [:], wires: [Page: Double] = [:]
        /// Names sit on whole pixels once the board rests, because they are the sharpest there.
        var calm = 0.0
        var colors = Names.Colors(), size = CGSize.zero, scale = 1.0, surface: CAMetalLayer?
        /// Something still comes or goes.
        var isFading = false
        var isDirty = true, isRunning = false, last = 0.0, time = 0.0
        var waiting: [(id: Int, resume: CheckedContinuation<Void, Never>)] = [], count = 0
        /// Close enough to go on. The last bit takes long and nobody can see it.
        var isArrived: Bool { (shot - goal).magnitudeSquared < 1 && plugs.isDone && mount.isDone }
    }
    private let state: Mutex<State>
    private let names = Names()
    /// Only used while drawing.
    private var smooth: MTLTexture?, depth: MTLTexture?
    private let queue = DispatchQueue(label: "Board", qos: .userInteractive)

    init(scene: Scene3D, shot: Shot, mount: Double) {
        state = Mutex(State(scene: scene, shot: shot, goal: shot, mount: Way(value: mount, goal: mount)))
    }

    // MARK: From the window

    private func change(_ change: (inout State) -> Void) {
        let isAsleep = state.withLock { state in
            change(&state)
            state.isDirty = true
            defer { state.isRunning = true }
            return !state.isRunning
        }
        if isAsleep { queue.async { [self] in while autoreleasepool(invoking: tick) {} } }
    }

    func update(_ change: (inout Scene3D) -> Void) { self.change { change(&$0.scene) } }

    /// Flies to a shot. It takes over the speed that the camera already has.
    func fly(to shot: Shot, _ spring: Spring) {
        change { state in
            // The short way around.
            var goal = shot
            goal.direction.yaw += ((state.shot.direction.yaw - shot.direction.yaw) / 360).rounded() * 360
            (state.goal, state.spring) = (goal, spring)
        }
    }

    /// Follows the hand.
    func hold(_ shot: Shot) { change { ($0.shot, $0.goal, $0.speed) = (shot, shot, .zero) } }

    /// How far a plug goes into each of the ports at these places.
    func plug(_ goals: [Int: Double], at sockets: [Socket] = [], seconds: Double? = nil, isStack: Bool = false) { change { $0.plugs.set(goals, at: sockets, seconds: seconds, isStack: isStack) } }
    func mount(to goal: Double, seconds: Double) { change { ($0.mount.goal, $0.mount.seconds) = (goal, seconds) } }

    /// Where the camera is at the moment.
    var shot: Shot { state.withLock { $0.shot } }

    var width: Double { state.withLock { $0.size.width } }

    /// Waits until everything is where it should be, or until something else is asked for. A hidden window doesn’t move, so there is a limit.
    func arrive(limit: Double) async {
        let id: Int? = state.withLock { state in
            guard !state.isArrived else { return nil }
            state.count += 1
            return state.count
        }
        guard let id else { return }
        let alarm = Task { try? await Task.sleep(for: .seconds(limit)); finish(id) }
        await withTaskCancellationHandler {
            await withCheckedContinuation { resume in
                let isDone = state.withLock { state in
                    if state.isArrived || Task.isCancelled { return true }
                    state.waiting.append((id, resume))
                    return false
                }
                if isDone { resume.resume() }
            }
        } onCancel: { finish(id) }
        alarm.cancel()
    }
    private func finish(_ id: Int) {
        state.withLock { state in state.waiting.firstIndex { $0.id == id }.map { state.waiting.remove(at: $0).resume } }?.resume()
    }

    // MARK: Drawing

    func attach(_ surface: CAMetalLayer) { change { $0.surface = surface } }
    /// The screen was off or something covered the window.
    func refresh() { change { _ in } }
    func resize(_ size: CGSize, scale: Double) { change { ($0.size, $0.scale) = (size, scale) } }
    func paint(_ colors: Names.Colors) { change { $0.colors = colors } }

    /// Waits until the screen takes another picture, then moves everything on by the time since the last one, but never by much more than one picture.
    /// Gives back whether there is more to do.
    private func tick() -> Bool {
        let surface: CAMetalLayer? = state.withLock { state in
            let hasWork = state.isDirty || state.shot != state.goal || !state.plugs.isDone || !state.mount.isDone || state.isFading
            if hasWork, state.size.width >= 1, let surface = state.surface { return surface }
            (state.isRunning, state.last) = (false, 0)
            return nil
        }
        guard let surface else { return false }
        let drawable = surface.nextDrawable(), now = CACurrentMediaTime()
        let (current, arrived): (State, [CheckedContinuation<Void, Never>]) = state.withLock { state in
            // Pictures come a little early or late. An even pace looks smoother.
            let passed = state.last == 0 ? 1.0 / 60 : min(now - state.last, 1.0 / 15)
            state.time = state.last == 0 ? passed : state.time + (passed - state.time) * 0.3
            state.last = now
            state.isFading = Self.step(&state, state.time)
            // Without a screen there is nothing to draw on, but everything still arrives.
            state.isDirty = false
            defer { if state.isArrived { state.waiting = [] } }
            return (state, state.isArrived ? state.waiting.map(\.resume) : [])
        }
        arrived.forEach { $0.resume() }
        if let drawable { draw(current, drawable) }
        return true
    }

    private static func step(_ state: inout State, _ time: Double) -> Bool {
        var moved = false
        if state.shot != state.goal {
            state.spring.update(value: &state.shot, velocity: &state.speed, target: state.goal, deltaTime: time)
            // Closer than anyone can see.
            if (state.shot - state.goal).magnitudeSquared < 0.0004, state.speed.magnitudeSquared < 0.02 { (state.shot, state.speed) = (state.goal, .zero) }
            moved = true
        }
        if !state.plugs.isDone { state.plugs.step(time); moved = true }
        if !state.mount.isDone { state.mount.step(time); moved = true }
        func fade<Key>(_ values: inout [Key: Double], _ goal: (Key) -> Double, _ keys: some Sequence<Key>) {
            for key in Set(values.keys).union(keys) {
                let old = values[key] ?? 0, goal = goal(key)
                guard old != goal else { continue }
                let new = old < goal ? min(goal, old + time * 7) : max(goal, old - time * 7)
                values[key] = new == 0 ? nil : new
                moved = true
            }
        }
        let scene = state.scene
        fade(&state.rings, scene.light, scene.lit.union(scene.hovered.map { [$0] } ?? []))
        fade(&state.found, { scene.found.contains($0) ? 1 : 0 }, scene.found)
        fade(&state.frames, { scene.litParts.contains($0) ? 1 : $0 == scene.hoveredPart ? 0.7 : 0 }, scene.litParts.union(scene.hoveredPart.map { [$0] } ?? []))
        fade(&state.wires, { $0 == scene.page ? 1 : 0 }, scene.page.wires.isEmpty && !scene.page.hasColors && scene.page != .pins ? [] : [scene.page])
        let isCalm = (state.shot - state.goal).magnitudeSquared < 0.05, calm = max(0, min(1, state.calm + (isCalm ? time : -time) * 5))
        if calm != state.calm { state.calm = calm; moved = true }
        return moved
    }

    private func draw(_ state: State, _ drawable: CAMetalDrawable) {
        guard let painter = Painter.shared else { return }
        let target = drawable.texture
        // While the window changes its size, a picture can still have the old one.
        guard target.width == Int((state.size.width * state.scale).rounded()), target.height == Int((state.size.height * state.scale).rounded()) else { return refresh() }
        if smooth?.width != target.width || smooth?.height != target.height {
            func texture(_ format: MTLPixelFormat) -> MTLTexture? {
                let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: target.width, height: target.height, mipmapped: false)
                (what.textureType, what.sampleCount, what.usage, what.storageMode) = (.type2DMultisample, Painter.samples, .renderTarget, .private)
                return painter.device.makeTexture(descriptor: what)
            }
            (smooth, depth) = (texture(Painter.format), texture(Painter.depthFormat))
        }
        let picture = picture(state)
        guard let smooth, let depth, let commands = painter.draw(picture, into: target, smooth, depth) else { return }
        commands.present(drawable)
        commands.commit()
    }

    /// Everything on the screen for one moment of a movement.
    private func picture(_ state: State) -> Picture {
        let scene = state.scene, model = scene.model, shot = state.shot, mount = state.mount.value, open = shot.open
        let camera = Camera(shot: shot, area: CGSize(width: state.size.width, height: shot.area), whole: (model.outline, model.shot(for: .overview).direction))
        var items: [Picture.Item] = []
        func add(_ name: String, _ change: (inout Picture.Item) -> Void = { _ in }) {
            guard let piece = scene.pieces[name] else { return }
            var item = Picture.Item(piece: piece)
            change(&item)
            items.append(item)
        }
        var ground = model.table == nil ? 0.0 : 1.0
        switch model.id {
        case "cm5": add("cm5") { $0.move = mm(0, 0, Self.height(0)) }
        case "cm5io":
            // The board comes into view while the module goes down.
            ground = min(1, mount / Self.appearing)
            add("cm5io") { $0.opacity = ground }
            add("cm5") { $0.move = mm(0, 0, Self.height((mount - Self.appearing) / (1 - Self.appearing))) }
        case "pi500plus" where open > 0.001:
            let lid = Moves.all.lid
            add("pi500plus-inside")
            add("pi500plus-lid") {
                $0.fold = (lid[0], lid[1], lid[2] * open * .pi / 180)
                $0.move = mm(0, lid[3], lid[4]) * open
            }
        default: add(model.id)
        }
        if let cable = scene.cable {
            let plugs = state.plugs.list.filter { $0.depth > 0 }.map { ($0, cable[$0.socket]) }
            for (plug, (piece, port)) in plugs.sorted(by: { $0.1.piece.front(at: $0.0.place, camera) < $1.1.piece.front(at: $1.0.place, camera) }) {
                let fade = port.fade(at: plug.depth, room: plug.room, camera)
                items.append(Picture.Item(piece: piece, move: port.move(at: plug.depth, room: plug.room) + plug.place, fade: (port.port + plug.place, fade.from, fade.to)))
            }
        }
        // The status light sits at the left edge and points outward and up.
        let light = scene.isOn ? model.light.map { ($0, min(1, camera.faces([-0.6, 0, 0.8]) * 2)) } : nil
        var feet: [Picture.Foot] = []
        for (page, strength) in state.wires where model.header.foot > 0 {
            for (pin, color) in page.circles(at: model.header) {
                // A wire steps back when you select another one. Power stays power.
                let share = page == .pins ? 1 : min(1, state.rings[pin] ?? 0)
                let facing = model.header.facing, deep = 0.03 - model.header.foot
                let place = model.header.place(pin) + mm(facing.x * deep, facing.y * deep, facing.z * deep)
                feet.append(Picture.Foot(place: [Float(place.x), Float(place.y), Float(place.z), 1.1], color: [color.x, color.y, color.z, Float(strength * share)]))
            }
        }
        // Where the feet show the color of the wire, the pins stay gold and only get brighter.
        let gold = state.wires.reduce(0) { max($0, $1.key.hasColors ? $1.value : 0) }
        let tint = simd_mix(state.colors.tint, Wire.gold, SIMD4(repeating: Float(gold)))
        let found = model.header.found(state.found, camera)
        let marks = names.marks(scene, shot, camera, rings: state.rings, found: found, frames: state.frames, wires: state.wires, calm: state.calm, scale: state.scale, colors: state.colors)
        return Picture(camera: camera.tall(Shot.tallest), items: items, exposure: model.exposure, header: model.header, pins: state.rings, tint: tint, table: model.table, ground: ground, light: light, feet: feet, found: found, marks: marks, height: shot.area, top: shot.top, bottom: shot.bottom)
    }

    private static let appearing = 0.18
    /// The module comes down, slows down above the connectors, and goes in.
    private static func height(_ t: Double) -> Double {
        t <= 0 ? 45 : t < 0.74 ? 4 + 41 * (1 + cos(.pi * t / 0.74)) / 2 : 4 * (1 - pow((min(t, 1) - 0.74) / 0.26, 2))
    }
}
