import Foundation

/// The words for people. The keys and values stay behind the info button.
struct Plain {
    let name: String
    /// Only if the name isn’t clear by itself, or if there can be a warning in its place. It is there for every value, so that the row keeps its height.
    var about: String?
    var values: [String: String] = [:]
    /// What to know about a value, below it in the menu.
    var hints: [String: String] = [:]
    /// In place of the description, while the value is in use.
    var warnings: [String: String] = [:]
    /// Behind the info button, one paragraph each: what people can do with it, when they need it, and what to do if there is a problem.
    var info: [String] { Self.info[name] ?? [] }
    init(_ name: String, _ about: String? = nil, _ values: [String: String] = [:], hints: [String: String] = [:], warnings: [String: String] = [:]) {
        (self.name, self.about, self.values, self.hints, self.warnings) = (name, about, values, hints, warnings)
    }
    func word(_ value: String) -> String {
        if name == "Charge the Clock Battery", let voltage = Double(value) { return (voltage / 1_000_000).formatted(.number.precision(.fractionLength(1))) + " V" }
        return values[value] ?? value
    }

    /// Whether the value does something. A few settings are on by themselves.
    static func isOn(_ value: String?, _ setting: StartupSetting) -> Bool { value.map { !setting.isSwitch || !setting.guide.isStandard($0) } ?? false }
    func state(_ value: String?, _ setting: StartupSetting) -> String {
        guard let value, Self.isOn(value, setting) else { return "Off" }
        return setting.isSwitch || setting.isCurve || value.isEmpty || setting.file == .options ? "On" : word(value)
    }
    static func of(_ setting: StartupSetting) -> Plain { all[setting.id] ?? Plain(setting.name) }

    /// In the order of the page.
    static let groups: [(name: String, page: Page, ids: [String])] = [
        ("Pins", .hardware, ["dtparam=i2c_arm", "dtparam=i2c_arm_baudrate", "dtparam=spi", "dtparam=uart0", "dtparam=uart0_console", "dtoverlay"]),
        ("Ports", .hardware, ["usb_max_current_enable", "dtoverlay=dwc2", "dtparam=pciex1", "dtparam=pciex1_gen", "dtparam=sd_cqe"]),
        ("Fan, Clock, and Light", .hardware, ["dtparam=fan_temp0…3", "dtparam=rtc_bbat_vchg", "dtparam=act_led_trigger", "dtparam=act_led_activelow"]),
        ("Startup Recovery", .hardware, ["dtparam=watchdog", "kernel_watchdog_timeout", "uart_2ndstage"]),
        // cmdline.txt has no sections, so these have a page without boards.
        ("Startup Messages", .startup, ["-v", "console", "quiet"]),
    ]
    /// macOS doesn’t start without these lines, so nobody has to know about them.
    static let needed: Set = ["kernel", "kernel_address", "initramfs", "framebuffer_depth", "framebuffer_ignore_alpha", "pciex4_reset", "pciex1_reset"]

