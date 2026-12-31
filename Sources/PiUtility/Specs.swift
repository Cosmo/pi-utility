extension Model {
    /// What a port can do, from the product briefs and data sheets of Raspberry Pi.
    func specs(for page: Page) -> [Fact] {
        let isKeyboard = id == "pi500" || id == "pi500plus", isBoard = id == "cm5io"
        let rows: [(String, String)] = switch page {
        case .ethernet: [("Maximum Speed", "1 Gbit/s")] + (isKeyboard ? [] : [("Power over Ethernet", "With a PoE HAT")])
        case .usb: isBoard
            ? [("USB 3", "2 ports, 5 Gbit/s"), ("USB 2", "USB-C port, 480 Mbit/s"), ("Power Output", "Up to 1.2 A")]
            : [("USB 3", "2 ports, 5 Gbit/s"), ("USB 2", isKeyboard ? "1 port, 480 Mbit/s" : "2 ports, 480 Mbit/s"), ("Power Output", "Up to 1.6 A with a 5 A power supply")]
        // All boards run the slot at 200 MHz. The standard would allow 208 MHz and 104 MB/s.
        case .card: [("Interface", "UHS-I, SDR104"), ("Maximum Speed", "100 MB/s")]
        case .hdmi: [("Connectors", isBoard ? "2 × HDMI" : "2 × micro HDMI"), ("Maximum Resolution", "4K at 60 Hz on each display")]
        case .camera: [("Ports", "2, for cameras or displays"), ("Cable", "22 pins"), ("Lanes", "4 for each port")]
        case .pcie: switch id {
            case "pi500plus", "cm5io": [("Slot", "M.2, M key"), ("Card Sizes", "2230, 2242, 2260, and 2280"), ("Certified Speed", "PCIe 2.0, 1 lane")]
            default: [("Connector", "16-pin flat cable, 0.5 mm pitch"), ("Certified Speed", "PCIe 2.0, 1 lane")]
            }
        case .power: [("Connector", "USB-C"), ("Recommended Power Supply", "5 V, 5 A")]
        case .poe: [("Standard", "802.3af or 802.3at"), ("Connectors", "40-pin header and PoE pins")]
        case .supply: [("5 V", "Pin 2 or 4"), ("Ground", "Pin 6"), ("Recommended Power Supply", "5 V, 5 A")]
        case .fan: [("Connector", "4-pin JST-SH")]
        case .battery: switch id {
            case "cm5io": [("Battery", "CR2032")]
            case "pi5": [("Battery", "Rechargeable lithium manganese cell")]
            default: []
            }
        case .uart: [("Speed", "115,200 baud")]
        default: []
        }
        return has(page) && !showsPins(page) ? rows.map { Fact(name: $0.0, value: $0.1) } : []
    }

    /// What a port is for, if its name doesn’t tell.
    func about(_ page: Page) -> String? {
        guard has(page), !showsPins(page) else { return nil }
        return switch page {
        case .power: id == "cm5io" ? "Power your board with a single cable. You can use the power supply for Raspberry Pi 5." : "Power your Raspberry Pi with a single cable. Use a 5 A power supply to give drives and other USB devices full power."
        case .poe: "Get power and a network connection from one cable. Requires a PoE HAT for this model, and a switch or an injector that supports PoE."
        case .supply: "Use the power supply of your project. Connect only 5 V, and check the wires first. A higher voltage or reversed wires can damage your Raspberry Pi."
        case .battery: "Keep the correct time when your Raspberry Pi is unplugged."
        case .uart: "View startup messages on another computer."
        case .hardware: "Customize the pins, ports, fan, and light."
        case .startup: "Customize how your Raspberry Pi starts up."
        case .card where id == "cm5io": "For Compute Module 5 Lite, which has no built-in storage."
        default: nil
        }
    }
}
