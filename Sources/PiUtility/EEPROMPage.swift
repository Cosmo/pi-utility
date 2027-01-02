import SwiftUI
import UniformTypeIdentifiers

/// The settings of the chip in this Raspberry Pi.
struct ChipPage: View {
    let chip: ChipSettings, screen: Screen
    private let boot = BootVolume.shared
    @State private var tab = ChipSetting.Tab.startup
    @State private var info: String?
    @State private var isApplying = false
    @State private var isRestarting = false
    @State private var problem: (title: String, reason: String)?

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Settings"), selection: $tab) { ForEach(ChipSetting.Tab.allCases) { Text(tr($0.rawValue)).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize().padding(.top, 4).padding(.bottom, 8)
            Form {
                if tab == .startup { order }
                if tab == .versions { VersionRows(chip: chip) { isApplying = chip.canApply } }
                ForEach(ChipSetting.groups.filter { $0.tab == tab }, id: \.name) { group in
                    let settings = group.settings.filter { $0.fits(chip.model.id) }
                    Section(tr(group.name == "microSD Card" && chip.model.id.hasPrefix("cm5") ? "eMMC or microSD Card" : group.name)) { ForEach(settings) { row($0, isIndented: settings.contains(where: \.isToggle)) } }
                }
                let others = chip.now.others(than: ChipSetting.known.subtracting(ChipSetting.groups.flatMap(\.settings).filter { !$0.fits(chip.model.id) }.map(\.key)))
                if tab == .trouble, !others.isEmpty {
                    Section { VStack(alignment: .leading, spacing: 5) { ForEach(others.indices, id: \.self) { code(others[$0]) } } } header: { Text(tr("More Settings")) } footer: { Text(tr("This app doesn’t change these.")).foregroundStyle(.secondary) }
                }
            }
            .formStyle(.grouped).id(tab)
            Divider()
            bar
        }
        .onChange(of: chip.canApply, initial: true) { screen.apply = chip.canApply ? { isApplying = true } : nil }
        .onDisappear { screen.apply = nil }
        .task(id: boot.folder) { await chip.check() }
        .sheet(isPresented: $isApplying) { ChipSheet(chip: chip) }
        .confirmationDialog(tr("Are you sure you want to restart your Raspberry Pi now?"), isPresented: $isRestarting) { Button(tr("Restart")) { Task { await restart() } } } message: { Text(tr("Keep the power connected until macOS has started.")) }
        .alert(tr(problem?.title ?? ""), isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(tr(problem?.reason ?? "")) }
    }

    @ViewBuilder private var order: some View {
        Section {
            OrderList(chip: chip)
            LabeledContent(tr("If Nothing Is Found")) { Picker(tr("If Nothing Is Found"), selection: Binding { chip.end } set: { chip.finish(with: $0) }) { Text(tr("Try Again")).tag(EEPROM.Source.restart); Text(tr("Stop")).tag(EEPROM.Source.stop) }.labelsHidden().fixedSize() }
        } header: {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Boot Order"))
                Text(tr("Your Raspberry Pi starts from the first one with a system. Drag to change the order.")).font(.subheadline).fontWeight(.regular).foregroundStyle(.secondary)
            }
        } footer: { if let blocked = chip.blocked { Warned(text: blocked) } }
    }

    // MARK: Rows

    private func row(_ setting: ChipSetting, isIndented: Bool) -> some View {
        let value = chip.value(setting), warning = warning(setting, value)
        return HStack(spacing: 10) {
            if case .toggle(let on, let off) = setting.control {
                Toggle(tr(setting.name), isOn: Binding { value == on } set: { chip.set(setting, to: $0 ? on : off) }).toggleStyle(.checkbox).labelsHidden()
            } else if isIndented { Color.clear.frame(width: 16, height: 16) }
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(setting.name))
                if let warning { Warned(text: warning) } else if let about = setting.about, setting.key != "WAIT_FOR_POWER_BUTTON" || !chip.isOn("POWER_OFF_ON_HALT") { Text(tr(about)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 12)
            control(setting, value)
            Button(tr("About {value}", tr(setting.name)), systemImage: "info.circle") { info = info == setting.key ? nil : setting.key }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.system(size: 15))
                .popover(isPresented: Binding { info == setting.key } set: { if !$0, info == setting.key { info = nil } }, arrowEdge: .trailing) { details(setting) }
        }
    }
    @ViewBuilder private func control(_ setting: ChipSetting, _ value: String) -> some View {
        let change = Binding { value } set: { chip.set(setting, to: $0) }
        switch setting.control {
        case .toggle: EmptyView()
        case .choice(let choices):
            // A picker leaves out the notes below the names.
            PopUpLabel(value: setting.word(value)).overlay { MenuButton(label: setting.name, value: setting.word(value)) { menu(choices, value, setting) } }
        case .number(let range, let unit, let scale): NumberField(name: setting.name, value: change, range: range, unit: unit, scale: scale)
        case .text(let empty, _): TextField(tr(setting.name), text: change, prompt: Text(tr(empty))).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 210)
        case .flags(let flags):
            let on = ChipSetting.number(value)
            Menu(on == 0 ? tr("None") : on == flags.reduce(0) { $0 | $1.bit } ? tr("All") : tr("{value} of {total}", on.nonzeroBitCount, flags.count)) {
                ForEach(flags, id: \.bit) { flag in Toggle(tr(flag.word), isOn: Binding { on & flag.bit != 0 } set: { chip.set(setting, to: $0 ? "0x" + String(on | flag.bit, radix: 16) : on & ~flag.bit == 0 ? "0" : "0x" + String(on & ~flag.bit, radix: 16)) }) }
            }
            .fixedSize()
        case .certificate:
            HStack {
                Text(tr(value.isEmpty ? "None" : "Custom")).foregroundStyle(.secondary)
                if !value.isEmpty { Button(tr("Remove")) { chip.use(certificate: nil) } }
                Button(tr("Choose…"), action: chooseCertificate)
            }
        }
    }

    private func menu(_ choices: [ChipSetting.Choice], _ now: String, _ setting: ChipSetting) -> NSMenu {
        let menu = NSMenu()
        for choice in choices { menu.addItem(MenuButton.Item(choice.word, choice.hint, isOn: choice.value == now) { chip.set(setting, to: choice.value) }) }
        if !choices.contains(where: { $0.value == now }) { menu.addItem(.separator()); menu.addItem(MenuButton.Item(now, isOn: true) {}) }
        return menu
    }

    private func warning(_ setting: ChipSetting, _ value: String) -> String? {
        if let problem = setting.problem(value) { return problem }
        return switch setting.key {
        case "WAIT_FOR_POWER_BUTTON" where value == "1" && !chip.isOn("POWER_OFF_ON_HALT"): "Turn on Save Power When Shut Down, which this needs."
        case "NET_INSTALL_ENABLED" where value == "1" && chip.isOn("DISABLE_HDMI"), "NET_INSTALL_AT_POWER_ON" where value == "1" && chip.isOn("DISABLE_HDMI"): "Turn on Show Startup Information, which this needs."
        case "ENABLE_SELF_UPDATE" where value == "0", "FREEZE_VERSION" where value == "1": "You then need a rescue card to change the EEPROM again."
        case "TFTP_PREFIX_STR" where !value.isEmpty && chip.now["TFTP_PREFIX"] != "1": "Set Folder to Custom to use it."
        case "CLIENT_IP" where !value.isEmpty && (chip.now["TFTP_IP"] == nil || chip.now["SUBNET"] == nil): "Also fill in Server and Subnet Mask."
        case "HTTP_PATH" where !value.isEmpty && chip.now["HTTP_HOST"] == nil: "Only counts with your own server."
        case "XHCI_DEBUG" where ChipSetting.number(value) & 0x60 != 0: "Can slow down startup a lot, or stop it."
        default: nil
        }
    }

    private func details(_ setting: ChipSetting) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr(setting.name)).font(.headline)
            ForEach(setting.info, id: \.self) { Text(LocalizedStringKey(tr($0))).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true) }
            Divider().padding(.vertical, 4)
            Text(tr("In the EEPROM:")).font(.subheadline).foregroundStyle(.secondary)
            if let value = chip.now[setting.key] { code("\(setting.key)=\(value)") } else {
                let standard = setting.standard(chip.model.id)
                code(setting.key)
                Text(tr(standard.isEmpty ? "Not set" : tr("Not set, counts as {value}", tr(standard)))).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(width: 360, alignment: .leading).background { Color(nsColor: .windowBackgroundColor).padding(-20) }
    }
    private func code(_ line: String) -> some View { Text(StartupFile.config.colored(line)).font(.system(size: 12, design: .monospaced)).textSelection(.enabled) }

    private var bar: some View {
        let count = chip.changes.count
        return HStack(spacing: 10) {
            Button(tr("Restore Defaults")) { withAnimation { chip.restoreDefaults() } }
            Spacer(minLength: 16)
            if chip.isBusy || boot.isBusy { ProgressView().controlSize(.small) }
            if count > 0 {
                if let refusal = chip.refusal { status(refusal, "exclamationmark.triangle.fill", .yellow) } else { status(count == 1 ? "1 change" : tr("{value} changes", String(count))) }
                Button(tr("Revert")) { withAnimation { chip.revert() } }
                Button(tr("Apply…")) { isApplying = true }.buttonStyle(.borderedProminent).disabled(!chip.canApply)
            } else {
                switch chip.state {
                case .waiting:
                    if let problem = boot.problem { status(problem, "exclamationmark.triangle.fill", .yellow) } else { status("Restart to change the EEPROM", "checkmark.circle.fill", .green) }
                    Button(tr("Don’t Change")) { Task { await cancel() } }
                    Button(tr("Restart…")) { isRestarting = true }.buttonStyle(.borderedProminent)
                case .failed:
                    status("The EEPROM wasn’t changed", "exclamationmark.triangle.fill", .yellow)
                    Button(tr("OK")) { chip.finishFailure(tryAgain: false) }
                    Button(tr("Try Again")) { withAnimation { chip.finishFailure(tryAgain: true) } }.buttonStyle(.borderedProminent)
                case .nothing: if let refusal = chip.refusal { status(refusal, "exclamationmark.triangle.fill", .yellow) } else { status("No changes") }
                }
            }
        }
        .buttonBorderShape(.capsule).disabled(chip.isBusy || boot.isBusy).padding(.horizontal, 20).frame(height: 56)
    }
    private func status(_ text: String, _ symbol: String? = nil, _ color: Color = .secondary) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).foregroundStyle(color) }
            Text(tr(text)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private func restart() async {
        if await !Restart.unmountAndRestart(boot) { problem = ("Your Raspberry Pi is ready to restart.", "Choose Apple menu > Restart to change the EEPROM.") }
    }
    private func cancel() async {
        do throws(EEPROMUpdate.Problem) { try await chip.cancel() } catch { problem = error.words.map { ("The EEPROM will still change.", $0) } }
    }

    private func chooseCertificate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.x509Certificate]
        guard panel.runModal() == .OK, let file = panel.url else { return }
        // The chip has little room for it, and can only read this format.
        guard let data = try? Data(contentsOf: file), data.count <= EEPROMImage.longestCertificate, SecCertificateCreateWithData(nil, data as CFData) != nil else {
            return problem = (tr("“{value}” can’t be used.", file.lastPathComponent), "Choose a certificate in DER format that isn’t larger than 2 KB.")
        }
        chip.use(certificate: data)
    }
}

