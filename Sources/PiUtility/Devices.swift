import Foundation
import PinoutKit

/// One kind of device from devices.json.
struct DeviceKind: Codable, Hashable, Sendable {
    struct Identity: Codable, Hashable, Sendable { let register: String, value: String }
    let name: String, model: String, addresses: [String]
    var id: Identity?

    func isAt(_ address: Int) -> Bool { addresses.contains { Self.number($0) == address } }
    static func number(_ text: String) -> Int? { Int(text.dropFirst(text.hasPrefix("0x") ? 2 : 0), radix: 16) }
}

/// A device that answered on I²C.
struct Device: Identifiable, Equatable, Sendable {
    /// The address.
    let id: Int
    /// Kinds that use this address, the most common first. One if the device told its model.
    let matches: [DeviceKind]
    let isRecognized: Bool
    /// What the user said it is.
    var choice: DeviceChoice?

    var address: String { "0x" + String(id, radix: 16, uppercase: true) }
    var name: String { isRecognized ? matches[0].name : choice?.name ?? matches.first?.name ?? "Unknown Device" }
    var model: String? { isRecognized ? matches[0].model : choice?.model }
    var isCertain: Bool { isRecognized || choice != nil }
}

struct DeviceChoice: Codable, Equatable, Sendable { let name: String, model: String? }

/// The list of known devices. Many share an address, so an address alone is only a hint.
struct Catalog: Sendable {
    let kinds: [DeviceKind]

    /// Addresses where the app may ask for the model. Asking means sending the number of a register.
    /// Elsewhere this could switch something: a port expander takes the same byte as new outputs.
    static let addressesWithModel: Set<Int> = [0x18, 0x19, 0x1C, 0x1D, 0x1E, 0x28, 0x29, 0x53, 0x57, 0x68, 0x69, 0x6A, 0x6B, 0x76, 0x77]

    /// The list in the app, plus the user's own from Application Support in the same format.
    static let standard: Catalog = {
        func read(_ file: URL?) -> [DeviceKind] { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([DeviceKind].self, from: $0) } ?? [] }
        return Catalog(kinds: read(ownList) + read(Bundle.main.url(forResource: "devices", withExtension: "json")))
    }()
    static let ownList = URL.applicationSupportDirectory.appending(path: "Pi Utility/devices.json")

    /// Asks every address with a read of one byte. `read` gets the address, and a register to read from.
    func search(_ read: (Int, UInt8?) throws -> UInt8) throws -> [Device] {
        try (0x08...0x77).compactMap { address in
            do { _ = try read(address, nil) } catch PinoutError.noAnswer { return nil }
            return device(at: address) { try? read(address, $0) }
        }
    }

    func device(at address: Int, read: (UInt8) -> UInt8?) -> Device {
        let here = kinds.filter { $0.isAt(address) }
        var answers: [Int: UInt8] = [:], ruledOut: Set<DeviceKind> = []
        if Self.addressesWithModel.contains(address) {
            for kind in here {
                guard let id = kind.id, let register = DeviceKind.number(id.register), let value = DeviceKind.number(id.value) else { continue }
                if answers[register] == nil { answers[register] = read(UInt8(register)) }
                if let answer = answers[register], Int(answer) == value { return Device(id: address, matches: [kind], isRecognized: true) }
                ruledOut.insert(kind)
            }
        }
        return Device(id: address, matches: here.filter { !ruledOut.contains($0) }, isRecognized: false)
    }
}

/// Remembers what the user said about an address.
enum Choices {
    private static let key = "deviceChoices"
    static func all() -> [Int: DeviceChoice] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([Int: DeviceChoice].self, from: data)) ?? [:]
    }
    static func set(_ choice: DeviceChoice?, for address: Int) {
        var choices = all()
        choices[address] = choice
        UserDefaults.standard.set(try? JSONEncoder().encode(choices), forKey: key)
    }
}
