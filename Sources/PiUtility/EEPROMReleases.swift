import Foundation

/// A version that Raspberry Pi offers.
struct EEPROMRelease: Identifiable, Equatable, Sendable {
    let version: EEPROMUpdate.Version
    /// Raspberry Pi recommends it, or did so until a newer one.
    let isRecommended: Bool
    /// Boards that were made later need a higher one.
    let level: Int
    /// What changed, in the words of Raspberry Pi.
    let title: String?, notes: String?
    var id: String { version.day }

    /// From `versions.txt` and `release-notes.md`, newest first.
    static func all(list: String, notes: String) -> [EEPROMRelease] {
        let sections = sections(of: notes), recommended = recommended(in: notes)
        return list.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 4, parts[0].wholeMatch(of: /\d{4}-\d\d-\d\d/) != nil, let time = TimeInterval(parts[1]), parts[2].count == 8 else { return nil }
            let about = sections[parts[0]]
            return EEPROMRelease(version: .init(day: parts[0], time: Date(timeIntervalSince1970: time), code: parts[2]), isRecommended: parts[3] == "default" || recommended.contains(parts[0]), level: parts.count > 4 ? Int(parts[4]) ?? 0 : 0, title: about?.title, notes: about?.text)
        }
        .sorted { $0.version.time > $1.version.time }
    }
    /// “Promote 2026-12-02 to the default release (default)”, or the mark alone.
    private static func recommended(in notes: String) -> Set<String> {
        Set(notes.split(whereSeparator: \.isNewline).compactMap { line in
            if let match = line.firstMatch(of: /^## .*Promote (?:the )?(?:pieeprom-)?(\d{4}-\d\d-\d\d)/) { return String(match.output.1) }
            return line.firstMatch(of: /^## (\d{4}-\d\d-\d\d):.*\(default\)/).map { String($0.output.1) }
        })
    }
    private static func sections(of notes: String) -> [String: (title: String, text: String)] {
        var found: [String: (title: String, text: String)] = [:], day: String?
        for line in notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            // One heading lacks its marks.
            if let match = line.wholeMatch(of: /(?:## )?(\d{4}-\d\d-\d\d):\s*(.*)/) {
                let title = match.output.2.replacing(/\s*\((latest|default|beta)[^)]*\)\s*$/, with: "").replacing(/^(2712|recovery):\s*/, with: "")
                // The same day can have another heading that only says that it is recommended now.
                day = title.hasPrefix("Promote") || found[String(match.output.1)] != nil ? nil : String(match.output.1)
                if let day { found[day] = (title: String(title), text: "") }
            } else if line.hasPrefix("## ") { day = nil } else if let day { found[day]?.text += line + "\n" }
        }
        return found.mapValues { ($0.title, joined($0.text)) }
    }
    /// Its lines are short, which looks broken in a window.
    private static func joined(_ text: String) -> String {
        var all: [String] = [], isNew = true
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            if let match = line.wholeMatch(of: /[*-] (.*)/) { all.append("• " + match.output.1.replacing(/^2712:\s*/, with: "")); isNew = true } else if isNew { all.append(line); isNew = false } else { all[all.count - 1] += " " + line }
        }
        return all.joined(separator: "\n")
    }

    /// What was current when the board came out. Older ones may not know it, or its memory.
    static func oldest(for model: String, memory: UInt64) -> String {
        let board = switch model {
        case "pi500plus": "2025-09-23"
        case "pi500", "cm5": "2024-11-12"
        // From here on, they know both versions of its chip.
        default: "2024-07-30"
        }
        return memory > 9 << 30 ? max(board, "2025-01-13") : board
    }
}

/// What Raspberry Pi offers, as soon as someone wants to see it.
@MainActor @Observable final class EEPROMReleases {
    static let shared = EEPROMReleases()
    private(set) var all: [EEPROMRelease] = []
    private(set) var isLoading = false
    private(set) var isOffline = false

    func load(from source: URL) async {
        guard all.isEmpty, !isLoading else { return }
        (isLoading, isOffline) = (true, false)
        defer { isLoading = false }
        func text(_ name: String) async -> String? {
            guard let (data, answer) = try? await URLSession.shared.data(from: source.appending(path: name)), (answer as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        async let list = text("versions.txt"), notes = text("release-notes.md")
        // Without the notes, there is still something to choose.
        if let list = await list { all = EEPROMRelease.all(list: list, notes: await notes ?? "") }
        isOffline = all.isEmpty
    }
    func release(_ version: EEPROMUpdate.Version?) -> EEPROMRelease? { all.first { $0.version == version } }
    var recommended: EEPROMRelease? { all.first(where: \.isRecommended) }
}
