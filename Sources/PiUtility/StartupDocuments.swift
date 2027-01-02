import Foundation
import IOKit

/// One file as it is on the drive, and with the changes of the page.
struct StartupDocument: Equatable, Sendable {
    let file: StartupFile
    /// The text on the drive.
    private(set) var original: String
    var text: String
    private let encoding: String.Encoding
    /// Some editors on Windows start a file with three bytes that no one sees.
    private let start: Data

    init(_ file: StartupFile, _ data: Data) {
        self.file = file
        start = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.prefix(3) : Data()
        let data = data.dropFirst(start.count), text = String(data: data, encoding: .utf8)
        // Any bytes are valid in Latin 1, so nothing gets lost.
        (encoding, original) = text.map { (.utf8, $0) } ?? (.isoLatin1, String(data: data, encoding: .isoLatin1) ?? "")
        self.text = original
    }

    var isChanged: Bool { text != original }
    /// The same bytes as in the file, if nothing was changed.
    var data: Data { data(of: text) }
    var originalData: Data { data(of: original) }
    private func data(of text: String) -> Data { start + (text.data(using: encoding) ?? Data(text.utf8)) }
    /// Someone put the text on the drive, so it is no change anymore.
    mutating func isSaved(as data: Data) -> Bool {
        guard data == self.data else { return false }
        original = text
        return true
    }
}

/// What all boards have, read once after each change.
struct StartupState: Equatable, Sendable {
    /// The value of each setting on each section. Those in cmdline.txt are the same everywhere.
    private var values: [String: [String: String]] = [:]
    private(set) var sections: [StartupSection] = []
    /// Lines that the app doesn’t change.
    private(set) var others: [StartupConfig.Other] = []

    init() {}
    init(_ config: StartupConfig?, options: String?, for all: [StartupSection]) {
        for setting in StartupSetting.all {
            if setting.file == .options {
                if let value = options.flatMap({ StartupOptions.value(setting.id, in: $0) }) { values[setting.id] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, value) }) }
            } else if let config { for section in all { values[setting.id, default: [:]][section.id] = config.value(setting, on: section) } }
        }
        sections = config?.sections ?? []
        others = config?.others(than: StartupSetting.all, Plain.needed) ?? []
    }
    func value(_ setting: StartupSetting, on section: StartupSection) -> String? { values[setting.id]?[section.id] }
}