    static let all: [String: Plain] = [
        "dtparam=i2c_arm": .init("I²C"),
        "dtparam=i2c_arm_baudrate": .init("I²C Speed", nil, ["100000": "Standard", "400000": "Fast"], hints: ["400000": "Some older devices only work with the standard speed."]),
        "dtparam=spi": .init("SPI"),
        "dtparam=uart0": .init("Serial Port"),
        "dtoverlay": .init("Sound Card", "Connected to pins 12, 35, 38, and 40", ["hifiberry-dac": "HiFiBerry DAC", "i2s-dac": "PCM1794A", "max98357a": "MAX98357A", "googlevoicehat-soundcard": "Google voiceHAT"],
                           hints: ["hifiberry-dac": "Also for boards with a PCM5102A.", "max98357a": "Connect its SD pin to pin 7.", "googlevoicehat-soundcard": "Also records with its microphones."]),
        "usb_max_current_enable": .init("Full USB Power", "Only needed with a power supply below 5 A"),
        "dtoverlay=dwc2": .init("USB-C Port", "Also powers your Raspberry Pi", ["peripheral": "Connect to a computer", "host": "USB devices", "otg": "Either one"], hints: ["host": "Use another power source for your Raspberry Pi."], warnings: ["host": "Use another power source for your Raspberry Pi."]),
        "dtparam=pciex1": .init("PCIe"),
        "dtparam=pciex1_gen": .init("PCIe Speed Limit", nil, ["1": "PCIe 1.0", "2": "PCIe 2.0", "3": "PCIe 3.0"], hints: ["3": "May be unstable with some cables and adapters."]),
        "dtparam=sd_cqe": .init("Faster A2 microSD Cards", nil, ["0": "No cards", "1": "Cards made for Raspberry Pi", "2": "All cards"], hints: ["2": "Some cards may become unstable."]),
        "dtparam=fan_temp0…3": .init("Quieter Fan"),
        "dtparam=rtc_bbat_vchg": .init("Charge the Clock Battery", "Only for rechargeable batteries"),
        "dtparam=act_led_trigger": .init("Activity Light", nil, ["mmc0": "microSD activity", "heartbeat": "Heartbeat", "timer": "Blinking", "default-on": "Always on", "none": "Always off"]),
        "dtparam=act_led_activelow": .init("Invert the Activity Light"),
        "dtparam=watchdog": .init("Restart If Startup Freezes"),
        "kernel_watchdog_timeout": .init("Restart If Startup Takes Too Long", nil, ["0": "Never", "30": "After 30 seconds", "60": "After 1 minute", "120": "After 2 minutes", "300": "After 5 minutes"]),
        "-v": .init("Show on the Display"),
        "console": .init("Send to the Serial Port"),
        "quiet": .init("Send Only Important Messages"),
        "uart_2ndstage": .init("Send Firmware Messages", "May slow down startup"),
        "dtparam=uart0_console": .init("Startup Messages on Pins 8 and 10", "Uses the same pins as Serial Port"),
    ]

