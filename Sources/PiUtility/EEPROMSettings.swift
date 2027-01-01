import Foundation

/// A setting of the chip, in words for people. The names and values are from the documentation of Raspberry Pi.
struct ChipSetting: Identifiable, Sendable {
    struct Choice: Sendable { let value: String, word: String; var hint: String? }
    enum Check: Sendable { case address, hardware, rows, devices, host, short, hex, console, port, any }
    enum Control: Sendable {
        case toggle(on: String = "1", off: String = "0")
        /// An empty value leaves the line out.
        case choice([Choice])
        /// The chip counts some of them in thousandths.
        case number(ClosedRange<Double>, unit: String = "", scale: Double = 1)
        case text(String, Check)
        case flags([(bit: Int, word: String)])
        case certificate
    }
    let key: String, name: String
    var about: String?
    let control: Control
    /// What counts without a line.
    var standard = "0"
    /// Other values for some models.
    var standards: [String: String] = [:]
    /// Nothing if every model has it.
    var models: Set<String>?
    let info: [String]
    var id: String { key }

    func standard(_ model: String) -> String { standards[model] ?? standard }
    func fits(_ model: String) -> Bool { models?.contains(model) ?? true }

    func word(_ value: String) -> String {
        switch control {
        case .toggle(let on, _): return value == on ? "On" : "Off"
        case .choice(let choices): return choices.first { $0.value == value }?.word ?? value
        case .number(_, let unit, let scale): return Double(value).map { ($0 / scale).formatted() + (unit.isEmpty ? "" : " \(unit)") } ?? value
        case .text(let empty, _): return value.isEmpty ? empty : value
        case .flags(let flags): let now = Self.number(value); return now == 0 ? "None" : flags.filter { now & $0.bit != 0 }.map(\.word).joined(separator: ", ")
        case .certificate: return value.isEmpty ? "None" : "Custom"
        }
    }
    static func number(_ value: String) -> Int { value.lowercased().hasPrefix("0x") ? Int(value.dropFirst(2), radix: 16) ?? 0 : Int(value) ?? 0 }

    /// What is wrong with a text, and what to enter instead.
    func problem(_ value: String) -> String? {
        guard case .text(_, let check) = control, !value.isEmpty else { return nil }
        func all(_ parts: [Substring], _ count: Int, _ test: (Substring) -> Bool) -> Bool { parts.count == count && parts.allSatisfy(test) }
        func hex(_ text: Substring, _ count: Int) -> Bool { text.count == count && text.allSatisfy(\.isHexDigit) }
        switch check {
        case .address: return all(value.split(separator: ".", omittingEmptySubsequences: false), 4) { Int($0).map { (0...255).contains($0) } ?? false } ? nil : "Enter four numbers, such as 192.168.1.10."
        case .hardware: return all(value.split(separator: ":", omittingEmptySubsequences: false), 6) { hex($0, 2) } ? nil : "Enter six pairs, such as 2c:cf:67:01:02:03."
        case .rows: return all(value.split(separator: ",", omittingEmptySubsequences: false), 2) { Int($0).map { (0...7).contains($0) } ?? false } ? nil : "Enter two rows from 0 to 7, such as 0,1."
        case .devices: let parts = value.split(separator: ",", omittingEmptySubsequences: false); return parts.count <= 4 && parts.allSatisfy { hex($0, 8) } ? nil : "Enter up to four IDs, such as 034700a0,a4231234."
        case .host: return value.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-" || $0 == ".") } ? nil : "Use only lowercase letters, numbers, hyphens, and periods."
        case .short: return value.utf8.count <= 32 ? nil : "Use up to 32 characters."
        case .hex: return value == "0" || value.lowercased().hasPrefix("0x") && (1...8).contains(value.count - 2) && value.dropFirst(2).allSatisfy(\.isHexDigit) ? nil : "Enter a value such as 0x35695052."
        case .console: return value.utf8.count <= 32 && value.contains("@") && value.contains("/,") && value.hasSuffix("/") ? nil : "Enter an address such as 6665@192.168.1.5/,6666@/"
        case .port: return Int(value).map { (1...65535).contains($0) } ?? false ? nil : "Enter a number from 1 to 65535."
        case .any: return nil
        }
    }

