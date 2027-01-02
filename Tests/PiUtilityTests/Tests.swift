import CoreGraphics
import Foundation
import PinoutKit
import Testing
@testable import PiUtility

private let catalog = Catalog(kinds: try! JSONDecoder().decode([DeviceKind].self, from: Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../Resources/devices.json").standardized)))

@Test func searchRecognizesDevices() throws {
    let ids: [Int: [UInt8: UInt8]] = [0x68: [0x75: 0x70], 0x77: [0xD0: 0x55]], present: Set = [0x08, 0x27, 0x68, 0x77]
    var asked: Set<Int> = []
    let found = try catalog.search { address, register in
        guard present.contains(address) else { throw PinoutError.noAnswer }
        guard let register else { return 0 }
        asked.insert(address)
        return ids[address]?[register] ?? 0
    }
    #expect(found.map(\.address) == ["0x8", "0x27", "0x68", "0x77"])
    #expect(found.map(\.isRecognized) == [false, false, true, true])
    #expect(found.map(\.name) == ["Unknown Device", "Text Display", "Motion Sensor", "Air Pressure Sensor"])
    #expect(found.map(\.model) == [nil, nil, "MPU6500", "BMP180"])
    #expect(found[1].matches.count == 3 && found[0].matches.isEmpty)
    #expect(asked == [0x68, 0x77]) // nothing is ever written to the text display
}

@Test func clockInsteadOfMotionSensor() {
    let device = catalog.device(at: 0x68) { _ in 0x12 }
    #expect(!device.isRecognized && device.matches.first?.name == "Clock" && !device.matches.contains { $0.model == "MPU6050" })
}

@Test func ownNameWinsOnlyWithoutModel() {
    var display = Device(id: 0x27, matches: catalog.kinds.filter { $0.isAt(0x27) }, isRecognized: false)
    display.choice = DeviceChoice(name: "Kitchen", model: nil)
    #expect(display.name == "Kitchen" && display.isCertain)
    var sensor = catalog.device(at: 0x77) { _ in 0x60 }
    sensor.choice = DeviceChoice(name: "Kitchen", model: nil)
    #expect(sensor.name == "Climate Sensor" && sensor.model == "BME280")
}

@Test func searchStopsWhenTheBusIsOff() {
    #expect(throws: PinoutError.busOff("I²C")) { try catalog.search { _, _ in throw PinoutError.busOff("I²C") } }
}

@Test func listOfDevicesIsValid() {
    #expect(catalog.kinds.count > 50)
    for kind in catalog.kinds {
        #expect(!kind.addresses.isEmpty && kind.addresses.allSatisfy { (0x08...0x77).contains(DeviceKind.number($0) ?? 0) }, "\(kind.model)")
        if let id = kind.id { #expect((0...255).contains(DeviceKind.number(id.register) ?? -1) && (0...255).contains(DeviceKind.number(id.value) ?? -1)) }
    }
}

@Test func headerHasTheRightPins() {
    let pins = HeaderPin.all
    #expect(pins.count == 40 && Set(pins.compactMap(\.gpio)) == Set(0...27))
    #expect(pins.count { $0.name == "Ground" } == 8)
    #expect(pins[31].name == "GPIO 12" && pins[31].jobs.map(\.page) == [.pins, .i2c, .spi, .serial, .pwm, .sound, .display, .pio])
    #expect(pins.count { $0.gpio != nil && $0.use == nil } == 11)
    #expect(pins.filter { $0.use == "Sound" }.compactMap(\.gpio).sorted() == [4, 16, 18, 19, 20, 21])
}

@Test func fanFacts() {
    var board: [String: Any] = ["Pi5FanRoute": "rp1-pwm1-gpio45", "Pi5FanTachValid": true, "Pi5FanTach": 5035, "Pi5FanDutyPercent": 43,
                                "Pi5SoCTemperatureValid": true, "Pi5SoCTemperatureMilliC": 61777]
    #expect(Ports.fan(board).map(\.value) == ["\(5035.formatted()) rpm", "43%", "62 °C"])
    board["Pi5FanDutyPercent"] = 0
    #expect(Ports.fan(board).map(\.value) == ["Stopped", "Off", "62 °C"])
    #expect(Ports.fan(["Pi5FanRoute": "external"]) == [Fact(name: "Fan", value: "Not Detected")])
}

@Test func usbAndCamera() {
    let camera: [String: Any] = ["USB Product Name": "Raspberry Pi Camera", "USB Serial Number": "PI5-CAM0"]
    let receiver: [String: Any] = ["USB Product Name": "USB Receiver", "USB Vendor Name": "Logitech", "UsbLinkSpeed": 12_000_000]
    #expect(Ports.usb([camera, receiver, receiver]) == [Fact(name: "USB Receiver", value: "Logitech, 12 Mbit/s"), Fact(name: "USB Receiver (2)", value: "Logitech, 12 Mbit/s")])
    let drive: [String: Any] = ["USB Product Name": "External", "USB Vendor Name": "JMicron", "UsbLinkSpeed": 5_000_000_000, "Size": 250_059_350_016, "Device Characteristics": ["Medium Type": "Solid State"]]
    #expect(Ports.usb([drive]) == [Fact(name: "SSD", value: "JMicron, 250 GB, 5 Gbit/s")])
    #expect([31_914_983_424, 1_000_204_886_016].map(Ports.size) == ["32 GB", "1 TB"])
    #expect(Ports.camera([camera, receiver]) == [Fact(name: "Port 0", value: "Raspberry Pi Camera")])
    #expect(Ports.speed(5_000_000_000) == "5 Gbit/s")
}

@Test func everyModelIsComplete() throws {
    let folder = URL(filePath: #filePath).appending(path: "../../../Resources/Boards").standardized
    let moves = try JSONDecoder().decode(Moves.self, from: Data(contentsOf: folder.appending(path: "moves.json")))
    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: name + ".board").path) }
    for model in Model.all {
        #expect(model.has(.eeprom) && model.port(for: .eeprom) == nil && !model.showsPins(.eeprom))
        let pages = model.sections.flatMap(\.pages).filter { !$0.isWhole }
        #expect(Set(model.parts.map(\.page.entry)).isSubset(of: pages))
        #expect(exists(model.id))
        for page in pages {
            #expect(model.sides[model.view(for: page).side] != nil)
            #expect(page.isOnHeader || model.parts.contains { $0.page == page } || !model.hasPorts)
            if page != .pins { #expect(page.isOnHeader || !model.hasPorts ? !model.pins(for: page).isEmpty : model.pins(for: page).isEmpty, "\(model.id) \(page)") }
            // The IO Board has a holder for its battery, so there is no cable.
            if let port = model.port(for: page), !(page == .battery && model.id == "cm5io") {
                let name = model.id + (port.side == "inside" ? "-inside-" : "-") + page.cable
                #expect(moves.cables[name] != nil && exists(name), "\(name)")
                // The two flat cables of the Raspberry Pi 5 are close to each other, so one has a larger arc.
                #expect(exists(name + "-1") == (name == "pi5-camera"), "\(name)")
                // The cable is made for the first of several ports.
                if let at = moves.cables[name]?.at, let box = model.sockets(for: page).first?.box { #expect(box.x.contains(at[0]) || box.y.contains(at[1]) && box.z.contains(at[2]), "\(name)") }
            }
        }
        if let partner = model.partner { #expect(Model.named(partner)?.partner == model.id) }
    }
}

@Test func cableStopsInItsPort() {
    func view(_ yaw: Double, _ pitch: Double) -> Camera { var shot = Model.pi5.shot(for: .hdmi); shot.direction = Direction(yaw: yaw, pitch: pitch); return Camera(shot: shot, area: CGSize(width: 820, height: 430)) }
    let cable = Moves.Cable(at: [0, 0, 0], direction: [0, -1, 0], from: 36, to: 46, deep: 11.5), flat = Moves.Cable(at: [0, 0, 0], direction: [0, 0, 1], from: 36, to: 46, deep: 3.3)
    #expect(abs(cable.move(at: 0).y + cable.to + 18 + cable.deep + 2) < 0.001 && cable.move(at: 1).y == 0)
    // All of its metal is outside while it waits.
    #expect(abs(cable.move(at: Moves.Cable.waiting).y + 18) < 0.001 && abs(flat.move(at: Moves.Cable.waiting).z - 10) < 0.001)
    // Behind another plug it waits further away. In the port, the room makes no difference.
    #expect(abs(cable.move(at: Moves.Cable.waiting, room: 14).y + 32) < 0.001 && cable.move(at: 1, room: 14).y == 0 && cable.fade(at: 1, room: 14, view(-35, 28)).from == cable.from && cable.fade(at: 1, room: 14, view(0, 0)).from > cable.from + 50)
}

@Test func plugsFitEveryPort() {
    let counts = Dictionary(uniqueKeysWithValues: Model.all.map { model in (model.id, [Page.usb, .hdmi, .camera, .ethernet, .power].map { model.sockets(for: $0).count }) })
    #expect(counts == ["pi5": [4, 2, 2, 0, 0], "pi500": [3, 2, 0, 0, 0], "pi500plus": [3, 2, 0, 0, 0], "cm5": [0, 0, 0, 0, 0], "cm5io": [2, 2, 2, 0, 0]])
    for model in Model.all { for page in Page.board {
        let sockets = model.sockets(for: page)
        #expect(sockets.first.map { $0.move == mm(0, 0) } ?? true)
        #expect(Set(sockets.map(\.name)).count == sockets.count)
        #expect(sockets.allSatisfy { socket in !model.parts.contains { $0.id == socket.name } })
    } }
    // The second USB port is right below the first one, the third is beside it.
    let usb = Model.pi5.sockets(for: .usb)
    #expect(usb[1].move == mm(0, 0, -8.5) && usb[2].move.z == 0 && abs(usb[2].move.y - 17.9) < 0.1 && usb[3].move.z == -8.5)
}

@Test func onePlugIsInAPort() {
    // Unless you choose one, it is the first port in use.
    #expect(Use().plugged(chosen: nil) == 0 && Use(isConnected: true).plugged(chosen: nil) == 0 && Use(isConnected: true, sockets: [1, 3]).plugged(chosen: nil) == 1)
    #expect(Use(isConnected: false).plugged(chosen: nil) == nil && Use(isConnected: false, sockets: []).plugged(chosen: nil) == nil)
    #expect(Use(isConnected: false).plugged(chosen: 1) == 1 && Use(isConnected: true, sockets: [1]).plugged(chosen: 2) == 2)
    #expect(Use(isConnected: true, sockets: [1, 3]).new(since: Use(isConnected: true, sockets: [1])) == 3 && Use(isConnected: true, sockets: [1]).new(since: Use(isConnected: true, sockets: [1, 3])) == nil)
}

@Test func everyWayToPowerIsThere() throws {
    let moves = try JSONDecoder().decode(Moves.self, from: Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../Resources/Boards/moves.json").standardized)).cables
    let ways: [String: [Page]] = ["pi5": [.power, .poe, .supply], "cm5io": [.power, .poe, .supply], "pi500": [.power, .supply], "pi500plus": [.power, .supply], "cm5": []]
    for model in Model.all {
        #expect(model.powerPages == ways[model.id], "\(model.id)")
        // Only boards with PoE pins have a part for them, and it opens the page with the HAT.
        #expect(model.parts.contains { $0.page == .poe } == model.has(.poe) && model.has(.powerPins) == model.hasPorts, "\(model.id)")
        // The contacts of a module have their own page.
        guard model.hasPorts else { #expect(model.has(.power) && model.about(.power) == nil && !model.has(.poe) && !model.has(.supply)); continue }
        for page in Page.powerWays {
            #expect(model.has(page) == model.powerPages.contains(page), "\(model.id) \(page)")
            guard model.has(page) else { continue }
            #expect(page.entry == .power && model.about(page) != nil && !model.specs(for: page).isEmpty && moves["\(model.id)-\(page.cable)"] != nil, "\(model.id) \(page)")
        }
        // The HAT comes from above, its network cable goes into the same port as on the Ethernet page.
        if model.has(.poe) { #expect(moves["\(model.id)-poe"]?.direction == [0, 0, 1] && moves["\(model.id)-poe-1"]?.at == moves["\(model.id)-ethernet"]?.at) }
    }
    #expect(Page.powerPins.entry == .powerPins && Model.pi5.pins(for: .powerPins).map(\.id) == [1, 2, 4, 6, 9, 14, 17, 20, 25, 30, 34, 39])
}

@Test func theHatIsOnBeforeItsCable() {
    var plugs = Plugs()
    let places = [mm(0, 0), mm(0, 0)].map { Socket(name: "", move: $0, box: Box(0...1, 0...1, 0...1)) }
    #expect(Model.pi5.plugs(for: .poe, in: nil) == [0: 1, 1: 1])
    plugs.set([0: 1, 1: 1], at: places, isStack: true)
    var way: [[Double]] = []
    while !plugs.isDone, way.count < 1000 { plugs.step(0.01); way.append(plugs.list.map(\.depth)) }
    #expect(plugs.isDone && plugs.list.map(\.depth) == [1, 1])
    #expect(way.allSatisfy { $0.count < 2 || $0[1] <= 0.001 || $0[0] >= 0.999 })
}

@Test func plugsTakeTurns() {
    let places = [mm(0, 0), mm(0, 0, -8.5), mm(0, 18)], ports = places.map { Socket(name: "", move: $0, box: Box(0...1, 0...1, 0...1)) }, wait = Moves.Cable.waiting
    // No other plug is above the one that is in.
    #expect(Model.pi5.plugs(for: .usb, in: 0) == [0: 1, 1: wait, 2: wait, 3: wait] && Model.pi5.plugs(for: .usb, in: 1) == [1: 1, 2: wait, 3: wait])
    #expect(Model.pi5.plugs(for: .hdmi, in: 1) == [0: wait, 1: 1] && Model.pi5.plugs(for: .hdmi, in: nil) == [0: wait, 1: wait])
    #expect(Model.pi5.plugs(for: .ethernet, in: nil) == [0: wait] && Model.pi5.plugs(for: .ethernet, in: 0) == [0: 1])
    var plugs = Plugs()
    func run() -> [[Double]] {
        var way: [[Double]] = []
        while !plugs.isDone, way.count < 1000 { plugs.step(0.01); way.append(plugs.list.map(\.depth)) }
        return way
    }
    plugs.set([0: 1, 1: wait, 2: wait], at: ports)
    _ = run()
    #expect(plugs.list.map(\.depth) == [1, wait, wait] && plugs.list.map(\.place) == places)
    // The first one goes back to where it waits, then the other one goes in.
    plugs.set([0: wait, 1: 1, 2: wait], at: ports)
    let way = run()
    #expect(plugs.list.map(\.depth) == [wait, 1, wait])
    #expect(way.allSatisfy { $0[2] == wait && $0[0] + $0[1] <= 1 + wait + 0.001 } && way.contains { $0[0] < 0.9 && $0[1] == wait })
    // All leave together: the one in the port comes out first, so that no cable goes through another one.
    plugs.set([:], at: [])
    let out = run()
    #expect(plugs.list.isEmpty && plugs.isDone && out.count <= 26)
    #expect(out.allSatisfy { $0.count < 3 || $0[1] - $0[0] < 0.05 || $0[0] == wait })
}

@Test func aClickFindsItsPort() {
    for model in Model.all where model.hasPorts {
        let camera = Camera(shot: model.shot(for: .overview), area: CGSize(width: 900, height: 420), whole: (model.outline, model.shot(for: .overview).direction))
        for page in [Page.usb, .hdmi, .camera] {
            for (index, socket) in model.sockets(for: page).enumerated() where !socket.name.hasPrefix("Lower") {
                let part = model.parts.first { $0.page == page && $0.boxes.contains { $0.x.contains(socket.box.middle.x) && $0.y.contains(socket.box.middle.y) } }!, middle = socket.box.middle
                #expect(model.socket(of: part, at: camera.place(mm(middle.x, middle.y, socket.box.z.upperBound)), camera) == index, "\(model.id) \(socket.name)")
            }
        }
        // Without a point, for example for a name, it is the first port of the part.
        for part in model.parts where part.id == "HDMI 1" { #expect(model.socket(of: part, at: nil, camera) == 1, "\(model.id)") }
    }
}

@Test func usbAddressesBelongToPorts() {
    #expect([0x0010_0000, 0x0030_0000, 0x0110_0000, 0x0130_0000, 0x0020_0000, 0x0120_0000, 0x0121_0000].map(Ports.socket) == [0, 0, 1, 1, 2, 3, 3])
    #expect(Ports.socket(0x0200_0000) == nil && Ports.socket(0x0140_0000) == nil)
}

@Test func headerCanBeSeenStraight() {
    // From the top on a board, from behind on a keyboard. The contacts of a module are already seen like that.
    for (model, straight) in [(Model.pi5, Direction(yaw: 0, pitch: 90)), (.cm5io, Direction(yaw: 0, pitch: 90)), (.pi500, Direction(yaw: 0, pitch: 0)), (.pi500plus, Direction(yaw: 0, pitch: 0))] {
        for page in Page.header {
            #expect(model.stops(for: page) == [model.shot(for: page).direction, straight], "\(model.id) \(page)")
            // All names stay in the picture.
            var shot = model.shot(for: page)
            shot.direction = straight
            let camera = Camera(shot: shot, area: CGSize(width: 820, height: shot.area)), header = model.header
            for lead in header.leads(page.wires.compactMap { header.pin(of: $0)?.id }) { #expect((35...shot.area - 35).contains(camera.place(lead.last!).y), "\(model.id) \(page)") }
        }
    }
    #expect(Model.cm5.stops(for: .pins).count == 1)
}

@Test func pinsReactFromTipToBoard() {
    for model in Model.all where model.hasPorts { for direction in model.stops(for: .pins) {
        var shot = model.shot(for: .pins)
        shot.direction = direction
        let camera = Camera(shot: shot, area: CGSize(width: 820, height: shot.area)), header = model.header
        for pin in header.pins {
            let tip = header.place(pin.id), low = mm(tip.x - header.facing.x * 2, tip.y - header.facing.y * 2, tip.z - header.facing.z * 2)
            #expect(header.pin(at: camera.place(tip), camera) == pin.id, "\(model.id) \(pin.id)")
            #expect(header.pin(at: camera.place(low), camera) == pin.id, "\(model.id) \(pin.id)")
        }
    } }
    // The front pins stand free down to the board. The fan connector is not a pin.
    let shot = Model.pi5.shot(for: .pins), camera = Camera(shot: shot, area: CGSize(width: 820, height: shot.area)), header = Model.pi5.header, tip = header.place(9)
    #expect(header.pin(at: camera.place(mm(tip.x, tip.y, 2.5)), camera) == 9)
    #expect(header.pin(at: camera.place(mm(66.75, 51.6, 3)), camera) == nil)
}

@Test func plugsNeverPopIntoView() throws {
    let moves = try JSONDecoder().decode(Moves.self, from: Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../Resources/Boards/moves.json").standardized))
    let camera = Camera(shot: Model.pi5.shot(for: .overview), area: CGSize(width: 820, height: 430))
    for (name, cable) in moves.cables where abs(cable.direction[2]) < 0.5 {
        for room in [0.0, 14] {
            let start = cable.move(at: 0, room: room), way = hypot(hypot(start.x, start.y), start.z), fade = cable.fade(at: 0, room: room, camera)
            #expect(way - cable.deep >= fade.to, "\(name)")
        }
    }
}

@Test func zoomLeansTowardsAPort() {
    let model = Model.pi5, start = model.shot(for: .overview), goal = model.shot(for: .usb)
    let near = Stage.lean(from: start, to: goal, by: 0.9), out = Stage.lean(from: goal, to: start, by: -0.5)
    #expect(near.width < start.width && near.width > goal.width && near.area == start.area && near.labels < 1)
    #expect(out.width > goal.width && out.width < start.width)
    #expect(Stage.lean(from: goal, to: nil, by: 1).width < goal.width && Stage.lean(from: start, to: nil, by: -1).width > start.width)
    // A case doesn’t open on the way.
    let inside = Model.pi500plus.shot(for: .battery)
    #expect(Stage.lean(from: inside, to: Model.pi500plus.shot(for: .overview), by: -1).open == 1)
}

@Test func readsTheBootOrder() {
    #expect(EEPROM.order(0xF72641) == [.card, .usb, .nvme, .network, .http, .restart] && EEPROM.factoryOrder == [.card, .nvme, .usb, .restart])
    #expect(EEPROM.date("2026/12/02 07:14:07 version 8f766213 (release)") == Date(timeIntervalSince1970: 1_796_195_647) && EEPROM.date("?") == nil)
}

@Test func cameraKeepsTheHeaderInView() {
    for model in Model.all where model.hasPorts {
        for view in [model.board, model.view(for: .pins)] {
            let camera = Camera(shot: model.shot(of: view), area: CGSize(width: 820, height: view.shot.area))
            let points = model.header.pins.map { camera.place(model.header.place($0.id)) } + model.header.leads([3, 5, 32]).joined().map(camera.place)
            #expect(points.allSatisfy { (0...820).contains($0.x) && (0...view.shot.area).contains($0.y) }, "\(model.id) \(view.side)")
        }
    }
}

@Test(arguments: Model.all) func smallBoardFitsNextToItsName(_ model: Model) {
    #expect(Page.allCases.filter(\.hasSmallBoard) == [.eeprom, .volume, .hardware, .startup])
    for width in [819.0, 1400] {
        let shot = model.shot(for: .eeprom), camera = Camera(shot: shot, area: CGSize(width: width, height: shot.area)), text = width / 2 + model.small.text
        let board = camera.outline((model.size ?? Box(80...120, 35...90, 47...51)).corners)
        #expect(board.minY > shot.area * shot.top && board.maxY < shot.area * (1 - shot.bottom), "\(model.id): \(board) fades out")
        #expect(board.maxX < text - 20 && abs(board.minX + text + Model.textWidth - width) < 1, "\(model.id): \(board) and its name aren’t in the middle")
        #expect(shot.labels == 0 && shot.direction.yaw == 0)
    }
    #expect(Page.settings.allSatisfy { model.shot(for: $0) == model.shot(for: .eeprom) })
}

@Test func boardFitsFromEverySide() {
    for model in Model.all where model.size != nil {
        var shot = model.shot(of: model.board)
        let home = shot.direction, room = CGRect(x: 0, y: 0, width: 820, height: shot.area), outer = model.stops(for: .overview)
        for direction in outer {
            shot.direction = direction
            let camera = Camera(shot: shot, area: room.size, whole: (model.outline, home))
            for spot in model.names(model.parts, camera) where spot.strength > 0.05 { #expect(room.contains(spot.area), "\(model.id): \(spot.part.id) from \(direction) \(spot.area)") }
        }
        // Also from everywhere that the pointer can turn it to.
        for x in stride(from: -900.0, through: 900, by: 60) {
            for y in stride(from: -400.0, through: 400, by: 50) {
                shot.direction = Stage.pull(home, by: CGSize(width: x, height: y))
                let camera = Camera(shot: shot, area: room.size, whole: (model.outline, home))
                #expect(model.size!.corners.allSatisfy { room.insetBy(dx: -1, dy: -1).contains(camera.place($0)) }, "\(model.id) from \(shot.direction)")
            }
        }
    }
}

@Test func namesOnTheBoardDoNotTouch() {
    for model in Model.all {
        let shot = model.shot(of: model.board), area = CGSize(width: 820, height: shot.area)
        for direction in model.stops(for: .overview) {
            var turned = shot
            turned.direction = direction
            let camera = Camera(shot: turned, area: area, whole: (model.outline, shot.direction))
            let names = model.names(model.parts, camera).filter { $0.strength > 0.05 }.map { ($0.part.id, $0) }
            // From the edge, most names would be on top of each other.
            if direction == shot.direction || direction.pitch == 90 { #expect(names.count >= 5, "\(model.id) \(direction)") }
            for (index, name) in names.enumerated() {
                #expect(CGRect(x: 4, y: 0, width: 812, height: shot.area).contains(name.1.area), "\(model.id) \(direction): \(name.0) is cut off")
                for other in names[..<index] { #expect(!name.1.area.insetBy(dx: -3, dy: 0).intersects(other.1.area), "\(model.id) \(direction): \(name.0) touches \(other.0)") }
            }
        }
    }
}

@Test func namesMoveSmoothly() {
    for model in Model.all where model.size != nil {
        var shot = model.shot(of: model.board)
        let home = shot.direction
        for pitch in stride(from: -60.0, through: 90, by: 30) {
            var last: [String: Spot] = [:]
            for yaw in stride(from: 0.0, to: 360, by: 1) {
                shot.direction = Direction(yaw: yaw, pitch: pitch)
                let camera = Camera(shot: shot, area: CGSize(width: 820, height: shot.area), whole: (model.outline, home))
                for spot in model.names(model.parts, camera) {
                    let part = spot.part
                    // One degree may not move a name by more than a few points, or show it all at once.
                    if let old = last[part.id], min(old.strength, spot.strength) > 0.2 {
                        #expect(hypot(spot.area.midX - old.area.midX, spot.area.midY - old.area.midY) < 32, "\(model.id): \(part.id) jumps at \(shot.direction)")
                    }
                    last[part.id] = spot
                }
            }
        }
    }
}

@Test func modelNamesFromPectin() {
    #expect(Ports.model(named: "Raspberry Pi 5 (Model B, Rev 1.1)")?.id == "pi5")
    #expect(Ports.model(named: "Raspberry Pi 500 (Rev 1.0)")?.id == "pi500")
    #expect(Ports.model(named: "Raspberry Pi 500+ (Rev 1.0)")?.id == "pi500plus")
    #expect(Ports.model(named: "Raspberry Pi CM5 (Lite, Rev 1.0)")?.id == "cm5")
    #expect(Ports.model(named: "Raspberry Pi (Board 0x1b, Rev 1.0)") == nil)
}

@Test func moduleHasAllContacts() {
    let contacts = HeaderPin.contacts
    #expect(contacts.count == 200 && contacts.map(\.id) == Array(1...200))
    #expect(contacts.compactMap(\.gpio).sorted() == Array(0...27))
    #expect(contacts[57].name == "GPIO 2" && contacts[55].name == "GPIO 3" && contacts[75].name == "VBAT" && contacts[199].name == "HDMI0_SCL")
    #expect(contacts.allSatisfy { $0.gpio != nil || !$0.purpose.isEmpty }, "\(contacts.filter { $0.gpio == nil && $0.purpose.isEmpty }.map(\.name))")
}

@Test func namesDoNotTouch() {
    #expect(spread([10, 0, 20], gap: 5) == [10, 0, 20])
    #expect(spread([10, 10, 30], gap: 4) == [8, 12, 30])
    #expect(spread([0, 1, 2], gap: 3) == [-2, 1, 4])
}

@Test func boardSpringsBackOrGoesOn() {
    let all = Model.pi5.stops(for: .overview), home = Model.pi5.sides["home"]!
    func stop(_ yaw: Double, _ pitch: Double, from start: Direction? = nil) -> Direction { Stage.stop(from: start ?? home, to: Direction(yaw: yaw, pitch: pitch), sides: all) }
    #expect(stop(6, 57) == home)
    // All six faces, and the view that it started with.
    #expect(all.count == 7 && Model.all.allSatisfy { $0.stops(for: .overview).count >= 6 })
    let faces = [(0.0, 90.0), (0, -90), (0, 0), (180, 0), (-90, 0), (90, 0)].map { Direction(yaw: $0.0, pitch: $0.1) }
    #expect(faces.allSatisfy { stop($0.yaw, $0.pitch) == $0 })
    #expect(stop(5, 85) == faces[0] && stop(10, -70) == faces[1] && stop(8, 12) == faces[2] && stop(200, 10) == faces[3] && stop(-170, 10) == faces[3] && stop(-75, 15) == faces[4] && stop(100, 20) == faces[5])
    // Back to where it started.
    #expect(stop(5, 55, from: faces[0]) == home && stop(20, 5, from: faces[2]) == faces[2])
}

@Test func portsAreSeenAtAnAngle() throws {
    let moves = try JSONDecoder().decode(Moves.self, from: Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../Resources/Boards/moves.json").standardized))
    for model in Model.all where model.hasPorts {
        for page in Page.board { if let port = model.port(for: page) {
            // Not straight at any face, and the face with the port can be seen.
            let own = model.sides[port.side]!, stops = model.stops(for: page)
            #expect(stops.count == 7 && stops[0] == own, "\(model.id) \(page)")
            // An SSD lies flat on the board, so it doesn’t matter where its slot points.
            guard page != .pcie, let cable = moves.cables[model.id + (port.side == "inside" ? "-inside-" : "-") + page.cable] else { continue }
            let camera = Camera(shot: model.shot(for: page), area: CGSize(width: 820, height: 430))
            #expect(camera.faces(SIMD3(cable.direction[0], cable.direction[1], cable.direction[2])) > 0.3, "\(model.id) \(page)")
        } }
    }
}

@Test func boardTurnsAllTheWay() {
    let start = Direction(yaw: 0, pitch: 60)
    #expect(Stage.pull(start, by: CGSize(width: -900, height: 0)).yaw == 360)
    #expect(Stage.pull(start, by: CGSize(width: 0, height: 500)).pitch == 90 && Stage.pull(start, by: CGSize(width: 0, height: -500)).pitch == -90)
}

@Test func everyPortSaysWhatItCanDo() {
    for model in Model.all {
        for page in Page.board {
            let specs = model.specs(for: page)
            // The battery of a keyboard has no data from Raspberry Pi, only a sentence about it.
            #expect((specs.isEmpty && model.about(page) == nil) != (model.hasPorts && model.has(page)), "\(model.id) \(page)")
            #expect(Set(specs.map(\.name)).count == specs.count)
        }
    }
}

@Test func searchFindsPins() {
    func find(_ text: String) -> [Int] { HeaderPin.all.filter { PinQuery(text: text).match($0) != nil }.map(\.id) }
    #expect(find("gpio 1").isEmpty == false && find("GPIO 17") == [11] && find("gpio17") == [11])
    #expect(find("39") == [39] && find("SDA").contains(3) && find("5 V") == [2, 4] && find("xyz").isEmpty)
}

@Test func everySignalHasAPurpose() {
    #expect(Signals.purpose(of: "MISO", on: .spi) == "Data from the device")
    #expect(Signals.purpose(of: "DPI DE", on: .display) == "Marks the visible pixels")
    #expect(Signals.purpose(of: "DPI D13, DSI 1 TE", on: .display) == "Part of each pixel’s color")
    let header = Model.all[0].header
    for page in [Page.sound, .display, .sd] {
        for job in header.pins.flatMap(\.jobs) where job.page == page {
            #expect(!Signals.purpose(of: job.signals.joined(separator: ", "), on: page).isEmpty, "\(page.rawValue): \(job.signals)")
        }
    }
    for page in [Page.i2c, .spi, .serial] { for wire in page.wires { #expect(!Signals.purpose(of: wire.name, on: page).isEmpty) } }
}

@Test func asksOnlyWhereNothingCanSwitch() {
    for kind in catalog.kinds {
        if ["Port Expander", "Text Display", "Servo Driver"].contains(kind.name) { #expect(!Catalog.addressesWithModel.contains { kind.isAt($0) }, "\(kind.model)") }
        // An ID is of no use at an address that the app never asks.
        if kind.id != nil { #expect(Catalog.addressesWithModel.contains { kind.isAt($0) }, "\(kind.model)") }
    }
    #expect(catalog.device(at: 0x53) { $0 == 0 ? 0xE5 : 0 }.model == "ADXL345")
    #expect(catalog.device(at: 0x29) { $0 == 0xC0 ? 0xEE : 0 }.name == "Distance Sensor")
    #expect(!catalog.device(at: 0x57) { _ in 0xFF }.isRecognized)
}

@Test func findsSignalsAsDiagramsWriteThem() {
    func found(_ search: String) -> [Int] { HeaderPin.all.filter { PinQuery(text: search).match($0) != nil }.map(\.id).sorted() }
    for search in ["SPI1 MISO", "SPI1_MISO", "spi 1 miso"] { #expect(found(search) == [35]) }
    #expect(found("i2c3_sda") == found("I²C 3 SDA") && !found("i2c3_sda").isEmpty)
    #expect(found("GND") == found("Ground") && found("GND").count == 8)
    #expect(found("5V") == [2, 4] && found("3V3") == [1, 17] && found("3.3V") == [1, 17])
    // SPI 2 CE1 has the same letters.
    #expect(found("i2c").count == 18 && found("i2c") == HeaderPin.all.filter { $0.jobs.contains { $0.page == .i2c } }.map(\.id))
    #expect(HeaderPin.contacts.contains { $0.name == "Ethernet_nLED3" && PinQuery(text: "led").match($0) != nil })
    #expect(found("") .count == 40 && found("nonsense").isEmpty)
}

@Test func filtersTellPinsAndGPIOsApart() {
    func found(_ query: PinQuery) -> [Int] { HeaderPin.all.filter { query.match($0) != nil }.map(\.id) }
    #expect(found(PinQuery(text: "7")) == [7, 26])
    for text in ["pin:7", "Pin 7", "pin7", "PIN: 7"] { #expect(found(PinQuery(text: text)) == [7], "\(text)") }
    for text in ["gpio:7", "GPIO 7", "gpio7"] { #expect(found(PinQuery(text: text)) == [26], "\(text)") }
    #expect(found(PinQuery(text: "gpio:2,3,4")) == [3, 5, 7] && found(PinQuery(text: "pin:1, 6 gpio:2")) == [1, 3, 6])
    #expect(found(PinQuery(text: "pin:41")).isEmpty && found(PinQuery(text: "gpio:28")).isEmpty)
    // Until there is a number, it is a word like any other.
    #expect(found(PinQuery(text: "gpio:")).count == 28 && PinFilter.read("GPIO_VREF").isEmpty)
    let pin = PinFilter(kind: .pin, number: 7), gpio = PinFilter(kind: .gpio, number: 7)
    #expect(found(PinQuery(filters: [gpio])) == [26] && found(PinQuery(filters: [pin, gpio])) == [7, 26])
    // More text narrows it down.
    #expect(found(PinQuery(text: "clock", filters: [pin, gpio])) == [7])
    #expect(pin.name == "Pin 7" && gpio.name == "GPIO 7")
}

@Test func showsWhyAPinWasFound() throws {
    func match(_ text: String, _ number: Int) throws -> PinQuery.Match { try #require(PinQuery(text: text).match(HeaderPin.all[number - 1])) }
    func name(_ text: String, _ number: Int) throws -> Substring? { try match(text, number).name.map { HeaderPin.all[number - 1].name[$0] } }
    #expect(try match("7", 7).isNumber && name("7", 7) == nil)
    #expect(try !match("7", 26).isNumber && name("7", 26) == "7")
    #expect(try match("pin:7", 7).isNumber && name("gpio:7", 26) == "GPIO 7")
    #expect(try name("gnd", 6) == "Ground" && name("3v3", 1) == "3.3 V" && name("5v", 2) == "5 V" && name("gro", 6) == "Gro")
    // A signal is only there if the row doesn’t show it already.
    let sda = try match("i2c1_sda", 3)
    #expect(sda.jobs.isEmpty && sda.signals.map { String($0.text[$0.range]) } == ["I²C 1 SDA"])
    let i2c = try match("i2c", 3)
    #expect(i2c.signals.isEmpty && i2c.jobs[.i2c].map { "I²C"[$0] } == "I²C")
    #expect(PinQuery().isEmpty && PinQuery(text: " ").isEmpty && !PinQuery(filters: [PinFilter(kind: .pin, number: 1)]).isEmpty)
}

@Test(arguments: Model.all) func ringsStayOnTheVisiblePartOfAPin(_ model: Model) {
    let header = model.header, area = CGSize(width: 820, height: 260)
    var shot = model.shot(for: .pins)
    for side in model.stops(for: .pins) {
        shot.direction = side
        let camera = Camera(shot: shot, area: area), found = header.found([1: 1, 2: 1], camera)
        #expect(found.count == 2 && found.allSatisfy { $0.reach >= 4 && $0.strength > 0 })
        for (pin, number) in zip(found, [1, 2]) { #expect(pin.tip == camera.place(header.place(number))) }
        // Only one row has its whole length.
        let long = found.map { hypot($0.end.x - $0.tip.x, $0.end.y - $0.tip.y) }, apart = hypot(found[0].tip.x - found[1].tip.x, found[0].tip.y - found[1].tip.y)
        #expect(long.min()! <= apart)
    }
    // Nothing shines through the board.
    shot.direction = Direction(yaw: 0, pitch: header.facing.z > 0 ? -90 : 90)
    #expect(header.found([1: 1], Camera(shot: shot, area: area)).isEmpty)
}

@Test func showsOnlyWhatThePowerSupplySaysItself() {
    let board: [String: Any] = ["Pi5PowerRails": ["EXT5V": ["Microvolts": 5_121_480], "VDD_CORE": ["Microwatts": 1_352_797], "HDMI": ["Microwatts": 128_815]]]
    let official = Ports.power(board, ["Name": "Raspberry Pi 27W USB-C Power Supply", "Current": 5000, "AdapterVoltage": 5000])
    #expect(official.map(\.name) == ["Power Supply", "Rating", "Input Voltage", "Chip Power Usage"])
    #expect(official[0].value == "Raspberry Pi 27W")
    #expect(Ports.power(board, ["Current": 3000, "AdapterVoltage": 5000])[0].value == "USB-C")
    // A PoE HAT, for example. The bootloader only assumes the current.
    let unknown = Ports.power(board, ["Current": 3000])
    #expect(unknown.map(\.name) == ["Power Supply", "Assumed Rating", "Input Voltage", "Chip Power Usage"])
    #expect(unknown[0].value == "Unknown" && unknown[1].value == "3 A")
    #expect(Ports.power([:], nil).map(\.name) == ["Power Supply", "Input Voltage"])
    #expect(Ports.knowsSupply(official) && !Ports.knowsSupply(unknown))
}

@Test func aSelectedPinStandsOut() {
    var scene = Scene3D(model: .pi5, pieces: [:])
    scene.lit = [12, 35, 40]
    #expect([12, 35, 40, 3].map(scene.light) == [1, 1, 1, 0])
    scene.chosen = 35
    #expect([12, 35, 40, 3].map(scene.light) == [0, 1, 0, 0])
    // The pointer still shows which pin it is on.
    scene.hovered = 12
    #expect(scene.light(of: 12) == 0.6 && scene.light(of: 35) == 1)
    // A pin that isn’t on this page changes nothing.
    (scene.chosen, scene.hovered) = (3, nil)
    #expect([12, 35, 40].map(scene.light) == [1, 1, 1])
}

@Test func showsTheRealSpeedOfAnSSD() {
    let drive: [String: Any] = ["Model Number": "XP1000F256G   ", "IOPCIExpressLinkStatus": 0x9013]
    #expect(Ports.pcie([drive]) == [Fact(name: "Drive", value: "XP1000F256G"), Fact(name: "Active Speed", value: "PCIe 3.0, 1 lane")])
    #expect(Ports.pcie([drive, drive]).map(\.name) == ["Drive", "Active Speed", "Drive 2", "Active Speed 2"])
    #expect(Ports.link(36930) == "PCIe 2.0, 4 lanes")
    // No connection, and a slot that is switched off.
    #expect(Ports.link(0) == nil && Ports.link(0xFFFF) == nil)
    #expect(Ports.pcie([["Model Number": "SSD"]]) == [Fact(name: "Drive", value: "SSD")] && Ports.pcie([]).isEmpty)
}

@Test func wiresHaveTheColorsOfTheirCables() {
    func colors(_ page: Page) -> [Int: Wire.Color] {
        Dictionary(uniqueKeysWithValues: page.wires.map { (Model.pi5.header.pin(of: $0)!.id, $0.color!) })
    }
    #expect(colors(.i2c) == [1: .red, 3: .blue, 5: .yellow, 9: .black])
    // Orange is TX of the Debug Probe, so it goes to RX of the board.
    #expect(colors(.serial) == [6: .black, 8: .yellow, 10: .orange])
    #expect(colors(.spi) == [19: .green, 21: .blue, 23: .yellow, 24: .purple, 26: .purple])
    #expect((Page.pwm.wires + Page.clock.wires).allSatisfy { $0.color == nil })
    #expect(Model.pi5.header.pin(1)?.name.contains("3.3") == true && Model.pi5.header.pin(6)?.name == "Ground" && Model.pi5.header.pin(9)?.name == "Ground")
    // The contacts of a module are numbered differently, so only the signals have a place there.
    #expect(Model.cm5.pins(for: .i2c).allSatisfy { $0.gpio != nil })
    // The picture of the header in the documentation of Raspberry Pi has the same groups.
    let kinds = Dictionary(grouping: Page.pins.circles(at: Model.pi5.header), by: \.color).mapValues { $0.map(\.pin) }
    #expect(kinds == [Wire.Color.orange.parts: [1, 17], Wire.Color.red.parts: [2, 4], Wire.Color.black.parts: [6, 9, 14, 20, 25, 30, 34, 39]])
    #expect(Page.pins.circles(at: Model.cm5.header).isEmpty)
    #expect(colors(.sound) == [12: .yellow, 35: .purple, 38: .blue, 40: .green, 39: .black])
    #expect(colors(.sd) == [17: .red, 15: .yellow, 16: .green, 18: .blue, 22: .blue, 37: .blue, 13: .blue, 20: .black])
    // A panel gets eight pins for each color.
    let panel = Dictionary(grouping: Page.display.circles(at: Model.pi5.header), by: \.color).mapValues(\.count)
    #expect(panel == [Wire.Color.red.parts: 8, Wire.Color.green.parts: 8, Wire.Color.blue.parts: 8])
    // Only black needs an edge.
    for color in [Wire.Color.red, .black, .blue, .yellow, .orange, .green, .purple] {
        #expect((Picture.Foot(place: .zero, color: color.parts).edge != color.parts) == (color == .black), "\(color)")
    }
    // Circles lie at the foot of real pins. Contacts have none.
    for model in Model.all { #expect((model.header.foot > 0) == (model.header.length > 0) && model.header.foot < model.header.length || model.id == "cm5", "\(model.id)") }
    #expect(Page.i2c.colors(at: Model.pi5.header).map(\.pin) == [1, 3, 5, 9] && Page.pwm.colors(at: Model.pi5.header).isEmpty)
}
