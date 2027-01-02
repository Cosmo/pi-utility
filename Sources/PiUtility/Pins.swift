import Charts
import PinoutKit
import SwiftUI

/// One of the 40 pins of the header, or a contact of a module.
struct HeaderPin: Identifiable {
    struct Job: Identifiable, Equatable {
        let page: Page, signals: [String]
        var id: Page { page }
        var name: String { page == .pins ? "Digital Pin" : page.rawValue }
    }
    let id: Int, gpio: Int?, name: String
    /// What the pin can do, always in the order of the sidebar.
    let jobs: [Job]
    /// What Pectin reserves the pin for.
    var use: String?
    /// The page of a port that this contact belongs to.
    var port: Page?
    /// What a pin without jobs is good for.
    var purpose = ""
    /// Power has the colors from the pictures of Raspberry Pi. Ground is black like its wires.
    var kind: Wire.Color?

    init(id: Int, gpio: Int?, name: String, jobs: [Job], use: String? = nil, port: Page? = nil, purpose: String = "") {
        (self.id, self.gpio, self.name, self.jobs, self.use, self.port, self.purpose) = (id, gpio, name, jobs, use, port, purpose)
    }
    init(gpio: Int, number: Int) { self.init(id: number, gpio: gpio, name: "GPIO \(gpio)", jobs: Self.jobs(Self.functions[gpio]), use: Self.use(gpio)) }

    static let all: [HeaderPin] = {
        let gpios = [3: 2, 5: 3, 7: 4, 8: 14, 10: 15, 11: 17, 12: 18, 13: 27, 15: 22, 16: 23, 18: 24, 19: 10, 21: 9, 22: 25, 23: 11, 24: 8, 26: 7, 27: 0, 28: 1,
                     29: 5, 31: 6, 32: 12, 33: 13, 35: 19, 36: 16, 37: 26, 38: 20, 40: 21]
        return (1...40).map { number in
            if let gpio = gpios[number] { return HeaderPin(gpio: gpio, number: number) }
            let (name, kind, purpose): (String, Wire.Color, String) = switch number {
            case 1, 17: ("3.3 V", .orange, "Power for sensors and small modules.")
            case 2, 4: ("5 V", .red, "Power directly from the power supply, for displays and motors.")
            default: ("Ground", .black, "Completes the circuit. Every device needs a connection to ground.")
            }
            var pin = HeaderPin(id: number, gpio: nil, name: name, jobs: [], purpose: purpose)
            pin.kind = kind
            return pin
        }
    }()

    // The pins that the drivers of Pectin claim when it starts.
    private static func use(_ gpio: Int) -> String? {
        switch gpio {
        case 0, 1: "Board ID"
        case 2, 3: "I²C"
        case 7...11: "SPI"
        case 14, 15: "Serial"
        // The amplifier of a sound card can have a switch.
        case 4, 16, 18...21: "Sound"
        default: nil
        }
    }

    private static func jobs(_ functions: String) -> [Job] {
        var signals: [Page: [String]] = [.pins: ["On or off"], .pio: ["Programmable"]]
        for function in functions.split(separator: " ") {
            let parts = function.split(separator: "_", maxSplits: 1).map(String.init), unit = parts[0].last.map(String.init) ?? "", signal = parts.count > 1 ? parts[1] : ""
            switch parts[0].prefix(3) {
            case "I2C": signals[.i2c, default: []].append("I²C \(unit) \(signal)")
            case "SPI": signals[.spi, default: []].append("SPI \(unit) \(signal)")
            case "UAR": signals[.serial, default: []].append("UART \(unit) \(signal.replacing("_", with: " "))")
            case "PWM": signals[.pwm, default: []].append("Channel \(signal)")
            // Both I²S units have the same signal on the same pin.
            case "I2S": if unit == "0" { signals[.sound, default: []].append("I²S 0/1 \(signal)") }
            case "AUD": signals[.sound, default: []].append("Audio " + signal.replacing("_", with: " ").capitalized)
            case "DPI": signals[.display, default: []].append("DPI \(signal)")
            case "DSI": signals[.display, default: []].append("DSI \(unit) \(signal)")
            case "SD0": signals[.sd, default: []].append("SD \(signal)")
            case "CLK": signals[.clock, default: []].append("Clock \(signal)")
            default: preconditionFailure("unknown function \(function)")
            }
        }
        return Page.header.compactMap { page in signals[page].map { Job(page: page, signals: $0) } }
    }

