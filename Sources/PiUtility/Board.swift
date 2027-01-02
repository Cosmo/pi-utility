import SwiftUI

/// The board. `Motion` draws all of it, also the names. Here is only what reacts to the pointer, once the camera rests.
struct Board: View {
    let stage: Stage, page: Page, states: [Int: PinUse], isOn: Bool, found: Set<Int>
    @Binding var selection: Int?
    @Binding var openPin: Int?
    let choosePin: (Int) -> Void, choosePart: (Part) -> Void, go: (Page) -> Void

    private var model: Model { stage.model }
    private struct Marked: Equatable { let page: Page, lit: Set<Int>, chosen: Int?, found: Set<Int>, parts: Set<String>, isOn: Bool }

    var body: some View {
        GeometryReader { area in
            let shot = stage.shot, camera = Camera(shot: shot, area: CGSize(width: area.size.width, height: shot.area), whole: (model.outline, model.shot(for: .overview).direction))
            ZStack {
                Canvas3D(motion: stage.motion).frame(height: Shot.tallest).frame(height: 0, alignment: .top).frame(maxHeight: .infinity, alignment: .top).accessibilityHidden(true)
                if stage.isResting {
                    // Contacts of a module are too small to hit from further away.
                    let hasPins = model.showsPins(page) && (shot.pins == 1 || !model.hasPorts) && model.header.pitch / 2.54 * camera.scale > 2
                    Pointer(motion: stage.motion, camera: camera, header: hasPins ? model.header : nil, parts: hasPins ? parts.filter { $0.page != .pins } : parts,
                            names: shot.labels == 1 ? model.names(model.parts.filter { !$0.isInside }, camera) : [], choosePin: choosePin) { choose($0, at: $1, camera) }
                    if hasPins, let openPin { details(openPin, camera) }
                }
            }
        }
        .frame(height: stage.area)
        .onChange(of: Language.shared.catalog.code) { stage.motion.update { _ in } }
        .clipped()
        .contentShape(.rect)
        .background {
            if !page.hasSmallBoard { ZoomCatcher { step, point in if let step { stage.zoom(by: step, at: point, page: page, go: go) } else { stage.endZoom() } } }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 6)
            .onChanged { stage.drag(by: $0.translation) }
            .onEnded { _ in stage.drop() })
        .onChange(of: Marked(page: page, lit: lit, chosen: chosen, found: page == .pins ? found : [], parts: litParts, isOn: isOn), initial: true) { _, now in
            stage.motion.update { ($0.page, $0.lit, $0.chosen, $0.found, $0.litParts, $0.isOn) = (now.page, now.lit, now.chosen, now.found, now.parts, now.isOn) }
        }
    }

    /// Close up, each port of this page can be chosen on its own, and so can its plug.
    private var parts: [Part] {
        let parts = model.parts.filter { $0.isInside == (stage.shot.open == 1) }, sockets = model.sockets(for: page)
        // Seen from above, an upper port covers the lower one, so it comes later.
        let own = sockets.isEmpty ? parts.filter { $0.page == page && $0.id != "Power Button" } : sockets.sorted { $0.box.z.lowerBound < $1.box.z.lowerBound }.map { Part(id: $0.name, page: page, side: .bottom, lines: [], boxes: [$0.box]) }
        guard !page.isWhole, !page.isOnHeader else { return parts }
        return parts.filter { part in part.page != page || part.id == "Power Button" } + own.map { part in
            var part = part
            let socket = sockets.firstIndex { $0.name == part.id }
            if page == page.entry, let port = stage.port, let depth = stage.plugs[socket ?? 0] { part.boxes += part.boxes.map { port.body(at: $0, isIn: depth == 1, room: socket.map { sockets[$0].room } ?? 0) } }
            return part
        }
    }
    private func choose(_ part: Part, at point: CGPoint?, _ camera: Camera) {
        if part.page == page, !page.isOnHeader, part.id != "Power Button" { return stage.choose(model.sockets(for: page).firstIndex { $0.name == part.id } ?? 0, page) }
        // A single port also gets its plug when you click it.
        if model.port(for: part.page) != nil, part.id != "Power Button" { stage.choose(model.socket(of: part, at: point, camera) ?? 0, part.page) }
        choosePart(part)
    }
    private var litParts: Set<String> { Set(model.parts.filter { part in part.page == page || part.page == .pins && (page.isOnHeader || page == .supply) }.filter { $0.id != "Power Button" || page == .power }.map(\.id)) }

    /// The pins of this page and the selected one.
    private var lit: Set<Int> {
        guard model.showsPins(page) else { return [] }
        return Set(model.pins(for: page).map(\.id) + (page == .pins ? found : []) + [page == .pins ? selection : chosen].compactMap { $0 })
    }
    /// Your own board shows its I²C devices instead of a list of pins, so there a pin is only selected while its details are open.
    private var chosen: Int? {
        guard let selection, openPin != nil || page == .pins || !(page == .i2c && isOn) else { return nil }
        return openPin != nil || page == .pins || model.pins(for: page).contains { $0.id == selection } ? selection : nil
    }

    /// One popover for all pins, at the place of the open one.
    private func details(_ number: Int, _ camera: Camera) -> some View {
        let item = model.header.pin(number) ?? model.header.pins[0], size = max(model.header.pitch * camera.scale, 12)
        return Color.clear.frame(width: size, height: size)
            .popover(isPresented: Binding { openPin == number } set: { if !$0, openPin == number { openPin = nil } }, arrowEdge: .bottom) {
                PinDetails(pin: item, state: item.gpio.flatMap { states[$0] }, go: go)
            }
            .id(number)
            .position(camera.place(model.header.place(number)))
            .allowsHitTesting(false)
    }
}