/// The files on the page, where they are, and the boards that changes are for.
@MainActor @Observable final class StartupDocuments {
    static let shared = StartupDocuments(this: this)
    /// The Raspberry Pi that the app runs on.
    nonisolated private static let this: (serial: String, model: Model)? = {
        guard let model = Ports.model, case let device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice")), device != 0 else { return nil }
        defer { IOObjectRelease(device) }
        let serial = IORegistryEntryCreateCFProperty(device, kIOPlatformSerialNumberKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        return serial.map { ($0, model) }
    }()
    private let this: (serial: String, model: Model)?
    init(this: (serial: String, model: Model)?) { self.this = this }

    private(set) var files: [StartupDocument] = []
    /// Nothing for the startup volume.
    private(set) var folder: URL?
    /// Another page wants to see the settings of the startup volume.
    var wantsBoot = false
    /// Another page wants to show this setting.
    var wanted: String?
    /// The folder has no files yet.
    private(set) var isNew = false
    /// The changes are on the drive.
    private(set) var isApplied = false
    private(set) var state = StartupState()
    private(set) var changes: [StartupStep] = []
    /// The sections on the page, and those that changes are for.
    private(set) var shown: [StartupSection] = []
    private(set) var chosen: Set<String> = []
    /// Every model, and the single boards in the file.
    private var all: [StartupSection] = []
    /// The one that people look at.
    private var board = StartupSection.boards[0]
    /// Models that are on the page without a section in the file.
    private var extra: Set<String> = []

    var isChanged: Bool { files.contains(where: \.isChanged) }
    /// The boards that the settings on the page are for. Without a selection, it is the part above all sections.
    var selection: [StartupSection] { target == .root ? [.root] : target == .all ? StartupSection.boards : shown.filter { chosen.contains($0.id) } }
    /// Something other than single sections.
    var target: StartupSection? { chosen.isEmpty ? .root : chosen.contains(StartupSection.all.id) ? .all : nil }
    private func text(_ file: StartupFile) -> String? { files.first { $0.file == file }?.text }
    func has(_ file: StartupFile) -> Bool { files.contains { $0.file == file } }

    // MARK: Opening

    /// Shows what is on the volume, but never in place of something that someone changed or opened.
    func follow(_ boot: BootVolume) {
        guard folder == nil, boot.folder != nil else { return }
        var saved = files
        let isSame = files.count == boot.files.count && saved.indices.allSatisfy { index in boot.files[saved[index].file].map { saved[index].isSaved(as: $0) } ?? false }
        if isSame { files = saved; update() } else if !isChanged { open(boot.files) }
    }
    func open(_ boot: BootVolume) { (folder, isNew) = (nil, false); open(boot.files) }

    /// The name of a location, as in the menu.
    nonisolated static func name(_ folder: URL?) -> String { folder.map { "“\($0.lastPathComponent)”" } ?? "Boot Volume" }
    /// Whether another location would replace changes. An empty folder gets what is on the page, so nothing is lost there.
    func loses(to folder: URL?) -> Bool { isChanged && folder.map { !Self.read($0).isEmpty } ?? true }

    /// A folder without files starts with what is on the page.
    func open(_ folder: URL) {
        let found = Self.read(folder)
        (self.folder, isNew, isApplied) = (folder, found.isEmpty, false)
        if !found.isEmpty { open(found) }
    }
    private func open(_ data: [StartupFile: Data]) {
        files = StartupFile.allCases.compactMap { file in data[file].map { StartupDocument(file, $0) } }
        isApplied = false
        start()
    }
    /// Without sections for models, every line is for all of them. So all of them are there, and what is selected is where the lines are.
    private func start() {
        let config = text(.config).map { StartupConfig($0, this: this) }, isPlain = !(config?.sections ?? []).contains { !$0.isSingle }
        extra = isPlain ? Set(StartupSection.boards.map(\.id)) : [board.id]
        chosen = !isPlain ? [board.id] : config?.hasSections == true ? [StartupSection.all.id] : []
        update()
    }
    static func read(_ folder: URL) -> [StartupFile: Data] {
        // Both files are tiny.
        StartupFile.allCases.reduce(into: [:]) { found, file in
            let url = folder.appending(path: file.rawValue)
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size < 1_000_000 { found[file] = try? Data(contentsOf: url) }
        }
    }

    /// Writes the files of the page into a folder that has none.
    func create() throws {
        guard let folder, isNew else { return }
        for file in files { try file.data.write(to: folder.appending(path: file.file.rawValue), options: .withoutOverwriting) }
        open(folder)
        isApplied = true
    }
    func didApply() {
        for index in files.indices { _ = files[index].isSaved(as: files[index].data) }
        isApplied = true
        update()
    }

    // MARK: Changing

    private struct Step { let texts: [String], extra: Set<String>, chosen: Set<String> }
    private func change(_ undo: UndoManager?, _ name: String, _ action: () -> Void) {
        let old = Step(texts: files.map(\.text), extra: extra, chosen: chosen)
        action()
        isApplied = false
        update()
        register(old, undo, name)
    }
    private func register(_ step: Step, _ undo: UndoManager?, _ name: String) {
        undo?.registerUndo(withTarget: self) { documents in
            MainActor.assumeIsolated {
                // Other files may be open now.
                guard documents.files.count == step.texts.count else { return }
                documents.change(undo, name) {
                    for index in step.texts.indices { documents.files[index].text = step.texts[index] }
                    (documents.extra, documents.chosen) = (step.extra, step.chosen)
                }
            }
        }
        undo?.setActionName(name)
    }
    private func edit(_ change: (inout StartupConfig) -> Void) {
        guard let index = files.firstIndex(where: { $0.file == .config }) else { return }
        var config = StartupConfig(files[index].text, this: this)
        change(&config)
        files[index].text = config.text
    }

    /// Nothing turns it off.
    func set(_ setting: StartupSetting, to value: String?, on sections: Set<StartupSection>, _ undo: UndoManager?) {
        change(undo, tr("Change of “{value}”", tr(Plain.of(setting).name))) {
            if setting.file == .config { edit { $0.set(setting, to: value, on: sections, among: all) } } else if let index = files.firstIndex(where: { $0.file == .options }) {
                files[index].text = StartupOptions.set(setting, isOn: value != nil, in: files[index].text, original: files[index].original)
            }
            if setting.id == "dtoverlay=dwc2" { setNetwork() }
        }
    }

    private var usesNetwork: Bool {
        guard let text = text(.config), let port = StartupSetting.all.first(where: { $0.id == "dtoverlay=dwc2" }) else { return false }
        let config = StartupConfig(text, this: this)
        return all.contains { config.value(port, on: $0).map { $0 != "host" } ?? false }
    }
    /// The connection to a computer over USB-C also needs drivers in cmdline.txt.
    private func setNetwork() {
        guard let index = files.firstIndex(where: { $0.file == .options }) else { return }
        files[index].text = StartupOptions.setNetwork(usesNetwork, in: files[index].text, original: files[index].original)
    }
    var lacksNetwork: Bool { usesNetwork && !(text(.options).map(StartupOptions.hasNetwork) ?? false) }
    /// Whether the firmware finds the file of an overlay. An older installation may not have it.
    func lacksOverlay(_ name: String) -> Bool {
        guard let overlays = (folder ?? BootVolume.shared.folder)?.appending(path: "overlays") else { return false }
        return FileManager.default.fileExists(atPath: overlays.path) && !FileManager.default.fileExists(atPath: overlays.appending(path: name + ".dtbo").path)
    }
    func canTurnOff(_ setting: StartupSetting, on section: StartupSection) -> Bool { text(.config).map { StartupConfig($0, this: this).canTurnOff(setting, on: section) } ?? true }

    // MARK: Boards

    func toggle(_ section: StartupSection) {
        // All models and a single one of them would say two things.
        if chosen.contains(section.id) { chosen.remove(section.id) } else if section == .all { chosen = [section.id] } else { chosen.remove(StartupSection.all.id); chosen.insert(section.id) }
    }

    /// Sections that people can add. The last one is for the board that the app runs on.
    var missing: [StartupSection] {
        (StartupSection.boards + [this.flatMap { StartupSection.single($0.serial, this: $0) }].compactMap(\.self)).filter { new in !shown.contains(new) }
    }
    func single(_ serial: String) -> StartupSection? { StartupSection.single(serial, this: this) }

    func add(_ section: StartupSection, _ undo: UndoManager?) {
        guard !shown.contains(section) else { return chosen = [section.id] }
        change(undo, tr("Adding “{value}”", tr(section.name))) {
            extra.insert(section.id)
            edit { $0.add(section) }
            chosen = [section.id]
        }
    }
    func remove(_ section: StartupSection, _ undo: UndoManager?) {
        change(undo, tr("Removing “{value}”", tr(section.name))) {
            extra.remove(section.id)
            edit { $0.remove(section) }
            // Without a selection, the next change would be for everyone.
            if chosen == [section.id], let next = shown.first(where: { $0 == board && $0 != section }) ?? shown.first(where: { $0 != section }) { chosen = [next.id] }
        }
    }

    func show(_ model: Model) {
        let new = StartupSection.board(of: model)
        guard new != board else { return }
        board = new
        // What people already changed or added stays.
        guard isChanged else { return start() }
        chosen = [new.id]
        extra.insert(new.id)
        update()
    }

    private func update() {
        read()
        // Back at the start, the file stays as it was, whatever a # or an empty line would leave behind.
        if isChanged, changes.isEmpty { for index in files.indices { files[index].text = files[index].original }; read() }
        chosen.formIntersection((shown + [.all]).map(\.id))
    }
    private func read() {
        let now = text(.config).map { StartupConfig($0, this: this) }, before = files.first { $0.file == .config }.map { StartupConfig($0.original, this: this) }
        let inFile = now?.sections ?? []
        shown = StartupSection.boards.filter { extra.contains($0.id) || inFile.contains($0) } + inFile.filter(\.isSingle)
        let every = StartupSection.boards + ((before?.sections ?? []) + inFile).filter(\.isSingle).reduce(into: [StartupSection]()) { if !$0.contains($1) { $0.append($1) } }
        all = StartupSection.boards + inFile.filter(\.isSingle)
        state = StartupState(now, options: text(.options), for: every + [.root])
        changes = isChanged ? StartupStep.all(from: StartupState(before, options: files.first { $0.file == .options }?.original, for: every + [.root]), to: state, all) : []
    }
}

/// The words in cmdline.txt.
enum StartupOptions {
    private static func key(_ word: Substring) -> Substring { word.prefix { $0 != "=" } }
    static func value(_ key: String, in text: String) -> String? { text.split(whereSeparator: \.isWhitespace).last { self.key($0) == key }.map { String($0.dropFirst(key.count + 1)) } }

