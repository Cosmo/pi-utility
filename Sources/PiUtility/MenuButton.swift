import SwiftUI

/// Opens a menu with a click, above whatever it lies on. A `Menu` of SwiftUI changes how its label looks.
struct MenuButton: NSViewRepresentable {
    let label: String, value: String?, menu: () -> NSMenu
    func makeNSView(context _: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context _: Context) {
        view.menuToOpen = menu
        view.setAccessibilityLabel(tr(label))
        view.setAccessibilityValue(value.map(tr))
    }

    final class Catcher: NSView {
        var menuToOpen: () -> NSMenu = { NSMenu() }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func mouseDown(with _: NSEvent) { open() }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
        override func accessibilityPerformPress() -> Bool { open(); return true }
        private func open() {
            let menu = menuToOpen()
            // Above the button if there isn’t enough room below, so that nothing is hidden.
            let below = window.map { $0.convertPoint(toScreen: convert(NSPoint(x: 0, y: bounds.maxY + 4), to: nil)).y - ($0.screen?.visibleFrame.minY ?? 0) } ?? .infinity
            menu.popUp(positioning: nil, at: NSPoint(x: -14, y: below < menu.size.height ? -4 - menu.size.height : bounds.maxY + 4), in: self)
        }
    }

    final class Item: NSMenuItem {
        private let run: () -> Void
        init(_ title: String, _ about: String? = nil, isOn: Bool = false, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: tr(title), action: #selector(choose), keyEquivalent: "")
            (target, state, subtitle) = (self, isOn ? .on : .off, about.map(tr))
        }
        required init(coder _: NSCoder) { fatalError() }
        @objc private func choose() { run() }
    }
}

/// What people see below it: the value, and a symbol like the one of a pop-up button.
struct PopUpLabel: View {
    let value: String
    var isOn = true
    var body: some View {
        HStack(spacing: 7) {
            Text(tr(value))
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5, weight: .semibold)).frame(width: 19, height: 19).background(.primary.opacity(isOn ? 0.08 : 0.04), in: .circle)
        }
        .opacity(isOn ? 1 : 0.35).accessibilityHidden(true)
    }
}
