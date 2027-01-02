import AppKit
import IOKit
import SwiftUI

/// The chip that starts the Raspberry Pi. Pectin publishes its settings from the last start.
enum EEPROM {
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
    /// What Raspberry Pi writes to the chip of these models.
    static let factoryOrder = order(0xF461)

    /// Reads from the last digit to the first.
    static func order(_ number: Int) -> [Source] {
        var rest = number, sources: [Source] = []
        repeat { Source(rawValue: rest & 15).map { sources.append($0) }; rest >>= 4 } while rest > 0
        return sources
    }

    static func date(_ text: String) -> Date? { try? Date(String(text.prefix(19)).trimmingCharacters(in: .whitespaces), strategy: format) }
    private static let format = Date.ParseStrategy(format: "\(year: .defaultDigits)/\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                                                 locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt)

    // MARK: This Raspberry Pi

    /// Nothing if this Mac is not a Raspberry Pi, or its Pectin doesn’t publish the settings.
    @MainActor static let published: (settings: String, version: String?)? = {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/chosen")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        func text(_ key: String) -> String? {
            let value = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            return (value as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? value as? String
        }
        return text("bootloader-config").map { ($0, text("system-firmware-version")) }
    }()
    /// When the version on the chip was made.
    @MainActor static let version = published?.version.flatMap(date)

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

/// Another model than this computer, so nothing about its chip is known.
struct EEPROMFacts: View {
    let model: Model, go: (Page) -> Void

    var body: some View {
        Form {
            Section {
                ForEach(Array(EEPROM.factoryOrder.filter { $0 != .restart }.enumerated()), id: \.offset) { index, source in row(index + 1, source) }
            } header: { Text(tr("Default Boot Order")) } footer: {
                Text(tr("If no startup disk is found, your Raspberry Pi tries the list again.")).foregroundStyle(.secondary)
            }
            Section { Link(tr("Raspberry Pi Bootloader Documentation"), destination: URL(string: "https://www.raspberrypi.com/documentation/computers/raspberry-pi.html#raspberry-pi-bootloader-configuration")!) }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func row(_ number: Int, _ source: EEPROM.Source) -> some View {
        let page = source.page.flatMap { model.has($0) ? $0 : nil }
        let content = LabeledContent {
            if page != nil { Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
        } label: { Label { Text(tr(source == .card && model.id.hasPrefix("cm5") ? "eMMC or microSD Card" : source.name)) } icon: { Text("\(number)").monospacedDigit().foregroundStyle(.secondary) } }.contentShape(.rect)
        if let page { Button { go(page) } label: { content }.buttonStyle(.plain) } else { content }
    }
}
