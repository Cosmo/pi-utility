import SwiftUI

/// The boards that the settings below are for, like the fingerprints of Touch ID.
struct BoardBubbles: View {
    let model: Model
    private let documents = StartupDocuments.shared
    @Environment(\.undoManager) private var undo
    @State private var isAsking = false
    @State private var serial = ""
    /// With many boards they move closer together, so that the plus stays in view.
    private var width: Double { min(138, max(92, 684 / Double(documents.shown.count + 2))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Apply Settings To")).font(.headline)
                Text(tr(note)).font(.subheadline).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(documents.shown) { section in
                        BoardBubble(section: section, width: width, isOn: documents.chosen.contains(section.id), toggle: { documents.toggle(section) }, remove: { documents.remove(section, undo) })
                    }
                    BoardBubble(section: .all, width: width, isOn: documents.target == .all, toggle: { documents.toggle(.all) }, remove: nil)
                    plus
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // The first name starts where the text above does.
            .padding(.leading, -(width - BoardBubble.size) / 2)
        }
        .padding(.horizontal, 10).frame(maxWidth: 704, alignment: .leading).padding(.horizontal, 20)
        .onChange(of: model.id, initial: true) { documents.show(model) }
        .alert(tr("Add a Raspberry Pi"), isPresented: $isAsking) {
            TextField(tr("Serial Number"), text: $serial)
            Button(tr("Add")) { if let new = documents.single(serial) { documents.add(new, undo) } }.disabled(documents.single(serial) == nil)
            Button(tr("Cancel"), role: .cancel) {}
        } message: { Text(tr("Enter the serial number. To find it on that Raspberry Pi, go to System Settings > General > About.")) }
    }

    private var note: String {
        switch documents.target {
        case .root: "With nothing selected, changes apply to every model without its own setting."
        case .all: "Changes apply to every model."
        default: "Changes apply to every Raspberry Pi you select."
        }
    }

    private var plus: some View {
        VStack(spacing: 6) {
            Circle().strokeBorder(.primary.opacity(0.14), lineWidth: 1).background(.primary.opacity(0.03), in: .circle).frame(width: BoardBubble.size, height: BoardBubble.size)
                .overlay { Image(systemName: "plus").font(.system(size: 21)).foregroundStyle(.secondary) }
            Text(tr("Add Raspberry Pi")).font(.system(size: 11.5)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: width - 14)
        }
        .frame(width: width).accessibilityHidden(true)
        .overlay { MenuButton(label: "Add Raspberry Pi", value: nil) { menu } }
    }

    private var menu: NSMenu {
        let menu = NSMenu(), missing = documents.missing
        for section in missing.filter({ !$0.isSingle }) { menu.addItem(MenuButton.Item(section.name) { documents.add(section, undo) }) }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        for section in missing.filter(\.isSingle) { menu.addItem(MenuButton.Item(tr("Only {value}", tr(section.name))) { documents.add(section, undo) }) }
        menu.addItem(MenuButton.Item("Serial Number…") { serial = ""; isAsking = true })
        return menu
    }
}

private struct BoardBubble: View {
    static let size = 60.0
    let section: StartupSection, width: Double, isOn: Bool, toggle: () -> Void, remove: (() -> Void)?
    @State private var isHovered = false

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 6) {
                Circle().fill(.primary.opacity(isOn ? 0.05 : 0.03)).frame(width: Self.size, height: Self.size)
                    .overlay { picture.grayscale(isOn ? 0 : 1).opacity(isOn ? 1 : 0.4) }
                    .overlay { Circle().strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.08)), lineWidth: isOn ? 2.5 : 1) }
                    .overlay(alignment: .bottomTrailing) {
                        if isOn { Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).symbolRenderingMode(.palette).foregroundStyle(.white, .tint).background(.background, in: .circle.inset(by: -2)) }
                    }
                Text(tr(section.name)).font(.system(size: 11.5)).foregroundStyle(isOn ? .primary : .secondary).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(width: width - 14)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
        .frame(width: width)
        .overlay(alignment: .topLeading) {
            if isHovered, let remove {
                Button(tr("Remove {value}", tr(section.name)), systemImage: "xmark.circle.fill", action: remove).labelStyle(.iconOnly).buttonStyle(.plain)
                    .font(.system(size: 17)).symbolRenderingMode(.palette).foregroundStyle(.white, .gray).help(tr("Remove"))
                    .offset(x: (width - Self.size) / 2 - 4, y: -3)
            }
        }
        .onHover { isHovered = $0 }
        .contextMenu { if let remove { Button(tr("Remove"), action: remove) } }
        .accessibilityAction(named: "Remove") { remove?() }
    }

    private static let pictures = Dictionary(uniqueKeysWithValues: Model.all.compactMap { model in
        Bundle.main.url(forResource: model.id, withExtension: "png", subdirectory: "Models").flatMap(NSImage.init).map { (model.id, $0) }
    })
    @ViewBuilder private var picture: some View {
        if let image = section.model.flatMap({ Self.pictures[$0] }) { Image(nsImage: image).resizable().interpolation(.high).frame(width: Self.size - 12, height: Self.size - 12) } else {
            Image(systemName: section == .all ? "square.stack.3d.up" : "number").font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
        }
    }
}
