import SwiftUI

// The measures come from Raspberry Pi's drawings, or from photos where there are none.
extension Model {
    private static func close(_ center: Place, _ width: Double = 86, _ height: Double = 50) -> Shot { Shot(center: center, width: width, height: height) }

    /// A line from a part of the Pi 5 down to its name, which may need to go a little to the side.
    private static func bent(_ part: Double, _ name: Double, from start: Double = -2) -> [Place] { [mm(part, start), mm(part, -2.4), mm(name, -4.2), mm(name, -5)] }

    static let pi5 = Model(
        id: "pi5", name: "Raspberry Pi 5",
        parts: [
            Part(id: "40-Pin Header", page: .pins, side: .top, lines: [[mm(32.5, 55.2, 9.8), mm(32.5, 59, 9.8)]], boxes: [Box(7.1...57.9, 49.9...55.1, 0...9.8)]),
            Part(id: "Fan", page: .fan, side: .top, lines: [[mm(66.75, 55.3, 5.6), mm(66.75, 63.5, 5.6)]], boxes: [Box(65.2...68.3, 48.9...55.1, 0...5.6)]),
            Part(id: "USB 2", page: .usb, side: .trailing, lines: [[mm(88.6, 47, 9), mm(93, 47, 9)]], boxes: [Box(70.6...88.2, 40.1...53.9, 0...17.4)]),
            Part(id: "USB 3", page: .usb, side: .trailing, lines: [[mm(88.6, 29.1, 9), mm(93, 29.1, 9)]], boxes: [Box(70.6...88.2, 22.2...36, 0...17.4)]),
            Part(id: "Ethernet", page: .ethernet, side: .trailing, lines: [[mm(88.6, 10.2, 7), mm(93, 10.2, 7)]], boxes: [Box(66.6...88.2, 3.2...18.2, 0...14.6)]),
            // Under the board.
            Part(id: "microSD", page: .card, side: .leading, lines: [[mm(-0.4, 25), mm(-3.5, 25.2)]], boxes: [Box(0...15, 22.1...34.1, -1.4...0)]),
            Part(id: "PCIe", page: .pcie, side: .leading, lines: [[mm(0.6, 33.5), mm(-3.5, 33.5)]], boxes: [Box(1...4.8, 23...36.9, 0...5.3)]),
            Part(id: "Power Button", page: .power, side: .leading, lines: [[mm(-0.8, 18.4), mm(-3.5, 16.9)]], boxes: [Box(-0.6...3.1, 16...20.8, 0...5)]),
            Part(id: "Power", page: .power, side: .bottom, lines: [bent(11.2, 8.2)], boxes: [Box(6.6...15.8, -1.5...6.2, 0...4.6)]),
            Part(id: "Battery", page: .battery, side: .bottom, lines: [bent(19, 17.1, from: 2.8)], boxes: [Box(17...21, 3.3...6.2, 0...5.6)]),
            Part(id: "HDMI 0", page: .hdmi, side: .bottom, lines: [bent(26.3, 26.3)], boxes: [Box(22.4...29.2, -1.8...6.8, 0...4.3)]),
            Part(id: "UART", page: .uart, side: .bottom, lines: [bent(32.5, 34.8, from: 1.6)], boxes: [Box(29.9...35.1, 2.4...5.6, 0...5.6)]),
            Part(id: "HDMI 1", page: .hdmi, side: .bottom, lines: [bent(39.8, 43.3)], boxes: [Box(35.8...42.6, -1.8...6.8, 0...4.3)]),
            Part(id: "PoE", page: .poe, side: .bottom, lines: [[mm(61.5, -0.6), mm(61.5, -2.4), mm(73, -4.2), mm(73, -5)]], boxes: [Box(58.9...64.1, 6.9...12.1, 0...9.7)]),
            Part(id: "Camera & Display", page: .camera, side: .bottom, lines: [[mm(48.7, -0.6), mm(48.7, -2.4), mm(54.8, -2.4), mm(54.8, -0.6)], [mm(54.8, -2.4), mm(58, -4.2), mm(58, -5)]],
                 boxes: [Box(47.1...50.2, 0...16.9, 0...5.3), Box(53.3...56.4, 0...16.9, 0...5.3)]),
        ],
        // Each port is seen at an angle, so that the port, its plugs and what is around them are all visible.
        sides: ["home": Direction(yaw: 0, pitch: 60), "front": Direction(yaw: -35, pitch: 28), "right": Direction(yaw: 58, pitch: 24), "above": Direction(yaw: -35, pitch: 36), "left": Direction(yaw: -60, pitch: 24), "corner": Direction(yaw: 35, pitch: 34), "small": Direction(yaw: 0, pitch: 60)],
        board: ("home", Shot(center: mm(44, 28.2, 3), width: 132, height: 72.8, labels: 1, top: 0, bottom: 0)),
        views: [
            .pins: ("home", Shot(center: mm(33, 51.4, 9.8), width: 72, height: 290 / 12, area: 290, pins: 1, top: 0, bottom: 0.37)),
            .ethernet: ("right", close(mm(94, 16, 3))), .usb: ("right", close(mm(97, 33, -1))),
            .power: ("front", close(mm(17, -4, 0))), .hdmi: ("front", close(mm(35, -4, 0))), .uart: ("above", close(mm(33, 4, 8))), .battery: ("above", close(mm(22, 4, 8))),
            .poe: ("corner", close(mm(49, 26, 11), 150, 85)), .supply: ("above", close(mm(10, 46, 14))),
            .fan: ("above", close(mm(62, 48, 6))), .camera: ("above", close(mm(60, 12, 8))), .pcie: ("above", close(mm(8, 30, 6))), .card: ("left", close(mm(-4, 27, 0), 58, 34)),
        ],
        // The ends of the pins, which are 9.8 mm high.
        header: .rows(first: mm(8.37, 51.23, 9.8), column: 2.54, out: mm(0, 1), reach: 4.8, foot: 5.92, side: .top),
        sections: [("Header", Page.header), ("Ports", Page.board), ("System", Page.system), ("Settings", Page.settings)],
        table: -1.47, light: mm(0.7, 14.1, 0.6),
        size: Box(-1...88.2, -1.8...56, 0...17.4)
    )

