import SwiftUI

/// The settings of config.txt for the boards that are selected above, or those of cmdline.txt.
struct StartupRows: View {
    let page: Page
    private let documents = StartupDocuments.shared
    @Environment(\.undoManager) private var undo
    /// The setting with an open explanation.
    @State private var info: String?
    /// The setting that another page led to.
    @State private var lit: String?

    var body: some View {
        let selection = page == .startup ? StartupSection.boards : documents.selection
        ScrollViewReader { list in
            Form {
                ForEach(Plain.groups.filter { $0.page == page }, id: \.name) { group in
                    let rows = group.ids.compactMap { id in StartupSetting.all.first { $0.id == id } }.map { setting in (setting, selection.filter { $0.settings.contains(setting) }) }.filter { documents.has($0.0.file) && !$0.1.isEmpty }
                    if !rows.isEmpty { Section(tr(group.name)) { ForEach(rows, id: \.0.id) { row($0.0, $0.1) } } }
                }
                let others = documents.state.others
                if !others.isEmpty, page == .hardware {
                    Section {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(others.count == 1 ? tr("1 More Setting") : tr("{value} More Settings", String(others.count)))
                                Text(tr(others.count == 1 ? "This app doesn’t change it." : "This app doesn’t change them.")).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            about("more", "More Settings") {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(tr("In config.txt:")).font(.subheadline).foregroundStyle(.secondary)
                                    ForEach(others.indices, id: \.self) { index in
                                        if let filter = others[index].filter, index == 0 || others[index - 1].filter != filter { code(filter, .config).padding(.top, 4) }
                                        code(others[index].text, .config)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: documents.wanted, initial: true) {
                guard page == .hardware, let id = documents.wanted else { return }
                documents.wanted = nil
                Task {
                    // First the page has to be there.
                    try? await Task.sleep(for: .seconds(0.3))
                    withAnimation { list.scrollTo(id, anchor: .center); lit = id }
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation(.easeOut(duration: 0.6)) { if lit == id { lit = nil } }
                }
            }
        }
    }

    // MARK: Rows

    /// The board, and what it has.
    private typealias Found = (section: StartupSection, value: String?, isOn: Bool)

    private func row(_ setting: StartupSetting, _ sections: [StartupSection]) -> some View {
        let plain = Plain.of(setting), all = sections.map { section -> Found in let value = documents.state.value(setting, on: section); return (section, value, Plain.isOn(value, setting)) }
        let on = all.filter(\.isOn), values = Set(on.compactMap(\.value)), value = values.first ?? setting.guide.standard ?? setting.value
        let choices = setting.isSwitch || setting.isCurve ? [] : StartupFiles.lines(setting.line(with: value), of: setting.file).first?.parts.first?.choices ?? []
        return HStack(spacing: 10) {
            Toggle(tr(plain.name), sources: all.map { one in Binding { one.isOn } set: { _ in } }, isOn: \.self).toggleStyle(.checkbox).labelsHidden().disabled(!canChange(setting, all)).allowsHitTesting(false)
                // A click on a dash turns it on everywhere, in one step.
                .overlay { Button(tr(plain.name)) { turn(setting, sections, on: on.count < all.count) }.buttonStyle(Invisible()).disabled(!canChange(setting, all)).accessibilityHidden(true) }
                .accessibilityAction { turn(setting, sections, on: on.count < all.count) }
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(plain.name))
                // The text can change, but it is always there, so that no row moves.
                if let about = plain.about {
                    if let warning = warning(setting, plain, on) { Label(tr(warning), systemImage: "exclamationmark.triangle.fill").labelStyle(Warning()) } else { Text(tr(about)).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            .lineLimit(1).layoutPriority(1)
            Spacer(minLength: 12)
            if let remark = remark(all, on) { ViewThatFits(in: .horizontal) { ForEach(remark, id: \.self) { Text(tr($0)).lineLimit(1).fixedSize() } }.foregroundStyle(.secondary) }
            if !choices.isEmpty {
                let shown = values.count > 1 ? "Multiple Values" : plain.word(value)
                PopUpLabel(value: shown, isOn: !on.isEmpty).overlay {
                    if !on.isEmpty { MenuButton(label: plain.name, value: shown) { menu(choices, values.count == 1 ? value : nil, setting, sections) } }
                }
            } else if !setting.isSwitch, !setting.isCurve, setting.file == .config, !on.isEmpty { Text(tr(values.count > 1 ? "Multiple Values" : plain.word(value))).foregroundStyle(.secondary) }
            about(setting.id, plain.name) { details(setting, plain) }
        }
        .contentShape(.rect)
        .background { RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(lit == setting.id ? 0.2 : 0)).padding(.horizontal, -7).padding(.vertical, -5) }
        .help(canChange(setting, all) ? "" : tr("To turn this off, select {value}.", tr(all[0].section.family.flatMap { id in StartupSection.boards.first { $0.id == id }?.name } ?? "every Raspberry Pi")))
    }

    /// Only if the selected boards don’t agree. The first one that fits is on the page.
    private func remark(_ all: [Found], _ on: [Found]) -> [String]? {
        guard !on.isEmpty, on.count < all.count else { return nil }
        let off = all.filter { !$0.isOn }, count = tr("On {value} of {total}", on.count, all.count)
        return on.count == 1 ? [tr("Only {value}", tr(on[0].section.name)), count] : off.count == 1 ? [tr("Not on {value}", tr(off[0].section.name)), count] : [count]
    }

    private func warning(_ setting: StartupSetting, _ plain: Plain, _ on: [Found]) -> String? {
        func has(_ id: String, _ section: StartupSection) -> Bool { StartupSetting.all.first { $0.id == id }.map { Plain.isOn(documents.state.value($0, on: section), $0) } ?? false }
        if setting.id == "dtparam=uart0_console", on.contains(where: { has("dtparam=uart0", $0.section) }) { return "Turn off Serial Port, which uses the same pins." }
        if setting.id == "dtoverlay=dwc2", on.contains(where: { $0.value != "host" }), documents.lacksNetwork { return "Turn this off and on again to set up the connection." }
        if setting.id == "dtoverlay", on.contains(where: { $0.value.map(documents.lacksOverlay) ?? false }) { return "Update Pectin to use this card." }
        return on.lazy.compactMap { $0.value.flatMap { plain.warnings[$0] } }.first
    }

    private func canChange(_ setting: StartupSetting, _ all: [Found]) -> Bool {
        all.contains { !$0.isOn } || all.contains { one in documents.canTurnOff(setting, on: one.section) || all.contains { $0.section.id == one.section.family } }
    }
    private func turn(_ setting: StartupSetting, _ sections: [StartupSection], on: Bool) {
        documents.set(setting, to: on ? setting.value : nil, on: goal(sections.filter { !on || !Plain.isOn(documents.state.value(setting, on: $0), setting) }), undo)
    }
    private func goal(_ sections: [StartupSection]) -> Set<StartupSection> { documents.target.map { [$0] } ?? Set(sections) }

    private func menu(_ choices: [String], _ now: String?, _ setting: StartupSetting, _ sections: [StartupSection]) -> NSMenu {
        let menu = NSMenu()
        for value in choices { menu.addItem(MenuButton.Item(Plain.of(setting).word(value), Plain.of(setting).hints[value], isOn: value == now) { documents.set(setting, to: value, on: goal(sections), undo) }) }
        return menu
    }

    // MARK: Details

    private func about(_ id: String, _ name: String, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        Button(tr("About {value}", tr(name)), systemImage: "info.circle") { info = info == id ? nil : id }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.system(size: 15))
            .popover(isPresented: Binding { info == id } set: { if !$0, info == id { info = nil } }, arrowEdge: .trailing) {
                content().padding(16).frame(width: 360, alignment: .leading).background { Color(nsColor: .windowBackgroundColor).padding(-20) }
            }
    }
    private func code(_ line: String, _ file: StartupFile) -> some View { Text(file.colored(line)).font(.system(size: 12, design: .monospaced)).textSelection(.enabled) }

    /// The only place with the real keys and values.
    private func details(_ setting: StartupSetting, _ plain: Plain) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr(plain.name)).font(.headline)
                ForEach(plain.info, id: \.self) { Text(LocalizedStringKey(tr($0))).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                if setting.file == .options {
                    Text(tr("In cmdline.txt, for every Raspberry Pi:")).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    code(setting.line, .options)
                } else {
                    ForEach(((documents.target == .root ? [.root] : []) + documents.shown).filter { $0.settings.contains(setting) }) { section in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr(section.name)).font(.subheadline).foregroundStyle(.secondary)
                            if let value = documents.state.value(setting, on: section) { code(setting.line(with: value), .config) } else { Text(tr("Not in config.txt")).font(.system(size: 12)).foregroundStyle(.tertiary) }
                        }
                    }
                }
            }
        }
    }
}

private struct Warning: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) { configuration.icon.foregroundStyle(.yellow); configuration.title.foregroundStyle(.secondary) }.font(.subheadline)
    }
}
private struct Invisible: ButtonStyle { func makeBody(configuration _: Configuration) -> some View { Color.clear.contentShape(.rect) } }
