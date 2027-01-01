import Observation
import PinoutKit

/// What the app reads from the header of this Raspberry Pi. It never changes a pin.
@MainActor @Observable final class HeaderStatus {
    private(set) var devices: [Device]?
    private(set) var problem: PinoutError?
    private(set) var isSearching = false
    /// What each GPIO does, or nothing if this Mac has no header.
    private(set) var pins: [Int: PinUse] = [:]

    /// What the ports report. Nothing for a page means that this Mac is not a Raspberry Pi.
    private(set) var facts: [Page: [Fact]] = [:]

    /// Which ports have something in them.
    private(set) var uses: [Page: Use] = [:]

    func updateFacts(for page: Page) {
        facts[page] = Ports.facts(for: page)
        let use = Ports.use(of: page, facts[page])
        if uses[page] != use { uses[page] = use }
    }

    /// Whether each GPIO is high. Apart from `pins`, so that a busy pin redraws only its own text.
    private(set) var levels: [Int: Bool] = [:]

    /// Jobs of the header that are turned off in config.txt.
    private(set) var off: Set<Page> = []

    func updateJobs() {
        let now = Set(Ports.drivers.keys.filter { Ports.isOff($0) })
        if now != off { off = now }
    }

    func updatePins() {
        let header = (try? Header.pins()) ?? []
        // A pin that switches by itself has no level that means anything.
        let level = Dictionary(uniqueKeysWithValues: header.filter { !$0.isPulsing && !$0.isClock }.compactMap { pin in pin.isHigh.map { (pin.gpio, $0) } })
        if level != levels { levels = level }
        let now = Dictionary(uniqueKeysWithValues: header.map { ($0.gpio, PinUse($0)) })
        // Only a real change may redraw the board.
        if now != pins { pins = now }
    }

    func searchDevices() async {
        guard !isSearching else { return }
        isSearching = true
        let result = await Self.search()
        isSearching = false
        switch result {
        case .success(let found):
            let choices = Choices.all()
            devices = found.map { var device = $0; device.choice = choices[$0.id]; return device }
            problem = nil
        case .failure(let error): (devices, problem) = (nil, error)
        }
    }

    func choose(_ choice: DeviceChoice?, for address: Int) {
        Choices.set(choice, for: address)
        if let index = devices?.firstIndex(where: { $0.id == address }) { devices?[index].choice = choice }
    }

    @concurrent private nonisolated static func search() async -> Result<[Device], PinoutError> {
        do {
            return .success(try Catalog.standard.search { address, register in
                let bus = try I2C(address), bytes = try register.map { try bus.read(1, from: $0) } ?? bus.read(1)
                return bytes.first ?? 0
            })
        } catch { return .failure(error as? PinoutError ?? .driver(-1)) }
    }
}
