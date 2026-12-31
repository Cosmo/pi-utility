/// The 200 contacts of a Compute Module 5, from its datasheet. The names are the ones printed there, apart from the GPIO and power pins.
extension HeaderPin {
    static let contacts: [HeaderPin] = names.split(separator: /,\s+/).enumerated().map { index, name in
        let name = String(name), number = index + 1
        if let gpio = name.wholeMatch(of: /GPIO (\d+)/).flatMap({ Int($0.1) }) { return HeaderPin(gpio: gpio, number: number) }
        return HeaderPin(id: number, gpio: nil, name: name, jobs: [], port: port(name), purpose: purpose(name))
    }

    /// The page that tells more about a signal.
    private static func port(_ name: String) -> Page? {
        let groups: [(String, Page)] = [("Ethernet", .ethernet), ("USB", .usb), ("VBUS", .usb), ("HDMI", .hdmi), ("MIPI", .camera), ("CAM", .camera), ("SCL0", .camera), ("SDA0", .camera), ("PCI", .pcie), ("Fan", .fan),
                                        ("5 V", .power), ("3.3 V", .power), ("1.8 V", .power), ("VBAT", .power), ("PWR", .power), ("PMIC", .power), ("LED_nPWR", .power), ("CC", .power)]
        return groups.first { name.hasPrefix($0.0) }?.1
    }

    private static func purpose(_ name: String) -> String {
        switch name {
        case "Ground": "Completes the circuit. Every device needs a connection to ground."
        case "5 V": "Power for the module."
        case "3.3 V", "1.8 V": "Power from the module for other parts, up to 0.6 A for each voltage."
        case "VBAT": "A 3 V battery that keeps the clock running without power."
        case "GPIO_VREF": "Sets the voltage of the GPIO pins. Connect it to 3.3 V or 1.8 V."
        case "nRPIBOOT": "Connect it to ground during startup to load software from another computer over USB."
        case "PWR_Button": "For a power button. It switches to ground."
        case "PMIC_Enable": "Connect it to ground to turn the module off."
        case "CC1", "CC2": "For a USB-C power connector. The module uses them to ask for 5 A."
        case "WL_nDisable": "Connect it to ground to turn off Wi-Fi."
        case "BT_nDisable": "Connect it to ground to turn off Bluetooth."
        case "LED_nACT": "For the activity light."
        case "LED_nPWR": "For the power light."
        case "EEPROM_nWP": "Connect it to ground to protect the startup software from changes."
        case "SCL0", "SDA0": "An I²C bus of its own for cameras and displays."
        case "Fan_PWM": "Sets the speed of the fan."
        case "Fan_Tacho": "Reads the speed of the fan."
        case "USB_OTG_ID": "Decides whether USB 2 connects devices or a computer."
        case "VBUS_EN": "Turns on power for USB devices."
        default:
            switch name.prefix(4) {
            case "Ethe": name.contains("LED") ? "For a light on the Ethernet port." : name.contains("SYNC") ? "Exact time signals for the network." : "One of four wire pairs of the network cable."
            case "SD_D", "SD_C": "For the SD card. Only on the CM5 Lite."
            case "SD_V", "SD_P": "Power control for the SD card."
            case "USB3": "One of two USB 3 ports."
            case "USB_": "USB 2 data."
            case "HDMI": "Port \(name.dropFirst(4).prefix(1)) for a display."
            case "MIPI": "Port \(name.dropFirst(4).prefix(1)) for a camera or display."
            case "CAM_": "Power control for a camera."
            case "PCIe", "PCIE": "For an SSD or another fast card."
            default: ""
            }
        }
    }

    private static let names = """
        Ground, Ground, Ethernet_Pair3_P, Ethernet_Pair1_P, Ethernet_Pair3_N, Ethernet_Pair1_N, Ground, Ground, Ethernet_Pair2_N, Ethernet_Pair0_N,
        Ethernet_Pair2_P, Ethernet_Pair0_P, Ground, Ground, Ethernet_nLED3, Fan_Tacho, Ethernet_nLED2, Ethernet_SYNC_OUT, Fan_PWM, EEPROM_nWP, LED_nACT, Ground,
        Ground, GPIO 26, GPIO 21, GPIO 19, GPIO 20, GPIO 13, GPIO 16, GPIO 6, GPIO 12, Ground, Ground, GPIO 5, GPIO 1, GPIO 0, GPIO 7, GPIO 11, GPIO 8, GPIO 9,
        GPIO 25, Ground, Ground, GPIO 10, GPIO 24, GPIO 22, GPIO 23, GPIO 27, GPIO 18, GPIO 17, GPIO 15, Ground, Ground, GPIO 4, GPIO 14, GPIO 3, SD_CLK, GPIO 2,
        Ground, Ground, SD_DAT3, SD_CMD, SD_DAT0, SD_DAT5, Ground, Ground, SD_DAT1, SD_DAT4, SD_DAT2, SD_DAT7, Ground, SD_DAT6, SD_VDD_OVERRIDE, Ground,
        SD_PWR_ON, VBAT, 5 V, GPIO_VREF, 5 V, SCL0, 5 V, SDA0, 5 V, 3.3 V, 5 V, 3.3 V, 5 V, 1.8 V, WL_nDisable, 1.8 V, BT_nDisable, PWR_Button, nRPIBOOT, CC1,
        LED_nPWR, CC2, CAM_GPIO0, Ground, PMIC_Enable, CAM_GPIO1, USB_OTG_ID, PCIe_CLK_nREQ, USB_N, PCIE_nWAKE, USB_P, PCIE_PWR_EN, Ground, Ground, PCIe_nRST,
        PCIe_CLK_P, VBUS_EN, PCIe_CLK_N, Ground, Ground, MIPI0_D0_N, PCIe_RX_P, MIPI0_D0_P, PCIe_RX_N, Ground, Ground, MIPI0_D1_N, PCIe_TX_P, MIPI0_D1_P,
        PCIe_TX_N, Ground, Ground, MIPI0_C_N, USB3-0-RX_N, MIPI0_C_P, USB3-0-RX_P, Ground, Ground, MIPI0_D2_N, USB3-0-DP, MIPI0_D2_P, USB3-0-DM, Ground, Ground,
        MIPI0_D3_N, USB3-0-TX_N, MIPI0_D3_P, USB3-0-TX_P, HDMI1_HOTPLUG, Ground, HDMI1_SDA, HDMI1_TX2_P, HDMI1_SCL, HDMI1_TX2_N, HDMI1_CEC, Ground, HDMI0_CEC,
        HDMI1_TX1_P, HDMI0_HOTPLUG, HDMI1_TX1_N, Ground, Ground, USB3-1-RX_N, HDMI1_TX0_P, USB3-1-RX_P, HDMI1_TX0_N, Ground, Ground, USB3-1-DP, HDMI1_CLK_P,
        USB3-1-DM, HDMI1_CLK_N, Ground, Ground, USB3-1-TX_N, HDMI0_TX2_P, USB3-1-TX_P, HDMI0_TX2_N, Ground, Ground, MIPI1_D0_N, HDMI0_TX1_P, MIPI1_D0_P,
        HDMI0_TX1_N, Ground, Ground, MIPI1_D1_N, HDMI0_TX0_P, MIPI1_D1_P, HDMI0_TX0_N, Ground, Ground, MIPI1_C_N, HDMI0_CLK_P, MIPI1_C_P, HDMI0_CLK_N, Ground,
        Ground, MIPI1_D2_N, MIPI1_D3_N, MIPI1_D2_P, MIPI1_D3_P, Ground, Ground, HDMI0_SDA, HDMI0_SCL
        """
}
