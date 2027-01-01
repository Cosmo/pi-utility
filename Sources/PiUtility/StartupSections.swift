import Foundation

/// A part of config.txt that is only for some boards: those of one model, or a single one with its serial number.
struct StartupSection: Identifiable, Hashable, Sendable {
    /// The line that starts it.
    let id: String
    let name: String
    /// The model in the picture. Nothing if only the serial number is known.
    let model: String?
    /// The section of its model, for a single board.
    let family: String?

    /// Boards that Pectin runs on. None of them reads the section of another one.
    static let boards = [StartupSection(id: "[board-type=0x17]", name: "Raspberry Pi 5", model: "pi5", family: nil),
                         StartupSection(id: "[pi500]", name: "Raspberry Pi 500 and 500+", model: "pi500plus", family: nil),
                         StartupSection(id: "[cm5]", name: "Compute Module 5", model: "cm5", family: nil)]
    /// Everything below `[all]`.
    static let all = StartupSection(id: "[all]", name: "All Models", model: nil, family: nil)
    /// Lines above the first section. They are for every board too, but any section can change them.
    static let root = StartupSection(id: "", name: "Without a Section", model: nil, family: nil)
    var isSingle: Bool { id.hasPrefix("[0x") }

    static func board(of model: Model) -> StartupSection { model.id.hasPrefix("cm5") ? boards[2] : model.id.hasPrefix("pi500") ? boards[1] : boards[0] }

    /// One Raspberry Pi. The firmware only looks at the last eight digits.
    static func single(_ serial: String, this: (serial: String, model: Model)?) -> StartupSection? {
        let digits = serial.trimmingCharacters(in: .whitespaces).lowercased().replacing(/^0x/, with: "")
        guard (8...16).contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let end = String(digits.suffix(8)), isThis = this.map { $0.serial.lowercased().suffix(8) == end } ?? false
        return StartupSection(id: "[0x\(end)]", name: isThis ? "This Raspberry Pi" : "Serial Number \(end)", model: isThis ? this!.model.id : nil, family: isThis ? board(of: this!.model).id : nil)
    }

    /// Everything that it can have. Nobody knows the model of a board with only a serial number, so that gets all of it.
    var settings: [StartupSetting] { model.flatMap { Self.known[$0] } ?? StartupSetting.all }
    /// The ports of a Compute Module are on its IO Board.
    private static let known = Dictionary(uniqueKeysWithValues: Model.all.map { ($0.id, StartupSetting.all(for: $0.id == "cm5" ? .cm5io : $0)) })
}

/// The lines of config.txt with the boards that they are for. It only changes lines of the setting that someone changes.
struct StartupConfig {
    private(set) var lines: [String]
    private let newline: String
    var text: String { lines.joined(separator: newline) }
    /// The board that this app runs on.
    let this: (serial: String, model: Model)?

    init(_ text: String, this: (serial: String, model: Model)? = nil) {
        newline = StartupFiles.newline(of: text)
        lines = text.components(separatedBy: newline)
        self.this = this
    }

    // MARK: Reading

    /// `never` is for boards that Pectin doesn’t run on. `partly` depends on something else, such as a pin.
    private enum Scope: Equatable { case all, section(String), never, partly }

    /// Filters of one kind replace each other, those of different kinds all have to be true. The app leaves combined ones alone.
    private var scopes: [Scope] {
        var board = Scope.all, single: String?, isOther = false
        return lines.map { line in
            let line = line.trimmingCharacters(in: .whitespaces).lowercased()
            guard line.hasPrefix("["), line.hasSuffix("]") else { return board == .never ? .never : isOther || single != nil && board != .all ? .partly : single.map(Scope.section) ?? board }
            let filter = line.dropFirst().dropLast()
            switch filter {
            case "all": (board, single, isOther) = (.all, nil, false)
            // All boards that Pectin runs on.
            case "pi5": board = .all
            case "pi500", "board-type=0x19": board = .section("[pi500]")
            case "board-type=0x17", "board-type=23": board = .section("[board-type=0x17]")
            case "cm5": board = .section("[cm5]")
            case _ where filter.hasPrefix("0x"): single = StartupSection.single(String(filter), this: nil)?.id ?? line
            case _ where filter == "none" || filter.hasPrefix("board-type=") || filter.wholeMatch(of: /(pi|cm)\d+[a-z+]*/) != nil: board = ["board-type=0x18", "board-type=0x1a"].contains(filter) ? .partly : .never
            default: isOther = true
            }
            return .never
        }
    }

