import Foundation
import Testing
@testable import PiUtility

@Suite struct SectionsTests {
    static let this = (serial: "a1b2c3d4e5f60718", model: Model.pi5)
    static let files = [StartupTests.config, "", "[all]\ndtparam=spi=on,i2c=on\n", "dtparam=spi=on\n# mine\n", "[pi500]\ndtparam=spi=on\n", "[cm5]\n# x\nhdmi_force_hotplug=1",
                        "[0xe5f60718]\ndtparam=pciex1_gen=1\n[all]\ndtparam=pciex1_gen=2\n#dtoverlay=dwc2,dr_mode=host\n", "[pi5]\r\ndtoverlay=dwc2\r\n[gpio4=1]\r\ndtparam=spi=on\r\n[all]\r\n", "[none]\ndtparam=spi=on\n[pi4]\narm_boost=1\n[cm5]\n[0x11112222]\ndtparam=spi=on"]
    static let keys = ["dtparam=spi", "dtparam=uart0_console", "dtparam=pciex1_gen", "dtoverlay=dwc2", "dtparam=fan_temp0…3"]
    static let single = StartupSection.single("0xE5F60718", this: this)!, other = StartupSection.single("11112222", this: this)!

    private static func setting(_ id: String) -> StartupSetting { StartupSetting.all.first { $0.id == id }! }

    /// Several changes in a row, for any boards: only those change, and all other lines stay as they are.
    @Test(arguments: files.indices, keys) func onlyChosenBoardsChange(number: Int, key: String) {
        let setting = Self.setting(key), values = [setting.value, ["dtparam=pciex1_gen": "1", "dtoverlay=dwc2": "host"][key] ?? setting.value]
        func others(_ config: StartupConfig) -> [String] { config.lines.flatMap { line -> [String] in
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.lowercased() == "[all]" || StartupSection.boards.contains(where: { $0.id == text }) || text.hasPrefix("[0x") { return [] }
            let parts = StartupFiles.lines(text, of: .config).first?.parts ?? []
            return parts.contains { setting.has($0.key) } ? parts.filter { !setting.has($0.key) }.map(\.key) : parts.isEmpty ? [text] : parts.map(\.key)
        } }
        var seed = UInt64(number * 100 + key.count)
        func next(_ count: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % count }
        for _ in 0..<(number == 0 ? 6 : 25) {
            var config = StartupConfig(Self.files[number], this: Self.this)
            for section in StartupSection.boards + [Self.single, Self.other] where next(3) > 0 { config.add(section) }
            let shown = config.sections
            guard !shown.isEmpty else { continue }
            for _ in 0..<4 {
                let all = StartupSection.boards + shown.filter(\.isSingle), old = config, value = next(3) == 0 ? nil : values[next(2)], chosen = Set(shown.filter { _ in next(2) == 0 }.filter { value != nil || config.canTurnOff(setting, on: $0) })
                config.set(setting, to: value, on: chosen, among: all)
                // Models without a section keep what they have too.
                for section in all {
                    func read(_ config: StartupConfig) -> [String?] { zip(setting.keys, setting.off?.map(Optional.some) ?? [nil]).map { config.value($0.key, on: section) ?? $1 } }
                    let goal = chosen.contains(section) ? value.map { value in setting.keys.map { setting.isCurve || $0.key != setting.id ? $0.value : value } } ?? setting.off ?? [nil] : read(old)
                    // An overlay of the model can’t be taken back for one board.
                    let follows = setting.off == nil && section.family.map { id in chosen.contains { $0.id == id } } ?? false
                    if read(config) != goal, !follows { Issue.record("\(section.name), \(value ?? "off") for \(chosen.map(\.name))\n\(old.text)\n→\n\(config.text)"); return }
                }
                if others(old) != others(config) { Issue.record("other lines\n\(old.text)\n→\n\(config.text)"); return }
                if config.text.contains("\r\n") != Self.files[number].contains("\r\n") { Issue.record("ends of lines"); return }
                // Nothing left to do.
                var again = config
                again.set(setting, to: value, on: chosen, among: all)
                #expect(again.text == config.text)
            }
        }
    }

