import AppKit
import SwiftUI
@testable import PiUtility
import Testing

@Suite struct StartupTests {
    static let boards = ["pi5", "pi500", "pi500plus", "cm5", "cm5io"].map { Model.named($0)! }
    /// A copy of the one that Pectin comes with.
    static let config = try! String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Files/config.txt"), encoding: .utf8)
    static let options = "console=serial0,115200 quiet root=PARTUUID=0A1B2C3D-0A1B-2C3D-4E5F-0A1B2C3D4E5F modules-load=snd-dummy\n"

    private func lines(_ text: String, _ file: StartupFile = .config) -> [StartupLine] { StartupFiles.lines(text, of: file) }
    /// What counts, as "key=value name meaning".
    private func active(_ text: String) -> [String] { lines(text).filter { $0.kind != .unused }.flatMap(\.parts).map { "\($0.key)=\($0.value) \($0.name ?? "?"), \($0.meaning ?? "?")" } }

    // MARK: Reading

    /// The page has all of Pectin’s file, or says how much is missing.
    @Test func readsEveryLineOfPectin() {
        for line in lines(Self.config) where line.kind == .setting || line.kind == .unused { #expect(line.parts.allSatisfy { $0.name != nil && $0.meaning != nil }, "\((Self.config as NSString).substring(with: line.range))") }
        #expect(!lines(Self.config).contains { $0.kind == .plain && !(Self.config as NSString).substring(with: $0.range).hasPrefix("initramfs") } || !StartupConfig(Self.config).others(than: StartupSetting.all, Plain.needed).isEmpty)
        #expect(StartupConfig("kernel=a\nhdmi_force_hotplug=1\n[none]\nx=1\n[all]\ndtparam=spi=on\ndtparam=cooling_fan=off\n").others(than: StartupSetting.all, Plain.needed).map(\.text) == ["hdmi_force_hotplug=1", "dtparam=cooling_fan=off"])
        // The page counts what can matter for a board with Pectin, and leaves out other boards.
        #expect(StartupConfig("[pi4]\narm_boost=1\n[gpio4=1]\ndtparam=spi=on\n[all]\n[gpio4=1]\ndtparam=spi=on\n[board-type=0x18]\ndtparam=i2c=on\n").others(than: StartupSetting.all, Plain.needed)
            == [.init(filter: "[gpio4=1]", text: "dtparam=spi=on"), .init(filter: "[board-type=0x18]", text: "dtparam=i2c=on")])
        // Only config.txt has sections, so only its settings are on the page with the boards.
        #expect(Plain.groups.allSatisfy { group in group.ids.allSatisfy { id in StartupSetting.all.contains { $0.id == id && ($0.file == .config) == (group.page == .hardware) } } })
        #expect(Set(Plain.groups.flatMap(\.ids)) == Set(StartupSetting.all.map(\.id)) && StartupSetting.all.allSatisfy { Plain.all[$0.id] != nil })
    }

    /// A warning takes the place of a description, so there has to be one. A description of a value needs a menu.
    @Test func descriptionsStayInPlace() {
        for (id, plain) in Plain.all {
            // What it is good for, and what to know. The real keys only stand below.
            #expect((2...4).contains(plain.info.count) && plain.info.allSatisfy { $0.hasSuffix(".") && $0.count < 260 && !$0.contains("=") && !$0.contains(id) }, "\(id)")
            #expect(plain.warnings.isEmpty || plain.about != nil, "\(id)")
            #expect(Set(plain.hints.keys).isSubset(of: plain.values.keys), "\(id)")
        }
    }