    static let cm5io: Model = {
        func at(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ height: Double) -> [Box] { [Box(x, y, 1.6...1.6 + height)] }
        func below(_ name: String, _ page: Page, _ x: Double, _ boxes: [Box]) -> Part { Part(id: name, page: page, side: .bottom, lines: [[mm(x, -2.5), mm(x, -6)]], boxes: boxes) }
        func above(_ name: String, _ page: Page, _ x: Double, _ y: Double, _ boxes: [Box]) -> Part { Part(id: name, page: page, side: .top, lines: [[mm(x, y, 4), mm(x, 96, 4)]], boxes: boxes) }
        func front(_ x: Double) -> Model.View { ("front", close(mm(x, 6, 4), 124, 72)) }
        func over(_ x: Double, _ y: Double) -> Model.View { ("above", close(mm(x, y, 4), 124, 72)) }
        return Model(
            id: "cm5io", name: "CM5 with IO Board",
            parts: [
                Part(id: "40-Pin Header", page: .pins, side: .leading, lines: [[mm(6.4, 52.5, 10), mm(-4, 52.5, 10)]], boxes: at(7.1...57.9, 50...55, 8.5)),
                Part(id: "Clock Battery", page: .battery, side: .leading, lines: [[mm(-0.6, 36.8, 2), mm(-4, 36.8, 2)]], boxes: at(0...22, 25.8...47.8, 4)),
                // These two names need some room between them.
                Part(id: "Camera & Display", page: .camera, side: .top, lines: [[mm(11.5, 90, 4), mm(11.5, 92, 4), mm(7.5, 94.6, 4), mm(7.5, 96, 4)]], boxes: at(3.9...19, 83...89.4, 2) + at(39.9...55, 83...89.4, 2)),
                Part(id: "Power Button", page: .power, side: .top, lines: [[mm(29.5, 91, 4), mm(29.5, 92, 4), mm(33, 94.6, 4), mm(33, 96, 4)]], boxes: at(25.8...33.3, 85.5...89.7, 7)),
                above("Fan", .fan, 126.2, 81, at(124.4...128, 74.3...80.3, 4.4)),
                below("HDMI 0", .hdmi, 23, at(15.5...30.5, -1...11.2, 6.3)), below("HDMI 1", .hdmi, 48, at(40.5...55.5, -1...11.2, 6.3)),
                below("PoE", .poe, 61.5, at(58.9...64.1, 6.9...12.1, 8.5)), below("Ethernet", .ethernet, 74, at(65.9...82.1, -1.3...20, 13.5)), below("USB 3", .usb, 93, at(85.2...100.8, -1.1...16.4, 16.3)),
                below("Power", .power, 108, at(103.5...112.5, -1.2...6.2, 3.3)), below("microSD", .card, 123, at(115.5...128.6, 0.5...14.6, 1.3)), below("PCIe", .pcie, 147.5, at(136.6...158.4, 1.7...10.1, 3)),
            ],
            sides: ["home": Direction(yaw: 0, pitch: 58), "front": Direction(yaw: -35, pitch: 28), "above": Direction(yaw: -35, pitch: 36), "behind": Direction(yaw: 145, pitch: 34), "small": Direction(yaw: 0, pitch: 60)],
            board: ("home", Shot(center: mm(71, 45, 3), width: 206, height: 106, labels: 1, top: 0, bottom: 0)),
            views: [
                .pins: ("home", Shot(center: mm(33, 51.4, 10.1), width: 72, height: 290 / 12, area: 290, pins: 1, top: 0.3, bottom: 0.37)),
                .hdmi: front(35), .ethernet: front(74), .usb: front(88), .power: front(100), .card: ("front", close(mm(118, 4, 4), 72, 42)),
                .poe: ("front", close(mm(50, 26, 6), 142, 80)), .supply: ("above", close(mm(10, 46, 14), 124, 72)),
                .camera: ("behind", close(mm(32, 84, 4), 124, 72)), .fan: over(118, 72), .pcie: over(128, 30), .battery: over(40, 38),
            ],
            header: .rows(first: mm(8.37, 51.23, 10.1), column: 2.54, out: mm(0, 1), reach: 4.8, foot: 5.96, side: .top),
            sections: [("Header", Page.header), ("Ports", Page.board.filter { $0 != .uart }), ("System", Page.system), ("Settings", Page.settings)],
            table: -0.02, size: Box(0...160, -1.3...90, 0...16.3), partner: "cm5"
        )
    }()