extension EEPROMUpdate.Problem {
    /// Nothing if people stopped it themselves.
    var words: String? {
        switch self {
        case .cancelled: nil
        case .offline: "To change the EEPROM, the app needs a file from Raspberry Pi. Check your internet connection, then try again."
        case .notFound: "Raspberry Pi doesn’t offer the version that’s on your EEPROM anymore."
        case .damaged: "The file from Raspberry Pi is damaged. Try again later."
        case .tooLong: "The settings are too long."
        case .turnedOff: "In config.txt, bootloader_update=0 prevents changes. Remove that line, then try again."
        case .failed(let reason): reason.hasSuffix(".") ? reason : reason + "."
        }
    }
}

extension ChipSetting { var isToggle: Bool { if case .toggle = control { true } else { false } } }

private struct Warned: View {
    let text: String
    var body: some View { HStack(alignment: .firstTextBaseline, spacing: 4) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow); Text(tr(text)).foregroundStyle(.secondary) }.font(.subheadline) }
}

/// Takes the closest number that the chip allows.
private struct NumberField: View {
    let name: String
    @Binding var value: String
    let range: ClosedRange<Double>, unit: String, scale: Double
    var body: some View {
        HStack(spacing: 5) {
            TextField(name, value: Binding { (Double(value) ?? 0) / scale } set: { value = String(Int((min(max($0, range.lowerBound), range.upperBound) * scale).rounded())) }, format: .number.grouping(.never))
                .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit().frame(width: 64)
            if !unit.isEmpty { Text(tr(unit)).foregroundStyle(.secondary) }
        }
    }
}

