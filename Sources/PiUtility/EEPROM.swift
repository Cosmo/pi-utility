import AppKit
import IOKit
import SwiftUI

/// The chip that starts the Raspberry Pi, and its settings. The app only reads what Pectin publishes from the last start.
struct EEPROM: Equatable, Sendable {
    /// A place to start from, one digit of `BOOT_ORDER`.
    enum Source: Int, Sendable {
        case cardDetect = 0, card, network, rpiboot, usb, usbC, nvme, http, stop = 14, restart

        var name: String {
            switch self {
            case .cardDetect, .card: "microSD Card"
            case .network: "Network"
            case .rpiboot: "Another Computer over USB-C"
            case .usb: "USB Drive"
            case .usbC: "USB Drive on the USB-C Port"
            case .nvme: "NVMe SSD"
            case .http: "Internet"
            case .stop: "Stop"
            case .restart: "Try Again"
            }
        }
        /// Its port on the board.
        var page: Page? {
            switch self {
            case .cardDetect, .card: .card
            case .network, .http: .ethernet
            case .usb: .usb
            case .nvme: .pcie
            case .rpiboot, .usbC: .power
            case .stop, .restart: nil
            }
        }
    }
    struct Setting: Identifiable, Equatable, Sendable {
        let key: String, value: String
        /// What it means, and its value in words. Nothing if they wouldn’t say more.
        var name: String?, meaning: String?
        var id: String { key }
    }

    var version: Date?
    var order: [Source]
    var settings: [Setting] = []

    /// What Raspberry Pi writes to the chip of these models.
    static let factoryOrder = order(0xF461)

    /// Reads from the last digit to the first.
    static func order(_ number: Int) -> [Source] {
        var rest = number, sources: [Source] = []
        repeat { Source(rawValue: rest & 15).map { sources.append($0) }; rest >>= 4 } while rest > 0
        return sources
    }

    /// `config` has the same format as config.txt. Parts for other models don’t count.
    init(version: String?, config: String, model: String) {
        self.version = version.flatMap { text in try? Date(String(text.prefix(19)).trimmingCharacters(in: .whitespaces), strategy: Self.date) }
        let names: Set = ["all", "pi5", model == "pi500plus" ? "pi500" : model == "cm5io" ? "cm5" : model]
        var values: [(key: String, value: String)] = [], counts = true
        for line in config.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.hasPrefix("#") {
            if line.hasPrefix("[") { counts = names.contains(line.trimmingCharacters(in: ["[", "]"]).lowercased()); continue }
            guard counts, let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces), value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            values.removeAll { $0.key == key }
            values.append((key, value))
        }
        let number = values.first { $0.key == "BOOT_ORDER" }.flatMap { Int($0.value.lowercased().trimmingPrefix("0x"), radix: 16) }
        // Without the setting, the chip tries these.
        order = Self.order(number ?? 0xF41)
        settings = values.filter { $0.key != "BOOT_ORDER" }.map { key, value in
            let known = Self.known[key], meaning = known?.kind.text(value)
            return Setting(key: key, value: value, name: known?.name, meaning: meaning == value ? nil : meaning)
        }
    }
    private static let date = Date.ParseStrategy(format: "\(year: .defaultDigits)/\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                                                 locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt)

    private enum Kind { case onOff, offOn, number, seconds, milliseconds, milliamperes, text
        func text(_ value: String) -> String {
            guard let number = Int(value) else { return value }
            return switch self {
            case .onOff: number == 0 ? "Off" : "On"
            case .offOn: number == 0 ? "On" : "Off"
            case .number: number == -1 ? "No Limit" : number.formatted()
            case .seconds: number == 0 ? "Off" : "\(number) s"
            case .milliseconds: "\((Double(number) / 1000).formatted()) s"
            case .milliamperes: "\((Double(number) / 1000).formatted()) A"
            case .text: value
            }
        }
    }
    /// From the documentation of Raspberry Pi. Others appear without a description.
    private static let known: [String: (name: String, kind: Kind)] = [
        "BOOT_UART": ("Debug UART Messages", .onOff), "UART_BAUD": ("Debug UART Speed", .number),
        "POWER_OFF_ON_HALT": ("Full Power Off", .onOff), "WAIT_FOR_POWER_BUTTON": ("Wait for the Power Button", .onOff), "WAKE_ON_GPIO": ("Wake with GPIO 3", .onOff),
        "NET_INSTALL_ENABLED": ("Network Install", .onOff), "NET_INSTALL_AT_POWER_ON": ("Show Network Install at Startup", .onOff), "NET_INSTALL_KEYBOARD_WAIT": ("Wait for a Keyboard", .milliseconds),
        "BOOT_WATCHDOG_TIMEOUT": ("Startup Time Limit", .seconds), "BOOT_WATCHDOG_PARTITION": ("Partition After Time Limit", .number), "MAX_RESTARTS": ("Boot Order Attempts", .number),
        "REBOOT_ON_FATAL_ERROR": ("Restart After an Error", .onOff), "PARTITION": ("Startup Partition", .number), "PARTITION_WALK": ("Try Other Partitions", .onOff),
        "SD_BOOT_MAX_RETRIES": ("microSD Card Retries", .number), "NET_BOOT_MAX_RETRIES": ("Network Retries", .number), "SD_OVERCURRENT_CHECK": ("microSD Short Circuit Check", .onOff),
        "DISABLE_HDMI": ("Startup Screen on HDMI", .offOn), "HDMI_DELAY": ("Startup Screen Delay", .seconds),
        "ENABLE_SELF_UPDATE": ("Updates from the Startup Disk", .onOff), "FREEZE_VERSION": ("Keep This Version", .onOff),
        "PCIE_PROBE": ("Detect All PCIe Cards", .onOff), "PSU_MAX_CURRENT": ("Power Supply Rating", .milliamperes), "SDRAM_BANKLOW": ("Memory Layout", .text),
        "USB_MSD_DISCOVER_TIMEOUT": ("USB Drive Search Time", .milliseconds), "USB_MSD_STARTUP_DELAY": ("USB Drive Search Delay", .milliseconds),
        "HTTP_HOST": ("Server Address", .text), "HTTP_PATH": ("Server Folder", .text), "TFTP_IP": ("Network Server", .text), "MAC_ADDRESS": ("Ethernet Address", .text),
    ]

    // MARK: This Raspberry Pi

    /// Nothing if this Mac is not a Raspberry Pi, or its Pectin doesn’t publish the settings.
    @MainActor static let this: EEPROM? = {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/chosen")
        guard entry != 0, let model = Ports.model?.id else { return nil }
        defer { IOObjectRelease(entry) }
        func text(_ key: String) -> String? {
            let value = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            return (value as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? value as? String
        }
        return text("bootloader-config").map { EEPROM(version: text("system-firmware-version"), config: $0, model: model) }
    }()

    /// Where the running system is.
    @MainActor static let start: Source? = {
        var disk = statfs()
        guard statfs("/", &disk) == 0 else { return nil }
        let name = withUnsafeBytes(of: disk.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }.replacing("/dev/", with: "")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, name))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let link = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Protocol Characteristics" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
        return switch link?["Physical Interconnect"] as? String {
        case "USB": .usb
        case "PCI-Express", "PCI": .nvme
        case "Secure Digital": .card
        default: nil
        }
    }()
}