    // MARK: All of them

    enum Tab: String, CaseIterable, Identifiable, Sendable { case startup = "Startup", disks = "Disks", network = "Network", trouble = "Troubleshooting"; var id: Self { self } }
    static let known = Set(groups.flatMap(\.settings).map(\.key)).union(["BOOT_ORDER"])
    private static let retries: Control = .choice([.init(value: "0", word: "Never"), .init(value: "1", word: "Once"), .init(value: "2", word: "2 times"), .init(value: "3", word: "3 times"), .init(value: "5", word: "5 times"), .init(value: "10", word: "10 times"), .init(value: "-1", word: "Always")])
    private static let modules: Set = ["cm5", "cm5io"], boards: Set = ["pi5", "pi500", "pi500plus"]

    static let groups: [(tab: Tab, name: String, settings: [ChipSetting])] = [
        (.startup, "Power", [
            .init(key: "WAIT_FOR_POWER_BUTTON", name: "Start Only with the Power Button", about: "Needs Save Power When Shut Down", control: .toggle(), info: [
                "Keep your Raspberry Pi off when you connect the power. It starts when you press the power button.",
                "Leave this off if it has to start by itself after a power failure."]),
            .init(key: "POWER_OFF_ON_HALT", name: "Save Power When Shut Down", about: "May cause problems with some HATs", control: .toggle(), standards: ["pi500": "1", "pi500plus": "1", "cm5": "1", "cm5io": "1"], info: [
                "Use as little power as possible while your Raspberry Pi is shut down. To start it again, press the power button.",
                "HATs then still get 5 V, but no 3.3 V. If yours gets warm or stops working, turn this off."]),
            .init(key: "PSU_MAX_CURRENT", name: "Power Supply", control: .choice([.init(value: "", word: "Automatic"), .init(value: "3000", word: "3 A"), .init(value: "5000", word: "5 A", hint: "Only if your power supply delivers it.")]), standard: "", models: ["pi5"], info: [
                "Say how much your power supply delivers. This is for one that your Raspberry Pi can’t ask, such as a PoE HAT or one that’s connected to the header pins.",
                "With **5 A**, USB devices get full power. If your power supply delivers less, your Raspberry Pi can freeze or restart."]),
        ]),
        (.startup, "Memory", [
            .init(key: "SDRAM_BANKLOW", name: "Memory Layout", control: .choice([
                .init(value: "", word: "Default", hint: "For deep sleep and Raspberry Pi OS."), .init(value: "3", word: "Faster in macOS", hint: "Without deep sleep."),
                .init(value: "0", word: "Layout 0"), .init(value: "1", word: "Layout 1"), .init(value: "2", word: "Layout 2"), .init(value: "4", word: "Layout 4")]), standard: "", info: [
                "Speed up memory in macOS with **Faster in macOS**. Filling memory becomes up to 70% faster, and copying up to 40%.",
                "To use deep sleep in macOS, choose **Default**. Raspberry Pi OS is also fastest with it.",
                "The numbered layouts are for your own measurements. Layout 1 is the same as Default."]),
        ]),
        (.startup, "Startup Screen", [
            .init(key: "DISABLE_HDMI", name: "Show Startup Information", control: .toggle(on: "0", off: "1"), info: [
                "See on the display what your Raspberry Pi does before it starts from a disk, and why it can’t find one.",
                "Turn this off to keep the display dark until the system starts. Network Install then isn’t available either."]),
            .init(key: "HDMI_DELAY", name: "Show It After", control: .number(0...60, unit: "s"), standard: "5", info: [
                "Choose how long your Raspberry Pi waits before it shows the information. With a normal startup, you then never see it.",
                "To see it every time, enter 0. Errors always appear right away."]),
        ]),
        (.startup, "Network Install", [
            .init(key: "NET_INSTALL_ENABLED", name: "Allow Network Install", control: .toggle(), standard: "1", standards: ["cm5": "0", "cm5io": "0"], info: [
                "Install Raspberry Pi OS over an Ethernet cable, without another computer. To do this, hold the Shift key while your Raspberry Pi starts.",
                "Turn this off to start about a second sooner."]),
            .init(key: "NET_INSTALL_AT_POWER_ON", name: "Show It When You Connect the Power", control: .toggle(), info: [
                "See for a moment how to open Network Install, each time you connect the power.",
                "While this is on, Network Install is always available."]),
            .init(key: "NET_INSTALL_KEYBOARD_WAIT", name: "Wait for the Shift Key", control: .number(0...60, unit: "s", scale: 1000), standard: "900", info: [
                "Choose how long your Raspberry Pi waits for the Shift key. It takes about 0.75 seconds to find a keyboard.",
                "Enter more if your keyboard isn’t noticed, or 0 to not wait at all."]),
        ]),
        (.disks, "microSD Card", [
            .init(key: "SD_BOOT_MAX_RETRIES", name: "Try Again", control: retries, info: ["Choose how often your Raspberry Pi tries the microSD card again before it goes to the next place in the boot order."]),
            .init(key: "SD_OVERCURRENT_CHECK", name: "Check for a Short Circuit", control: .toggle(), standard: "1", models: boards, info: [
                "Protect your Raspberry Pi from a damaged card, which can get hot. It turns off the card and tries again after five seconds.",
                "If you turn this off, you only get a message, and startup goes on."]),
            .init(key: "SD_QUIRKS", name: "Read Slowly", about: "For cards that don’t start", control: .toggle(), info: ["Limit the speed of the microSD card during startup to 12.5 MHz. Try this if your Raspberry Pi doesn’t start from a card that works elsewhere.", "Once the system runs, it uses its own speed."]),
        ]),
        (.disks, "USB Drive", [
            .init(key: "USB_MSD_DISCOVER_TIMEOUT", name: "Search For", control: .number(5...600, unit: "s", scale: 1000), standard: "20000", info: ["Choose how long your Raspberry Pi looks for a USB drive before it goes to the next place in the boot order.", "The shortest time is 5 seconds."]),
            .init(key: "USB_MSD_STARTUP_DELAY", name: "Wait Before Searching", control: .number(0...30, unit: "s", scale: 1000), info: ["Give a hard disk time to start before your Raspberry Pi looks for it. The longest time is 30 seconds.", "If your disk still isn’t found, increase Search For as well."]),
            .init(key: "USB_MSD_LUN_TIMEOUT", name: "Wait for Each Card Slot", control: .number(0.1...60, unit: "s", scale: 1000), standard: "2000", info: ["Start sooner if a card reader with several slots is connected. Your Raspberry Pi waits this long for each of them.", "The shortest time is 0.1 seconds."]),
            .init(key: "USB_MSD_EXCLUDE_VID_PID", name: "Ignore Devices", control: .text("None", .devices), standard: "", info: ["Skip up to four USB devices that slow down startup. If you skip a hub, everything connected to it is skipped as well.", "Enter the vendor ID and product ID of each device together, separated by commas, such as 034700a0,a4231234. You find both in System Information.", "macOS can still use the devices."]),
        ]),
        (.disks, "NVMe SSD", [
            .init(key: "PCIE_PROBE", name: "Find Adapters Without HAT+", control: .toggle(), info: ["Start from an SSD on an adapter that doesn’t follow the HAT+ standard of Raspberry Pi.", "Turn this on if your SSD isn’t found during startup. Adapters with HAT+ don’t need it."]),
        ]),
        (.disks, "Partition", [
            .init(key: "PARTITION", name: "Start from Partition", control: .number(0...63), info: ["Choose the partition with the startup files, if a disk has more than one. With 0, your Raspberry Pi finds it by itself."]),
            .init(key: "PARTITION_WALK", name: "Try Other Partitions", control: .toggle(), standard: "1", info: ["Let your Raspberry Pi look for startup files on the other partitions of the disk if it can’t start from the chosen one."]),
        ]),
        (.network, "Ethernet", [
            .init(key: "MAC_ADDRESS", name: "Ethernet Address", control: .text("Built-in", .hardware), standard: "", info: ["Use another address than the one that your Raspberry Pi was made with, also known as a MAC address.", "Two devices with the same address in one network can’t connect."]),
            .init(key: "MAC_ADDRESS_OTP", name: "Ethernet Address from Memory", control: .text("None", .rows), standard: "", info: ["Use an address that a manufacturer stored permanently in the processor. Enter its two rows, such as 0,1.", "This only reads the address. It doesn’t store anything in the processor."]),
        ]),
        (.network, "Starting from a Network Server", [
            .init(key: "NET_BOOT_MAX_RETRIES", name: "Try Again", control: retries, info: ["Choose how often your Raspberry Pi tries the network again before it goes to the next place in the boot order."]),
            .init(key: "USE_IPV6", name: "Use IPv6", control: .toggle(), info: ["Find the server over IPv6 instead of IPv4. Your router and the server need to support it."]),
            .init(key: "TFTP_IP", name: "Server", control: .text("Automatic", .address), standard: "", info: ["Enter the IP address of the TFTP server with the startup files. This helps if your router can’t tell your Raspberry Pi where it is."]),
            .init(key: "CLIENT_IP", name: "IP Address", control: .text("Automatic", .address), standard: "", info: ["Give your Raspberry Pi a fixed address during startup. Also fill in Server and Subnet Mask. It then doesn’t ask your router."]),
            .init(key: "SUBNET", name: "Subnet Mask", control: .text("Automatic", .address), standard: "", info: ["Needed for a fixed IP address. In most home networks, it’s 255.255.255.0."]),
            .init(key: "GATEWAY", name: "Router", control: .text("Automatic", .address), standard: "", info: ["Only needed for a fixed IP address, and only if the server is in another network."]),
            .init(key: "TFTP_PREFIX", name: "Folder", control: .choice([.init(value: "0", word: "Serial number"), .init(value: "2", word: "Ethernet address"), .init(value: "1", word: "Custom")]), info: ["Choose the name of the folder on the server with the startup files for this Raspberry Pi. That way, each one can have its own.", "If the folder doesn’t exist, your Raspberry Pi looks at the top level of the server."]),
            .init(key: "TFTP_PREFIX_STR", name: "Custom Folder", control: .text("None", .short), standard: "", info: ["Enter the name of the folder, with a slash at the end, such as macos/. To use it, set Folder to Custom."]),
            .init(key: "PXE_OPTION43", name: "Server Name", control: .text("Raspberry Pi Boot", .any), standard: "", info: ["Enter the name that your server answers with. It’s usually better to change it on the server."]),
            .init(key: "DHCP_OPTION97", name: "Identify As", control: .text("Raspberry Pi 5", .hex), standard: "", info: ["Choose how your Raspberry Pi introduces itself to the server. Enter your own beginning for its ID, such as 0x35695052, or 0 to only send the serial number."]),
        ]),
        (.network, "Time Limits for the Network", [
            .init(key: "DHCP_TIMEOUT", name: "Get an IP Address", control: .number(5...600, unit: "s", scale: 1000), standard: "45000", info: ["Choose how long your Raspberry Pi tries to get an IP address. The shortest time is 5 seconds."]),
            .init(key: "DHCP_REQ_TIMEOUT", name: "Ask Again After", control: .number(0.5...60, unit: "s", scale: 1000), standard: "4000", info: ["Choose how long your Raspberry Pi waits for an answer before it asks for an IP address again. The shortest time is 0.5 seconds."]),
            .init(key: "TFTP_FILE_TIMEOUT", name: "Load a File", control: .number(5...600, unit: "s", scale: 1000), standard: "30000", info: ["Choose how long loading one file can take. The shortest time is 5 seconds."]),
        ]),
        (.network, "Starting from the Internet", [
            .init(key: "HTTP_HOST", name: "Server", control: .text("Raspberry Pi", .host), standard: "", info: ["Start from your own web server instead of the one from Raspberry Pi. This also applies to Network Install.", "Enter its name or IP address without http://. The server needs a boot.img and a signed boot.sig file, and the EEPROM needs your public key. This app can’t add the key yet."]),
            .init(key: "HTTP_PORT", name: "Port", control: .text("Automatic", .port), standard: "", info: ["Use another port on the server. Normally, it’s 443 for secure connections and 80 for others."]),
            .init(key: "HTTP_PATH", name: "Folder", control: .text("net_install", .any), standard: "", info: ["Enter the folder on your server that has boot.img. Uppercase and lowercase letters matter.", "This only counts with your own server."]),
            .init(key: "HTTP_CACERT_HASH", name: "Certificate", control: .certificate, standard: "", info: ["Connect to your own server securely. Choose the certificate of its authority as a DER file.", "Without one, the connection isn’t encrypted."]),
            .init(key: "HTTP_ALLOW_REDIRECTS", name: "Allow Redirects", control: .toggle(), info: ["Let your own server send your Raspberry Pi to another address. For safety, this is normally off."]),
        ]),
        (.trouble, "If Startup Fails", [
            .init(key: "REBOOT_ON_FATAL_ERROR", name: "Restart After an Error", control: .toggle(), standard: "1", info: ["Let your Raspberry Pi restart by itself after a serious error. First, the light on the board shows the error three times.", "Turn this off to keep showing the error until you disconnect the power."]),
            .init(key: "BOOT_WATCHDOG_TIMEOUT", name: "Restart If It Takes Longer Than", control: .number(0...3600, unit: "s"), info: ["Let your Raspberry Pi restart if it can’t start a system in this time. This is helpful if it’s hard to reach. Enter 0 for no limit.", "It only counts until the system starts. For macOS itself, go to Hardware and use Restart If Startup Takes Too Long."]),
            .init(key: "BOOT_WATCHDOG_PARTITION", name: "Then Start from Partition", control: .number(0...63), info: ["After such a restart, start from another partition, for example one with a rescue system. With 0, it’s the same one again."]),
            .init(key: "MAX_RESTARTS", name: "Restart After Trying the Boot Order", control: .choice([.init(value: "-1", word: "Never"), .init(value: "1", word: "Once"), .init(value: "3", word: "3 times"), .init(value: "5", word: "5 times"), .init(value: "10", word: "10 times"), .init(value: "50", word: "50 times")]), standard: "-1", info: ["If your Raspberry Pi has gone through the boot order this often without finding a system, it restarts completely. This can help with devices that got stuck."]),
        ]),
        (.trouble, "Messages", [
            .init(key: "BOOT_UART", name: "Send to the Debug UART", control: .toggle(), info: ["Read on another computer what happens before the system starts. This helps if nothing appears on the display.", "Connect a 3.3 V serial adapter to the Debug UART connector, and set it to the speed below."]),
            .init(key: "UART_BAUD", name: "Speed", control: .choice(["9600", "19200", "38400", "57600", "115200", "230400", "460800", "921600"].map { .init(value: $0, word: "\($0) baud") }), standard: "115200", info: ["Choose the same speed as on the other computer. 115200 baud is common."]),
            .init(key: "NETCONSOLE", name: "Send over the Network", control: .text("Off", .console), standard: "", info: ["Send the messages to another computer over Ethernet. Enter the address for your Raspberry Pi, such as 6665@192.168.1.5/,6666@/", "Only use this while you look for a problem. Startup waits for the network, and everyone in your network can read the messages."]),
            .init(key: "XHCI_DEBUG", name: "USB Details", control: .flags([(0x1, "USB descriptors"), (0x2, "Drives"), (0x4, "Drives, detailed"), (0x8, "All requests"), (0x10, "Devices and hubs"), (0x20, "All transfers"), (0x40, "All events")]), info: ["Add details about USB drives to the messages. Choose only what you need, because they slow down startup a lot and can even stop it."]),
        ]),
        (.trouble, "Updates", [
            .init(key: "ENABLE_SELF_UPDATE", name: "Allow Updates from the Startup Disk", about: "This app needs it to change the EEPROM", control: .toggle(), standard: "1", info: ["Let your Raspberry Pi update the EEPROM with files from the startup disk. This app uses the same way.", "If you turn this off, you need a microSD card made with Raspberry Pi Imager to change anything here again."]),
            .init(key: "FREEZE_VERSION", name: "Keep This Version", about: "Stops all changes, also from this app", control: .toggle(), info: ["Protect the EEPROM from every update.", "If you turn this on, you need a microSD card made with Raspberry Pi Imager to change anything here again."]),
        ]),
        (.trouble, "Your Own Conditions", [
            .init(key: "BOOTVAR0", name: "Value for config.txt", control: .number(0...4_294_967_295), info: ["Store a number that config.txt can ask for, with a section such as [bootvar0=42]. That way, one startup disk can have different settings for several boards."]),
        ]),
    ]
}