/// The places to start from. The row under the pointer follows it, and the others make room.
private struct OrderList: View {
    let chip: ChipSettings
    @State private var dragged: Int?
    @State private var offset = 0.0
    @State private var origin = 0
    private let height = 38.0

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(chip.places.enumerated()), id: \.element.id) { index, place in
                row(place).frame(height: height)
                    .overlay(alignment: .bottom) { if index < chip.places.count - 1 { Divider() } }
                    .background { if dragged == place.id { RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)).shadow(color: .black.opacity(0.25), radius: 5, y: 2).padding(.horizontal, -6) } }
                    .offset(y: dragged == place.id ? offset : 0).zIndex(dragged == place.id ? 1 : 0)
                    // The others glide, but this one stays under the pointer.
                    .transaction { if dragged == place.id { $0.animation = nil } }
                    .highPriorityGesture(drag(place)).allowsWindowActivationEvents(true)
                    .accessibilityElement(children: .combine)
                    .accessibilityAction(named: "Move Up") { if index > 0 { chip.move(index, to: index - 1) } }.accessibilityAction(named: "Move Down") { if index < chip.places.count - 1 { chip.move(index, to: index + 1) } }
            }
        }
        .padding(.vertical, -6)
    }

    private func row(_ place: ChipSettings.Place) -> some View {
        let isStart = place.source == chip.start
        return HStack(spacing: 10) {
            Toggle(tr(place.source.name), isOn: Binding { place.isOn } set: { chip.turn(place, on: $0) }).toggleStyle(.checkbox).labelsHidden().disabled(chip.isNeeded(place))
                .help(isStart ? tr("macOS starts from this disk, so you can’t turn it off.") : "")
            Text(tr(place.source == .card && chip.model.id.hasPrefix("cm5") ? "eMMC or microSD Card" : place.source.name)).foregroundStyle(place.isOn ? .primary : .secondary)
            Spacer()
            if isStart { Text(tr("Current Startup Disk")).foregroundStyle(.secondary) }
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    private func drag(_ place: ChipSettings.Place) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { now in
            guard let index = chip.places.firstIndex(where: { $0.id == place.id }) else { return }
            if dragged == nil { (dragged, origin) = (place.id, index) }
            let goal = min(max(origin + Int((now.translation.height / height).rounded()), 0), chip.places.count - 1)
            if goal != index { withAnimation(.snappy(duration: 0.2)) { chip.move(index, to: goal) } }
            offset = now.translation.height - Double(goal - origin) * height
        }
        .onEnded { _ in withAnimation(.snappy(duration: 0.2)) { (dragged, offset) = (nil, 0) } }
    }
}