    /// The sections in the file. Boards come first, in their usual order.
    var sections: [StartupSection] {
        var ids: [String] = []
        // A section can be empty.
        for (index, scope) in scopes.enumerated() {
            let next = scope == .never && isHead(index) ? StartupConfig.scope(after: index, in: self) : scope
            if case .section(let id) = next, !ids.contains(id) { ids.append(id) }
        }
        return StartupSection.boards.filter { ids.contains($0.id) } + ids.compactMap { id in id.hasPrefix("[0x") ? StartupSection.single(String(id.dropFirst(3).dropLast()), this: this) : nil }
    }
    /// Where the first section starts.
    private var rootEnd: Int { lines.indices.first(where: isHead) ?? lines.count }
    var hasSections: Bool { rootEnd < lines.count }
    private func isHead(_ index: Int) -> Bool { let line = lines[index].trimmingCharacters(in: .whitespaces); return line.hasPrefix("[") && line.hasSuffix("]") }
    private static func scope(after index: Int, in config: StartupConfig) -> Scope {
        var start = config
        start.lines = Array(config.lines[...index]) + [""]
        return start.scopes.last!
    }

    private struct Found { let index: Int, scope: Scope, isOn: Bool, value: String }

    /// Each line for one setting, also if it is turned off.
    private func find(_ key: String) -> [Found] {
        // Reading a line takes a while, so first look for a word of it.
        let word = key.split(separator: "=").last.map(String.init) ?? key, names = key == "dtparam=i2c_arm" ? ["i2c"] : key == "dtparam=i2c_arm_baudrate" ? ["i2c"] : key == "dtparam=pciex1" ? ["pciex1", "nvme"] : [word]
        var scopes: [Scope]?
        return lines.enumerated().flatMap { index, line -> [Found] in
            guard names.contains(where: line.contains), let read = StartupFiles.lines(line, of: .config).first, read.kind == .setting || read.kind == .unused else { return [] }
            let all = scopes ?? self.scopes
            scopes = all
            return read.parts.filter { $0.key == key }.map { Found(index: index, scope: all[index], isOn: read.kind == .setting, value: $0.value) }
        }
    }

    /// What a key has on a board. The last line counts.
    func value(_ key: String, on section: StartupSection) -> String? {
        if section == .root { let end = rootEnd; return find(key).last { $0.isOn && $0.index < end }?.value }
        return find(key).last { $0.isOn && ($0.scope == .all || $0.scope == .section(section.id) || $0.scope == section.family.map(Scope.section)) }?.value
    }
    func value(_ setting: StartupSetting, on section: StartupSection) -> String? { setting.isCurve ? value(ofCurve: setting, on: section) : value(setting.id, on: section) }
    /// The usual curve is the same as none.
    private func value(ofCurve setting: StartupSetting, on section: StartupSection) -> String? {
        let found = zip(setting.keys, setting.off ?? []).compactMap { key, off in value(key.key, on: section).map { ($0, off) } }
        return found.allSatisfy { $0 == $1 } ? nil : found[0].0
    }

    struct Other: Equatable, Sendable { let filter: String?, text: String }
    /// Lines that can count for some board, but that the app doesn’t change.
    func others(than settings: [StartupSetting], _ needed: Set<String>) -> [Other] {
        var filter = ""
        return zip(lines, scopes).enumerated().compactMap { index, pair in
            let (line, scope) = pair
            if isHead(index) { filter = line.trimmingCharacters(in: .whitespaces) }
            guard scope != .never, let read = StartupFiles.lines(line, of: .config).first, read.kind == .setting || read.kind == .plain else { return nil }
            if scope == .partly { return isHead(index) ? nil : Other(filter: filter, text: line.trimmingCharacters(in: .whitespaces)) }
            let word = String(line.trimmingCharacters(in: .whitespaces).prefix { $0 != "=" && $0 != " " })
            return needed.contains(word) || read.parts.contains { part in settings.contains { $0.has(part.key) } } ? nil : Other(filter: nil, text: line.trimmingCharacters(in: .whitespaces))
        }
    }

    // MARK: Changing

    /// Whether a single board can be different from its model. An overlay that is loaded once can’t be taken back.
    func canTurnOff(_ setting: StartupSetting, on section: StartupSection) -> Bool {
        guard section.isSingle, setting.off == nil else { return true }
        return !setting.keys.contains { key in find(key.key).contains { $0.isOn && $0.scope != .section(section.id) && ($0.scope == .all || $0.scope == section.family.map(Scope.section)) } }
    }

    /// Nothing turns it off. `.root` and `.all` stand alone. Otherwise, `all` has every model, also those that people don’t see, and they keep what they have.
    /// Only an overlay also reaches a single board of the same model, because the firmware can’t take it back.
    mutating func set(_ setting: StartupSetting, to value: String?, on chosen: Set<StartupSection>, among all: [StartupSection]) {
        for (index, key) in setting.keys.enumerated() {
            let value = value.map { setting.isCurve || key.key != setting.id ? key.value : $0 }
            if chosen == [.root] { setRoot(key.key, to: value, joint: setting.joint) } else if chosen == [.all] { setAll(key.key, to: value, off: setting.off?[index], joint: setting.joint, among: all) } else {
                set(key.key, to: value, off: setting.off?[index], joint: setting.joint, on: chosen, among: all)
            }
        }
    }

