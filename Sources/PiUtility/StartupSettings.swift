import Foundation

/// A setting that people can change. Only has what Pectin follows.
struct StartupSetting: Identifiable, Equatable, Sendable {
    /// The key as it is in the file.
    let id: String
    let name: String, file: StartupFile
    /// A good value to start with.
    let value: String
    /// Everything that goes into the file. A fan curve has more than one line.
    let lines: [String]
    let joint: String

    private init(_ key: String, _ name: String, _ value: String, joint: String = "=", lines: [String]? = nil, file: StartupFile = .config) {
        (id, self.name, self.value, self.joint, self.file) = (key, name, value, joint, file)
        self.lines = lines ?? [value.isEmpty ? key : key + joint + value]
    }

    var guide: StartupGuide { StartupGuide.all[id] ?? .init() }
    var isCurve: Bool { id.hasSuffix("…3") }
    /// The line that has the value.
    var line: String { isCurve ? lines[0] : lines.last ?? id }
    func line(with value: String) -> String { isCurve ? line : value.isEmpty ? id : id + joint + value }

    /// Everything that a board can have.
    static func all(for model: Model) -> [StartupSetting] { config(for: model) + options }
    /// Everything that any board can have.
    static let all = ["pi5", "pi500plus", "cm5io"].compactMap(Model.named).reduce(into: [StartupSetting]()) { all, model in all += Self.all(for: model).filter { new in !all.contains { $0.id == new.id } } }
    /// Whether it can only be on or off.
    var isSwitch: Bool { guide.values["on"] != nil }

    /// Each line with its value.
    var keys: [(key: String, value: String)] {
        (isCurve ? lines : lines.dropLast()).map { line in let equals = line.lastIndex(of: "=")!; return (String(line[..<equals]), String(line[line.index(after: equals)...])) } + (isCurve ? [] : [(id, value)])
    }
    /// What takes it back below a line that turns it on, for each of its lines. Nothing if the firmware can’t do that.
    var off: [String]? {
        if isCurve { return FanStep.standard.flatMap { ["\($0.temperature)", "\($0.margin)", "\($0.speed)"] } }
        let all = keys.compactMap { StartupGuide.all[$0.key]?.standard }
        return all.count == lines.count ? all : nil
    }

    /// Whether a line with this key belongs to the setting, such as each step of the fan.
    func has(_ key: String) -> Bool { key == id || lines.contains { $0.hasPrefix(key + "=") } }
    private static func config(for model: Model) -> [StartupSetting] {
        let curve = FanStep.quiet.enumerated().flatMap { ["dtparam=fan_temp\($0)=\($1.temperature)", "dtparam=fan_temp\($0)_hyst=\($1.margin)", "dtparam=fan_temp\($0)_speed=\($1.speed)"] }
        var all = [
            StartupSetting("dtparam=i2c_arm", "I²C on Pins 3 and 5", "on"),
            StartupSetting("dtparam=i2c_arm_baudrate", "I²C Speed", "400000"),
            StartupSetting("dtparam=spi", "SPI on Pins 19, 21, 23, 24, and 26", "on"),
            StartupSetting("dtparam=uart0", "Serial Port for Apps on Pins 8 and 10", "on"),
            StartupSetting("dtoverlay", "Sound Card on Pins 12, 35, 38, and 40", "hifiberry-dac"),
            StartupSetting("dtoverlay=dwc2", "USB-C Port", "peripheral", joint: ",dr_mode="),
            StartupSetting("usb_max_current_enable", "Full USB Power with Any Supply", "1"),
        ]
        if model.has(.pcie) { all += [StartupSetting("dtparam=pciex1", "PCIe", "on"), StartupSetting("dtparam=pciex1_gen", "PCIe Speed Limit", "3")] }
        if model.has(.card) { all.append(StartupSetting("dtparam=sd_cqe", "Faster A2 microSD Cards", "2")) }
        if model.has(.fan) { all.append(StartupSetting("dtparam=fan_temp0…3", "Quieter Fan", "", lines: curve)) }
        if model.has(.battery) { all.append(StartupSetting("dtparam=rtc_bbat_vchg", "Clock Battery Charging", "3000000")) }
        return all + [
            StartupSetting("dtparam=act_led_trigger", "Activity Light", "heartbeat"),
            StartupSetting("dtparam=act_led_activelow", "Inverted Activity Light", "off"),
            StartupSetting("dtparam=watchdog", "Startup Watchdog", "on"),
            StartupSetting("kernel_watchdog_timeout", "Startup Time Limit", "60"),
            StartupSetting("dtparam=uart0_console", "Startup Messages on Pins 8 and 10", "on", lines: ["enable_rp1_uart=1", "dtparam=uart0_console=on"]),
            StartupSetting("uart_2ndstage", "Firmware Messages", "1"),
        ]
    }

    private static let options = [
        StartupSetting("-v", "Startup Messages on the Display", "", file: .options),
        StartupSetting("console", "Messages on the Serial Port", "serial0,115200", file: .options),
        StartupSetting("quiet", "Brief Messages", "", file: .options),
    ]
}