    /// The functions of GPIO 0 to 27, from table 4 of the RP1 datasheet. The simple pin and PIO work on all of them.
    private static let functions = [
        "SPI0_SIO3 DPI_PCLK UART1_TX I2C0_SDA SPI2_CE0", "SPI0_SIO2 DPI_DE UART1_RX I2C0_SCL SPI2_MISO",
        "SPI0_CE3 DPI_VSYNC UART1_CTS I2C1_SDA UART0_IR_RX SPI2_MOSI", "SPI0_CE2 DPI_HSYNC UART1_RTS I2C1_SCL UART0_IR_TX SPI2_SCLK",
        "CLK_0 DPI_D0 UART2_TX I2C2_SDA UART0_RI SPI3_CE0", "CLK_1 DPI_D1 UART2_RX I2C2_SCL UART0_DTR SPI3_MISO",
        "CLK_2 DPI_D2 UART2_CTS I2C3_SDA UART0_DCD SPI3_MOSI", "SPI0_CE1 DPI_D3 UART2_RTS I2C3_SCL UART0_DSR SPI3_SCLK",
        "SPI0_CE0 DPI_D4 UART3_TX I2C0_SDA SPI4_CE0", "SPI0_MISO DPI_D5 UART3_RX I2C0_SCL SPI4_MOSI",
        "SPI0_MOSI DPI_D6 UART3_CTS I2C1_SDA SPI4_MISO", "SPI0_SCLK DPI_D7 UART3_RTS I2C1_SCL SPI4_SCLK",
        "PWM_0 DPI_D8 UART4_TX I2C2_SDA AUDIO_OUT_LEFT SPI5_CE0", "PWM_1 DPI_D9 UART4_RX I2C2_SCL AUDIO_OUT_RIGHT SPI5_MISO",
        "PWM_2 DPI_D10 UART4_CTS I2C3_SDA UART0_TX SPI5_MOSI", "PWM_3 DPI_D11 UART4_RTS I2C3_SCL UART0_RX SPI5_SCLK",
        "SPI1_CE2 DPI_D12 DSI0_TE UART0_CTS", "SPI1_CE1 DPI_D13 DSI1_TE UART0_RTS",
        "SPI1_CE0 DPI_D14 I2S0_SCLK PWM_2 I2S1_SCLK CLK_1", "SPI1_MISO DPI_D15 I2S0_WS PWM_3 I2S1_WS",
        "SPI1_MOSI DPI_D16 I2S0_SDI0 CLK_0 I2S1_SDI0", "SPI1_SCLK DPI_D17 I2S0_SDO0 CLK_1 I2S1_SDO0",
        "SD0_CLK DPI_D18 I2S0_SDI1 I2C3_SDA I2S1_SDI1", "SD0_CMD DPI_D19 I2S0_SDO1 I2C3_SCL I2S1_SDO1",
        "SD0_DAT0 DPI_D20 I2S0_SDI2 I2S1_SDI2 SPI2_CE1", "SD0_DAT1 DPI_D21 I2S0_SDO2 AUDIO_IN_CLOCK I2S1_SDO2 SPI3_CE1",
        "SD0_DAT2 DPI_D22 I2S0_SDI3 AUDIO_IN_0 I2S1_SDI3 SPI5_CE1", "SD0_DAT3 DPI_D23 I2S0_SDO3 AUDIO_IN_1 I2S1_SDO3 SPI1_CE1",
    ]
}

extension Page {
    /// Chosen so that neighbors in the ring of any pin stay apart, also for color-blind people.
    var color: Color {
        switch self {
        case .i2c: .green
        case .spi: .cyan
        case .serial: .orange
        case .pwm: .yellow
        case .sound: .indigo
        case .display: .mint
        case .sd: .brown
        case .clock: .pink
        case .pio: .purple
        default: .gray
        }
    }
}

/// What a pin does right now.
enum PinUse: Equatable {
    /// `app` has the name of the program, and the page of the job if Pectin knows it.
    case free, reserved, app(String?, Page?)

