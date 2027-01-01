import CryptoKit
import Foundation

/// What people changed, and what the chip has.
@MainActor @Observable final class ChipSettings {
    struct Place: Identifiable, Equatable { let id: Int, source: EEPROM.Source; var isOn: Bool }
    struct Change: Identifiable { let id: String, name: String, about: String, old: String?, new: String }
    /// What applying needs from outside.
    struct World {
        var source = EEPROMUpdate.source
        var store: URL? = EEPROMUpdate.store
        var start = EEPROMUpdate.thisStart
        var memory = UserDefaults.standard
        var folder: @MainActor () -> URL? = { BootVolume.shared.folder }
        var change: @MainActor (@escaping @Sendable (URL) throws(EEPROMUpdate.Problem) -> Void) async throws(EEPROMUpdate.Problem) -> Void = { work async throws(EEPROMUpdate.Problem) in try await BootVolume.shared.change(work) }
    }
    /// Nothing if this is no Raspberry Pi, or its Pectin doesn’t publish the settings.
    static let shared: ChipSettings? = EEPROM.published.flatMap { chip in Ports.model.map { ChipSettings(chip.settings, version: chip.version, model: $0, start: EEPROM.start) } }

    let model: Model, start: EEPROM.Source?
    /// What the chip has now, which stays until the next start.
    private let chip: String
    let version: EEPROMUpdate.Version?
    let world: World
    /// What the chip has, or gets with the next start.
    private(set) var saved: EEPROMText
    private(set) var now: EEPROMText
    /// The version that goes with the saved settings, and the one that people chose.
    private(set) var savedTarget: EEPROMUpdate.Version?
    var target: EEPROMUpdate.Version?
    private(set) var places: [Place] = []
    /// What happens after the last one.
    private(set) var end = EEPROM.Source.restart
    private(set) var state = EEPROMUpdate.State.nothing
    /// The app can’t read it back from the chip.
    private(set) var certificate: Data?
    private(set) var isBusy = false

    init(_ text: String, version: String?, model: Model, start: EEPROM.Source?, world: World = World()) {
        (chip, self.version, self.model, self.start, self.world) = (text, version.flatMap(EEPROMUpdate.Version.init), model, start, world)
        let read = EEPROMText(text, model: model.id)
        (saved, now) = (read, read)
        state = EEPROMUpdate.state(of: record, settings: text, version: self.version, start: world.start)
        (savedTarget, target) = (self.version, self.version)
        if case .waiting(let text) = state { saved = EEPROMText(text, model: model.id); now = saved; if let other = record?.version { (savedTarget, target) = (other, other) } }
        readOrder()
    }

    func value(_ setting: ChipSetting) -> String { now[setting.key] ?? setting.standard(model.id) }
    func set(_ setting: ChipSetting, to value: String) { now[setting.key] = value == setting.standard(model.id) ? nil : value }
    func isOn(_ key: String) -> Bool { ChipSetting.groups.lazy.flatMap(\.settings).first { $0.key == key }.map { value($0) == "1" } ?? false }

    func use(certificate new: Data?) {
        certificate = new
        now["HTTP_CACERT_HASH"] = new.map(EEPROMImage.checksum)
    }

    // MARK: Boot order

    private func readOrder() {
        let order = EEPROM.order(Int((now["BOOT_ORDER"] ?? "0xf41").lowercased().trimmingPrefix("0x"), radix: 16) ?? 0xF41)
        end = order.last == .stop ? .stop : .restart
        let on = order.filter { $0 != .stop && $0 != .restart }
        let all: [EEPROM.Source] = [.card, .nvme, .usb, .network, .http, .rpiboot].filter { $0 != .nvme || model.has(.pcie) }
        places = (on.map { ($0, true) } + all.filter { !on.contains($0) }.map { ($0, false) }).enumerated().map { Place(id: $0.offset, source: $0.element.0, isOn: $0.element.1) }
    }
    private func writeOrder() {
        now["BOOT_ORDER"] = "0x" + String(end.rawValue, radix: 16) + places.filter(\.isOn).reversed().map { String($0.source.rawValue, radix: 16) }.joined()
        if EEPROM.order(Int(now["BOOT_ORDER"]!.dropFirst(2), radix: 16)!) == EEPROM.order(Int((saved["BOOT_ORDER"] ?? "0xf41").lowercased().trimmingPrefix("0x"), radix: 16) ?? 0) { now["BOOT_ORDER"] = saved["BOOT_ORDER"] }
    }
    func move(_ from: Int, to goal: Int) { places.move(fromOffsets: [from], toOffset: goal > from ? goal + 1 : goal); writeOrder() }
    func turn(_ place: Place, on: Bool) { if let index = places.firstIndex(where: { $0.id == place.id }) { places[index].isOn = on; writeOrder() } }
    func finish(with new: EEPROM.Source) { end = new; writeOrder() }
    /// The system would not start anymore.
    func isNeeded(_ place: Place) -> Bool { place.isOn && (place.source == start || places.count(where: \.isOn) == 1) }
    /// Waits forever, so nothing after it gets a turn.
    var blocked: String? { places.filter(\.isOn).dropLast().first { $0.source == .rpiboot }.map { _ in "Another Computer has to be last, because it waits forever." } }

    // MARK: Changes

