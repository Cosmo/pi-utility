import AppKit
import IOKit

/// One line on the page of a port.
struct Fact: Identifiable, Equatable, Sendable {
    let name: String, value: String
    var id: String { name }
}

/// What the ports of this Raspberry Pi report. Only reads what macOS and Pectin publish anyway.
enum Ports {
    /// The model that this Mac runs on, or nothing if it is not a Raspberry Pi with Pectin.
    static let model = name.flatMap(model(named:))

    /// Whether the app runs on this board. A Compute Module is on its own page and on the one of the IO Board.
    static func isThis(_ shown: Model) -> Bool { model.map { [$0.id, $0.partner].contains(shown.id) } ?? false }

    /// Its full name, such as "Raspberry Pi 5 (Model B, Rev 1.1)".
    static let name: String? = {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        let name = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data
        return name.map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    /// Pectin writes names such as "Raspberry Pi 500+ (Rev 1.0)".
    static func model(named name: String) -> Model? {
        let names = [("Raspberry Pi 500+", Model.pi500plus), ("Raspberry Pi 500", .pi500), ("Raspberry Pi CM5", .cm5), ("Raspberry Pi 5", .pi5)]
        return names.first { name.hasPrefix($0.0) }?.1
    }

    /// Pectin only has these while the firmware turns their pins on.
    static let drivers: [Page: String] = [.i2c: "PectinRP1I2C", .spi: "PectinRP1SPI", .serial: "PectinRP1Serial", .sound: "PectinI2SAudio"]
    static func isOff(_ page: Page) -> Bool { drivers[page].map { has("PectinRP1GPIO") && !has($0) } ?? false }
    private static func has(_ driver: String) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(driver))
        defer { if service != 0 { IOObjectRelease(service) } }
        return service != 0
    }

    /// Nothing if this Mac is not a Raspberry Pi with Pectin.
    @MainActor static func facts(for page: Page) -> [Fact]? {
        guard let board = properties(of: "AppleVirtualPlatformARMPE").first, board["Pi5FanRoute"] != nil else { return nil }
        return switch page {
        case .fan: fan(board)
        case .power: power(board, properties(of: "IOPMPowerSource").compactMap { $0["AdapterDetails"] as? [String: Any] }.first)
        case .battery: battery(board)
        case .ethernet: ethernet()
        case .usb: usb(properties(of: "IOUSBHostDevice", withDrive: true))
        // Unlike a drive, a card says nothing about itself but its size.
        case .card: card(properties(of: "PectinPi5SDXC", withDrive: true))
        case .camera: camera(properties(of: "IOUSBHostDevice"))
        case .pcie: pcie(properties(of: "IONVMeController"))
        case .hdmi: NSScreen.screens.map { screen in
            Fact(name: screen.localizedName, value: "\(Int(screen.frame.width * screen.backingScaleFactor)) × \(Int(screen.frame.height * screen.backingScaleFactor)), \(screen.maximumFramesPerSecond) Hz")
        }
        default: []
        }
    }

    /// Whether something is plugged in. Nothing if there is no way to tell.
    static func isConnected(_ page: Page, _ facts: [Fact]?) -> Bool? {
        guard let facts, page != .uart, page != .power else { return nil }
        return page == .fan || page == .battery ? facts.first?.value != notDetected : !facts.isEmpty
    }
    private static let notDetected = "Not Detected"

    /// Which of several ports are in use, in the order of `Model.sockets`.
    @MainActor static func use(of page: Page, _ facts: [Fact]?) -> Use {
        let isConnected = isConnected(page, facts)
        guard let facts, let model else { return Use(isConnected: isConnected) }
        if page == .power { return Use(isConnected: knowsSupply(facts)) }
        if page == .camera { return Use(isConnected: isConnected, sockets: Set(facts.compactMap { $0.name.last?.wholeNumberValue })) }
        // Pectin doesn’t say which HDMI port it is, unless both are in use.
        if page == .hdmi, facts.count == 2 { return Use(isConnected: true, sockets: [0, 1]) }
        guard page == .usb, model.id == "pi5" else { return Use(isConnected: isConnected, sockets: facts.isEmpty ? [] : nil) }
        let devices = properties(of: "IOUSBHostDevice").filter { !isPiCamera($0) }
        return Use(isConnected: isConnected, sockets: Set(devices.compactMap { ($0["locationID"] as? Int).flatMap(socket) }))
    }

    /// The USB port of a Raspberry Pi 5 with this address. Each of its two controllers has one USB 3 port, with the numbers 1 and 3 for slow and fast devices, and one USB 2 port with the number 2.
    static func socket(_ location: Int) -> Int? {
        let controller = location >> 24, port = location >> 20 & 15
        return (0...1).contains(controller) && (1...3).contains(port) ? (port == 2 ? 2 : 0) + controller : nil
    }

    static func fan(_ board: [String: Any]) -> [Fact] {
        var facts: [Fact] = []
        if (board["Pi5FanRoute"] as? String)?.hasPrefix("rp1") == true {
            let power = board["Pi5FanDutyPercent"] as? Int
            let speed = board["Pi5FanTachValid"] as? Bool == true ? (board["Pi5FanTach"] as? Int).map { "\($0.formatted()) rpm" } : nil
            facts = [Fact(name: "Speed", value: power == 0 ? "Stopped" : speed ?? "—"), Fact(name: "Power", value: power.map { $0 == 0 ? "Off" : "\($0)%" } ?? "—")]
        } else { facts = [Fact(name: "Fan", value: notDetected)] }
        if board["Pi5SoCTemperatureValid"] as? Bool == true, let temperature = board["Pi5SoCTemperatureMilliC"] as? Int {
            facts.append(Fact(name: "Chip Temperature", value: "\(Int((Double(temperature) / 1000).rounded())) °C"))
        }
        return facts
    }

    /// `supply` holds only what the power supply said about itself.
    static func power(_ board: [String: Any], _ supply: [String: Any]?) -> [Fact] {
        var facts: [Fact] = []
        func number(_ value: Int) -> String { (Double(value) / 1000).formatted() }
        let current = (supply?["Current"] as? Int).map { number($0) + " A" }
        if let voltage = supply?["AdapterVoltage"] as? Int, let current {
            facts.append(Fact(name: "Power Supply", value: (supply?["Name"] as? String)?.replacing(" USB-C Power Supply", with: "") ?? "USB-C"))
            facts.append(Fact(name: "Rating", value: number(voltage) + " V, " + current))
        } else {
            // Without USB Power Delivery, the current is what the bootloader assumes. The power may not even come from the USB-C port.
            facts.append(Fact(name: "Power Supply", value: "Unknown"))
            if let current { facts.append(Fact(name: "Assumed Rating", value: current)) }
        }
        facts.append(Fact(name: "Input Voltage", value: volts("EXT5V", board).map(volts) ?? "—"))
        // Without USB devices and what gets lost on the way.
        let used = (board["Pi5PowerRails"] as? [String: [String: Any]] ?? [:]).values.compactMap { $0["Microwatts"] as? Int }.reduce(0, +)
        if used > 0 { facts.append(Fact(name: "Chip Power Usage", value: (Double(used) / 1_000_000).formatted(.number.precision(.fractionLength(1))) + " W")) }
        return facts
    }

    /// Whether the power supply said what it is, which only works over USB-C.
    static func knowsSupply(_ facts: [Fact]) -> Bool { facts.contains { $0.name == "Rating" } }

    static func battery(_ board: [String: Any]) -> [Fact] {
        // Without a battery there are only a few millivolts.
        let volts = volts("BATT", board).flatMap { $0 > 1 ? $0 : nil }
        return [Fact(name: volts == nil ? "Battery" : "Voltage", value: volts.map(Self.volts) ?? notDetected)]
    }

    private static func volts(_ rail: String, _ board: [String: Any]) -> Double? {
        ((board["Pi5PowerRails"] as? [String: [String: Any]])?[rail]?["Microvolts"] as? Int).map { Double($0) / 1_000_000 }
    }
    private static func volts(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) + " V" }

    static func usb(_ devices: [[String: Any]]) -> [Fact] {
        var names: [String: Int] = [:]
        return devices.filter { !isPiCamera($0) }.map { device in
            let product = (device["USB Product Name"] as? String)?.trimmingCharacters(in: .whitespaces)
            let maker = (device["USB Vendor Name"] as? String)?.trimmingCharacters(in: .whitespaces)
            let size = (device["Size"] as? Int).map(size)
            // The product name of a drive is often the one of its adapter, for example "External".
            let isSSD = (device["Device Characteristics"] as? [String: Any])?["Medium Type"] as? String == "Solid State"
            let name = size != nil ? isSSD ? "SSD" : "Drive" : product ?? "USB Device"
            names[name, default: 0] += 1
            return Fact(name: names[name]! > 1 ? "\(name) (\(names[name]!))" : name, value: [maker, size, (device["UsbLinkSpeed"] as? Int).map(speed)].compactMap { $0 }.joined(separator: ", "))
        }
    }

    static func card(_ readers: [[String: Any]]) -> [Fact] {
        readers.compactMap { $0["Size"] as? Int }.map { Fact(name: "Capacity", value: size($0)) }
    }

    // Pectin shows a camera on the flat cable to macOS as a USB camera with this serial number.
    private static func isPiCamera(_ device: [String: Any]) -> Bool { (device["USB Serial Number"] as? String)?.hasPrefix("PI5-CAM") == true }

    static func camera(_ devices: [[String: Any]]) -> [Fact] {
        devices.filter(isPiCamera).map { Fact(name: "Port " + String(($0["USB Serial Number"] as! String).last!), value: $0["USB Product Name"] as? String ?? "Camera") }
    }

    static func pcie(_ drives: [[String: Any]]) -> [Fact] {
        drives.enumerated().flatMap { index, drive in
            guard let model = drive["Model Number"] as? String else { return [Fact]() }
            let number = index == 0 ? "" : " \(index + 1)", link = (drive["IOPCIExpressLinkStatus"] as? Int).flatMap(link)
            return [Fact(name: "Drive" + number, value: model.trimmingCharacters(in: .whitespaces))] + (link.map { [Fact(name: "Active Speed" + number, value: $0)] } ?? [])
        }
    }

    /// The speed that a PCIe card and the board agreed on, from the link status register of the PCIe standard. Nothing without a connection.
    static func link(_ status: Int) -> String? {
        let generation = status & 15, lanes = status >> 4 & 63
        guard (1...6).contains(generation), (1...32).contains(lanes) else { return nil }
        return "PCIe \(generation).0, \(lanes) \(lanes == 1 ? "lane" : "lanes")"
    }

    /// Rounded like the label on the drive.
    static func size(_ bytes: Int) -> String {
        let gigabytes = Double(bytes) / 1e9
        return gigabytes < 999.5 ? "\(Int(gigabytes.rounded())) GB" : (gigabytes / 1000).formatted(.number.precision(.fractionLength(0...1))) + " TB"
    }

    static func speed(_ bitsPerSecond: Int) -> String {
        let (value, unit) = bitsPerSecond >= 1_000_000_000 ? (Double(bitsPerSecond) / 1e9, "Gbit/s") : (Double(bitsPerSecond) / 1e6, "Mbit/s")
        return value.formatted(.number.precision(.fractionLength(0...1))) + " " + unit
    }

    private static func ethernet() -> [Fact] {
        guard let name = properties(of: "PectinRP1EthernetInterface").first?["BSD Name"] as? String else { return [] }
        var list: UnsafeMutablePointer<ifaddrs>?, linkSpeed = 0, isRunning = false, address: String?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap({ $0?.pointee }) where String(cString: entry.ifa_name) == name {
            guard let socket = entry.ifa_addr else { continue }
            if socket.pointee.sa_family == AF_LINK, let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self) {
                linkSpeed = Int(data.pointee.ifi_baudrate)
                isRunning = entry.ifa_flags & UInt32(IFF_RUNNING) != 0
            } else if socket.pointee.sa_family == AF_INET {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { address = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) }
            }
        }
        guard isRunning else { return [] }
        return [Fact(name: "Speed", value: speed(linkSpeed)), Fact(name: "IP Address", value: address ?? "—")]
    }

    private static func properties(of service: String, withDrive: Bool = false) -> [[String: Any]] {
        var iterator: io_iterator_t = 0, found: [[String: Any]] = []
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var values: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &values, kCFAllocatorDefault, 0) == KERN_SUCCESS, var values = values?.takeRetainedValue() as? [String: Any] {
                // A hub also leads to the drives of other devices.
                if withDrive, values["bDeviceClass"] as? Int != 9 {
                    for key in ["Size", "Device Characteristics"] {
                        values[key] = IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively))
                    }
                }
                found.append(values)
            }
            IOObjectRelease(entry)
        }
        return found
    }
}
