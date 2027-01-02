import Foundation
import Testing
@testable import PiUtility

@Test func systemLanguageAndFallback() {
    #expect(Language.Catalog("", preferred: ["zh-Hans-CN"]).code == "zh-Hans")
    #expect(Language.Catalog("en", preferred: ["zh-Hans"]).words.isEmpty)
    #expect(Language.Catalog("unavailable", preferred: ["en-US"]).code == "en")
}

@MainActor @Test func switchingLanguagePersists() {
    let suite = "language-" + UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let language = Language(suite: suite)
    language.select("zh-Hans")
    #expect(language.catalog.words["Settings"] == "设置")
    #expect(Language(suite: suite).catalog.code == "zh-Hans")
    language.select("en")
    #expect(language.catalog.words.isEmpty)
    language.select("")
    #expect(Language(suite: suite).catalog.selection.isEmpty)
}

@Test func translatedPinSearch() {
    let catalog = Language.Catalog("zh-Hans")
    func results(_ text: String) -> [Int] {
        HeaderPin.all.filter { PinQuery(text: text).match($0, catalog: catalog) != nil }.map(\.id)
    }
    #expect(results("接地") == results("ground"))
    #expect(results("串口") == results("serial"))
    #expect(results("接地").contains(6))
    #expect(results("gpio:4") == [7])
}

@Test func translationPlaceholders() {
    for code in Language.supported where code != "en" {
        let catalog = Language.Catalog(code)
        #expect(!catalog.words.isEmpty)
        for (key, value) in catalog.words {
            #expect(!value.isEmpty)
            for placeholder in ["{value}", "{total}"] {
                #expect(key.contains(placeholder) == value.contains(placeholder), "Check \(code) translation of \(key)")
            }
        }
    }
}