    var isChanged: Bool { now != saved || target != savedTarget }
    var changes: [Change] {
        var all: [Change] = []
        if target != savedTarget, let target { all.append(Change(id: "", name: "Version", about: savedTarget.map { $0.time < target.time } ?? true ? "Newer version" : "Older version", old: savedTarget?.words, new: target.words)) }
        if now["BOOT_ORDER"] != saved["BOOT_ORDER"] { all.append(Change(id: "BOOT_ORDER", name: "Boot Order", about: (places.filter(\.isOn).map(\.source.name) + (end == .stop ? ["then stop"] : [])).joined(separator: ", "), old: nil, new: "")) }
        for group in ChipSetting.groups { for setting in group.settings {
            let old = saved[setting.key] ?? setting.standard(model.id), new = value(setting)
            if old != new { all.append(Change(id: setting.key, name: setting.name, about: group.name, old: setting.word(old), new: setting.word(new))) }
        } }
        return all
    }
    func revert() { (now, target, certificate) = (saved, savedTarget, nil); readOrder() }

    /// What Raspberry Pi writes to the chip. Lines that the app doesn’t change stay.
    func restoreDefaults() {
        for key in ChipSetting.known { now[key] = nil }
        for (key, value) in [("BOOT_UART", "1"), ("BOOT_ORDER", "0xf461"), ("NET_INSTALL_AT_POWER_ON", "1")] { now[key] = value }
        certificate = nil
        // Settings that already had these values keep their lines and their notes.
        if !changes.contains(where: { !$0.id.isEmpty }) { now = saved }
        readOrder()
    }

    // MARK: Applying

    /// Why this chip can’t be changed, or not like this.
    var refusal: String? {
        let lines = chip.split(whereSeparator: \.isNewline).map { $0.filter { !$0.isWhitespace } }
        // Pectin gets no more than 1024 bytes from the chip, and the rest would be lost.
        if chip.utf8.count >= 1000 || chip.hasPrefix("error=") { return "This app can’t read all settings of this EEPROM, so it can’t change them." }
        if lines.contains(where: { $0.hasPrefix("SIGNED_BOOT=") && !$0.hasPrefix("SIGNED_BOOT=0") }) { return "Secure boot is on, so this app can’t change the EEPROM." }
        if lines.contains(where: { $0.hasPrefix("ENABLE_SELF_UPDATE=0") || $0.hasPrefix("FREEZE_VERSION=1") }) { return "This EEPROM only accepts changes from a rescue card." }
        if target == nil { return "Raspberry Pi doesn’t offer this version. To make changes, choose another one in Versions." }
        if now.text.utf8.count >= 1000 { return "These settings are too long for the EEPROM. Shorten or remove some." }
        if let hash = now["HTTP_CACERT_HASH"], hash.lowercased() != certificate.map(EEPROMImage.checksum) { return "Choose your certificate again in Network. The app can’t read it from the EEPROM." }
        return nil
    }
    /// Whether applying needs the internet.
    var needsDownload: Bool { target.map { EEPROMUpdate.stored($0, in: world.store) == nil } ?? true }
    var isOlder: Bool { if let target, let version { target.time < version.time } else { false } }
    var canApply: Bool { isChanged && !isBusy && refusal == nil && blocked == nil && !ChipSetting.groups.flatMap(\.settings).contains { $0.problem(value($0)) != nil } }

    private var record: EEPROMUpdate.Record? {
        get { world.memory.data(forKey: "eepromUpdate").flatMap { try? JSONDecoder().decode(EEPROMUpdate.Record.self, from: $0) } }
        set { world.memory.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "eepromUpdate") }
    }

    func apply() async throws(EEPROMUpdate.Problem) {
        guard canApply, let target else { return }
        // Back to what the chip has.
        if EEPROMUpdate.isSame(now.text, chip), target == version { return try await cancel() }
        isBusy = true
        defer { isBusy = false }
        let goal = now, data = try EEPROMUpdate.add(goal.text, certificate: certificate, to: await EEPROMUpdate.software(target, from: world.source, store: world.store)), date = Date.now
        try await world.change { folder throws(EEPROMUpdate.Problem) in try EEPROMUpdate.write(data, at: date, to: folder) }
        record = .init(settings: goal.text, checksum: EEPROMImage.checksum(of: data), start: world.start, version: target)
        (saved, savedTarget, state) = (goal, target, .waiting(goal.text))
    }

    /// Takes the files away again. Until the restart, nothing has happened to the chip.
    func cancel() async throws(EEPROMUpdate.Problem) {
        isBusy = true
        defer { isBusy = false }
        try await world.change { folder throws(EEPROMUpdate.Problem) in try EEPROMUpdate.remove(from: folder) }
        forget()
    }
    private func forget() {
        record = nil
        (state, saved, savedTarget) = (.nothing, EEPROMText(chip, model: model.id), version)
        revert()
    }

    /// The chip didn’t take the changes. They go back on the page, or away.
    func finishFailure(tryAgain: Bool) {
        guard case .failed(let text) = state else { return }
        let other = record?.version
        forget()
        if tryAgain { now = EEPROMText(text, model: model.id); if let other { target = other }; readOrder() }
    }

    /// Other apps can change the volume too, and the chip leaves the files there.
    func check() async {
        guard !isBusy, let record, let folder = world.folder() else { return }
        let isOurs = EEPROMUpdate.waiting(in: folder) == record.checksum
        switch state {
        case .waiting: if !isOurs { let (old, other, isOld) = (now, target, !isChanged); forget(); if !isOld { (now, target) = (old, other); readOrder() } }
        case .nothing, .failed:
            if isOurs { guard (try? await world.change { folder throws(EEPROMUpdate.Problem) in try EEPROMUpdate.remove(from: folder) }) != nil else { return } }
            if state == .nothing { self.record = nil }
        }
    }
}