    static let pi500 = keyboard("pi500", "Raspberry Pi 500", center: mm(143, 61), width: 286, floor: -9.396, back: 0.1, z: 10.8,
                                usb2: 61.2, usb: 78.6, card: 113, power: 127.2, hdmi: 141.7, header: 191.3, ethernet: 232.2, foot: 7.13)
    static let pi500plus = keyboard("pi500plus", "Raspberry Pi 500+", center: mm(156, 61.5), width: 312, floor: -14.119, back: -0.2, z: 11.8,
                                    usb2: 74.8, usb: 92.2, card: 126.6, power: 140.8, hdmi: 155.3, header: 204.9, ethernet: 245.8, foot: 7.19, opens: true)

    /// A Raspberry Pi in a keyboard, seen from behind, where its ports are. `z` is the height of the USB ports above the table.
    private static func keyboard(_ id: String, _ name: String, center: Place, width: Double, floor: Double, back: Double, z: Double,
                                 usb2: Double, usb: Double, card: Double, power: Double, hdmi: Double, header: Double, ethernet: Double, foot: Double, opens: Bool = false) -> Model {
        func opening(_ x: Double, _ dz: Double, _ width: Double, _ height: Double) -> Box {
            Box((x - width / 2)...(x + width / 2), back...back + 0.1, (floor + z + dz - height / 2)...(floor + z + dz + height / 2))
        }
        func part(_ name: String, _ page: Page, _ boxes: [Box], aside: Double = 0) -> Part {
            let middles = boxes.map { ($0.x.lowerBound + $0.x.upperBound) / 2 }, middle = middles.reduce(0, +) / Double(middles.count)
            /// Down and away from the case, so that the lines can be seen from the front, from the top and from below.
            func out(_ x: Double, _ way: Double) -> Place { mm(x, back - way * 0.8, floor - way * 0.45) }
            // One line for each opening, and one down to the name.
            let lines = middles.count == 1 ? [] : [[out(middles[0], 1), out(middles[0], 4), out(middles[1], 4), out(middles[1], 1)]]
            return Part(id: name, page: page, side: .bottom, lines: lines + [[out(middle, lines.isEmpty ? 1 : 4)] + (aside == 0 ? [] : [out(middle, 2.5), out(middle + aside, 6)]) + [out(middle + aside, 8)]], boxes: boxes)
        }
        func front(_ x: Double) -> Model.View { ("side", close(mm(x, back - 6, floor + 7), 100, 58)) }
        /// The top of the circuit board inside.
        let board = floor + 7.5
        func inner(_ name: String, _ page: Page, _ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ height: Double) -> Part {
            Part(id: name, page: page, side: .top, lines: [], boxes: [Box(x, y, board...board + height)], isInside: true)
        }
        let inside = [
            inner("PCIe", .pcie, 39.6...123.3, 20.7...42.7, 4), inner("Clock Battery", .battery, 58.3...62.9, 44...47.6, 3.6), inner("Debug UART", .uart, 202.8...208.4, 20.2...23.6, 3.6),
        ]
        return Model(
            id: id, name: name,
            parts: [
                part("USB 2", .usb, [opening(usb2, 0, 13.9, 5.9)]),
                part("USB 3", .usb, [opening(usb, 0, 13.9, 5.9), opening(usb + 17.35, 0, 13.9, 5.9)]),
                part("microSD", .card, [opening(card, -4, 12, 1.4)], aside: -4),
                part("Power", .power, [opening(power, -2.7, 9.8, 4)], aside: 2.5),
                part("HDMI", .hdmi, [opening(hdmi, -2.6, 8.1, 4.1), opening(hdmi + 13.5, -2.6, 8.1, 4.1)]),
                part("40-Pin Header", .pins, [opening(header, -0.1, 59.1, 9.1)]),
                part("Ethernet", .ethernet, [opening(ethernet, -1.5, 16.9, 11.5)]),
            ] + (opens ? inside : []),
            sides: ["home": Direction(yaw: 0, pitch: 42), "front": Direction(yaw: 0, pitch: 20), "side": Direction(yaw: -35, pitch: 24), "small": Direction(yaw: 0, pitch: 60)].merging(opens ? ["inside": Direction(yaw: -30, pitch: 50)] : [:]) { $1 },
            board: ("home", Shot(center: center + mm(0, -4), width: width + 30, height: 140, labels: 1, top: 0, bottom: 0)),
            views: [
                .pins: ("front", Shot(center: mm(header, back, floor + 7.9), width: 72, height: 310 / 12, area: 310, pins: 1, top: 0.3, bottom: 0)),
                .usb: front(usb + 12), .card: ("side", close(mm(card, back - 4, floor + 7), 62, 36)), .power: front(power + 6), .supply: front(header + 18), .hdmi: front(hdmi + 6), .ethernet: front(ethernet - 14),
                // Nothing goes here without opening the case.
            ].merging(opens ? [.pcie: ("inside", close(mm(84, 38, board), 120, 69)), .battery: ("inside", close(mm(78, 48, board), 104, 60)), .uart: ("inside", close(mm(206, 28, board), 78, 45))] : [:]) { $1 },
            // From behind, pin 1 is at the upper right.
            header: .rows(first: mm(header + 9.5 * 2.54, back + 1.5, floor + z - 0.1 + 1.27), column: -2.54, out: mm(0, 0, -1), reach: z + 0.6, foot: foot, side: .bottom, facing: [0, -1, 0], covered: 3.5),
            sections: [("Header", Page.header), ("Ports", [.ethernet, .usb, .card, .hdmi, .power])] + (opens ? [("Inside", [.pcie, .battery, .uart])] : []) + [("System", Page.system), ("Settings", Page.settings)],
            exposure: 0.76, table: floor - 0.02,
            size: Box((center.x - width / 2)...(center.x + width / 2), back...2 * center.y, floor...floor + (opens ? 35.8 : 23))
        )
    }

