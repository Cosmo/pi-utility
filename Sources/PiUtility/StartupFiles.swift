import Foundation

/// The two files that the firmware reads before the system starts.
enum StartupFile: String, CaseIterable, Sendable { case config = "config.txt", options = "cmdline.txt" }

/// One line of a file, as someone wrote it. All ranges belong to the text of the whole file.
struct StartupLine: Equatable, Sendable {
    enum Kind: Sendable { case blank, note, section, setting, unused, plain }
    enum Ink: Sendable { case note, section, kind, word, number, text, mark }
    struct Part: Equatable, Sendable {
        /// Without the value, such as `dtparam=spi`.
        let key: String
        /// What it is set to, also if the line leaves it out.
        let value: String
        /// Where the value is. Empty if the line leaves it out.
        let place: NSRange
        /// The word that stands for the setting if there is no value.
        let word: NSRange
        /// What has to stand before a value that the line leaves out.
        var joint = "="
        /// Nothing if the app doesn’t know the setting.
        var name: String?, meaning: String?
        /// The values to choose from. Empty if any text is fine, or if macOS only starts with this one.
        var choices: [String] = []
    }
    /// Without the end of the line.
    let range: NSRange
    var kind = Kind.plain
    var parts: [Part] = []
    var inks: [Colored] = []
    struct Colored: Equatable, Sendable { let range: NSRange, ink: Ink }
    var key: String? { parts.first?.key }
}

/// Reads the lines, and never changes one by itself.
enum StartupFiles {
    static func lines(_ text: String, of file: StartupFile) -> [StartupLine] {
        let all = text as NSString
        var lines: [StartupLine] = [], start = 0
        while start < all.length {
            var end = 0, contents = 0
            all.getLineStart(nil, end: &end, contentsEnd: &contents, for: NSRange(location: start, length: 0))
            let range = NSRange(location: start, length: contents - start)
            lines.append(file == .config ? config(all.substring(with: range), at: range) : options(all.substring(with: range), at: range))
            start = end
        }
        return lines
    }
    /// The end of a line as the file has it.
    static func newline(of text: String) -> String { text.contains("\r\n") ? "\r\n" : "\n" }

    // MARK: config.txt

