import SwiftUI

/// Finds a pin only by its place on the header, or only by its GPIO number.
struct PinFilter: Identifiable, Hashable {
    enum Kind: String, CaseIterable { case pin, gpio }
    let kind: Kind, number: Int
    var id: Self { self }
    var name: String { (kind == .pin ? "Pin" : "GPIO") + " \(number)" }
    var displayName: String { kind == .pin ? tr("Pin {value}", String(number)) : name }
    func finds(_ pin: HeaderPin) -> Bool { number == (kind == .pin ? pin.id : pin.gpio) }

    /// Reads pin:7, GPIO 7, gpio:2,3,4, or pin:1 gpio:4. If anything else is in the text, there are no filters in it.
    static func read(_ text: String) -> [PinFilter] {
        var filters: [PinFilter] = [], kind: Kind?
        for word in text.lowercased().split(whereSeparator: { ": ,".contains($0) }) {
            var rest = word
            if let new = Kind.allCases.first(where: { word.hasPrefix($0.rawValue) }) { (kind, rest) = (new, word.dropFirst(new.rawValue.count)) }
            if rest.isEmpty { continue }
            guard let kind, let number = Int(rest) else { return [] }
            filters.append(PinFilter(kind: kind, number: number))
        }
        return filters
    }
}

/// What someone looks for: a name, a number, or a signal, and filters.
struct PinQuery: Equatable {
    var text = "", filters: [PinFilter] = []
    var isEmpty: Bool { filters.isEmpty && Self.key(text).isEmpty }

    /// Why a pin was found.
    struct Match {
        var isNumber = false
        /// Where the text is in the name of the pin and in the names of its jobs.
        var name: Range<String.Index>?, jobs: [Page: Range<String.Index>] = [:]
        /// Signals that the row doesn’t show otherwise.
        var signals: [(text: String, range: Range<String.Index>)] = []
        fileprivate var isEmpty: Bool { !isNumber && name == nil && jobs.isEmpty && signals.isEmpty }
    }

    /// Nothing if the pin has neither this name nor this number or signal. “GPIO 1” doesn’t find GPIO 12.
    func match(_ pin: HeaderPin, catalog: Language.Catalog = Language.shared.catalog) -> Match? {
        var match = Match()
        if !filters.isEmpty {
            guard Self.add(filters, pin, to: &match) else { return nil }
        }
        let key = Self.key(text), typed = PinFilter.read(text)
        if key.isEmpty { return match }
        if !typed.isEmpty { return Self.add(typed, pin, to: &match) ? match : nil }
        var found = Match()
        if let number = Int(key) {
            found.isNumber = pin.id == number
            if pin.gpio == number { found.name = pin.name.range(of: "\(number)", options: .backwards) }
        } else {
            found.name = Self.find(key, in: pin.name, catalog: catalog)
            if found.name == nil, let short = ["Ground": "gnd", "3.3 V": "3v3"][pin.name], short.contains(key) { found.name = pin.name.startIndex..<pin.name.endIndex }
            for job in pin.jobs {
                if let range = Self.find(key, in: job.name, catalog: catalog) { found.jobs[job.page] = range } else { found.signals += job.signals.compactMap { signal in Self.find(key, in: signal, catalog: catalog).map { (signal, $0) } } }
            }
        }
        guard !found.isEmpty else { return nil }
        return Match(isNumber: match.isNumber || found.isNumber, name: match.name ?? found.name, jobs: found.jobs, signals: found.signals)
    }

    private static func add(_ filters: [PinFilter], _ pin: HeaderPin, to match: inout Match) -> Bool {
        let own = filters.filter { $0.finds(pin) }
        if own.contains(where: { $0.kind == .pin }) { match.isNumber = true }
        if own.contains(where: { $0.kind == .gpio }) { match.name = pin.name.startIndex..<pin.name.endIndex }
        return !own.isEmpty
    }

    /// Wiring diagrams write the same signal as SPI1_MISO, SPI1 MISO or SPI 1 MISO.
    private static func key(_ text: String) -> String { String(text.compactMap(sign)) }
    private static func sign(_ letter: Character) -> Character? { letter == "²" ? "2" : letter.isLetter || letter.isNumber || letter == "." ? letter.lowercased().first : nil }

    /// The place of a key in a text, with everything between its letters. More than one word only counts from the start of a word: “i2c” isn’t in “SPI 2 CE1”.
    private static func find(_ key: String, in text: String, catalog: Language.Catalog) -> Range<String.Index>? {
        if let translated = catalog.words[text], Self.key(translated).contains(key) { return text.startIndex..<text.endIndex }
        let signs = text.indices.compactMap { place in sign(text[place]).map { (sign: $0, place: place) } }
        return signs.map(\.sign).ranges(of: Array(key)).lazy.map { signs[$0.lowerBound].place..<text.index(after: signs[$0.upperBound - 1].place) }.first { range in
            range.lowerBound == text.startIndex || sign(text[text.index(before: range.lowerBound)]) == nil || text[range].allSatisfy { sign($0) != nil }
        }
    }
}

/// The search field of the pin table, which stays when the table is hidden.
struct PinSearch: View {
    @Binding var query: PinQuery
    let pins: [HeaderPin], screen: Screen
    @FocusState private var isSearching: Bool

    /// A number can be both, so each suggestion says which pin it is.
    private var suggestions: [(filter: PinFilter, other: String)] {
        guard let number = Int(query.text.trimmingCharacters(in: .whitespaces)) else { return [] }
        return PinFilter.Kind.allCases.map { PinFilter(kind: $0, number: number) }.compactMap { filter in
            pins.first(where: filter.finds).map { (filter, filter.kind == .pin ? $0.name : tr("Pin {value}", String($0.id))) }
        }
    }

    var body: some View {
        Color.clear.allowsHitTesting(false)
            .searchable(text: $query.text, tokens: $query.filters, prompt: Text(tr("Name or Signal"))) { Text($0.displayName) }
            .searchSuggestions {
                ForEach(suggestions, id: \.filter) { filter, other in
                    HStack(spacing: 6) {
                        Text(filter.displayName)
                        Text(tr(other)).foregroundStyle(.secondary)
                    }
                    .searchCompletion(filter)
                }
            }
            .searchFocused($isSearching)
            .task(id: screen.isFinding) { if screen.isFinding { (isSearching, screen.isFinding) = (true, false) } }
    }
}

extension AttributedString {
    /// Match ranges refer to the original signal. A translated label may have entirely different indices.
    init(localizing source: String, marking range: Range<String.Index>?) {
        let label = tr(source)
        self.init(label, marking: label == source || range == nil ? range : label.startIndex..<label.endIndex)
    }

    /// A text with a yellow mark where the search found something.
    init(_ text: String, marking range: Range<String.Index>?) {
        guard let range else { self.init(text); return }
        var found = AttributedString(text[range])
        found.backgroundColor = .yellow.opacity(0.35)
        self = AttributedString(text[..<range.lowerBound]) + found + AttributedString(text[range.upperBound...])
    }
}
