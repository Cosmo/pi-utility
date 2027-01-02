import PinoutKit
import SwiftUI

@main struct PiUtility: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("board") private var choice = ""
    @State private var screen = Screen()

    var body: some Scene {
        Window("Pi Utility", id: "main") { Main(choice: $choice, screen: screen).environment(\.locale, Language.shared.locale) }.defaultSize(width: 1120, height: 780)
            .commands {
                SidebarCommands()
                CommandGroup(before: .saveItem) {
                    Button(tr("Apply Changes…")) { screen.apply?() }.keyboardShortcut("s").disabled(screen.apply == nil)
                    Divider()
                }
                CommandGroup(replacing: .help) {
                    Link(tr("config.txt Documentation"), destination: URL(string: "https://www.raspberrypi.com/documentation/computers/config_txt.html")!)
                    Link(tr("cmdline.txt Documentation"), destination: URL(string: "https://www.raspberrypi.com/documentation/computers/configuration.html#kernel-command-line-cmdline-txt")!)
                    Link(tr("EEPROM Documentation"), destination: URL(string: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#raspberry-pi-bootloader-configuration")!)
                    Link(tr("Raspberry Pi Documentation"), destination: URL(string: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#gpio")!)
                }
                CommandGroup(before: .sidebar) {
                    Menu(tr("Board")) { BoardPicker(choice: $choice) }
                    ViewCommands(screen: screen, overview: BoardPicker.model(for: choice).overviewName)
                    Divider()
                }
                CommandGroup(after: .pasteboard) {
                    Divider()
                    Button(tr("Find Pin…")) { screen.isFinding = true }.keyboardShortcut("f")
                }
            }
        Settings { LanguageSettings().environment(\.locale, Language.shared.locale) }
    }
}

/// What the menu bar and the window share.
@Observable @MainActor final class Screen {
    /// Goes to the whole board. Nothing if it is there already.
    var showOverview: (() -> Void)?
    /// The menu asked for the search field.
    var isFinding = false
    /// The board on the screen.
    var stage: Stage?
    /// Looks for devices again. Only on the page that lists them.
    var search: (() -> Void)?
    /// Only on the Hardware and Startup pages, with changes.
    var apply: (() -> Void)?
}

private struct ViewCommands: View {
    let screen: Screen, overview: String
    var body: some View {
        Button(tr(overview)) { screen.showOverview?() }.keyboardShortcut("b").disabled(screen.showOverview == nil)
        Button(tr("Search Again")) { screen.search?() }.keyboardShortcut("r").disabled(screen.search == nil)
    }
}

/// The menu entries for the board that the app shows: the one it runs on, or one that you choose.
struct BoardPicker: View {
    @Binding var choice: String

    /// Without a Raspberry Pi, the most common one.
    static func model(for choice: String) -> Model { Model.named(choice) ?? Ports.model ?? .pi5 }

    var body: some View {
        // The menu of a picker would leave out the second line.
        Toggle(isOn: isChosen("")) { Text(tr("Automatic")); Text(tr(Self.model(for: "").name)) }
        Divider()
        ForEach(Model.all) { Toggle(tr($0.name), isOn: isChosen($0.id)) }
    }

    private func isChosen(_ id: String) -> Binding<Bool> {
        Binding { Model.named(choice)?.id ?? "" == id } set: { _ in choice = id }
    }
}

/// The board on the screen, below the list of its pages. A click shows all others.
private struct BoardRow: View {
    @Binding var choice: String
    @State private var isHovered = false

    var body: some View {
        let name = BoardPicker.model(for: choice).name, isAutomatic = Model.named(choice) == nil
        VStack(spacing: 0) {
            Divider().padding(.horizontal, 16)
            HStack(spacing: 4) {
                Menu { BoardPicker(choice: $choice) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr(isAutomatic ? "Automatic" : name))
                            if isAutomatic { Text(tr(name)).font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(height: 30)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).padding(.horizontal, 8).padding(.vertical, 5)
                    .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).onHover { isHovered = $0 }.help(tr("Choose the board to show"))
                SettingsLink {
                    Label(tr("Settings"), systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help(tr("Settings"))
            }
            .padding(8)
        }
    }
}

struct Main: View {
    @Binding var choice: String
    let screen: Screen
    @State private var status = HeaderStatus()
    @State private var page: Page? = .overview
    private var model: Model { BoardPicker.model(for: choice) }
    /// How this Raspberry Pi gets its power, if you said so.
    @AppStorage("power") private var power = ""
    /// The board starts to move before the window builds the new page.
    private var shown: Binding<Page?> {
        Binding { page } set: { new in
            if let new, new != page { screen.stage?.hurry(to: new) }
            page = new
        }
    }
    private var selection: Binding<Page?> {
        Binding { page?.entry } set: { new in
            // The parts of the Power page have one entry together.
            if new != page?.entry { shown.wrappedValue = new == .power ? model.powerPage(power) : new }
        }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                ScrollViewReader { list in
                    List(selection: selection) {
                        Label(tr(model.overviewName), systemImage: Page.overview.symbol).tag(Page.overview).id(Page.overview.id)
                        ForEach(model.sections, id: \.name) { section in
                            Section(tr(section.name)) { ForEach(section.pages) { Label(tr($0.rawValue), systemImage: $0.symbol) } }
                        }
                    }
                    // You can also open a page on the board, and then its entry may be out of view.
                    .onChange(of: page?.entry) { if let entry = page?.entry { withAnimation { list.scrollTo(entry.id) } } }
                }
                BoardRow(choice: $choice)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            Detail(model: model, choice: $choice, page: Binding { page ?? .overview } set: { shown.wrappedValue = $0 }, power: $power, status: status, screen: screen).environment(status)
        }
        .frame(minWidth: 1020, minHeight: 640)
        .task { await BootVolume.shared.watch() }
        .onChange(of: model.id) { if let page, !model.has(page) { self.page = model.has(page.entry) ? page.entry : .overview } }
    }
}

struct Detail: View {
    let model: Model
    @Binding var choice: String
    @Binding var page: Page
    @Binding var power: String
    let status: HeaderStatus
    let screen: Screen
    private var canSearch: Bool { page == .i2c && isLive && !status.isSearching }
    @State private var selectedPin: Int?
    @State private var query = PinQuery()
    @State private var openPin: Int?
    @State private var keepsPins = false
    @State private var keepsStartup = false

    /// Made once when the window opens. SwiftUI calls `init` much more often.
    private var opened: Stage? { get { screen.stage } nonmutating set { screen.stage = newValue } }
    private struct Scene: Equatable { let model: String, page: Page }

    /// Whether the board on the screen is the one that this app runs on.
    private var isLive: Bool { Ports.isThis(model) }

    var body: some View {
        BoardAbove {
            if let stage = opened {
                Board(stage: stage, page: page, states: isLive ? status.pins : [:], isOn: isLive, found: query.isEmpty ? [] : Set(model.header.pins.filter { query.match($0) != nil }.map(\.id)), selection: $selectedPin, openPin: $openPin, choosePin: choose, choosePart: choose, go: go)
                    .allowsHitTesting(!page.hasSmallBoard).accessibilityHidden(page.hasSmallBoard)
                    .opacity(page.isSettings ? 0 : 1).animation(.easeOut(duration: 0.2), value: page.isSettings)
                    .id(ObjectIdentifier(stage))
                    .transition(.opacity)
                    .onChange(of: use) { stage.connect(use, page) }
            }
            // Building all rows takes long enough to stop the camera, so the table stays once it is there.
            if page == .pins || keepsPins {
                PinTable(pins: model.header.pins, selection: $selectedPin, open: Binding { openPin } set: { $0.map(choose) }, states: isLive ? status.pins : [:], go: go, query: query, isShown: page == .pins)
                    .opacity(page == .pins ? 1 : 0).allowsHitTesting(page == .pins).accessibilityHidden(page != .pins)
                    .layoutValue(key: BoardAbove.Height.self, value: model.view(for: .pins).shot.area)
            }
            if page.isSettings || keepsStartup {
                let isShown = page.isSettings, isAtTop = page == .startup || StartupDocuments.shared.files.isEmpty
                StartupPage(model: model, screen: screen, isShown: isShown, page: page == .startup ? .startup : .hardware)
                    // Whatever it loads later moves along with the rest.
                    .geometryGroup()
                    .opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown)
                    // Without boards at the top, the page starts right below the title.
                    .layoutValue(key: BoardAbove.Height.self, value: isAtTop ? 36 : model.view(for: .hardware).shot.area).layoutValue(key: BoardAbove.Fixed.self, value: isAtTop)
                    .onAppear { keepsStartup = true }
            }
            content.frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                .layoutValue(key: BoardAbove.Height.self, value: model.view(for: page).shot.area)
        }
        .clipped()
        .overlay(alignment: .top) { BoardTitle(model: model, page: page, isShown: !page.isSettings && page.hasSmallBoard && opened?.isSmall == true && opened?.model.id == model.id, isLive: isLive) }
        .overlay(alignment: .top) { if page == .hardware, StartupDocuments.shared.has(.config) { BoardBubbles(model: model).frame(height: model.view(for: .hardware).shot.area) } }
        .task { try? await Task.sleep(for: .seconds(2)); keepsPins = true }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .navigationTitle(page == .overview ? tr(model.name) : tr(page.entry.rawValue))
        .navigationSubtitle(tr(subtitle))
        .task(id: Scene(model: model.id, page: page)) { await show() }
        .task(id: page) { await update() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onChange(of: canSearch, initial: true) { screen.search = canSearch ? { Task { await update() } } : nil }
        .onChange(of: screen.isFinding) { if screen.isFinding, page != .pins { go(.pins) } }
        .onChange(of: page, initial: true) { old, new in
            openPin = nil
            // A page first shows all of its pins.
            if new != old, new != .pins { selectedPin = nil }
            screen.showOverview = new == .overview ? nil : { page = .overview }
        }
        .toolbar {
            if let partner = model.partner {
                ToolbarItem {
                    Button(tr(model.hasPorts ? "Hide IO Board" : "Show IO Board")) {
                        openPin = nil
                        page = .overview
                        choice = partner
                        opened?.hurry(to: .overview, of: Model.named(partner))
                    }
                    .help(tr(model.hasPorts ? "Show the module alone" : "Put the module on its IO Board"))
                }
                ToolbarSpacer(.fixed)
            }
            if page == .i2c, isLive {
                ToolbarItem {
                    Button(tr("Search Again"), systemImage: "arrow.clockwise") { Task { await update() } }
                        .disabled(status.isSearching)
                }
            }
        }
    }

    /// Brings the right board to the screen, then moves the camera to the page.
    private func show() async {
        if opened == nil {
            // A port first shows the whole board, then the camera moves to it.
            let first = await Stage.load(model: model, page: page.isOnHeader || page.hasSmallBoard ? page : .overview)
            guard !Task.isCancelled else { return }
            opened = first
        } else if let stage = opened, stage.model.id != model.id {
            selectedPin = nil
            if model.partner == stage.model.id {
                await stage.change(to: model)
            } else {
                let next = await Stage.load(model: model, page: page.isOnHeader || page.hasSmallBoard ? page : .overview)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.35)) { opened = next }
            }
        }
        // After another click, only the newest one counts.
        guard !Task.isCancelled else { return }
        await opened?.show(page, use: { use })
    }

    /// If you said that the power comes over USB-C, that counts.
    private var use: Use { isLive && !(page == .power && power == page.rawValue) ? status.uses[page] ?? Use() : Use() }

    @ViewBuilder private var content: some View {
        switch page {
        case .overview: Overview(model: model, status: isLive ? status : nil) { go($0 == .power ? model.powerPage(power) : $0) }
        case .eeprom: if isLive, let chip = ChipSettings.shared { ChipPage(chip: chip, screen: screen) } else { EEPROMFacts(model: model, go: go) }
        case .volume: VolumePage(go: go)
        case .hardware, .startup: Color.clear.allowsHitTesting(false)
        case .pins: PinSearch(query: $query, pins: model.header.pins, screen: screen)
        case .i2c where isLive: DeviceTable(status: status, change: change)
        case _ where model.showsPins(page): JobPins(page: page, model: model, status: isLive ? status : nil, selection: $selectedPin, change: change)
        case _ where model.powerPages.contains(page):
            VStack(spacing: 0) {
                Picker(tr("Power Source"), selection: powerPage) { ForEach(model.powerPages) { Text(tr($0 == .power ? "USB-C" : $0.rawValue)).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().padding(.top, 6)
                PortFacts(page: .power, about: model.about(page), now: isLive ? status.facts[.power] : nil, specs: model.specs(for: page), settings: settings, change: change)
            }
        default: PortFacts(page: page, about: model.about(page), now: isLive ? status.facts[page] : nil, specs: model.specs(for: page), settings: settings, change: change)
        }
    }

    /// What can be changed about the port on the page.
    private var settings: [StartupSetting] { isLive ? page.entry.settings.compactMap { id in StartupSection.board(of: model).settings.first { $0.id == id } } : [] }

    private var powerPage: Binding<Page> {
        Binding { page } set: { new in
            if isLive { power = new.rawValue }
            go(new)
        }
    }

    private var subtitle: String {
        switch page {
        case .pins: status.pins.isEmpty || !isLive ? "" : tr("{value} available", String(status.pins.values.count { $0 == .free }))
        case .i2c where isLive: status.isSearching ? "Searching…" : status.devices.map { $0.count == 1 ? "1 device" : tr("{value} devices", String($0.count)) } ?? ""
        case _ where !page.isSupported && page != .overview: "Not yet supported by Pectin"
        default: ""
        }
    }

    private func update() async {
        look()
        if page == .i2c, isLive { await status.searchDevices() }
        while !Task.isCancelled {
            try? await Task.sleep(for: page == .pins ? .seconds(0.5) : .seconds(2))
            look()
        }
        func look() {
            if page.isOnHeader || page == .overview { status.updatePins(); status.updateJobs() }
            if page == .overview { model.sections.dropFirst().flatMap(\.pages).forEach(status.updateFacts) } else if !page.isOnHeader, !page.isWhole { status.updateFacts(for: page.entry) }
        }
    }

    // MARK: Getting around

    private func go(_ target: Page) {
        openPin = nil
        page = target
    }

    /// Opens the page with this setting.
    private func change(_ setting: String) {
        StartupDocuments.shared.wanted = setting
        go(.hardware)
    }

    private func choose(_ part: Part) { go(part.page) }

    /// Shows what a pin can do.
    private func choose(_ pin: Int) { (selectedPin, openPin) = (pin, pin) }
}

/// The text next to the small board.
struct BoardTitle: View {
    let model: Model, page: Page, isShown: Bool
    /// Whether the board is this computer.
    let isLive: Bool

    var body: some View {
        GeometryReader { area in
            ZStack {
                if isShown {
                    VStack(alignment: .leading, spacing: 8) {
                        // The volume is the one of this computer, even with another model on the page.
                        Text(tr(page == .volume && !isLive && BootVolume.shared.exists == true ? "BOOT" : model.name)).font(.title.bold())
                        if page == .eeprom {
                            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                                if isLive, let version = EEPROM.version { row("Version", Text(version, format: .dateTime.year().month(.wide).day())) }
                                row("Size", Text("2 MB"))
                            }
                        } else if page == .volume {
                            let facts = BootVolume.shared.facts
                            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                                if let drive = facts.drive { row("Drive", Text(drive)) }
                                if let size = facts.size { row("Size", Text(size, format: .byteCount(style: .file))) }
                                if let free = facts.free { row("Available", Text(free, format: .byteCount(style: .file))) }
                            }
                            // Names of drives are long, and there is room at the right.
                            .fixedSize()
                        } else if let about = model.about(page) { Text(tr(about)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(width: Model.textWidth, height: Model.smallArea, alignment: .leading)
                    .position(x: area.size.width / 2 + model.small.text + Model.textWidth / 2, y: Model.smallArea / 2)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.35)), removal: .opacity.animation(.easeOut(duration: 0.12))))
                }
            }
            .animation(.default, value: isShown)
        }
        .frame(height: Model.smallArea)
    }

    private func row(_ name: String, _ value: Text) -> some View {
        GridRow { Text(tr(name)).foregroundStyle(.secondary); value.textSelection(.enabled) }
    }
}

