/// What the signals of each job are for, in plain words.
enum Signals {
    static func purpose(of signal: String, on page: Page) -> String {
        // The last word of the first function, such as "HSYNC" in "DPI HSYNC, DSI 1 TE".
        let name = signal.split(separator: ",").first?.split(separator: " ").last.map(String.init) ?? ""
        return purposes[page]?.first { name.hasPrefix($0.start) }?.purpose ?? ""
    }

    /// The first match counts, so longer names come first.
    private static let purposes: [Page: [(start: String, purpose: String)]] = [
        .i2c: [("V", "Power for the device"), ("Ground", "Always required"), ("SDA", "Data in both directions"), ("SCL", "Clock")],
        .spi: [("MOSI", "Data to the device"), ("MISO", "Data from the device"), ("SCLK", "Clock"), ("CE0", "Selects the first device"), ("CE1", "Selects the second device")],
        .serial: [("Ground", "Always required"), ("TX", "Data to the device, connects to its RX"), ("RX", "Data from the device, connects to its TX")],
        .sound: [("Ground", "Always required"), ("SCLK", "Clock for each bit"), ("WS", "Left or right channel"), ("SDI", "Sound from a microphone"), ("SDO", "Sound to an amplifier"), ("Left", "Left speaker"), ("Right", "Right speaker")],
        .display: [("DE", "Marks the visible pixels"), ("VSYNC", "Start of each picture"), ("HSYNC", "Start of each line"), ("PCLK", "Clock for each pixel"), ("D", "Part of each pixel’s color")],
        .sd: [("V", "Power for the card"), ("Ground", "Always required"), ("CLK", "Clock"), ("CMD", "Commands and replies"), ("DAT", "Data")],
    ]
}