    private static let info: [String: [String]] = [
        "I²C": [
            "Connect sensors, clocks, and small displays to pins 3 and 5. Many of them can share these two pins.",
            "Turn this on if an accessory says that it uses I²C. While it’s off, you can use both pins for something else, such as a button or an LED.",
        ],
        "I²C Speed": [
            "Choose how fast your Raspberry Pi exchanges data with I²C devices.",
            "**Standard** works with every device. **Fast** is up to four times as fast. This helps with displays that take long to update.",
            "If a device stops responding, choose Standard.",
        ],
        "SPI": [
            "Connect displays, memory chips, and card readers that need more speed than I²C.",
            "Turn this on if an accessory says that it uses SPI. It then uses pins 19, 21, 23, 24, and 26. While it’s off, you can use them for something else.",
        ],
        "Serial Port": [
            "Let apps exchange data with a microcontroller, a GPS module, or another computer over pins 8 and 10.",
            "Turn this on if an accessory says that it uses UART or a serial connection. In your app, choose the port named uart0.",
        ],
        "Sound Card": [
            "Play sound through a sound card or a small amplifier on the pins, and record with microphones. After a restart, choose it in the Sound settings of macOS.",
            "Your Raspberry Pi can’t tell which card is connected, so choose the one you have, or the chip that’s printed on it. This is still in testing.",
            "**MAX98357A:** Connect the SD pin of the amplifier to pin 7, so that your Raspberry Pi can turn it on and off.",
        ],
        "Startup Messages on Pins 8 and 10": [
            "Read startup messages on another computer. They help you find out why your Raspberry Pi doesn’t start.",
            "Normally, the messages go to the Debug UART connector. Turn this on if you can’t reach it, for example because it’s inside the case. Then connect a 3.3 V serial adapter to pins 8 and 10, and set it to 115200 baud.",
            "Apps can’t use these pins at the same time. If an app needs them, turn this off and turn on Serial Port.",
        ],
        "Full USB Power": [
            "Give your USB devices more power, up to 1.6 A in total. Drives often need it.",
            "With a 5 A power supply, such as the 27 W one from Raspberry Pi, you always have full power and don’t need this setting. With any other power supply, all USB devices share 0.6 A, so that they don’t take more than it can give.",
            "Turn this on if a USB drive disconnects, or if you want to start from a USB drive with a 3 A power supply.",
            "If your Raspberry Pi then freezes or restarts, the power supply might be too weak. Use one with 5 A, or connect your devices to a USB hub with its own power.",
        ],
        "USB-C Port": [
            "Use the USB-C port for more than power.",
            "**Connect to a computer:** One cable powers your Raspberry Pi and connects it to your Mac. You can reach it without a display or Wi-Fi.",
            "**USB devices:** Connect a keyboard, a drive, or a hub. Your Raspberry Pi then needs power another way, for example from a hub that passes it on. This is still in testing.",
            "**Either one** works like Connect to a computer.",
        ],
        "PCIe": [
            "Connect an SSD or another fast card to your Raspberry Pi.",
            "Leave this on if macOS starts from an SSD. Without it, your Raspberry Pi might not find the SSD, and macOS doesn’t start.",
            "If nothing is connected, you can turn it off.",
        ],
        "PCIe Speed Limit": [
            "Get more speed from an SSD. PCIe 3.0 is almost twice as fast as PCIe 2.0, with up to 985 MB/s instead of 500 MB/s.",
            "Your Raspberry Pi normally uses PCIe 2.0. PCIe 3.0 isn’t certified by Raspberry Pi, and can be unstable with some cables and adapters.",
            "An unstable connection can damage files, so back up the SSD first. If it disappears or macOS freezes, choose PCIe 2.0.",
        ],
        "Faster A2 microSD Cards": [
            "Open apps and files faster from a microSD card with the A2 symbol. The card then works on many requests at once.",
            "Your Raspberry Pi already does this with A2 cards made for Raspberry Pi. To use it with other brands, choose **All cards**.",
            "Some cards can become unstable. If you notice a problem, choose **Cards made for Raspberry Pi**.",
        ],
        "Quieter Fan": [
            "Reduce fan noise. It starts at 55 °C instead of 50 °C, and runs slower until the chip gets hot.",
            "Your Raspberry Pi gets a little warmer, but it stays protected: at 78 °C, the fan runs at full speed.",
            "This is for a fan that’s plugged into the fan connector on the board.",
        ],
        "Charge the Clock Battery": [
            "Keep the right time while your Raspberry Pi has no power. A small battery on the board runs the clock, and this keeps it charged.",
            "Your Raspberry Pi can’t tell which battery you have, so this is off until you turn it on.",
            "Only turn it on for a rechargeable battery, such as the one that Raspberry Pi sells for this board. Other batteries can leak or catch fire when they’re charged.",
        ],
        "Activity Light": [
            "Choose what the green light on the board shows.",
            "Normally, it shows when the microSD card is in use. If you don’t use one, **Heartbeat** is more helpful: the light blinks twice at a time while your Raspberry Pi is running, and faster when it’s busy.",
            "To keep the light off, choose **Always off**.",
        ],
        "Invert the Activity Light": [
            "Reverse how the green light works. It’s then on most of the time, and goes off when there is activity.",
            "This also swaps Always on and Always off.",
        ],
        "Restart If Startup Freezes": [
            "Let your Raspberry Pi restart by itself, even if it freezes at the very beginning of startup.",
            "Once macOS has found the startup disk, this always works: if everything stops, your Raspberry Pi restarts after 15 seconds. Turn this on to have the same protection from the first moment.",
            "This is helpful if your Raspberry Pi is hard to reach.",
        ],
        "Restart If Startup Takes Too Long": [
            "Let your Raspberry Pi try again if startup takes too long. This is helpful if it’s hard to reach.",
            "Choose more time than a normal startup takes. Otherwise, your Raspberry Pi restarts repeatedly before macOS is ready.",
            "If that happens, connect the startup disk to a Mac, open this app there, and choose a longer time.",
        ],
        "Send Firmware Messages": [
            "See what your Raspberry Pi does before macOS starts. This helps if nothing appears on the display.",
            "You need another computer with a 3.3 V serial adapter, set to 115200 baud. Connect it to the Debug UART connector.",
            "The messages can make startup slower, so turn this off when you’re done.",
        ],
        "Show on the Display": [
            "See what macOS does while it starts, as text instead of the progress bar.",
            "If macOS doesn’t start, the last lines on the display can tell you why.",
        ],
        "Send to the Serial Port": [
            "Read startup messages on another computer. This helps if nothing appears on the display.",
            "Connect a 3.3 V serial adapter to the Debug UART connector, and set it to 115200 baud. To use pins 8 and 10, go to Hardware and turn on Startup Messages on Pins 8 and 10.",
        ],
        "Send Only Important Messages": [
            "Keep the messages on the serial port short, with only the most important ones and errors.",
            "Turn this off to get every message. Startup can then take longer, so turn it on again when you’re done.",
        ],
    ]
}