    @Test func usesTheLinesOfPectin() {
        var config = StartupConfig(StartupTests.config, this: Self.this)
        #expect(config.sections == StartupSection.boards)
        config.set(Self.setting("dtparam=spi"), to: "on", on: [StartupSection.boards[0], StartupSection.boards[1]], among: config.sections)
        let gone = StartupTests.config.components(separatedBy: "\n").difference(from: config.lines)
        #expect(gone.count <= 2)
        #expect(!config.text.contains("[all]\ndtparam=spi"))
    }

    /// Whatever a file ends with, a new section counts for its board, and only for that.
    @Test(arguments: ["", "a=1", "[pi500]\n", "[cm5]\na=1\n", "[none]\n", "[gpio4=1]\na=1\n", "[0x11112222]\na=1\n", "[all]\n[pi4]\n[0x11112222]"]) func newSectionsCount(text: String) {
        for section in StartupSection.boards + [Self.single] {
            var config = StartupConfig(text, this: Self.this)
            let spi = Self.setting("dtparam=spi"), all = StartupSection.boards + [Self.single]
            config.add(section)
            #expect(config.sections.contains(section), "\(config.text)")
            config.set(spi, to: "on", on: [section], among: all)
            for one in all { #expect((config.value(spi, on: one) == "on") == (one == section), "\(one.name)\n\(config.text)") }
        }
    }

    @Test func addsAndRemovesSections() {
        var config = StartupConfig(StartupTests.config, this: Self.this)
        config.add(Self.single)
        #expect(config.sections.last?.name == "This Raspberry Pi")
        #expect(config.text.hasSuffix("\n[0xe5f60718]\n\n[all]\n"))
        config.set(Self.setting("dtparam=spi"), to: nil, on: [Self.single], among: config.sections)
        let pi5 = StartupConfig(StartupTests.config).value(Self.setting("dtparam=spi"), on: StartupSection.boards[0])
        #expect(config.text.contains("[0xe5f60718]\ndtparam=spi=off") == (pi5 == "on"))
        config.remove(Self.single)
        #expect(config.sections == StartupSection.boards)
        config.remove(StartupSection.boards[2])
        #expect(config.sections == Array(StartupSection.boards[...1]))
        #expect(!config.text.contains("Compute Module 5\n["))
        // Everything for all boards is still there.
        #expect(config.text.contains("kernel=kernel_2712.img"))
    }

    /// What each selection writes into an empty file, and what is left of a line for everyone.
    @Test(arguments: 1...7) func writesTheRightSections(mask: Int) {
        let boards = StartupSection.boards, spi = Self.setting("dtparam=spi"), chosen = boards.indices.filter { mask >> $0 & 1 == 1 }.map { boards[$0] }, rest = boards.filter { !chosen.contains($0) }
        func text(_ config: StartupConfig) -> [String] { config.lines.filter { !$0.isEmpty } }
        func sections(_ boards: [StartupSection]) -> [String] { boards.flatMap { [$0.id, "dtparam=spi=on", "[all]"] } }
        var config = StartupConfig("")
        config.set(spi, to: "on", on: Set(chosen), among: boards)
        #expect(text(config) == sections(chosen))
        config = StartupConfig("dtparam=spi=on\n")
        config.set(spi, to: nil, on: Set(chosen), among: boards)
        #expect(text(config) == ["#dtparam=spi=on"] + sections(rest))
    }

    /// Without a selection, only lines above the first section change. All Models writes below `[all]`, and counts for every model.
    @Test(arguments: files.indices, keys) func changesEveryModel(number: Int, key: String) {
        let setting = Self.setting(key), start = StartupConfig(Self.files[number], this: Self.this), all = StartupSection.boards + start.sections.filter(\.isSingle)
        func isOwn(_ line: String) -> Bool { StartupFiles.lines(line, of: .config).first?.parts.contains { setting.has($0.key) } ?? false }
        func rest(_ config: StartupConfig) -> [String] { config.lines.filter { !$0.isEmpty && $0 != "[all]" && !$0.hasPrefix("[0x") && !isOwn($0) } }
        func isHead(_ line: String) -> Bool { line.hasPrefix("[") }
        for value in [setting.value, nil, setting.value] {
            var root = start, every = start
            root.set(setting, to: value, on: [.root], among: all)
            #expect(setting.isCurve ? (root.value(setting, on: .root) != nil) == (value != nil) : root.value(setting, on: .root) == value)
            #expect(Array(root.lines.drop { !isHead($0) }) == Array(start.lines.drop { !isHead($0) }))
            every.set(setting, to: value, on: [.all], among: all)
            for board in StartupSection.boards { #expect(setting.isCurve ? (every.value(setting, on: board) != nil) == (value != nil) : every.value(setting, on: board) == value, "\(every.text)") }
            if !Self.files[number].contains("i2c") { #expect(rest(root) == rest(start) && rest(every) == rest(start)) }
            let end = every.lines.firstIndex(where: isHead) ?? every.lines.count, before = start.lines.firstIndex(where: isHead) ?? start.lines.count
            #expect(value == nil || every.lines[..<end].filter(isOwn) == start.lines[..<before].filter(isOwn) || Self.files[number].contains("i2c"))
        }
    }

    @Test func writesForEveryone() {
        let spi = Self.setting("dtparam=spi"), boards = StartupSection.boards
        func after(_ text: String, _ value: String?, _ section: StartupSection, _ all: [StartupSection] = boards) -> String { var config = StartupConfig(text, this: Self.this); config.set(spi, to: value, on: [section], among: all); return config.text }
        #expect(after("", "on", .root) == "dtparam=spi=on\n")
        #expect(after("", "on", .all) == "[all]\ndtparam=spi=on\n")
        #expect(after("a=1\n\n[cm5]\nb=1\n", "on", .root) == "a=1\ndtparam=spi=on\n\n[cm5]\nb=1\n")
        #expect(after("a=1\n\n[cm5]\nb=1\n", "on", .all) == "a=1\n\n[cm5]\nb=1\n\n[all]\ndtparam=spi=on\n")
        #expect(after("[all]\n#dtparam=spi=on\n", "on", .all) == "[all]\ndtparam=spi=on\n")
        #expect(after("dtparam=spi=on\n[cm5]\ndtparam=spi=on\n", nil, .all) == "#dtparam=spi=on\n[cm5]\n#dtparam=spi=on\n")
        #expect(after("dtparam=spi=on\n[cm5]\ndtparam=spi=on\n", nil, .root) == "#dtparam=spi=on\n[cm5]\ndtparam=spi=on\n")
        // A single board keeps its own line, and follows without one.
        let own = StartupConfig(after("[0x11112222]\ndtparam=spi=off\n[0xe5f60718]\na=1\n", "on", .all, boards + [Self.single, Self.other]), this: Self.this)
        #expect(own.value(spi, on: Self.other) == "off" && own.value(spi, on: Self.single) == "on")
    }

    @Test func knowsTheSectionOfEachBoard() {
        #expect(Model.all.map { StartupSection.board(of: $0).id } == ["[board-type=0x17]", "[pi500]", "[pi500]", "[cm5]", "[cm5]"])
    }

    @Test(arguments: Model.all) func hasAPicture(_ model: Model) {
        #expect(FileManager.default.fileExists(atPath: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Models/\(model.id).png").path))
    }

    @Test func readsSerialNumbers() {
        #expect(StartupSection.single("00000000E5F60718", this: Self.this) == Self.single)
        #expect(Self.single.model == "pi5" && Self.other.model == nil)
        for wrong in ["", "1234567", "0x12g45678", "12345678901234567"] { #expect(StartupSection.single(wrong, this: nil) == nil) }
        // Pi OS writes it with zeros in front, the firmware takes both.
        #expect(StartupConfig("[0x00000000e5f60718]\ndtparam=spi=on", this: Self.this).sections == [Self.single])
    }
}
