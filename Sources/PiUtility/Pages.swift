import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    /// People see `Model.overviewName`.
    case overview = "Overview"
    case pins = "GPIO", i2c = "I²C", spi = "SPI", serial = "Serial", pwm = "PWM", sound = "Sound", display = "Display", sd = "SD Card", clock = "Clock", pio = "PIO", powerPins = "Power Pins"
    case ethernet = "Ethernet", usb = "USB", card = "microSD", hdmi = "HDMI", camera = "Camera & Display", pcie = "PCIe", power = "Power", fan = "Fan", battery = "Clock Battery", uart = "Debug UART"
    /// Other ways to power a Raspberry Pi than over USB-C. They belong to the Power page.
    case poe = "PoE HAT", supply = "Header Pins"
    case eeprom = "EEPROM", volume = "Boot Volume", hardware = "Hardware", startup = "Startup"
    var id: Self { self }
    static let header: [Page] = [.pins, .i2c, .spi, .serial, .pwm, .sound, .display, .sd, .clock, .pio, .powerPins]
    static let board: [Page] = [.ethernet, .usb, .card, .hdmi, .camera, .pcie, .power, .fan, .battery, .uart]
    /// The parts of the Power page: USB-C, a HAT, and the pins.
    static let powerWays: [Page] = [.power, .poe, .supply]
    /// The page in the sidebar that this one belongs to.
    var entry: Page { Page.powerWays.contains(self) ? .power : self }
    /// Neither pins nor a port.
    static let settings: [Page] = [.hardware, .startup], system: [Page] = [.eeprom, .volume]
    var isSettings: Bool { Page.settings.contains(self) }
    var isWhole: Bool { self == .overview || hasSmallBoard }
    /// Whether the board is only a small picture next to its name, because nothing on the page belongs to a place on it.
    var hasSmallBoard: Bool { Page.system.contains(self) || isSettings }
    var isOnHeader: Bool { Page.header.contains(self) }

    var symbol: String {
        switch self {
        case .overview: "info.circle"
        case .pins: "circle.grid.2x2"
        case .i2c: "point.3.connected.trianglepath.dotted"
        case .spi: "arrow.left.arrow.right"
        case .serial: "cable.connector"
        case .pwm: "waveform"
        case .sound: "speaker.wave.2"
        case .display: "display"
        case .sd, .card: "sdcard"
        case .clock: "metronome"
        case .pio: "curlybraces"
        case .ethernet: "network"
        case .usb: "cable.connector.horizontal"
        case .hdmi: "display.2"
        case .camera: "camera"
        case .pcie: "memorychip"
        case .power, .poe, .supply, .powerPins: "bolt"
        case .fan: "fan"
        case .battery: "minus.plus.batteryblock"
        case .uart: "terminal"
        case .eeprom: "cpu"
        case .volume: "externaldrive"
        case .hardware: "slider.horizontal.3"
        case .startup: "power"
        }
    }

    /// The pins that Pectin uses for this job, with the name of each wire.
    var wires: [Wire] {
        switch self {
        // Qwiic and STEMMA QT cables have these colors.
        case .i2c: [Wire(pin: 1, "3.3 V", .red), Wire(2, "SDA", .blue), Wire(3, "SCL", .yellow), Wire(pin: 9, "Ground", .black)]
        // SPI has no standard. Yellow, green and blue are as in the cable guide of PX4. Its white for CE would not show on a white window.
        case .spi: [Wire(10, "MOSI", .green), Wire(9, "MISO", .blue), Wire(11, "SCLK", .yellow), Wire(8, "CE0", .purple), Wire(7, "CE1", .purple)]
        // The Raspberry Pi Debug Probe calls its orange wire TX. That is its own TX, so it goes to RX here.
        case .serial: [Wire(pin: 6, "Ground", .black), Wire(14, "TX", .yellow), Wire(15, "RX", .orange)]
        // Sound and SD cards have no standard either. The colors mean the same as for SPI: a clock is yellow, data to the device green, and data from it or both ways blue.
        case .sound: [Wire(18, "SCLK", .yellow), Wire(19, "WS", .purple), Wire(20, "SDI0", .blue), Wire(21, "SDO0", .green), Wire(pin: 39, "Ground", .black)]
        case .sd: [Wire(pin: 17, "3.3 V", .red), Wire(22, "CLK", .yellow), Wire(23, "CMD", .green), Wire(24, "DAT0", .blue), Wire(25, "DAT1", .blue), Wire(26, "DAT2", .blue), Wire(27, "DAT3", .blue), Wire(pin: 20, "Ground", .black)]
        case .pwm: [Wire(12, "PWM 0"), Wire(13, "PWM 1"), Wire(18, "PWM 2"), Wire(19, "PWM 3")]
        case .clock: [Wire(4, "Clock 0"), Wire(5, "Clock 1"), Wire(6, "Clock 2"), Wire(18, "Clock 1"), Wire(20, "Clock 0"), Wire(21, "Clock 1")]
        case .powerPins: HeaderPin.all.compactMap { pin in pin.kind.map { Wire(pin: pin.id, pin.name, $0) } }
        default: []
        }
    }
    /// The colors of the wires at a header.
    func colors(at header: Header40) -> [(pin: Int, color: SIMD4<Float>)] {
        if self == .display { return header.pins.compactMap { pin in panelColor(of: pin).map { (pin.id, $0.parts) } } }
        return wires.compactMap { wire in wire.color.flatMap { color in header.pin(of: wire).map { ($0.id, color.parts) } } }
    }
    /// The color that a pin sends to a display panel, with 24 bits for each pixel.
    func panelColor(of pin: HeaderPin) -> Wire.Color? {
        guard self == .display, let gpio = pin.gpio else { return nil }
        return switch gpio { case 4...11: .blue; case 12...19: .green; case 20...27: .red; default: nil }
    }
    var hasColors: Bool { self == .display || wires.contains { $0.color != nil } }
    /// Every pin with a circle at its foot.
    func circles(at header: Header40) -> [(pin: Int, color: SIMD4<Float>)] {
        self == .pins ? header.pins.compactMap { pin in pin.kind.map { (pin.id, $0.parts) } } : colors(at: header)
    }
    func wire(at pin: HeaderPin) -> Wire? { wires.first { pin.gpio == nil ? $0.pin == pin.id : $0.gpio == pin.gpio } }

    /// The name of the pictures with its cable.
    var cable: String {
        switch self {
        case .ethernet: "ethernet"
        case .usb: "usb"
        case .card: "card"
        case .hdmi: "hdmi"
        case .camera: "camera"
        case .pcie: "pcie"
        case .power: "power"
        case .poe: "poe"
        case .supply: "supply"
        case .fan: "fan"
        case .battery: "battery"
        case .uart: "uart"
        default: ""
        }
    }
    var isSupported: Bool { !isOnHeader || self == .pins || self != .sd && !wires.isEmpty }

    /// The settings on the Hardware page for it.
    var settings: [String] {
        switch self {
        case .i2c: ["dtparam=i2c_arm"]
        case .spi: ["dtparam=spi"]
        case .serial: ["dtparam=uart0"]
        case .sound: ["dtoverlay"]
        case .usb, .power: ["usb_max_current_enable", "dtoverlay=dwc2"]
        case .card: ["dtparam=sd_cqe"]
        case .pcie: ["dtparam=pciex1", "dtparam=pciex1_gen"]
        case .fan: ["dtparam=fan_temp0…3"]
        case .battery: ["dtparam=rtc_bbat_vchg"]
        case .uart: ["uart_2ndstage"]
        default: []
        }
    }

    var about: String {
        switch self {
        case .i2c: "Connect sensors, clocks, and small displays with two wires, plus power. Many devices can share the same two pins. The colors match Qwiic and STEMMA QT cables."
        case .spi: "Connect displays, memory chips, and card readers that need more speed. SPI devices can’t be detected automatically. For a second connection, use GPIO 19 to 21 and any available pin to select the device. Wire colors may vary."
        case .serial: "Exchange data with another computer or a module over two wires, plus ground. Apps can use it at /dev/cu.uart0. The colors match the Raspberry Pi Debug Probe."
        case .pwm: "Dim lights, move servos, and control the speed of motors."
        case .sound: "Connect a sound card, a digital amplifier, or microphones. Wire colors may vary."
        case .display: "Connect a display panel without HDMI. This uses most of the pins. With 24-bit color, each one sends a part of the red, green, or blue in the picture."
        case .sd: "Connect a second SD card. Wire colors may vary."
        case .clock: "Provides a steady timing signal for other chips, from 1 kHz to 25 MHz. Pins that share a clock can’t be used at the same time."
        case .powerPins: "Power sensors and other devices. You can also power your Raspberry Pi through the 5 V pins."
        case .pio: "Run small programs that control pins with precise timing."
        default: ""
        }
    }

    /// What the contacts of a module are for, without a board around it.
    var aboutContacts: String {
        switch self {
        case .ethernet: "The four wire pairs of a network cable. Your board needs a jack with a built-in transformer."
        case .usb: "Two USB 3 ports and one USB 2 port. Your board supplies the power for the devices."
        case .hdmi: "Two displays, up to 4K at 60 Hz each."
        case .camera: "Two ports with four lanes each. Both work with a camera or a display."
        case .pcie: "One lane for an SSD or another fast card."
        case .power: "The module runs on 5 V and gives 3.3 V and 1.8 V to other parts."
        case .fan: "Speed control for a fan. The fan gets its power from your board."
        default: ""
        }
    }
}