    /// The module alone. Its 200 contacts are on the underside, in two connectors.
    static let cm5: Model = {
        /// On the underside the first connector is on the right, contact 1 is at the top.
        let place: @Sendable (Int) -> Place = { number in
            let index = (number - 1) % 100, side = index % 2 == 0 ? 1.0 : -1.0
            return mm((number <= 100 ? 117 : 83) + side * 1.25, 55.2 + Double(index / 2) * 0.4, 47.86)
        }
        let contacts = HeaderPin.contacts
        /// All contacts between two numbers in one column.
        func column(_ first: Int, _ last: Int) -> Box { let a = place(first), b = place(last); return Box((a.x - 0.4)...(a.x + 0.4), (a.y - 0.2)...(b.y + 0.2), 47.8...47.9) }
        func part(_ name: String, _ page: Page, _ boxes: [Box], right: Bool, y: Double) -> Part {
            Part(id: name, page: page, side: right ? .trailing : .leading, lines: [[mm(right ? 118.9 : 81.1, y, 47.86), mm(right ? 122 : 78, y, 47.86)]], boxes: boxes)
        }
        func side(_ x: Double, _ y: Double = 65) -> Model.View { ("under", Shot(center: mm(x, y, 47.9), width: 40, height: 23)) }
        let first = side(117), second = side(83)
        func gpio(_ y: Double) -> Model.View { ("under", Shot(center: mm(117, y, 47.9), width: 24, height: 9.6, area: 300, pins: 1)) }
        return Model(
            id: "cm5", name: "Compute Module 5",
            parts: [
                part("Ethernet", .ethernet, [column(3, 17), column(4, 18)], right: true, y: 56.6),
                part("GPIO", .pins, [column(25, 55), column(24, 58)], right: true, y: 63),
                part("Power", .power, [column(77, 87), column(76, 90)], right: true, y: 71.4),
                part("PCIe", .pcie, [column(102, 124), column(109, 109)], right: false, y: 57.4),
                part("USB", .usb, [column(128, 142), column(157, 171)], right: false, y: 61.8),
                part("HDMI", .hdmi, [column(146, 190), column(143, 153)], right: false, y: 68.2),
                part("Camera & Display", .camera, [column(194, 196), column(175, 195), column(115, 141)], right: false, y: 73.8),
            ],
            sides: ["home": Direction(yaw: 0, pitch: 58), "under": Direction(yaw: 0, pitch: -82), "small": Direction(yaw: 0, pitch: 60)],
            board: ("under", Shot(center: mm(100, 62.5, 48), width: 100, height: 62, labels: 1, top: 0, bottom: 0)),
            views: [.pins: gpio(63), .i2c: gpio(65), .serial: gpio(65), .ethernet: first, .power: first, .fan: first, .usb: second, .hdmi: second, .camera: second, .pcie: second],
            header: .contacts(contacts, place: place, middle: 117),
            sections: [("Contacts", Page.header.filter { $0 != .powerPins }), ("Module", [.ethernet, .usb, .hdmi, .camera, .pcie, .power, .fan]), ("System", Page.system), ("Settings", Page.settings)],
            hasPorts: false, partner: "cm5io"
        )
    }()
}
