import Foundation

/// What each value of a setting does. The explanations are in `Plain`. Checked in Pectin, the documentation of Raspberry Pi and the device trees of the boards.
struct StartupGuide: Sendable {
    /// What counts without the setting.
    var standard: String?
    var values: [String: String] = [:]
    /// What can be typed, if there are too many values to list.
    var range: String?

    func about(_ value: String) -> String? { values[value] ?? Self.plain(value).flatMap { values[$0] } }
    func isStandard(_ value: String) -> Bool { standard.map { $0 == value || values["on"] != nil && Self.plain($0) == Self.plain(value) } ?? false }
    /// The firmware takes several words for on and off.
    private static func plain(_ value: String) -> String? { ["On": "on", "Off": "off"][StartupFiles.Kind.onOff.text(value) ?? ""] }

    static let all: [String: StartupGuide] = [
        // MARK: Header
        "dtparam=i2c_arm": .init(standard: "off",
                                 values: ["on": "Pins 3 (SDA) and 5 (SCL) are for I²C", "off": "Pins 3 and 5 are free for GPIO"]),
        "dtparam=i2c_arm_baudrate": .init(standard: "100000",
                                          values: ["100000": "100 kHz, works with every device", "400000": "400 kHz, up to four times as fast"]),
        "dtparam=spi": .init(standard: "off",
                             values: ["on": "Pins 19, 21, 23, 24, and 26 are for SPI", "off": "Pins 19, 21, 23, 24, and 26 are free for GPIO"]),
        "dtparam=i2s": .init(standard: "off",
                             values: ["on": "Pins 12, 35, 38, and 40 are for sound", "off": "Pins 12, 35, 38, and 40 are free for GPIO"]),
        "dtparam=uart0": .init(standard: "off",
                               values: ["on": "Apps can use pins 8 (TX) and 10 (RX)", "off": "Pins 8 and 10 are free for GPIO"]),
        "dtoverlay": .init(values: ["hifiberry-dac": "HiFiBerry DAC and other boards with a PCM5102A", "i2s-dac": "Boards with a PCM1794A", "max98357a": "Amplifiers with a MAX98357A", "googlevoicehat-soundcard": "Google voiceHAT, also records"]),
        // MARK: Ports
        "dtoverlay=dwc2": .init(values: ["peripheral": "Network connection to a computer, over the same cable", "host": "Keyboards, drives, and other USB devices", "otg": "Either one. With Pectin, the same as peripheral"]),
        "usb_max_current_enable": .init(standard: "0",
                                        values: ["on": "Always up to 1.6 A", "off": "1.6 A with a 5 A power supply, otherwise 600 mA"]),
        "dtparam=pciex1": .init(standard: "off", values: ["on": "The PCIe connector is on", "off": "The PCIe connector is off"]),
        "dtparam=pciex1_gen": .init(standard: "2",
                                    values: ["1": "PCIe 1.0, up to 250 MB/s", "2": "PCIe 2.0, up to 500 MB/s", "3": "PCIe 3.0, up to 985 MB/s"]),
        "dtparam=sd_cqe": .init(standard: "1",
                                values: ["0": "No cards", "1": "A2 cards made for Raspberry Pi", "2": "All A2 cards, can be unstable with some"]),
        // MARK: Board
        "dtparam=fan_temp0…3": .init(),
        "dtparam=cooling_fan": .init(values: ["on": "The fan follows the temperature", "off": "macOS doesn’t control the fan"]),
        "dtparam=rtc_bbat_vchg": .init(standard: "0", range: "1300000 to 4400000, or 0 to turn it off"),
        "dtparam=act_led_trigger": .init(standard: "mmc0",
                                         values: ["mmc0": "On while the microSD card is in use", "heartbeat": "Two short blinks, faster when the processor is busy", "timer": "Half a second on, half a second off", "default-on": "Always on", "none": "Always off"]),
        "dtparam=act_led_activelow": .init(standard: "on", values: ["on": "The light works as usual", "off": "On when it would be off, and off when it would be on"]),
        // MARK: Startup
        "dtparam=watchdog": .init(standard: "off",
                                  values: ["on": "Works from the first moment of the startup", "off": "Works once macOS has found the startup disk"]),
        "kernel_watchdog_timeout": .init(standard: "0",
                                         values: ["0": "No time limit", "30": "macOS has half a minute to start", "60": "macOS has 1 minute to start", "120": "macOS has 2 minutes to start", "300": "macOS has 5 minutes to start"]),
        "dtparam=uart0_console": .init(standard: "off",
                                       values: ["on": "Messages go to pins 8 and 10", "off": "Messages go to the Debug UART connector"]),
        "enable_rp1_uart": .init(standard: "0",
                                 values: ["on": "Pins 8 and 10 are ready for the earliest messages", "off": "The firmware leaves pins 8 and 10 alone"]),
        "enable_uart": .init(values: ["on": "Turns on the serial port for messages", "off": "Turns off the serial port for messages"]),
        "uart_2ndstage": .init(standard: "0",
                               values: ["on": "The firmware sends messages to the serial port", "off": "The firmware sends no messages"]),
        "disable_splash": .init(standard: "0", values: ["on": "No rainbow screen", "off": "Shows the rainbow screen"]),
        // MARK: Only in files that people bring
        "arm_boost": .init(values: ["on": "No effect on this Raspberry Pi", "off": "No effect on this Raspberry Pi"]),
        "force_turbo": .init(standard: "0", values: ["on": "Always at full speed, gets warmer", "off": "Slower when there is little to do"]),
        "camera_auto_detect": .init(values: ["on": "The firmware finds cameras by itself", "off": "Each camera needs a dtoverlay line"]),
        "display_auto_detect": .init(values: ["on": "The firmware finds displays by itself", "off": "Each display needs a dtoverlay line"]),
        "disable_poe_fan": .init(standard: "0", values: ["on": "Doesn’t look for its fan, starts a little sooner", "off": "The firmware looks for its fan and controls it"]),
        // MARK: cmdline.txt
        "-v": .init(),
        "console": .init(),
        "quiet": .init(),
        "modules-load": .init(values: ["snd-dummy": "A sound output that plays nothing, for apps that need one", "dwc2,g_ether": "Network over the USB-C port", "dwc2,g_ether,snd-dummy": "Both"]),
        "root": .init(),
    ]
}