    static func set(_ setting: StartupSetting, isOn: Bool, in text: String, original: String) -> String {
        guard (value(setting.id, in: text) != nil) != isOn else { return text }
        var new = text
        if isOn {
            // The whole file is one line of words.
            let end = new.lastIndex { !$0.isWhitespace }.map(new.index(after:)) ?? new.startIndex
            new.insert(contentsOf: (end == new.startIndex ? "" : " ") + setting.line, at: end)
        } else {
            while let word = new.split(whereSeparator: \.isWhitespace).last(where: { key($0) == setting.id }) {
                var range = word.startIndex..<word.endIndex
                if range.lowerBound > new.startIndex { range = new.index(before: range.lowerBound)..<range.upperBound } else if range.upperBound < new.endIndex, new[range.upperBound] == " " { range = range.lowerBound..<new.index(after: range.upperBound) }
                new.removeSubrange(range)
            }
        }
        return settled(new, original)
    }
    /// The order of the words makes no difference.
    private static func settled(_ new: String, _ original: String) -> String {
        func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace).sorted() }
        return words(new) == words(original) ? original : new
    }

    // MARK: Drivers

    private static let network = ["dwc2", "g_ether"]
    private static func modules(_ text: String) -> [String] { (value("modules-load", in: text) ?? "").split(separator: ",").map(String.init) }
    static func hasNetwork(_ text: String) -> Bool { modules(text).contains("g_ether") }

    /// Without the connection, the drivers are the ones from before.
    static func setNetwork(_ isOn: Bool, in text: String, original: String) -> String {
        let now = modules(text), new = isOn ? now + network.filter { !now.contains($0) } : modules(original)
        guard new != now else { return text }
        let word = "modules-load=" + new.joined(separator: ",")
        guard let old = text.split(whereSeparator: \.isWhitespace).last(where: { key($0) == "modules-load" }) else {
            let end = text.lastIndex { !$0.isWhitespace }.map(text.index(after:)) ?? text.startIndex
            return settled(text[..<end] + (end == text.startIndex ? "" : " ") + word + text[end...], original)
        }
        guard new.isEmpty else { return settled(text.replacingCharacters(in: old.startIndex..<old.endIndex, with: word), original) }
        let start = old.startIndex > text.startIndex ? text.index(before: old.startIndex) : old.startIndex
        return settled(text.replacingCharacters(in: start..<old.endIndex, with: ""), original)
    }
}
