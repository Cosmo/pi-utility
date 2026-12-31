/// One change in plain words, such as “SPI, Off to On” for some boards.
struct StartupStep: Identifiable, Equatable, Sendable {
    let id: String, name: String
    /// Nothing for a section that is new or gone.
    var boards: String?, old: String?
    let new: String

    static func all(from old: StartupState, to new: StartupState, _ all: [StartupSection]) -> [StartupStep] {
        let removed = old.sections.filter { !new.sections.contains($0) }, added = new.sections.filter { !old.sections.contains($0) }
        let settings = StartupSetting.all.flatMap { setting -> [StartupStep] in
            let plain = Plain.of(setting), having = all.filter { $0.settings.contains(setting) }
            let changes = having.map { ($0, plain.state(old.value(setting, on: $0), setting), plain.state(new.value(setting, on: $0), setting)) }.filter { $0.1 != $0.2 }
            var order: [String] = []
            for change in changes where !order.contains(change.1 + " → " + change.2) { order.append(change.1 + " → " + change.2) }
            if order.isEmpty, setting.file == .config, case let (old, new) = (plain.state(old.value(setting, on: .root), setting), plain.state(new.value(setting, on: .root), setting)), old != new {
                return [StartupStep(id: setting.id, name: plain.name, boards: "Models without their own setting", old: old, new: new)]
            }
            return order.map { key in
                let same = changes.filter { $0.1 + " → " + $0.2 == key }
                return StartupStep(id: setting.id + key, name: plain.name, boards: setting.file == .options || same.count == having.count && same.count > 1 ? "All models" : same.map(\.0.name).formatted(.list(type: .and)), old: same[0].1, new: same[0].2)
            }
        }
        // A new section that only holds changed settings is no news of its own.
        let empty = added.filter { section in settings.allSatisfy { !($0.boards ?? "").contains(section.name) } }
        var steps = removed.map { StartupStep(id: $0.id, name: $0.name, new: "Removed") } + empty.map { StartupStep(id: $0.id, name: $0.name, new: "Added") } + settings
        if steps.isEmpty, old.others != new.others { steps = [StartupStep(id: "others", name: "More Settings", new: "Removed")] }
        return steps
    }
}