/// One surface over the board. It knows which pin, part or name is under the pointer.
private struct Pointer: View {
    let motion: Motion, camera: Camera, header: Header40?, parts: [Part], names: [Spot]
    let choosePin: (Int) -> Void, choosePart: (Part, CGPoint?) -> Void
    @State private var hovered: Target?

    private enum Target: Equatable {
        case pin(Int), part(Part)
        static func == (a: Target, b: Target) -> Bool {
            switch (a, b) {
            case (.pin(let a), .pin(let b)): a == b
            case (.part(let a), .part(let b)): a.id == b.id
            default: false
            }
        }
    }

    private func target(at point: CGPoint) -> Target? {
        if let pin = header?.pin(at: point, camera) { return .pin(pin) }
        return (parts.last { $0.outlines(camera).contains { $0.contains(point) } } ?? names.first { $0.area.insetBy(dx: -3, dy: -3).contains(point) }?.part).map(Target.part)
    }
    private func choose(_ target: Target, at point: CGPoint) {
        switch target {
        case .pin(let pin): choosePin(pin)
        case .part(let part): choosePart(part, point)
        }
    }
    private var help: String {
        switch hovered {
        case .pin(let pin): header?.pin(pin)?.name ?? ""
        case .part(let part): names.isEmpty ? part.id : ""
        case nil: ""
        }
    }

    var body: some View {
        Color.clear.contentShape(.rect)
            .onContinuousHover { phase in
                let target = if case .active(let point) = phase { target(at: point) } else { Target?.none }
                guard target != hovered else { return }
                hovered = target
                motion.update {
                    ($0.hovered, $0.hoveredPart) = (nil, nil)
                    switch target {
                    case .pin(let pin): $0.hovered = pin
                    case .part(let part): $0.hoveredPart = part.id
                    case nil: break
                    }
                }
            }
            .onDisappear { motion.update { ($0.hovered, $0.hoveredPart) = (nil, nil) } }
            .onTapGesture { point in target(at: point).map { choose($0, at: point) } }
            .help(tr(help))
            .accessibilityChildren {
                ForEach(header?.pins ?? []) { item in Button(tr("Pin {value}", String(item.id)) + ", " + tr(item.name)) { choosePin(item.id) } }
                ForEach(parts) { part in Button(tr(part.id)) { choosePart(part, nil) } }
            }
    }
}

/// A pin that the search found: the line along the part that can be seen, how far its ring is away from that, and how visible it is.
struct FoundPin { let tip: CGPoint, end: CGPoint, reach: Double, strength: Double }