    private mutating func set(_ key: String, to value: String?, off: String?, joint: String, on chosen: Set<StartupSection>, among all: [StartupSection]) {
        let goals = all.map { chosen.contains($0) ? value : self.value(key, on: $0) }
        guard zip(all, goals).contains(where: { self.value(key, on: $0) != $1 }) else { return }
        separate(key)
        let boards = zip(all, goals).filter { !$0.0.isSingle }, singles = zip(all, goals).filter(\.0.isSingle)
        if boards.contains(where: { self.value(key, on: $0) != $1 }) {
            // What can’t be taken back must not come from a line for everyone.
            let keepsApart = off == nil && singles.contains { single in single.1 != value && !boards.contains { $0.0.id == single.0.family && $0.1 == value } }
            setBoards(key, joint, boards.map { ($0, $1) }, keepsApart: keepsApart)
        }
        setSingles(key, singles, off: off, joint: joint)
    }

    /// Their own lines come after those of all others.
    private mutating func setSingles(_ key: String, _ singles: [(StartupSection, String?)], off: String?, joint: String) {
        for (section, goal) in singles where self.value(key, on: section) != goal {
            for one in find(key) where one.isOn && one.scope == .section(section.id) { turnOff(one.index) }
            guard self.value(key, on: section) != goal, let new = goal ?? off else { continue }
            write(line(key, joint, new), key, in: section)
            if self.value(key, on: section) != new {
                // Another line below counts more, so this one goes to the end.
                for one in find(key) where one.isOn && one.scope == .section(section.id) { turnOff(one.index) }
                append(section.id, line(key, joint, new))
            }
        }
    }

    /// Every model gets it, also those that had something else. A single board keeps a line of its own.
    private mutating func setAll(_ key: String, to value: String?, off: String?, joint: String, among all: [StartupSection]) {
        let own = find(key).filter(\.isOn), singles = all.filter(\.isSingle).map { section in (section, own.contains { $0.scope == .section(section.id) } ? self.value(key, on: section) : value) }
        guard StartupSection.boards.contains(where: { self.value(key, on: $0) != value }) || singles.contains(where: { self.value(key, on: $0.0) != $0.1 }) else { return }
        separate(key)
        let end = rootEnd, models = StartupSection.boards.map { Scope.section($0.id) }
        for one in find(key) where one.isOn && one.value != value && (models.contains(one.scope) || value == nil && one.scope == .all) { turnOff(one.index) }
        if let value {
            let here = find(key).filter { $0.scope == .all && $0.index > end }, new = line(key, joint, value)
            if let one = here.last(where: \.isOn) ?? here.last { replace(one, new) } else { insertForAll(new) }
        }
        setSingles(key, singles, off: off, joint: joint)
    }