    private static func config(_ text: String, at range: NSRange) -> StartupLine {
        var line = StartupLine(range: range)
        let trimmed = text.trimmingCharacters(in: .whitespaces), indent = text.prefix { $0 == " " || $0 == "\t" }.utf16.count, start = range.location + indent
        if trimmed.isEmpty { line.kind = .blank; return line }
        if trimmed.hasPrefix("#") {
            (line.kind, line.inks) = (.note, [.init(range: range, ink: .note)])
            // A setting that someone turned off. A sentence has spaces.
            let body = trimmed.dropFirst().drop { $0 == " " }
            guard !body.contains(where: \.isWhitespace) else { return line }
            let parts = parts(of: String(body), at: start + trimmed.utf16.count - body.utf16.count).parts
            if !parts.isEmpty, parts.allSatisfy({ $0.name != nil && $0.meaning != nil }) { (line.kind, line.parts) = (.unused, parts) }
            return line
        }
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]") { (line.kind, line.inks) = (.section, [.init(range: range, ink: .section)]); return line }
        if trimmed.hasPrefix("initramfs ") {
            line.inks = [.init(range: NSRange(location: start, length: 9), ink: .kind)] + words(trimmed, at: start).dropFirst().map { .init(range: $0.range, ink: ink(for: $0.text)) }
            return line
        }
        let read = parts(of: trimmed, at: start)
        line.inks = read.inks
        guard !read.parts.isEmpty else { return line }
        if read.parts.contains(where: { $0.name != nil }) { (line.kind, line.parts) = (.setting, read.parts) }
        return line
    }

    /// One line can set several parameters of the board.
    private static func parts(of text: String, at start: Int) -> (parts: [StartupLine.Part], inks: [StartupLine.Colored]) {
        guard let equals = text.firstIndex(of: "=") else { return ([], []) }
        let first = String(text[..<equals]), offset = start + first.utf16.count + 1
        var parts: [StartupLine.Part] = [], inks = [StartupLine.Colored(range: NSRange(location: offset - 1, length: 1), ink: .mark)]
        func color(_ range: NSRange, _ ink: StartupLine.Ink) { if range.length > 0 { inks.append(.init(range: range, ink: ink)) } }
        if first == "dtparam" {
            color(NSRange(location: start, length: 7), .kind)
            var place = offset
            for piece in text[text.index(after: equals)...].split(separator: ",", omittingEmptySubsequences: false) {
                defer { place += piece.utf16.count + 1 }
                let split = piece.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), name = split.first ?? ""
                guard !name.isEmpty else { continue }
                let word = NSRange(location: place, length: name.utf16.count), known = parameters[alias(name)] ?? fan(alias(name)), hasValue = split.count > 1
                let value = hasValue ? split[1] : "on", range = NSRange(location: NSMaxRange(word) + (hasValue ? 1 : 0), length: hasValue ? value.utf16.count : 0)
                parts.append(.init(key: "dtparam=" + alias(name), value: value, place: range, word: word, name: known?.name, meaning: known.flatMap { meaning(of: value, $0.kind, key: "dtparam=" + alias(name)) }, choices: known.map { choices($0.kind, key: alias(name), value: value) } ?? []))
                if hasValue { color(NSRange(location: NSMaxRange(word), length: 1), .mark); color(range, ink(for: value)) }
            }
        } else if first == "dtoverlay" {
            color(NSRange(location: start, length: 9), .kind)
            let pieces = text[text.index(after: equals)...].split(separator: ",", omittingEmptySubsequences: false).map(String.init), name = pieces[0]
            let word = NSRange(location: offset, length: name.utf16.count)
            var part = StartupLine.Part(key: "dtoverlay=" + name, value: "", place: NSRange(location: NSMaxRange(word), length: 0), word: word)
            switch name {
            case "dwc2":
                var place = NSMaxRange(word) + 1, found = (value: "otg", range: NSRange(location: offset + text[text.index(after: equals)...].utf16.count, length: 0))
                for piece in pieces.dropFirst() {
                    if piece.hasPrefix("dr_mode=") { found = (String(piece.dropFirst(8)), NSRange(location: place + 8, length: piece.utf16.count - 8)) }
                    place += piece.utf16.count + 1
                }
                part = .init(key: part.key, value: found.value, place: found.range, word: word, joint: ",dr_mode=", name: "USB-C Port", meaning: usbC[found.value], choices: ["peripheral", "host", "otg"])
                color(found.range, .word)
            case "disable-wifi", "disable-wifi-pi5": (part.name, part.meaning) = ("Wi-Fi", "Off")
            case "disable-bt", "disable-bt-pi5": (part.name, part.meaning) = ("Bluetooth", "Off")
            case _ where soundCards[name] != nil:
                // One setting for all cards, because only one can have the pins.
                part = .init(key: "dtoverlay", value: name, place: word, word: word, name: "Sound Card", meaning: soundCards[name], choices: soundCards.keys.sorted())
                color(word, .word)
            default: break
            }
            parts = [part]
        } else {
            let value = String(text[text.index(after: equals)...]), known = settings[first], range = NSRange(location: offset, length: value.utf16.count)
            // The rest of the line can be a remark.
            if value.contains("#") { return ([], inks) }
            parts = [.init(key: first, value: value, place: range, word: NSRange(location: start, length: first.utf16.count), name: known?.name, meaning: known.flatMap { value.isEmpty ? nil : meaning(of: value, $0.kind, key: first) }, choices: known.map { choices($0.kind, key: first, value: value) } ?? [])]
            if known != nil { color(range, ink(for: value)) }
        }
        return (parts, inks)
    }

    static let usbC = ["peripheral": "Connects to a Computer", "host": "For USB Devices", "otg": "Connects to a Computer"]
    static let soundCards = ["hifiberry-dac": "HiFiBerry DAC or PCM5102A", "i2s-dac": "PCM1794A", "max98357a": "MAX98357A", "googlevoicehat-soundcard": "Google voiceHAT"]
    private static func alias(_ name: String) -> String { ["i2c": "i2c_arm", "i2c1": "i2c_arm", "i2c_baudrate": "i2c_arm_baudrate", "nvme": "pciex1"][name] ?? name }

    private static func fan(_ name: String) -> (name: String, kind: Kind)? {
        guard let level = name.wholeMatch(of: /fan_temp([0-3])(_hyst|_speed)?/), let number = Int(level.1) else { return nil }
        let title = "Fan Level \(number + 1)"
        return switch level.2 { case nil: (title, .from); case "_speed": (title + " Speed", .speed); default: (title + " Margin", .temperature) }
    }

    /// Nothing if the value makes no sense, or if Pectin doesn’t accept it.
    private static func meaning(of value: String, _ kind: Kind, key: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespaces)
        if key == "dtparam=i2c_arm_baudrate", !["100000", "400000"].contains(value) { return nil }
        if key == "dtparam=rtc_bbat_vchg", let voltage = number(value), voltage != 0, !(1_300_000...4_400_000).contains(voltage) { return nil }
        return kind.text(value)
    }

    /// Without these, macOS or its ports don’t start, so there is nothing to choose.
    private static let fixed: Set = ["pciex4_reset", "pciex1_reset", "framebuffer_ignore_alpha", "arm_64bit"]

    static func choices(_ kind: Kind, key: String, value: String) -> [String] {
        if fixed.contains(key) { return [] }
        return switch kind {
        case .onOff, .offOn: number(value) != nil || value.isEmpty ? ["1", "0"] : ["on", "off"]
        case .pcie: ["1", "2", "3"]
        case .queueing: ["0", "1", "2"]
        case .light: ["mmc0", "heartbeat", "timer", "default-on", "none"]
        case .hertz: ["100000", "400000"]
        case .seconds: ["0", "30", "60", "120", "300"]
        default: []
        }
    }

    private static func ink(for value: String) -> StartupLine.Ink {
        if number(value) != nil { return .number }
        return ["on", "off", "true", "false", "yes", "no", "mmc0", "heartbeat", "timer", "default-on", "none"].contains(value) ? .word : .text
    }

    // MARK: Values

    enum Kind: Sendable {
        case onOff, offOn, text, seconds, megahertz, hertz, bits, megabytes, microvolts, voltage, temperature, from, speed, pcie, queueing, light

        func text(_ value: String) -> String? {
            let number = StartupFiles.number(value)
            let isOn: Bool? = switch value.lowercased() { case "on", "true", "yes", "okay": true; case "off", "false", "no": false; default: number.map { $0 != 0 } }
            func amount(_ divisor: Double, _ unit: String) -> String? { number.map { (Double($0) / divisor).formatted() + " " + unit } }
            return switch self {
            case .onOff: isOn.map { $0 ? "On" : "Off" }
            case .offOn: isOn.map { $0 ? "Off" : "On" }
            case .text: value
            case .seconds: number == 0 ? "Off" : amount(1, "s")
            case .megahertz: amount(1000, "GHz")
            case .hertz: amount(1000, "kHz")
            case .bits: amount(1, "bits")
            case .megabytes: amount(1024, "GB")
            case .microvolts: amount(1_000_000, "V")
            case .voltage: number == 0 ? "Off" : amount(1_000_000, "V")
            case .temperature: number.map { (Double($0) / 1000).formatted() + " °C" }
            case .from: number.map { "From " + (Double($0) / 1000).formatted() + " °C" }
            case .speed: number.flatMap { (0...255).contains($0) ? (Double($0) / 255).formatted(.percent.precision(.fractionLength(0))) : nil }
            case .pcie: number.flatMap { (1...3).contains($0) ? "PCIe \($0).0" : nil }
            case .queueing: ["0": "Off", "1": "Raspberry Pi A2 Cards", "2": "All A2 Cards"][value]
            case .light: ["mmc0": "microSD Card", "heartbeat": "Double Blink", "timer": "Blinks", "default-on": "On", "none": "Off"][value]
            }
        }
    }

    /// From the list of parameters in the firmware of Raspberry Pi.
    static let parameters: [String: (name: String, kind: Kind)] = [
        "i2c_arm": ("I²C on the Header", .onOff), "i2c_arm_baudrate": ("I²C Speed", .hertz), "spi": ("SPI on the Header", .onOff), "i2s": ("Digital Sound on the Header", .onOff),
        "uart0": ("Serial on the Header", .onOff), "uart0_console": ("Startup Messages on the Header", .onOff),
        "pciex1": ("PCIe", .onOff), "pciex1_gen": ("PCIe Speed Limit", .pcie), "sd_cqe": ("microSD Command Queueing", .queueing),
        "rtc_bbat_vchg": ("Clock Battery Charging", .voltage), "watchdog": ("Startup Watchdog", .onOff), "act_led_trigger": ("Activity Light", .light), "act_led_activelow": ("Inverted Activity Light", .offOn), "cooling_fan": ("Fan", .onOff),
    ]
    /// From the documentation of config.txt.
    static let settings: [String: (name: String, kind: Kind)] = [
        "uart_2ndstage": ("Firmware Messages", .onOff), "enable_uart": ("Serial Console", .onOff), "enable_rp1_uart": ("Early Messages on the Header", .onOff),
        "kernel": ("Kernel File", .text), "kernel_address": ("Kernel Memory Address", .text), "cmdline": ("Startup Options File", .text), "arm_64bit": ("64-Bit Mode", .onOff),
        "framebuffer_depth": ("Colors of the Startup Screen", .bits), "framebuffer_ignore_alpha": ("Transparency of the Startup Screen", .offOn), "disable_splash": ("Rainbow Screen", .offOn),
        "pciex4_reset": ("Reset of USB, Ethernet, and GPIO", .onOff), "pciex1_reset": ("Reset of PCIe", .onOff), "usb_max_current_enable": ("Full USB Power with Any Supply", .onOff),
        "arm_freq": ("Processor Speed", .megahertz), "gpu_freq": ("Graphics Speed", .megahertz), "arm_boost": ("Processor Boost", .onOff), "over_voltage_delta": ("Extra Voltage", .microvolts),
        "force_turbo": ("Always at Full Speed", .onOff), "total_mem": ("Memory Limit", .megabytes), "kernel_watchdog_timeout": ("Startup Time Limit", .seconds),
        "camera_auto_detect": ("Find Cameras", .onOff), "display_auto_detect": ("Find Displays", .onOff), "disable_poe_fan": ("Fan of the PoE HAT", .offOn),
    ]

    // MARK: cmdline.txt

    private static func words(_ text: String, at start: Int) -> [(text: String, range: NSRange)] {
        text.split(whereSeparator: \.isWhitespace).map { (String($0), NSRange($0.startIndex..<$0.endIndex, in: text)) }.map { ($0.0, NSRange(location: $0.1.location + start, length: $0.1.length)) }
    }

    /// The whole file is one line of options with spaces between them.
    private static func options(_ text: String, at range: NSRange) -> StartupLine {
        var line = StartupLine(range: range)
        for (word, place) in words(text, at: range.location) {
            let equals = word.firstIndex(of: "="), key = equals.map { String(word[..<$0]) } ?? word, value = equals.map { String(word[word.index(after: $0)...]) } ?? ""
            let name = NSRange(location: place.location, length: key.utf16.count), rest = NSRange(location: NSMaxRange(place) - value.utf16.count, length: value.utf16.count)
            let known: (String, String?)? = switch key {
            case "quiet" where equals == nil: ("Startup Messages", "Brief")
            case "-v" where equals == nil: ("Startup Messages on the Display", "On")
            case "console": ("Messages on the Serial Port", nil)
            case "root": ("Startup Partition", nil)
            case "modules-load": ("Additional Drivers", nil)
            case "cfg80211.ieee80211_regdom": ("Wi-Fi Country", Locale(identifier: "en").localizedString(forRegionCode: value))
            default: nil
            }
            line.parts.append(.init(key: key, value: value, place: rest, word: name, name: known?.0, meaning: known?.1, choices: key == "modules-load" ? ["snd-dummy", "dwc2,g_ether", "dwc2,g_ether,snd-dummy"] : []))
            if equals != nil { line.inks.append(.init(range: NSRange(location: NSMaxRange(name), length: 1), ink: .mark)) }
            if known != nil { line.inks.append(.init(range: equals == nil ? place : rest, ink: equals == nil ? .word : .text)) }
        }
        line.kind = line.parts.isEmpty ? .blank : line.parts.contains { $0.name != nil } ? .setting : .plain
        return line
    }

    // MARK: Both

    static func number(_ text: String) -> Int? { text.lowercased().hasPrefix("0x") ? Int(text.dropFirst(2), radix: 16) : Int(text) }

}