    init(_ pin: Header.Pin) {
        self = switch pin.state {
        case .free: .free
        case .reserved: .reserved
        case .inUse: .app(pin.program, pin.isPulsing ? .pwm : pin.isClock ? .clock : pin.isI2C ? .i2c : pin.isSPI ? .spi : nil)
        }
    }

    var job: Page? { if case .app(_, let page) = self { page } else { nil } }

    func name(for pin: HeaderPin) -> String {
        switch self {
        case .free: "Available"
        case .reserved: pin.use ?? "System"
        case .app(let program, let page): page?.rawValue ?? program ?? "In Use"
        }
    }

    func description(of pin: HeaderPin) -> String {
        switch self {
        case .free: tr("Available")
        case .reserved: tr("Used by {value}", tr(pin.use ?? "the system"))
        case .app(let program, let page): tr("Used by {value}", program ?? tr("another app")) + (page.map { tr(" for {value}", tr($0.rawValue)) } ?? "")
        }
    }
}

/// What one pin can do: its jobs as a ring, and their names.
struct PinDetails: View {
    let pin: HeaderPin, state: PinUse?, go: (Page) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(pin.name)).font(.title2.bold())
                HStack(spacing: 0) {
                    Text(tr("Pin {value}", String(pin.id)) + (state.map { " · " + $0.description(of: pin) } ?? ""))
                    if state != nil { PinLevel(gpio: pin.gpio, prefix: " · ") }
                }
                .foregroundStyle(.secondary)
            }
            if pin.jobs.isEmpty {
                Text(tr(pin.purpose)).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 24) {
                    Chart(pin.jobs) { job in
                        SectorMark(angle: .value("Share", 1), innerRadius: .ratio(0.66), angularInset: 1.5)
                            .cornerRadius(3)
                            .foregroundStyle(job.page.color)
                            .accessibilityLabel(tr(job.name))
                    }
                    .frame(width: 132, height: 132)
                    .overlay {
                        VStack(spacing: 0) {
                            Text("\(pin.jobs.count)").font(.title.bold())
                            Text(tr(pin.jobs.count == 1 ? "Function" : "Functions")).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                        ForEach(pin.jobs) { job in
                            GridRow {
                                JobChip(job: job) { go(job.page) }
                                Text(job.signals.map(tr).joined(separator: ", ")).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(20)
        .frame(width: pin.jobs.isEmpty ? 260 : nil, alignment: .leading)
    }
}

/// Whether there is voltage on a pin right now.
struct PinLevel: View {
    let gpio: Int?
    var prefix = ""
    @Environment(HeaderStatus.self) private var status: HeaderStatus?

    var body: some View {
        if let gpio, let isHigh = status?.levels[gpio] {
            Text(prefix + tr(isHigh ? "High" : "Low")).foregroundStyle(.secondary).help(isHigh ? "3.3 V" : "0 V")
        }
    }
}

/// A job in its color. A click shows all pins that can do it.
struct JobChip: View {
    let job: HeaderPin.Job, action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(tr(job.name)).font(.caption.weight(.medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(job.page.color.opacity(hovered ? 0.5 : 0.24), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(job.signals.map(tr).joined(separator: ", "))
    }
}

/// The jobs of a pin next to each other. One view draws them all: 200 rows with a button for each job take a second to appear.
struct JobRow: View {
    let pin: HeaderPin, match: PinQuery.Match?, choose: (Page) -> Void
    @State private var hovered: Page?

    /// Every job has its own place, so that the same jobs stand below each other.
    private static var cachedPlaces: (code: String, frames: [Page: CGRect])?
    private static var places: [Page: CGRect] {
        let code = Language.shared.catalog.code
        if let cachedPlaces, cachedPlaces.code == code { return cachedPlaces.frames }
        var x = 0.0
        let frames = Dictionary(uniqueKeysWithValues: Page.header.filter { $0 != .powerPins }.map { page in
            let place = CGRect(x: x, y: 0, width: width(of: page), height: height)
            x = place.maxX + 4
            return (page, place)
        })
        cachedPlaces = (code, frames)
        return frames
    }
    static var width: Double { (places.values.map(\.maxX).max() ?? 0).rounded(.up) }
    private static let height = 17.0
    private static func width(of page: Page) -> Double {
        let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .medium)
        return (tr(HeaderPin.Job(page: page, signals: []).name) as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 14
    }

    private var chips: [(job: HeaderPin.Job, place: CGRect)] {
        if let port = pin.port { return [(HeaderPin.Job(page: port, signals: [pin.name]), CGRect(x: 0, y: 0, width: Self.width(of: port), height: Self.height))] }
        return pin.jobs.compactMap { job in Self.places[job.page].map { (job, $0) } }
    }

    var body: some View {
        let chips = chips
        JobPicture(language: Language.shared.catalog.code, jobs: chips.map(\.job), places: chips.map(\.place), marks: match?.jobs ?? [:], hovered: hovered).equatable()
        .frame(width: Self.width, height: Self.height)
        // Between the chips a click selects the row.
        .contentShape(Path { path in for chip in chips { path.addPath(Capsule().path(in: chip.place)) } })
        .onTapGesture { point in if let page = page(at: point) { choose(page) } }
        .onContinuousHover { if case .active(let point) = $0 { hovered = page(at: point) } else { hovered = nil } }
        .help(pin.jobs.first { $0.page == hovered }?.signals.map(tr).joined(separator: ", ") ?? "")
        .accessibilityRepresentation { HStack { ForEach(chips, id: \.job.page) { chip in Button(tr(chip.job.name)) { choose(chip.job.page) } } } }
    }

    private func page(at point: CGPoint) -> Page? { chips.first { $0.place.contains(point) }?.job.page }
}

/// Compared before drawing. The closure of the row would make it draw again every time.
private struct JobPicture: View, Equatable {
    let language: String
    let jobs: [HeaderPin.Job], places: [CGRect], marks: [Page: Range<String.Index>], hovered: Page?

    var body: some View {
        Canvas { context, _ in
            for (job, place) in zip(jobs, places) {
                context.fill(Capsule().path(in: place), with: .color(job.page.color.opacity(hovered == job.page ? 0.5 : 0.24)))
                context.draw(Text(AttributedString(localizing: job.name, marking: marks[job.page])).font(.caption.weight(.medium)), at: CGPoint(x: place.midX, y: place.midY))
            }
        }
    }
}

struct PinTable: View {
    let pins: [HeaderPin]
    @Binding var selection: Int?
    @Binding var open: Int?
    let states: [Int: PinUse], go: (Page) -> Void, query: PinQuery, isShown: Bool
    @FocusState private var hasKeys: Bool

    private var found: [HeaderPin] { query.isEmpty ? pins : pins.filter { query.match($0) != nil } }

    private func use(_ pin: HeaderPin) -> String {
        pin.gpio.flatMap { states[$0] }?.name(for: pin) ?? "—"
    }

    var body: some View {
        ScrollViewReader { rows in
            Table(found, selection: $selection) {
                TableColumn(tr("Pin")) { pin in
                    let number = "\(pin.id)"
                    Text(AttributedString(number, marking: query.match(pin)?.isNumber == true ? number.startIndex..<number.endIndex : nil)).monospacedDigit()
                }.width(36)
                TableColumn(tr("Name")) { pin in
                    HStack(spacing: 5) {
                        Text(AttributedString(localizing: pin.name, marking: query.match(pin)?.name))
                        if let kind = pin.kind { WireDot(color: kind) }
                    }
                }.width(pins.count > 40 ? 122 : 66)
                // Only your own board can tell.
                if !states.isEmpty {
                    TableColumn(tr("Used By")) { Text(tr(use($0))).foregroundStyle(.secondary) }.width(pins.count > 40 ? 62 : 84)
                    TableColumn(tr("Level")) { PinLevel(gpio: $0.gpio) }.width(36)
                }
                TableColumn(tr("Functions")) { pin in
                    let match = query.match(pin), signals = match?.signals ?? []
                    HStack(spacing: 12) {
                        JobRow(pin: pin, match: match) { if $0 == .pins { open = pin.id } else { go($0) } }
                        if !signals.isEmpty {
                            Text(signals.map { AttributedString(localizing: $0.text, marking: $0.range) }.reduce(AttributedString()) { $0.characters.isEmpty ? $1 : $0 + ", " + $1 })
                                .foregroundStyle(.secondary).lineLimit(1).help(signals.map(\.text).joined(separator: ", "))
                        }
                    }
                }.width(min: JobRow.width)
            }
            .id(pins.count)
            .alternatingRowBackgrounds(.disabled)
            .contextMenu(forSelectionType: Int.self) { _ in } primaryAction: { open = $0.first }
            .task(id: pins.count) { if let row = selection ?? (pins.count > 40 ? pins.first { $0.gpio != nil }?.id : nil) { rows.scrollTo(row, anchor: selection == nil ? .top : .center) } }
            .focused($hasKeys)
            .onChange(of: isShown) {
                // A pin can be chosen on another page.
                if !isShown { hasKeys = false } else if let selection { rows.scrollTo(selection, anchor: .center) }
            }
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: (query.filters.map(\.name) + [query.text]).joined(separator: " ")) } }
            .onChange(of: query) {
                // A pin that isn’t in the list anymore would hide the ones that are.
                if found.count == 1 { selection = found[0].id } else if !found.contains(where: { $0.id == selection }) { selection = nil }
            }
            .onChange(of: selection) { if isShown, let selection { withAnimation { rows.scrollTo(selection, anchor: .center) } } }
        }
    }
}

/// The page of one job: what it is good for and which pins do it.
struct JobPins: View {
    let page: Page, model: Model, status: HeaderStatus?
    @Binding var selection: Int?
    let change: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            AboutText(page.isOnHeader ? page.about : page.aboutContacts)
            if let setting = page.settings.first, status?.off.contains(page) == true { OffNotice(page: page) { change(setting) } }
            Table(model.pins(for: page), selection: $selection) {
                TableColumn(tr("Pin")) { Text("\($0.id)").monospacedDigit() }.width(36)
                TableColumn(tr("Name")) { Text(tr($0.name)) }.width(page.isOnHeader ? 90 : 144)
                if !page.isOnHeader {
                    TableColumn(tr("Purpose")) { Text(tr($0.purpose)).foregroundStyle(.secondary) }
                } else if page != .pio, page != .powerPins {
                    TableColumn(tr("Signal")) { Text(tr(signal($0))).foregroundStyle(.secondary) }.width(180)
                }
                if page.hasColors {
                    TableColumn(tr(page == .display ? "Color" : "Wire")) { pin in
                        if let color = page.panelColor(of: pin) ?? page.wire(at: pin)?.color {
                            HStack(spacing: 5) {
                                WireDot(color: color)
                                Text(tr(color.rawValue.capitalized)).foregroundStyle(.secondary)
                            }
                        }
                    }.width(70)
                }
                if page == .powerPins {
                    TableColumn(tr("Purpose")) { Text(tr($0.purpose)).foregroundStyle(.secondary) }
                }
                if [.i2c, .spi, .serial, .sound, .display, .sd].contains(page) {
                    TableColumn(tr("Purpose")) { Text(tr(Signals.purpose(of: signal($0), on: page))).foregroundStyle(.secondary) }
                }
                if let pins = status?.pins, !pins.isEmpty, [.pwm, .clock].contains(page) {
                    TableColumn(tr("Status")) { pin in Text(tr(pin.gpio.flatMap { pins[$0]?.job } == page ? "On" : "Off")).foregroundStyle(.secondary) }.width(90)
                }
            }
            .id(page)
            .alternatingRowBackgrounds(.disabled)
        }
    }

    private func signal(_ pin: HeaderPin) -> String {
        page.wire(at: pin)?.name ?? pin.jobs.first { $0.page == page }?.signals.map(tr).joined(separator: ", ") ?? ""
    }
}

extension Color {
    init(_ wire: Wire.Color) { self.init(red: Double(wire.parts.x), green: Double(wire.parts.y), blue: Double(wire.parts.z)) }
}

/// Says that the pins do something else for now.
private struct OffNotice: View {
    let page: Page, open: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: page.symbol).foregroundStyle(.secondary)
            Text(page == .sound ? tr("No sound card is turned on.") : tr("{value} is turned off.", tr(page.rawValue)))
            Spacer()
            Button(tr("Open Hardware Settings"), action: open)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 20).padding(.bottom, 12)
    }
}

struct WireDot: View {
    let color: Wire.Color
    var body: some View {
        Circle().fill(Color(color)).stroke(.primary.opacity(color == .black ? 0.75 : 0.25), lineWidth: color == .black ? 1 : 0.5)
            .frame(width: 9, height: 9).accessibilityHidden(true)
    }
}
