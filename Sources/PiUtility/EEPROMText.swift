import Foundation

/// The settings as the chip has them. Everything that isn’t changed stays as it was written.
struct EEPROMText: Equatable, Sendable {
    private(set) var lines: [String]
    private let newline: String
    /// The sections that count for this model.
    private let names: Set<String>
    var text: String { lines.joined(separator: newline) }

    init(_ text: String, model: String) {
        newline = text.contains("\r\n") ? "\r\n" : "\n"
        lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        names = ["all", "pi5", model == "pi500plus" ? "pi500" : model == "cm5io" ? "cm5" : model]
    }

    /// Lines that count, from top to bottom. Nothing after [config.txt] belongs to the chip.
    private var counting: [Int] {
        var counts = true, found: [Int] = []
        for (index, line) in lines.enumerated() {
            let line = line.trimmingCharacters(in: .whitespaces).lowercased()
            if line == "[config.txt]" { break }
            if line.hasPrefix("[") { counts = names.contains(line.trimmingCharacters(in: ["[", "]"])) }
            if counts { found.append(index) }
        }
        return found
    }
    private func part(_ index: Int) -> (key: String, value: String)? {
        let line = lines[index].trimmingCharacters(in: .whitespaces)
        guard !line.hasPrefix("#"), !line.hasPrefix("["), let equals = line.firstIndex(of: "=") else { return nil }
        // A note can follow after a space.
        let value = line[line.index(after: equals)...].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return (line[..<equals].trimmingCharacters(in: .whitespaces), value.trimmingCharacters(in: .whitespaces))
    }

    /// The last one counts.
    subscript(key: String) -> String? {
        get { counting.last { part($0)?.key == key }.flatMap { part($0)?.value } }
        set {
            let places = counting.filter { part($0)?.key == key }
            guard let newValue else { for index in places.reversed() { lines.remove(at: index) }; return }
            if let last = places.last { if part(last)?.value != newValue { lines[last] = "\(key)=\(newValue)" }; return }
            let after = counting.last { !lines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
            lines.insert("\(key)=\(newValue)", at: after.map { $0 + 1 } ?? 0)
            if lines.count == 2, lines[1].isEmpty, after == nil { lines = [lines[0], ""] }
        }
    }

    /// Settings that the app leaves alone, with the conditions they stand under.
    func others(than known: Set<String>) -> [String] {
        let counting = Set(counting)
        var found: [String] = []
        for (index, line) in lines.enumerated() {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") { if !counting.contains(index) { found.append(line) }; continue }
            if counting.contains(index), let key = part(index)?.key, known.contains(key) { continue }
            found.append(line)
        }
        return found
    }
}