/// The page of the chip, below its version and size: where the Raspberry Pi starts from, and its other settings.
struct EEPROMFacts: View {
    let model: Model
    /// Nothing if the board is not this computer.
    let chip: EEPROM?, start: EEPROM.Source?
    let go: (Page) -> Void
    private var order: [EEPROM.Source] { chip?.order ?? EEPROM.factoryOrder }

    var body: some View {
        Form {
            Section {
                ForEach(Array(order.filter { $0 != .restart }.enumerated()), id: \.offset) { index, source in row(index + 1, source) }
            } header: { Text(chip == nil ? "Default Boot Order" : "Boot Order") } footer: {
                if order.last == .restart { Text("If no startup disk is found, your Raspberry Pi tries the list again.").foregroundStyle(.secondary) }
            }
            if let settings = chip?.settings, !settings.isEmpty {
                Section("Settings") {
                    ForEach(settings) { SettingRow(key: $0.key, value: $0.value, name: $0.name, meaning: $0.meaning) }
                }
            }
            Section { Link("Raspberry Pi Bootloader Documentation", destination: URL(string: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#raspberry-pi-bootloader-configuration")!) }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func row(_ number: Int, _ source: EEPROM.Source) -> some View {
        let page = source.page.flatMap { model.has($0) ? $0 : nil }
        let content = LabeledContent {
            HStack(spacing: 6) {
                if chip != nil, source == start { Text("Current Startup Disk") }
                if page != nil { Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            }
        } label: { Label { Text(source == .card && model.id.hasPrefix("cm5") ? "eMMC or microSD Card" : source.name) } icon: { Text("\(number)").monospacedDigit().foregroundStyle(.secondary) } }.contentShape(.rect)
        if let page { Button { go(page) } label: { content }.buttonStyle(.plain) } else { content }
    }
}

/// People work with the real keys and values, so those come first and what they mean stands below.
struct SettingRow: View {
    let key: String, value: String
    var name: String?, meaning: String?, note: String?

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).monospaced().foregroundStyle(.primary).textSelection(.enabled)
                if let meaning { Text(meaning).font(.subheadline) }
            }
        } label: {
            Text(key).monospaced().textSelection(.enabled)
            if let name { Text(name) }
            if let note { Text(note) }
        }
    }
}