/// From this temperature on, the fan runs at this speed, until it is cooler again by the margin.
struct FanStep: Equatable, Sendable {
    /// In thousandths of a degree, and 0 to 255.
    let temperature: Int, margin: Int, speed: Int
    /// The curve of the firmware.
    static let standard = [FanStep(temperature: 50000, margin: 5000, speed: 75), FanStep(temperature: 60000, margin: 5000, speed: 125), FanStep(temperature: 67500, margin: 5000, speed: 175), FanStep(temperature: 75000, margin: 5000, speed: 250)]
    /// The quieter one of the Pectin installer.
    static let quiet = [FanStep(temperature: 55000, margin: 5000, speed: 75), FanStep(temperature: 65000, margin: 5000, speed: 110), FanStep(temperature: 72000, margin: 5000, speed: 160), FanStep(temperature: 78000, margin: 5000, speed: 255)]
    /// With a curve that goes down, the fan runs at full speed.
    static func isValid(_ steps: [FanStep]) -> Bool {
        zip(steps, steps.dropFirst()).allSatisfy { $0.temperature <= $1.temperature && $0.speed <= $1.speed }
            && steps.allSatisfy { (0...100_000).contains($0.temperature) && $0.margin >= 0 && $0.margin <= $0.temperature && (0...255).contains($0.speed) }
    }
}