/// The versions that Raspberry Pi offers. Choosing one is a change like any other.
private struct VersionRows: View {
    let chip: ChipSettings, apply: () -> Void
    private let releases = EEPROMReleases.shared
    @State private var showsAll = false
    @State private var info: String?

    private var shown: [EEPROMRelease] {
        let oldest = EEPROMRelease.oldest(for: chip.model.id, memory: ProcessInfo.processInfo.physicalMemory)
        return releases.all.filter { [chip.version, chip.target].contains($0.version) || $0.id >= oldest && (showsAll || $0.isRecommended) }
    }

    var body: some View {
        if let newest = releases.recommended?.version, let version = chip.savedTarget {
            let isNew = newest.time > version.time
            Section {
                HStack(spacing: 10) {
                    Image(systemName: isNew ? "arrow.down.circle.fill" : "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(isNew ? AnyShapeStyle(.tint) : AnyShapeStyle(.green)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(isNew ? "Update Available" : "Up to Date"))
                        Text((isNew ? newest : version).words).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    if isNew { Button(tr("Update…")) { chip.target = newest; apply() } }
                }
            }
        }
        Section {
            // Without the list, or a version of one’s own.
            if let version = chip.version, releases.release(version) == nil { row(version, nil) }
            ForEach(shown) { row($0.version, $0) }
            if releases.isLoading { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("Looking for versions…")).foregroundStyle(.secondary) } }
            if releases.isOffline {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(tr("The versions couldn’t be loaded.")); Text(tr("Check your internet connection.")).font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    Button(tr("Try Again")) { Task { await releases.load(from: chip.world.source) } }
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Versions"))
                    Text(tr("Choose a newer or older version. Your settings stay the same.")).font(.subheadline).fontWeight(.regular).foregroundStyle(.secondary)
                }
                Spacer()
                Picker(tr("Show"), selection: $showsAll) { Text(tr("Recommended")).tag(false); Text(tr("All")).tag(true) }.labelsHidden().fixedSize().disabled(releases.all.isEmpty)
            }
        }
        .task { await releases.load(from: chip.world.source) }
    }

    private func row(_ version: EEPROMUpdate.Version, _ release: EEPROMRelease?) -> some View {
        let isOn = chip.target == version, newest = releases.recommended?.version
        return HStack(spacing: 10) {
            Button { chip.target = version } label: {
                HStack(spacing: 10) {
                    Image(systemName: isOn ? "largecircle.fill.circle" : "circle").font(.system(size: 15)).foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(version.words)
                        if let title = release?.title { Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail) }
                    }
                    Spacer(minLength: 12)
                    Text(tr(version == chip.version ? "Installed" : version == newest ? "Recommended" : newest.map { version.time > $0.time } ?? false ? "Early Version" : "")).foregroundStyle(.secondary).fixedSize()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            Button(tr("About {value}", tr(version.words)), systemImage: "info.circle") { info = info == version.day ? nil : version.day }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.system(size: 15))
                .popover(isPresented: Binding { info == version.day } set: { if !$0, info == version.day { info = nil } }, arrowEdge: .trailing) { details(version, release) }
        }
    }

    private func details(_ version: EEPROMUpdate.Version, _ release: EEPROMRelease?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(version.words).font(.headline)
            if let release, let newest = releases.recommended {
                Text(tr(release == newest ? "Raspberry Pi recommends this version." : release.version.time > newest.version.time ? "Raspberry Pi doesn’t recommend this version for everyone yet." : release.isRecommended ? "Raspberry Pi recommended this version until a newer one came out." : "Raspberry Pi never recommended this version for everyone.")).fixedSize(horizontal: false, vertical: true)
            }
            if let title = release?.title, let notes = release?.notes {
                Divider().padding(.vertical, 4)
                Text(tr("What’s new, from Raspberry Pi:")).font(.subheadline).foregroundStyle(.secondary)
                ScrollView { Text(notes.isEmpty ? title : notes).font(.system(size: 11.5)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
            }
            Divider().padding(.vertical, 4)
            Text("pieeprom-\(version.day).bin, \(version.code)").font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
        }
        .padding(16).frame(width: 380, alignment: .leading).background { Color(nsColor: .windowBackgroundColor).padding(-20) }
    }
}