/// The heading of the specifications, below a sentence about the page. They share one heading, because the system makes the second of two smaller.
struct SpecsHeader: View {
    let about: String?
    var title: String? = "Specifications"
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let about { Text(tr(about)).font(.body).foregroundStyle(.secondary) }
            if let title { Text(tr(title)).font(.headline).foregroundStyle(.primary) }
        }
    }
}

struct AboutText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(tr(text)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10) }
}

/// What a port can do, and below that what it reports now.
struct PortFacts: View {
    let page: Page, about: String?
    /// Nothing if the board is not this computer.
    let now: [Fact]?
    let specs: [Fact]
    let settings: [StartupSetting], change: (String) -> Void
    private var hasNow: Bool { now != nil && page != .uart }
    var body: some View {
        Form {
            // Without specifications, the sentence belongs to the next list.
            if !specs.isEmpty || !hasNow { Section { rows(specs) } header: { SpecsHeader(about: about, title: specs.isEmpty ? nil : "Specifications") } }
            if let now, hasNow {
                Section { if now.isEmpty { Text(tr(page == .ethernet ? "Not Connected" : "None")).foregroundStyle(.secondary) } else { rows(now) } } header: { SpecsHeader(about: specs.isEmpty ? about : nil, title: page.nowTitle) } footer: {
                    if page == .power { Text((Ports.knowsSupply(now) ? "" : tr("Power supplies without USB Power Delivery, such as a PoE HAT, can’t be identified. ")) + tr("Values are updated every 30 seconds.")).foregroundStyle(.secondary) }
                }
            }
            if !settings.isEmpty {
                Section(tr("Settings")) {
                    ForEach(settings) { setting in
                        Button { change(setting.id) } label: {
                            LabeledContent(tr(Plain.of(setting).name)) { Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .animation(.default, value: now)
    }

    private func rows(_ facts: [Fact]) -> some View {
        ForEach(facts) { fact in
            LabeledContent(tr(fact.name)) { Text(tr(fact.value)).monospacedDigit().contentTransition(.numericText()).textSelection(.enabled) }
        }
    }
}

/// Puts the content below the board. While the board changes its height, the content only slides, with the size that it has
/// at the end. A table that changes its height at every step would measure its rows each time.
struct BoardAbove: Layout {
    /// Marks content, and tells how high the board is above it when it arrives.
    struct Height: LayoutValueKey { static let defaultValue: Double? = nil }
    /// Stays at that height and doesn’t slide.
    struct Fixed: LayoutValueKey { static let defaultValue = false }

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in area: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var top = area.minY
        for board in subviews where board[Height.self] == nil {
            board.place(at: area.origin, proposal: ProposedViewSize(width: area.width, height: nil))
            top = area.minY + board.sizeThatFits(ProposedViewSize(width: area.width, height: nil)).height
        }
        for content in subviews {
            guard let height = content[Height.self] else { continue }
            content.place(at: CGPoint(x: area.minX, y: content[Fixed.self] ? area.minY + height : top), proposal: ProposedViewSize(width: area.width, height: max(0, area.height - height)))
        }
    }
}

struct NoHeader: View {
    var body: some View {
        ContentUnavailableView(tr("No Raspberry Pi"), systemImage: "cpu", description: Text(tr("To see connected devices, open this app on a Raspberry Pi with Pectin.")))
    }
}

/// Why the list of I²C devices is empty.
struct NoDevices: View {
    let status: HeaderStatus, turnOn: () -> Void
    var body: some View {
        if let problem = status.problem {
            switch problem {
            case .noDriver: NoHeader()
            case .busOff:
                ContentUnavailableView {
                    Label(tr("I²C Is Turned Off"), systemImage: Page.i2c.symbol)
                } description: {
                    Text(tr("To see connected devices, turn on I²C, then restart your Raspberry Pi."))
                } actions: {
                    Button(tr("Open Hardware Settings"), action: turnOn)
                }
            default: ContentUnavailableView(tr("I²C Isn’t Responding"), systemImage: Page.i2c.symbol, description: Text(problem.description))
            }
        } else if status.devices?.isEmpty == true {
            ContentUnavailableView(tr("No Devices"), systemImage: Page.i2c.symbol, description: Text(tr("Connect a device to SDA and SCL, then search again.")))
        }
    }
}