    /// Nothing on the page moves, whatever people choose.
    @Test @MainActor func rowsKeepTheirHeight() async throws {
        let documents = StartupDocuments.shared, boards = StartupSection.boards
        documents.open(try Self.folder(Self.config, Self.options))
        for part in Page.settings {
            let view = NSHostingView(rootView: StartupRows(page: part)), window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 704, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            func page(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(page).first }
            func height() async throws -> Double {
                for _ in 0..<3 { view.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(5)) }
                return try #require(page(view)?.documentView).frame.height
            }
            documents.toggle(.all)
            let start = try await height()
            #expect(start > 100)
            for setting in StartupSetting.all where (setting.file == .config) == (part == .hardware) {
                let choices = StartupFiles.lines(setting.line, of: setting.file).first?.parts.first?.choices ?? []
                for value in [nil, setting.value] + (setting.isSwitch || setting.isCurve ? [] : choices) {
                    documents.set(setting, to: value, on: [.all], nil)
                    #expect(try await height() == start, "\(setting.id) \(value ?? "off")")
                    // Boards that differ get a remark at the right.
                    documents.set(setting, to: value == nil ? setting.value : nil, on: [boards[1]], nil)
                    #expect(try await height() == start, "\(setting.id) \(value ?? "off"), other on one")
                }
            }
            documents.toggle(.all)
        }
    }

    @Test func explainsValues() {
        #expect(active("dtparam=fan_temp0=50000,fan_temp0_hyst=5000,fan_temp0_speed=75\ndtparam=rtc_bbat_vchg=3000000\ndtparam=spi\narm_freq=2600\ndtoverlay=dwc2")
            == ["dtparam=fan_temp0=50000 Fan Level 1, From 50 °C", "dtparam=fan_temp0_hyst=5000 Fan Level 1 Margin, 5 °C", "dtparam=fan_temp0_speed=75 Fan Level 1 Speed, " + (0.29).formatted(.percent),
                "dtparam=rtc_bbat_vchg=3000000 Clock Battery Charging, 3 V", "dtparam=spi=on SPI on the Header, On", "arm_freq=2600 Processor Speed, \((2.6).formatted()) GHz", "dtoverlay=dwc2=otg USB-C Port, Connects to a Computer"])
        let words = lines(Self.options, .options)[0].parts
        #expect(words.map(\.name) == ["Messages on the Serial Port", "Startup Messages", "Startup Partition", "Additional Drivers"] && words[3].choices.contains(words[3].value))
    }

    /// Every value that people can choose says what it does, and nothing is explained that nobody can choose.
    @Test func everyChoiceIsExplained() {
        let known = StartupFiles.parameters.keys.map { "dtparam=" + $0 + "=on" } + StartupFiles.settings.keys.map { $0 + "=1" } + ["dtoverlay=dwc2", "dtoverlay=max98357a"]
        let parts = known.flatMap { lines($0)[0].parts } + lines("modules-load=snd-dummy", .options)[0].parts
        for part in parts where !part.choices.isEmpty {
            let guide = StartupGuide.all[part.key]
            for value in part.choices { #expect(guide?.about(value) != nil, "\(part.key)=\(value)") }
            #expect(guide?.values.keys.allSatisfy { part.choices.contains($0) || ["on", "off"].contains($0) } == true, "\(part.key)")
            if let standard = guide?.standard { #expect(part.choices.contains { guide!.isStandard($0) }, "\(part.key) \(standard)") }
        }
        for item in Self.boards.flatMap({ StartupSetting.all(for: $0) }) {
            #expect(StartupGuide.all[item.id] != nil, "\(item.id)")
        }
        for (key, guide) in StartupGuide.all { for text in guide.values.values { #expect(!text.hasSuffix(".") && text.count < 62, "\(key): \(text)") } }
        let guide = StartupGuide.all["usb_max_current_enable"]!
        #expect(guide.about("1") == guide.about("on") && guide.isStandard("0") && guide.isStandard("off") && !guide.isStandard("1") && guide.about("x") == nil)
        let speed = StartupGuide.all["dtparam=pciex1_gen"]!
        #expect(["1", "2", "3"].filter(speed.isStandard) == ["2"] && speed.about("4") == nil)
    }

    // MARK: Files

    private static func folder(_ config: String?, _ options: String?) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "startup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for (name, text) in [("config.txt", config), ("cmdline.txt", options)] { try text.map { try Data($0.utf8).write(to: folder.appending(path: name)) } }
        return folder
    }
    @MainActor private static func open(_ config: String?, _ options: String? = StartupTests.options) throws -> StartupDocuments {
        let folder = try folder(config, options), documents = StartupDocuments(this: SectionsTests.this)
        defer { try? FileManager.default.removeItem(at: folder) }
        documents.open(folder)
        return documents
    }
    private static func setting(_ id: String) -> StartupSetting { StartupSetting.all.first { $0.id == id }! }

    @Test func filesStayByteForByte() {
        for data in [Data(Self.config.utf8), Data(Self.config.replacing("\n", with: "\r\n").utf8), Data([0x23, 0xE4, 0xF6, 0x0A, 0x61]), Data("# “quotes” – ü 🍓\n\n\t x=1  \n".utf8), Data([0xEF, 0xBB, 0xBF]) + Data("a=1".utf8), Data()] {
            var file = StartupDocument(.config, data)
            #expect(file.data == data && !file.isChanged)
            file.text = StartupConfig(file.text).text
            #expect(file.data == data)
            file.text += "b=2\n"
            #expect(file.isChanged && file.originalData == data && file.data == data + Data("b=2\n".utf8))
        }
    }

    /// Everything that people can turn on and off again leaves the files as they were.
    @Test @MainActor func turningOffBringsTheFileBack() throws {
        let documents = try Self.open(Self.config)
        documents.shown.forEach { if !documents.chosen.contains($0.id) { documents.toggle($0) } }
        #expect(documents.shown == StartupSection.boards && documents.selection.count == 3)
        for setting in StartupSetting.all {
            let before = documents.shown.map { documents.state.value(setting, on: $0) }
            for value in [setting.value, nil] { documents.set(setting, to: value, on: Set(documents.selection), nil) }
            if before.allSatisfy({ !Plain.isOn($0, setting) }) { #expect(!documents.isChanged && documents.changes.isEmpty, "\(setting.id)") }
            documents.shown.indices.forEach { documents.set(setting, to: before[$0], on: [documents.shown[$0]], nil) }
            #expect(!documents.isChanged, "\(setting.id) \(documents.changes)")
        }
    }

    @Test @MainActor func tellsWhatIsDifferent() throws {
        let documents = try Self.open("[board-type=0x17]\ndtparam=spi=on\n[pi500]\n[cm5]\n[all]\n"), boards = StartupSection.boards
        documents.set(Self.setting("dtparam=spi"), to: "on", on: [boards[1]], nil)
        #expect(documents.changes.map { [$0.name, $0.boards ?? "", $0.old ?? "", $0.new] } == [["SPI", "Raspberry Pi 500 and 500+", "Off", "On"]])
        documents.set(Self.setting("quiet"), to: nil, on: [], nil)
        documents.set(Self.setting("dtparam=pciex1_gen"), to: "3", on: Set(boards), nil)
        #expect(documents.changes.map { $0.name + ": " + ($0.boards ?? "") } == ["SPI: Raspberry Pi 500 and 500+", "PCIe Speed Limit: All models", "Send Only Important Messages: All models"], "\(documents.changes)")
        documents.remove(boards[2], nil)
        #expect(documents.changes.first?.name == "Compute Module 5" && documents.changes.first?.new == "Removed" && documents.shown == Array(boards[...1]))
        // A board that shares a change of its model is part of that change.
        documents.add(try #require(documents.missing.last), nil)
        #expect(documents.changes.contains { $0.boards?.contains("This Raspberry Pi") ?? false })
        let new = try Self.open("[pi500]\n")
        new.add(try #require(new.missing.last), nil)
        #expect(new.shown.last?.name == "This Raspberry Pi" && new.selection == [new.shown.last!] && new.changes.map(\.new) == ["Added"])
        new.remove(try #require(new.shown.last), nil)
        #expect(new.changes.isEmpty && !new.isChanged)
    }

    @Test @MainActor func undoBringsEverythingBack() throws {
        let documents = try Self.open(Self.config), undo = UndoManager()
        undo.groupsByEvent = false
        func step(_ action: () -> Void) { undo.beginUndoGrouping(); action(); undo.endUndoGrouping() }
        step { documents.set(Self.setting("dtparam=spi"), to: "on", on: Set(documents.shown), undo) }
        step { documents.set(Self.setting("-v"), to: "", on: [], undo) }
        step { documents.remove(documents.shown[1], undo) }
        let end = documents.files, steps = documents.changes.count
        #expect(documents.shown.count == 2 && steps == 3)
        for _ in 0..<3 { undo.undo() }
        #expect(!documents.isChanged && documents.shown.count == 3)
        for _ in 0..<3 { undo.redo() }
        #expect(documents.files == end && documents.changes.count == steps)
    }

    /// Lines above the first section are for every model, so a file with nothing else starts there.
    @Test @MainActor func startsWithTheRightBoards() throws {
        let documents = try Self.open("dtparam=spi=on\n"), boards = StartupSection.boards, spi = Self.setting("dtparam=spi")
        #expect(documents.shown == boards && documents.target == .root && documents.missing.map(\.id) == [SectionsTests.single.id])
        documents.show(.cm5)
        #expect(documents.shown == boards && documents.selection == [.root])
        documents.set(spi, to: nil, on: [.root], nil)
        #expect(documents.files[0].text == "#dtparam=spi=on\n" && documents.changes.map(\.boards) == ["All models"])
        documents.set(spi, to: "on", on: [.root], nil)
        #expect(!documents.isChanged)
        // A model that people took off the page keeps what it has.
        documents.remove(boards[2], nil)
        #expect(documents.shown == Array(boards[...1]) && !documents.isChanged)
        documents.set(spi, to: nil, on: Set(documents.shown), nil)
        #expect(documents.files[0].text == "#dtparam=spi=on\n\n[cm5]\ndtparam=spi=on\n\n[all]\n" && documents.shown == boards)
        #expect(try Self.open("[all]\ndtparam=spi=on\n").target == .all)
    }

    /// People change settings of the startup volume, and then want them in a folder instead.
    @Test @MainActor func anEmptyFolderTakesTheChanges() throws {
        let start = try Self.folder(Self.config, Self.options), empty = try Self.folder(nil, nil), other = try Self.folder("a=1\n", nil), before = StartupDocuments.read(start)
        let documents = StartupDocuments(this: SectionsTests.this), spi = Self.setting("dtparam=spi")
        documents.open(start)
        for section in documents.shown { documents.remove(section, nil) }
        documents.set(spi, to: "on", on: [.all], nil)
        let new = documents.files.map(\.data)
        // Nothing is lost there, so there is no question.
        #expect(!documents.loses(to: empty) && documents.loses(to: other) && documents.loses(to: nil))
        documents.open(empty)
        #expect(documents.folder == empty && documents.isNew && documents.files.map(\.data) == new)
        try documents.create()
        #expect(StartupDocuments.read(empty)[.config] == new[0] && StartupDocuments.read(start) == before)
        #expect(!documents.isChanged && !documents.loses(to: nil) && !documents.loses(to: other))
    }

    @Test @MainActor func selectsBoards() throws {
        let documents = try Self.open("[pi500]\ndtparam=spi=on\n[cm5]\ndtparam=spi=on\n[board-type=0x17]\ndtparam=spi=on\n"), boards = StartupSection.boards, spi = Self.setting("dtparam=spi")
        #expect(documents.selection == [boards[0]] && documents.target == nil)
        documents.toggle(boards[1])
        #expect(documents.selection == Array(boards[...1]))
        // All Models and single ones take turns.
        documents.toggle(.all)
        #expect(documents.chosen == ["[all]"] && documents.selection == boards)
        documents.toggle(boards[2])
        #expect(documents.selection == [boards[2]])
        documents.toggle(boards[2])
        #expect(documents.target == .root && documents.state.value(spi, on: .root) == nil)
        // Every model has its own line, so this one changes none of them. It is still a change.
        documents.set(spi, to: "on", on: [.root], nil)
        #expect(documents.isChanged && documents.changes.map(\.boards) == ["Models without their own setting"])
        // Taking the selected board away never selects everyone.
        documents.toggle(boards[2])
        documents.remove(boards[2], nil)
        #expect(documents.selection == [boards[0]])
        for board in boards[...1] { documents.remove(board, nil) }
        #expect(documents.shown.isEmpty && documents.target == .root)
    }

    @Test @MainActor func keepsOtherBoards() throws {
        // The file has a section for another board only.
        let boards = StartupSection.boards, other = try Self.open("[pi500]\ndtparam=spi=on\n")
        #expect(other.shown == Array(boards[...1]))
        other.set(Self.setting("dtparam=spi"), to: "on", on: Set(other.shown), nil)
        #expect(other.files[0].text == "[pi500]\ndtparam=spi=on\n\n[board-type=0x17]\ndtparam=spi=on\n\n[all]\n")
    }

    /// Only one card can have the pins, and its options stay.
    @Test @MainActor func choosesASoundCard() throws {
        let card = Self.setting("dtoverlay"), start = "dtoverlay=gpio-fan\n\n[pi500]\ndtoverlay=max98357a,no-sdmode\n", board = StartupSection.boards[1]
        let documents = try Self.open(start)
        #expect(documents.state.value(card, on: board) == "max98357a" && documents.state.value(card, on: StartupSection.boards[0]) == nil)
        #expect(documents.state.others.map(\.text) == ["dtoverlay=gpio-fan"])
        func text() -> String { documents.files[0].text }
        documents.set(card, to: nil, on: [board], nil)
        #expect(text().contains("#dtoverlay=max98357a,no-sdmode"))
        documents.set(card, to: "max98357a", on: [board], nil)
        #expect(text() == start)
        documents.set(card, to: "googlevoicehat-soundcard", on: [board], nil)
        #expect(text() == start.replacing("max98357a,no-sdmode", with: "googlevoicehat-soundcard"))
        #expect(Plain.of(card).word("googlevoicehat-soundcard") == "Google voiceHAT")
    }

    /// Every link leads to a setting that is on the page.
    @Test func everyLinkLeadsToASetting() {
        let onPage = Set(Plain.groups.filter { $0.page == .hardware }.flatMap(\.ids))
        for page in Page.allCases { for id in page.settings { #expect(onPage.contains(id) && StartupSetting.all.contains { $0.id == id }, "\(page.rawValue): \(id)") } }
        for page in Ports.drivers.keys { #expect(!page.settings.isEmpty) }
    }

    @Test @MainActor func setsUpTheConnection() throws {
        let documents = try Self.open("a=1\n", "quiet modules-load=snd-dummy\n"), port = Self.setting("dtoverlay=dwc2")
        documents.set(port, to: "peripheral", on: Set(documents.selection), nil)
        #expect(documents.files[1].text == "quiet modules-load=snd-dummy,dwc2,g_ether\n" && !documents.lacksNetwork)
        documents.set(port, to: "host", on: Set(documents.selection), nil)
        #expect(!documents.files[1].isChanged && documents.files[0].isChanged)
        documents.set(port, to: nil, on: Set(documents.selection), nil)
        #expect(!documents.isChanged)
        #expect(StartupOptions.setNetwork(true, in: "quiet\n", original: "quiet\n") == "quiet modules-load=dwc2,g_ether\n" && StartupOptions.setNetwork(false, in: "quiet modules-load=dwc2,g_ether\n", original: "quiet\n") == "quiet\n")
        #expect(try Self.open("dtoverlay=dwc2\n").lacksNetwork)
    }

    @Test @MainActor func fillsAnEmptyFolder() throws {
        let empty = try Self.folder(nil, nil), full = try Self.folder("a=1\n", nil), documents = try Self.open(Self.config)
        defer { for folder in [empty, full] { try? FileManager.default.removeItem(at: folder) } }
        documents.open(empty)
        #expect(documents.isNew && documents.files.count == 2 && !documents.isApplied)
        documents.set(Self.setting("dtparam=spi"), to: "on", on: Set(documents.shown), nil)
        let new = documents.files.map(\.data)
        try documents.create()
        #expect(!documents.isNew && documents.isApplied && !documents.isChanged && documents.files.map(\.data) == new && StartupDocuments.read(empty) == [.config: new[0], .options: new[1]])
        // Files that are there already are opened, and never replaced.
        documents.open(full)
        try documents.create()
        #expect(documents.files.map(\.text) == ["a=1\n"] && StartupDocuments.read(full) == [.config: Data("a=1\n".utf8)])
    }

    // MARK: Saving

    @Test func showsWhatSavingChanges() {
        func lines(_ old: String, _ new: String, _ file: StartupFile) -> [String] { StartupChange.all(from: old, to: new, of: file).map { ($0.isNew ? "+" : "-") + $0.text } }
        #expect(lines("a=1\n\n#dtparam=pciex1_gen=3\narm_boost=1\n", "a=1\ndtparam=pciex1_gen=3\narm_boost=1\nusb_max_current_enable=1\n", .config) == ["-#dtparam=pciex1_gen=3", "+dtparam=pciex1_gen=3", "+usb_max_current_enable=1"])
        // One long line, so only its words tell what is different.
        #expect(lines("root=PARTUUID=1 quiet\n", "root=PARTUUID=1 -v console=1\n", .options) == ["-quiet", "+-v", "+console=1"])
        #expect(lines("a=1\n", "a=1\n\n", .config).isEmpty)
    }

    /// SAVE_FOLDER can be on a FAT volume, like the real one.
    private func folder() throws -> URL {
        let base = ProcessInfo.processInfo.environment["SAVE_FOLDER"].map { URL(filePath: $0) } ?? FileManager.default.temporaryDirectory, folder = base.appending(path: "save-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }
    /// Without the files in which FAT keeps the attributes of others.
    private func names(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix("._") }.sorted() }
    private func text(_ folder: URL, _ name: String) -> String? { (try? Data(contentsOf: folder.appending(path: name))).map { String(decoding: $0, as: UTF8.self) } }

    @Test func savesWithABackup() throws {
        let folder = try folder(), time = Date(timeIntervalSince1970: 1_800_000_000)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("a=1\n".utf8).write(to: folder.appending(path: "config.txt"))
        try Data("quiet\n".utf8).write(to: folder.appending(path: "cmdline.txt"))
        let first = StartupSave.backups(of: [.config, .options], in: folder, at: time)
        try StartupSave.write([.init(file: .config, old: Data("a=1\n".utf8), new: Data("a=2\n".utf8)), .init(file: .options, old: Data("quiet\n".utf8), new: Data("-v\n".utf8))], to: folder, backups: first)
        #expect(text(folder, "config.txt") == "a=2\n" && text(folder, "cmdline.txt") == "-v\n" && text(folder, first[.config]!) == "a=1\n" && text(folder, first[.options]!) == "quiet\n")
        // A second one in the same minute gets its own name.
        let second = StartupSave.backups(of: [.config], in: folder, at: time)
        #expect(second[.config] != first[.config])
        try StartupSave.write([.init(file: .config, old: Data("a=2\n".utf8), new: Data())], to: folder, backups: second)
        #expect(text(folder, "config.txt") == "" && text(folder, second[.config]!) == "a=2\n" && text(folder, first[.config]!) == "a=1\n")
        #expect(try names(folder) == (["config.txt", "cmdline.txt"] + first.values + second.values).sorted())
    }

    @Test func savesWithoutABackup() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("a=1\n".utf8).write(to: folder.appending(path: "config.txt"))
        try StartupSave.write([.init(file: .config, old: Data("a=1\n".utf8), new: Data("a=2\n".utf8))], to: folder, backups: [:])
        #expect(try names(folder) == ["config.txt"] && text(folder, "config.txt") == "a=2\n")
    }

    @Test func failsWithoutTouchingTheFiles() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("a=1\n".utf8).write(to: folder.appending(path: "config.txt"))
        try Data("new\n".utf8).write(to: folder.appending(path: "cmdline.txt"))
        try Data("mine".utf8).write(to: folder.appending(path: "taken.bak"))
        let config = StartupSave.Item(file: .config, old: Data("a=1\n".utf8), new: Data("a=2\n".utf8))
        // Someone else changed one of the files, so neither is saved.
        #expect(throws: StartupSave.Problem.changed(.options)) { try StartupSave.write([config, .init(file: .options, old: Data("quiet\n".utf8), new: Data("-v\n".utf8))], to: folder, backups: [.config: "b.bak"]) }
        // A backup never replaces a file.
        #expect(throws: StartupSave.Problem.self) { try StartupSave.write([config], to: folder, backups: [.config: "taken.bak"]) }
        #expect(throws: StartupSave.Problem.changed(.config)) { try StartupSave.write([config], to: folder.appending(path: "missing"), backups: [:]) }
        if ProcessInfo.processInfo.environment["SAVE_FOLDER"] != nil {
            // More than fits on the volume of the check.
            #expect { try StartupSave.write([.init(file: .config, old: config.old, new: Data(count: 80_000_000))], to: folder, backups: [.config: "b.bak"]) } throws: { if case .failed(_, saved: []) = $0 as? StartupSave.Problem { true } else { false } }
        }
        #expect(try names(folder) == ["cmdline.txt", "config.txt", "taken.bak"] && text(folder, "config.txt") == "a=1\n" && text(folder, "taken.bak") == "mine")
    }
}
