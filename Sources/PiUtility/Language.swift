import SwiftUI
import Synchronization

/// English UI strings are the keys. Never translate stored settings or hardware identifiers.
/// Metal draws labels off the main thread, so readers share an immutable table per language.
@Observable final class Language: Sendable {
    static let shared = Language()
    private static let preference = "interfaceLanguage"
    private static let directory = Bundle.main.url(forResource: "Languages", withExtension: nil)
        ?? Bundle.module.url(forResource: "Languages", withExtension: nil)
    static let supported: [String] = {
        guard let directory, let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return ["en"] }
        return ["en"] + files.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }()

    struct Catalog: Sendable {
        let selection: String
        let code: String
        let words: [String: String]

        init(_ choice: String, preferred: [String] = Locale.preferredLanguages) {
            selection = Language.supported.contains(choice) ? choice : ""
            code = selection.isEmpty ? Bundle.preferredLocalizations(from: Language.supported, forPreferences: preferred).first ?? "en" : selection
            if code != "en", let url = Language.directory?.appending(path: code + ".json"),
               let data = try? Data(contentsOf: url), let table = try? JSONDecoder().decode([String: String].self, from: data) {
                words = table
            } else {
                words = [:]
            }
        }
    }

    private let suite: String?
    @ObservationIgnored private let storage: Mutex<Catalog>

    private static func defaults(_ suite: String?) -> UserDefaults { suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard }

    init(suite: String? = nil) {
        self.suite = suite
        let defaults = Self.defaults(suite)
        storage = Mutex(Catalog(defaults.string(forKey: Self.preference) ?? ""))
    }
    var catalog: Catalog {
        access(keyPath: \.catalog)
        return storage.withLock { $0 }
    }

    @MainActor func select(_ choice: String) {
        let next = Catalog(choice)
        Self.defaults(suite).set(next.selection, forKey: Self.preference)
        withMutation(keyPath: \.catalog) { storage.withLock { $0 = next } }
    }

    var locale: Locale { catalog.selection.isEmpty ? .autoupdatingCurrent : Locale(identifier: catalog.code) }
}

func tr(_ key: String) -> String {
    Language.shared.catalog.words[key] ?? key
}

func tr(_ key: String, _ value: String) -> String {
    tr(key).replacingOccurrences(of: "{value}", with: value)
}

struct LanguageSettings: View {
    private let language = Language.shared

    var body: some View {
        Form {
            Picker(tr("Language"), selection: Binding(get: { language.catalog.selection }, set: language.select)) {
                Text(tr("System Default")).tag("")
                ForEach(Language.supported, id: \.self) { code in
                    let locale = Locale(identifier: code)
                    Text(locale.localizedString(forIdentifier: code) ?? code).tag(code)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 110)
        .navigationTitle(tr("Settings"))
    }
}

func tr(_ key: String, _ value: Int, _ total: Int) -> String {
    tr(key, String(value)).replacingOccurrences(of: "{total}", with: String(total))
}