extension Header40 {
    func found(_ strengths: [Int: Double], _ camera: Camera) -> [FoundPin] {
        // Nothing shines through the board.
        let facing = max(0, min(1, camera.faces(self.facing) * 6 - 0.3))
        guard facing > 0, !strengths.isEmpty else { return [] }
        let odd = place(1), even = place(2), a = camera.place(odd), b = camera.place(even), apart = hypot(a.x - b.x, a.y - b.y)
        let isOddInFront = (SIMD3(odd.x - even.x, odd.y - even.y, odd.z - even.z) * camera.back).sum() > 0
        return strengths.sorted { $0.key < $1.key }.map { pin, strength in
            let top = place(pin), tip = camera.place(top), foot = camera.place(mm(top.x - self.facing.x * length, top.y - self.facing.y * length, top.z - self.facing.z * length))
            // The front row hides the lower part of the back row.
            let long = hypot(foot.x - tip.x, foot.y - tip.y), seen = (pin % 2 == 1) == isOddInFront ? long : min(long, max(0, apart - 0.2 * pitch * camera.scale)), share = long > 0.01 ? min(seen / long, pin % 2 == 1 ? 1 - covered / length : 1) : 0
            return FoundPin(tip: tip, end: CGPoint(x: tip.x + (foot.x - tip.x) * share, y: tip.y + (foot.y - tip.y) * share), reach: (length > 0 ? 0.42 : 0.65) * pitch * camera.scale, strength: strength * facing)
        }
    }

    /// The pin at a point on the screen, from its tip down to the board. Where one stands in front of another, it is the front one.
    func pin(at point: CGPoint, _ camera: Camera) -> Int? {
        let unit = pitch / 2.54 * camera.scale
        let found = pins.map { pin in
            let top = place(pin.id), a = camera.place(top), b = camera.place(mm(top.x - facing.x * length, top.y - facing.y * length, top.z - facing.z * length))
            let way = CGPoint(x: b.x - a.x, y: b.y - a.y), long = way.x * way.x + way.y * way.y
            let along = long == 0 ? 0 : max(0, min(1, ((point.x - a.x) * way.x + (point.y - a.y) * way.y) / long))
            return (id: pin.id, far: hypot(a.x + way.x * along - point.x, a.y + way.y * along - point.y) / unit, front: (SIMD3(top.x, top.y, top.z) * camera.back).sum())
        }
        // Its metal counts first, then the space around it.
        return (found.filter { $0.far < 0.6 }.max { $0.front < $1.front } ?? found.min { $0.far < $1.far }.flatMap { $0.far < 1.6 ? $0 : nil })?.id
    }
}

/// Listens to the scroll wheel and to two fingers on the trackpad, wherever the pointer is over the board.
private struct ZoomCatcher: NSViewRepresentable {
    /// By how much, and where. Nothing at the end.
    let zoom: (Double?, CGPoint) -> Void
    func makeNSView(context _: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context _: Context) { view.zoom = zoom }
    static func dismantleNSView(_ view: Catcher, coordinator _: ()) { view.stop() }

    final class Catcher: NSView {
        var zoom: (Double?, CGPoint) -> Void = { _, _ in }
        private var monitor: Any?, end: Task<Void, Never>?
        override var isFlipped: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in self.map { $0.take(event) ? nil : event } ?? event }
        }
        func stop() {
            monitor.map(NSEvent.removeMonitor)
            (monitor, end) = (nil, nil)
        }

        private func take(_ event: NSEvent) -> Bool {
            let point = convert(event.locationInWindow, from: nil)
            guard event.window === window, bounds.contains(point) else { return false }
            if let step = Self.step(event) { zoom(step, point) }
            end?.cancel()
            // A wheel doesn’t say when it stops.
            let isLast = !event.phase.isDisjoint(with: [.ended, .cancelled]) || !event.momentumPhase.isDisjoint(with: [.ended, .cancelled])
            end = Task { [weak self] in
                if !isLast { try? await Task.sleep(for: .seconds(event.type == .scrollWheel && !event.hasPreciseScrollingDeltas ? 0.35 : 0.6)) }
                if !Task.isCancelled { self?.zoom(nil, point) }
            }
            return true
        }

        /// 1 is all the way to another page. That takes three clicks of a wheel.
        private static func step(_ event: NSEvent) -> Double? {
            if event.type == .magnify { return event.magnification * 2.5 }
            guard event.momentumPhase.isEmpty, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return nil }
            return event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 110 : max(-0.36, min(0.36, event.scrollingDeltaY * 0.36))
        }
    }
}