    /// Only the lines above the first section.
    private mutating func setRoot(_ key: String, to value: String?, joint: String) {
        guard self.value(key, on: .root) != value else { return }
        separate(key, before: rootEnd)
        let end = rootEnd, here = find(key).filter { $0.index < end }
        guard let value else { return here.filter(\.isOn).forEach { turnOff($0.index) } }
        let new = line(key, joint, value)
        if let one = here.last(where: \.isOn) ?? here.last { return replace(one, new) }
        let isEmpty = lines[..<end].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }, place = isEmpty ? 0 : self.end(before: end)
        // A remark belongs to the lines right below it.
        lines.insert(contentsOf: (place > 0 && isRemark(place - 1) ? [""] : []) + [new] + (place == end ? [""] : []), at: place)
    }

    private mutating func setBoards(_ key: String, _ joint: String, _ goals: [(section: StartupSection, value: String?)], keepsApart: Bool) {
        let here = find(key), all = here.filter { $0.scope == .all }, own = here.filter { one in goals.contains { one.scope == .section($0.section.id) } }
        if !keepsApart, let same = goals[0].value, goals.allSatisfy({ $0.value == same }), let one = all.last(where: \.isOn) {
            // There is a line for everyone already.
            for one in own where one.isOn && one.value != same { turnOff(one.index) }
            return replace(one, line(key, joint, same))
        }
        for one in all where one.isOn { turnOff(one.index) }
        for (section, goal) in goals {
            if let goal { write(line(key, joint, goal), key, in: section) } else { for one in find(key) where one.isOn && one.scope == .section(section.id) { turnOff(one.index) } }
        }
    }

    private func line(_ key: String, _ joint: String, _ value: String) -> String { value.isEmpty ? key : key + joint + value }
    /// A `#` in front keeps the line for later.
    private mutating func turnOff(_ index: Int) { lines[index] = "#" + lines[index] }
    private mutating func replace(_ one: Found, _ line: String) {
        let value = StartupFiles.lines(line, of: .config).first?.parts.first?.value
        if one.isOn, one.value == value { return }
        // A card can have options, such as the pin of its amplifier.
        if !one.isOn, one.value == value, line.hasPrefix("dtoverlay="), StartupFiles.soundCards[one.value] != nil {
            let old = lines[one.index], indent = old.prefix { $0 == " " || $0 == "\t" }
            lines[one.index] = String(indent) + old.dropFirst(indent.count).drop { $0 == "#" || $0 == " " }
            return
        }
        lines[one.index] = String(lines[one.index].prefix { $0 == " " || $0 == "\t" }) + line
    }

    /// A line with several parameters of the board gets one line for each of them.
    private mutating func separate(_ key: String, before end: Int = .max) {
        for index in Set(find(key).map(\.index)).sorted(by: >) where index < end {
            let line = lines[index], text = line.trimmingCharacters(in: .whitespaces)
            guard line.contains(","), let start = line.range(of: "dtparam="), text.hasPrefix("dtparam=") || text.hasPrefix("#") else { continue }
            let pieces = line[start.upperBound...].split(separator: ",")
            if pieces.count > 1 { lines.replaceSubrange(index...index, with: pieces.map { String(line[..<start.upperBound] + $0) }) }
        }
    }

    /// Uses the line that is there already. A new one comes last in the section.
    private mutating func write(_ line: String, _ key: String, in section: StartupSection) {
        let own = find(key).filter { $0.scope == .section(section.id) }
        if let one = own.last(where: \.isOn) ?? own.last { return replace(one, line) }
        guard let last = scopes.lastIndex(of: .section(section.id)) ?? lines.indices.last(where: { isHead($0) && Self.scope(after: $0, in: self) == .section(section.id) }) else { return append(section.id, line) }
        lines.insert(line, at: end(before: last + 1))
    }

    /// Remarks right above the next section belong to that, and empty lines stay between them.
    private func end(before index: Int) -> Int {
        var end = index
        if index < lines.count { while end > 0, isRemark(end - 1) { end -= 1 } }
        while end > 0, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        // Without an empty line, nobody knows whose remarks they are.
        return end == 0 || isHead(end - 1) && end < index && isRemark(end) ? index : end
    }
    private func isRemark(_ index: Int) -> Bool { StartupFiles.lines(lines[index], of: .config).first?.kind == .note }

    private mutating func append(_ head: String, _ line: String?, isLast: Bool = false) {
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        if head != "[all]" {
            // After a section of another kind, both would have to be true.
            var next = self
            next.lines.append(head)
            if Self.scope(after: lines.count, in: next) != .section(head) { lines += (lines.isEmpty ? [] : [""]) + ["[all]"] }
        }
        lines += (lines.isEmpty ? [] : [""]) + [head] + (line.map { [$0] } ?? []) + (isLast ? [""] : ["", "[all]", ""])
    }

    /// Below `[all]`, but before the sections of single boards, because the last line counts.
    private mutating func insertForAll(_ line: String) {
        func isAll(before index: Int) -> Bool { lines[..<index].indices.last(where: isHead).map { lines[$0].trimmingCharacters(in: .whitespaces).lowercased() == "[all]" } ?? false }
        guard let first = lines.indices.first(where: { isHead($0) && lines[$0].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("[0x") }) else {
            guard isAll(before: lines.count) else { return append("[all]", line, isLast: true) }
            // A remark belongs to the lines right below it.
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            let block = lines.indices.reversed().prefix { !lines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
            lines += (block.contains { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("#") } ? [""] : []) + [line, ""]
            return
        }
        let place = end(before: first)
        lines.insert(contentsOf: isAll(before: place) ? [line] + (place == first ? [""] : []) : ["", "[all]", line] + (place == first ? [""] : []), at: place)
    }

    // MARK: Sections

    mutating func add(_ section: StartupSection) { if !sections.contains(where: { $0.id == section.id }) { append(section.id, nil) } }

    /// Takes its lines and the remarks right above it away.
    mutating func remove(_ section: StartupSection) {
        let heads = lines.indices.filter(isHead)
        for head in heads.reversed() where Self.scope(after: head, in: self) == .section(section.id) {
            var start = head, end = heads.first { $0 > head } ?? lines.count
            while start > 0, isRemark(start - 1) { start -= 1 }
            if end < lines.count { while end > head + 1, isRemark(end - 1) { end -= 1 } }
            // What follows can be the rest of a combined filter.
            let isLast = !lines.indices.contains(end)
            lines.removeSubrange(start..<end)
            if isLast { lines.append("") }
        }
    }
}