/// A wire that goes to a pin of the header.
struct Wire: Sendable {
    /// What its cable looks like, if makers agree on it.
    enum Color: String { case red, black, blue, yellow, orange, green, purple
        var parts: SIMD4<Float> {
            switch self {
            case .red: [0.92, 0.2, 0.17, 1]
            case .black: [0.13, 0.13, 0.14, 1]
            case .blue: [0, 0.48, 1, 1]
            case .yellow: [1, 0.82, 0, 1]
            case .orange: [1, 0.48, 0, 1]
            case .green: [0.16, 0.72, 0.3, 1]
            case .purple: [0.67, 0.34, 0.9, 1]
            }
        }
    }
    /// A pin that lights up without a color of its own.
    static let gold: SIMD4<Float> = [1, 0.84, 0.45, 1]
    /// Power and ground have no GPIO, but the number of a pin.
    let gpio: Int?, pin: Int?, name: String, color: Color?
    init(_ gpio: Int, _ name: String, _ color: Color? = nil) { (self.gpio, pin, self.name, self.color) = (gpio, nil, name, color) }
    init(pin: Int, _ name: String, _ color: Color) { (gpio, self.pin, self.name, self.color) = (nil, pin, name, color) }
}

extension Model {
    func has(_ page: Page) -> Bool { page == .overview || sections.contains { $0.pages.contains(page.entry) } && (page == page.entry || powerPages.contains(page)) }
    /// The ways to power this model. A module gets its power from its board.
    var powerPages: [Page] { hasPorts ? Page.powerWays.filter { views[$0] != nil } : [] }
    /// The first page, in the sidebar and in the View menu.
    var overviewName: String { Ports.isThis(self) ? "My Raspberry Pi" : name }
    /// The part of the Power page to open: what the power supply says, or else what you said.
    @MainActor func powerPage(_ saved: String) -> Page {
        guard Ports.isThis(self), !Ports.knowsSupply(Ports.facts(for: .power) ?? []), let page = Page(rawValue: saved), powerPages.contains(page) else { return .power }
        return page
    }

    /// The pins that light up on a page.
    func pins(for page: Page) -> [HeaderPin] {
        if page == .pins || page.isWhole { return [] }
        if !page.isOnHeader { return hasPorts ? [] : header.pins.filter { $0.port == page } }
        return page.wires.isEmpty ? header.pins.filter { $0.jobs.contains { $0.page == page } } : page.wires.compactMap(header.pin(of:))
    }
}

extension Page {
    /// The heading for what a port reports now.
    var nowTitle: String {
        switch self {
        case .usb: "Connected Devices"
        case .hdmi: "Connected Displays"
        case .camera: "Connected Cameras"
        case .pcie: "Connected Drives"
        case .card: "Inserted Card"
        case .ethernet: "Connection"
        case .power: "Connected Power Supply"
        default: "Status"
        }
    }
}