extension EEPROMUpdate.Version { var words: String { time.formatted(.dateTime.year().month(.wide).day().locale(Language.shared.locale)) } }

/// Shows what changes, and what to have ready.
struct ChipSheet: View {
    let chip: ChipSettings
    private let boot = BootVolume.shared
    @State private var changes: [ChipSettings.Change]
    @State private var showsLines = false
    @State private var problem: (title: String, reason: String)?
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [StartupChange]
    private let needsDownload: Bool, keepsVersion: Bool
    /// They stay on the sheet until it has closed.
    init(chip: ChipSettings) {
        self.chip = chip
        _changes = State(initialValue: chip.changes)
        (needsDownload, keepsVersion) = (chip.needsDownload, chip.target == chip.savedTarget)
        _lines = State(initialValue: StartupChange.all(from: chip.saved.text, to: chip.now.text, of: .config))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Apply Changes to the EEPROM")).font(.title2.bold())
            Text(tr("Changes take effect the next time your Raspberry Pi starts.")).foregroundStyle(.secondary).padding(.top, 3)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(changes) { change in
                            if change.id != changes.first?.id { Divider().padding(.horizontal, 12) }
                            HStack(spacing: 7) {
                                VStack(alignment: .leading, spacing: 2) { Text(tr(change.name)); Text(tr(change.about)).font(.subheadline).foregroundStyle(.secondary) }
                                Spacer()
                                if let old = change.old {
                                    Text(tr(old)).foregroundStyle(.secondary)
                                    Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).accessibilityLabel(tr("to"))
                                    Text(tr(change.new))
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                        }
                    }
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
                    if !lines.isEmpty { DisclosureGroup(tr("Show Details"), isExpanded: $showsLines) {
                        VStack(spacing: 0) { ForEach(lines) { line($0) } }
                            .padding(.vertical, 5).background(.primary.opacity(0.04), in: .rect(cornerRadius: 8)).padding(.top, 8).foregroundStyle(.primary)
                    }
                    .foregroundStyle(.secondary).padding(.top, 12) }
                }
            }
            .scrollBounceBehavior(.basedOnSize).frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
            VStack(alignment: .leading, spacing: 12) {
                warning("Keep the power connected during the restart.", "If it’s interrupted, your Raspberry Pi may not start until you use a rescue card. To make one, choose Misc utility images in Raspberry Pi Imager.")
                ForEach(goingBack, id: \.title) { warning($0.title, $0.reason) }
                // The chip doesn’t tell whether it has one.
                if chip.saved["HTTP_HOST"] != nil { warning("Your own public key will be removed.", "If you added one for your server, add it again after the restart.") }
            }
            .padding(.top, 18)
            HStack {
                if chip.isBusy { ProgressView().controlSize(.small); Text(tr(boot.isBusy || !needsDownload ? "Saving the changes…" : "Downloading from Raspberry Pi…")).foregroundStyle(.secondary) } else if let target = chip.target {
                    Text((keepsVersion ? tr("Your version stays the same: {value}.", target.words) : tr("Your settings stay the same.")) + (needsDownload ? "\n" + tr("The app downloads 2 MB from Raspberry Pi.") : "")).font(.subheadline).foregroundStyle(.secondary).fixedSize()
                }
                Spacer()
                Button(tr("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Apply"), action: apply).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large).disabled(chip.isBusy).padding(.top, 22)
        }
        .padding(22).frame(width: 580).interactiveDismissDisabled(chip.isBusy)
        .alert(tr(problem?.title ?? ""), isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(tr(problem?.reason ?? "")) }
    }

    /// What people can lose with an older version.
    private var goingBack: [(title: String, reason: String)] {
        guard !keepsVersion, chip.isOlder, let target = chip.target, let version = chip.version else { return [] }
        var all: [(title: String, reason: String)] = []
        let releases = EEPROMReleases.shared
        if let old = releases.release(target)?.level, let new = releases.release(version)?.level, old < new { all.append(("This version may not work with newer boards.", "Your Raspberry Pi may keep the version it has, or need the rescue card to start.")) }
        if target.day < EEPROMUpdate.firstWithDeepSleep, version.day >= EEPROMUpdate.firstWithDeepSleep { all.append(("Deep sleep in macOS isn’t available with this version.", "It needs the version from December 2, 2026 or later.")) }
        return all
    }

    private func warning(_ title: String, _ reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 3) { Text(tr(title)); Text(tr(reason)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }

    private func apply() {
        Task {
            do throws(EEPROMUpdate.Problem) {
                try await chip.apply()
                dismiss()
            } catch { problem = error.words.map { ("The changes couldn’t be applied.", tr($0) + tr(" Your EEPROM wasn’t changed.")) } }
        }
    }
    private func line(_ change: StartupChange) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(change.isNew ? "+" : "−").foregroundStyle(change.isNew ? .green : .red).fontWeight(.bold).frame(width: 12)
            Text(StartupFile.config.colored(change.text)).strikethrough(!change.isNew, color: .secondary).opacity(change.isNew ? 1 : 0.6)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, design: .monospaced)).padding(.horizontal, 10).padding(.vertical, 4).background((change.isNew ? Color.green : .red).opacity(0.07))
    }
}
