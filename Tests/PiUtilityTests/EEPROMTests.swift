import Foundation
@testable import PiUtility
import Testing

private let text = "[all]\nBOOT_UART=1\nBOOT_ORDER=0xf2641\nNET_INSTALL_AT_POWER_ON=1\nSDRAM_BANKLOW=3\n"

@Test func changesOnlyTheirLine() {
    var chip = EEPROMText(text, model: "pi5")
    #expect(chip.text == text && chip["BOOT_ORDER"] == "0xf2641" && chip["PSU_MAX_CURRENT"] == nil)
    chip["BOOT_ORDER"] = "0xf146"
    chip["BOOT_UART"] = nil
    chip["PSU_MAX_CURRENT"] = "5000"
    #expect(chip.text == "[all]\nBOOT_ORDER=0xf146\nNET_INSTALL_AT_POWER_ON=1\nSDRAM_BANKLOW=3\nPSU_MAX_CURRENT=5000\n")
    chip["PSU_MAX_CURRENT"] = nil
    chip["BOOT_ORDER"] = "0xf2641"
    #expect(chip.text == text.replacing("BOOT_UART=1\n", with: ""))
}

@Test func keepsSectionsNotesAndConditions() {
    let long = "# Mine\r\n[all]\r\nBOOT_UART=0 # quiet\r\n[pi4]\r\nBOOT_UART=1\r\n[gpio8=0]\r\nBOOT_ORDER=0xf7\r\nHTTP_HOST=example.com\r\n[config.txt]\r\n[all]\r\nBOOT_UART=1\r\ndtparam=spi=on\r\n"
    var chip = EEPROMText(long, model: "pi500plus")
    #expect(chip.text == long && chip["BOOT_UART"] == "0" && chip["BOOT_ORDER"] == nil && chip["HTTP_HOST"] == nil)
    chip["BOOT_ORDER"] = "0xf6"
    #expect(chip.text == long.replacing("# quiet\r\n", with: "# quiet\r\nBOOT_ORDER=0xf6\r\n"))
    #expect(chip.others(than: ChipSetting.known) == ["[pi4]", "BOOT_UART=1", "[gpio8=0]", "BOOT_ORDER=0xf7", "HTTP_HOST=example.com", "[config.txt]", "[all]", "BOOT_UART=1", "dtparam=spi=on"])
    // Setting the same value keeps the note.
    chip["BOOT_UART"] = "0"
    #expect(chip.text.contains("BOOT_UART=0 # quiet"))
}

@Test(arguments: ["", "\n", "[pi4]\nBOOT_UART=1\n"]) func findsAPlaceInAnyText(old: String) {
    var chip = EEPROMText(old, model: "pi5")
    chip["BOOT_UART"] = "0"
    #expect(chip["BOOT_UART"] == "0" && EEPROMText(chip.text, model: "pi5")["BOOT_UART"] == "0" && chip.text.hasSuffix(old))
    chip["HDMI_DELAY"] = "0"
    #expect(EEPROMText(chip.text, model: "pi5")["HDMI_DELAY"] == "0")
}

@Test func everySettingIsComplete() {
    let all = ChipSetting.groups.flatMap(\.settings)
    #expect(Set(all.map(\.key)).count == all.count && all.allSatisfy { !$0.info.isEmpty && !$0.name.isEmpty })
    for setting in all { for model in ["pi5", "pi500", "pi500plus", "cm5", "cm5io"] {
        let standard = setting.standard(model)
        switch setting.control {
        case .toggle(let on, let off): #expect([on, off].contains(standard))
        case .choice(let choices): #expect(choices.contains { $0.value == standard } && Set(choices.map(\.value)).count == choices.count)
        case .number(let range, _, let scale): #expect(Double(standard).map { range.contains($0 / scale) } ?? false, "\(setting.key)")
        case .flags: #expect(standard == "0")
        case .text, .certificate: #expect(standard.isEmpty)
        }
    } }
}

@Test func checksWhatPeopleEnter() {
    func problem(_ key: String, _ value: String) -> String? { ChipSetting.groups.flatMap(\.settings).first { $0.key == key }!.problem(value) }
    for (key, good, bad) in [("TFTP_IP", "192.168.1.99", "192.168.1"), ("TFTP_IP", "0.0.0.0", "1.2.3.256"), ("MAC_ADDRESS", "dc:a6:32:01:36:c2", "dc-a6-32-01-36-c2"), ("MAC_ADDRESS_OTP", "0,1", "0,8"), ("USB_MSD_EXCLUDE_VID_PID", "034700a0,a4231234", "0347:00a0"), ("HTTP_HOST", "my-server.local", "http://a"), ("HTTP_PORT", "8080", "0"), ("DHCP_OPTION97", "0x35695052", "35695052"), ("NETCONSOLE", "6665@169.254.1.1/,6666@/", "169.254.1.1"), ("TFTP_PREFIX_STR", "macos/", String(repeating: "a", count: 33))] {
        #expect(problem(key, good) == nil && problem(key, "") == nil && problem(key, bad) != nil, "\(key)")
    }
}

@MainActor @Test func bootOrder() {
    let chip = ChipSettings(text, version: nil, model: Model.named("pi5")!, start: .usb, world: .init(memory: UserDefaults(suiteName: "chip-none")!, folder: { nil }, change: { _ in }))
    #expect(chip.places.filter(\.isOn).map(\.source) == [.card, .usb, .nvme, .network] && chip.places.filter { !$0.isOn }.map(\.source) == [.http, .rpiboot] && chip.changes.isEmpty)
    chip.move(2, to: 0)
    #expect(chip.now["BOOT_ORDER"] == "0xf2416" && chip.changes.map(\.id) == ["BOOT_ORDER"])
    chip.move(0, to: 2)
    #expect(chip.changes.isEmpty && chip.now == chip.saved)
    #expect(chip.isNeeded(chip.places[1]) && !chip.isNeeded(chip.places[0]))
    chip.turn(chip.places[5], on: true)
    #expect(chip.now["BOOT_ORDER"] == "0xf32641" && chip.blocked == nil)
    chip.move(5, to: 0)
    #expect(chip.blocked != nil)
    chip.revert()
    chip.finish(with: .stop)
    #expect(chip.now["BOOT_ORDER"] == "0xe2641")
}

@MainActor @Test func defaultsLeaveNoLine() {
    let chip = ChipSettings(text, version: nil, model: Model.named("pi500plus")!, start: .nvme, world: .init(memory: UserDefaults(suiteName: "chip-none")!, folder: { nil }, change: { _ in })), all = ChipSetting.groups.flatMap(\.settings)
    let off = all.first { $0.key == "POWER_OFF_ON_HALT" }!, uart = all.first { $0.key == "BOOT_UART" }!
    #expect(chip.value(off) == "1")
    chip.set(off, to: "0")
    #expect(chip.now.text.hasSuffix("POWER_OFF_ON_HALT=0\n") && chip.changes.map(\.new) == ["Off"])
    chip.set(off, to: "1")
    chip.set(uart, to: "0")
    #expect(!chip.now.text.contains("POWER_OFF") && !chip.now.text.contains("BOOT_UART") && chip.changes.map(\.old) == ["On"])
}

/// Without a line, the chip uses layout 1, so that one needs none.
@MainActor @Test func showsTheMemoryLayout() {
    func chip(_ line: String) -> ChipSettings { ChipSettings("[all]\n" + line, version: nil, model: Model.named("pi5")!, start: .usb, world: .init(memory: UserDefaults(suiteName: "chip-none")!, folder: { nil }, change: { _ in })) }
    let layout = setting("SDRAM_BANKLOW"), fast = chip("SDRAM_BANKLOW=3\n"), one = chip("SDRAM_BANKLOW=1\n")
    #expect(chip("").value(layout) == "1" && one.value(layout) == "1" && one.changes.isEmpty && fast.value(layout) == "3")
    fast.set(layout, to: "1")
    #expect(fast.now.text == "[all]\n" && fast.changes.map(\.new) == ["Layout 1 (Default)"])
    // Pectin needs the default for deep sleep, and is at least as fast with it.
    guard case .choice(let choices) = layout.control else { Issue.record("not a menu"); return }
    #expect(choices.filter { $0.hint != nil }.map(\.value) == ["1"])
}

// MARK: Writing

/// A package like the one of Raspberry Pi, with its own software in it.
private func package(_ settings: String = text, code: String = "8f766213", time: Int = 1_796_195_647) -> Data {
    var data = Data()
    func number(_ value: UInt32) { withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
    func fill(to end: Int) { data.append(Data(repeating: 0xFF, count: end - data.count)) }
    func file(_ name: String, _ content: Data, at place: Int) {
        if place > data.count { let start = data.count; number(0x55AA_FEEF); number(UInt32(place - start - 8)); fill(to: place) }
        number(0x55AA_F11F); number(UInt32(content.count + 16)); data.append(Data(name.utf8)); data.append(Data(repeating: 0, count: 16 - name.utf8.count)); data.append(content)
        while data.count % 8 != 0 { data.append(0xFF) }
    }
    let software = Data("BUILD_TIMESTAMP=\(time)\0VERSION:\(code)abc\0".utf8)
    number(0x55AA_F00F); number(UInt32(software.count)); data.append(software)
    while data.count % 8 != 0 { data.append(0xFF) }
    // The protected part has a file with the same name.
    file("bootconf.txt", Data("old".utf8), at: 32 << 10)
    file("bootsys", Data(repeating: 7, count: 1001), at: 64 << 10)
    file("cacert.der", Data(repeating: 0, count: 2048), at: 200 << 10)
    file("bootconf.txt", Data(settings.utf8), at: 208 << 10)
    file("pubkey.bin", Data(repeating: 9, count: 512), at: 212 << 10)
    fill(to: 2 << 20)
    return data
}

@Test func changesOnlyItsFileInThePackage() throws {
    let old = package(), new = Data((text + "PSU_MAX_CURRENT=5000\n").utf8)
    var image = try EEPROMImage(old)
    #expect(image.data == old && image["bootconf.txt"] == Data(text.utf8) && image.version == "8f766213" && image.date == Date(timeIntervalSince1970: 1_796_195_647))
    try image.replace("bootconf.txt", with: new)
    #expect(image["bootconf.txt"] == new && image["cacert.der"]?.count == 2048 && image["bootsys"]?.count == 1001 && image["pubkey.bin"] == Data(repeating: 9, count: 512))
    let changed = zip(old, image.data).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
    #expect(changed.allSatisfy { (208 << 10 ..< 212 << 10).contains($0) })
    try image.replace("bootconf.txt", with: Data(text.utf8))
    #expect(image.data == old)
    try image.replace("cacert.der", with: Data(repeating: 3, count: 700))
    #expect(image["cacert.der"]?.count == 700 && image["bootconf.txt"] == Data(text.utf8))
    #expect(throws: EEPROMImage.Problem.self) { try image.replace("bootconf.txt", with: Data(repeating: 65, count: 4076)) }
    #expect(throws: EEPROMImage.Problem.self) { try image.replace("nothing", with: Data()) }
    for bad in [Data(), old.dropLast(), Data(repeating: 0xFF, count: 2 << 20), Data(repeating: 1, count: 2 << 20)] { #expect(throws: EEPROMImage.Problem.self) { try EEPROMImage(bad) } }
}

@Test func readsTheVersionOfTheChip() {
    let version = EEPROMUpdate.Version("2026/12/02 07:14:07 version 8f766213a0b1c2d3e4f5 (release)")
    #expect(version?.day == "2026-12-02" && version?.code == "8f766213" && version?.time == Date(timeIntervalSince1970: 1_796_195_647))
    #expect(EEPROMUpdate.Version("2026/12/02 07:14:07") == nil && EEPROMUpdate.Version("") == nil)
}

/// A chip, a boot volume, and Raspberry Pi’s server, all in one folder.
@MainActor private final class Bench {
    let place = FileManager.default.temporaryDirectory.appending(path: "chip-\(UUID().uuidString)"), memory: UserDefaults, name = "chip-\(UUID().uuidString)"
    var chip = text, version = "2026/12/02 07:14:07 version 8f766213abc (release)", start = "1", last = 0
    var boot: URL { place.appending(path: "BOOT") }
    var upd: URL { boot.appending(path: "pieeprom.upd") }
    var sig: URL { boot.appending(path: "pieeprom.sig") }

    init(folder: String = "latest", software: Data = package()) throws {
        memory = UserDefaults(suiteName: name)!
        for path in ["BOOT", folder] { try FileManager.default.createDirectory(at: place.appending(path: path), withIntermediateDirectories: true) }
        try software.write(to: place.appending(path: "\(folder)/pieeprom-2026-12-02.bin"))
    }
    func close() { try? FileManager.default.removeItem(at: place); memory.removePersistentDomain(forName: name) }

    func settings(version: String? = nil) -> ChipSettings {
        let boot = boot, version = version ?? self.version
        return ChipSettings(chip, version: version, model: Model.named("pi5")!, start: .usb, world: .init(source: place, store: place.appending(path: "store"), start: start, memory: memory, folder: { boot }, change: { work async throws(EEPROMUpdate.Problem) in try work(boot) }))
    }
    /// What the chip does when the Raspberry Pi starts. It takes the files only if they belong together and are newer than the last ones.
    func restart() throws {
        start = UUID().uuidString
        guard let data = try? Data(contentsOf: upd), let signature = try? String(contentsOf: sig, encoding: .utf8) else { return }
        let lines = signature.split(separator: "\n"), time = lines.count > 1 ? Int(lines[1].dropFirst(4)) ?? 0 : 0
        guard lines[0] == EEPROMImage.checksum(of: data), time > last, lines[2] == "target-soc: 2712" else { return }
        let image = try EEPROMImage(data)
        (chip, last) = (String(decoding: try #require(image["bootconf.txt"]), as: UTF8.self), time)
        version = "\(image.date!.formatted(.verbatim("\(year: .defaultDigits)/\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)", timeZone: .gmt, calendar: .init(identifier: .gregorian)))) version \(image.version!) (release)"
    }
    var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: boot.path)) ?? []).sorted() }
}
private func setting(_ key: String) -> ChipSetting { ChipSetting.groups.flatMap(\.settings).first { $0.key == key }! }

@MainActor @Test(arguments: ["latest", "default", "old/latest", "old/default"]) func changesTheChipWithARestart(folder: String) async throws {
    let bench = try Bench(folder: folder)
    defer { bench.close() }
    var chip = bench.settings()
    #expect(!chip.canApply && chip.refusal == nil)
    chip.move(2, to: 0)
    chip.set(setting("HDMI_DELAY"), to: "0")
    let goal = chip.now.text
    try await chip.apply()
    #expect(chip.state == .waiting(goal) && !chip.isChanged && bench.files == ["pieeprom.sig", "pieeprom.upd"] && bench.chip == text)
    // The app opens again before the restart.
    chip = bench.settings()
    await chip.check()
    #expect(chip.state == .waiting(goal) && chip.saved.text == goal && chip.places.first?.source == .nvme)
    try bench.restart()
    #expect(bench.chip == goal)
    chip = bench.settings()
    await chip.check()
    #expect(chip.state == .nothing && chip.saved.text == goal && bench.files.isEmpty && bench.memory.data(forKey: "eepromUpdate") == nil)
}

@MainActor @Test func doesntChangeTheChipAfterCancelling() async throws {
    let bench = try Bench()
    defer { bench.close() }
    let chip = bench.settings()
    chip.finish(with: .stop)
    try await chip.apply()
    try await chip.cancel()
    #expect(chip.state == .nothing && chip.now.text == text && bench.files.isEmpty && chip.end == .restart)
    // Changing everything back does the same.
    chip.finish(with: .stop)
    try await chip.apply()
    chip.finish(with: .restart)
    #expect(chip.isChanged)
    try await chip.apply()
    #expect(chip.state == .nothing && bench.files.isEmpty)
    try bench.restart()
    #expect(bench.chip == text)
}

@MainActor @Test func noticesThatTheChipDidntChange() async throws {
    let bench = try Bench()
    defer { bench.close() }
    var chip = bench.settings()
    chip.finish(with: .stop)
    let goal = chip.now.text
    try await chip.apply()
    bench.last = .max
    try bench.restart()
    chip = bench.settings()
    #expect(chip.state == .failed(goal) && chip.saved.text == text)
    await chip.check()
    #expect(chip.state == .failed(goal) && bench.files.isEmpty)
    chip.finishFailure(tryAgain: true)
    #expect(chip.state == .nothing && chip.now.text == goal && chip.end == .stop && chip.canApply)
    #expect(bench.settings().state == .nothing)
}

@MainActor @Test func noticesThatTheFilesAreGone() async throws {
    let bench = try Bench()
    defer { bench.close() }
    let chip = bench.settings()
    chip.finish(with: .stop)
    try await chip.apply()
    chip.set(setting("HDMI_DELAY"), to: "0")
    let now = chip.now
    try FileManager.default.removeItem(at: bench.sig)
    await chip.check()
    #expect(chip.state == .nothing && chip.saved.text == text && chip.now == now)
}

@MainActor @Test func takesOnlyTheRightSoftware() async throws {
    func problem(_ bench: Bench) async -> EEPROMUpdate.Problem? {
        defer { bench.close() }
        let chip = bench.settings()
        chip.finish(with: .stop)
        do throws(EEPROMUpdate.Problem) { try await chip.apply(); return nil } catch { #expect(bench.files.isEmpty && chip.isChanged && chip.state == .nothing && !chip.isBusy); return error }
    }
    #expect(await problem(try Bench(software: package(code: "12345678"))) == .notFound)
    #expect(await problem(try Bench(software: package(time: 1_796_195_648))) == .notFound)
    #expect(await problem(try Bench(software: package().dropLast(9))) == .damaged)
    #expect(await problem(try Bench(folder: "elsewhere")) == .notFound)
}

@MainActor @Test func respectsConfigTxt() async throws {
    for (line, isOff) in [("bootloader_update=0", true), (" bootloader_update = 0", true), ("#bootloader_update=0", false), ("bootloader_update=1", false)] {
        let bench = try Bench(), chip = bench.settings()
        defer { bench.close() }
        try Data("[all]\r\n\(line)\r\n".utf8).write(to: bench.boot.appending(path: "config.txt"))
        chip.finish(with: .stop)
        do throws(EEPROMUpdate.Problem) { try await chip.apply(); #expect(!isOff, "\(line)") } catch { #expect(isOff && error == .turnedOff && bench.files == ["config.txt"], "\(line)") }
    }
}

@MainActor @Test func refusesChipsThatItCantChange() {
    func refusal(_ chip: String, version: String? = "2026/12/02 07:14:07 version 8f766213 (release)", _ change: (ChipSettings) -> Void = { _ in }) -> String? {
        let memory = UserDefaults(suiteName: "chip-none")!, chip = ChipSettings(chip, version: version, model: Model.named("pi5")!, start: .usb, world: .init(memory: memory, folder: { nil }, change: { _ in }))
        chip.finish(with: .stop)
        change(chip)
        #expect(chip.canApply == (chip.refusal == nil))
        return chip.refusal
    }
    #expect(refusal(text) == nil && refusal(text + "SIGNED_BOOT=0\nENABLE_SELF_UPDATE=1\n") == nil)
    for bad in ["SIGNED_BOOT=1", "SIGNED_BOOT = 1", "ENABLE_SELF_UPDATE=0", "FREEZE_VERSION=1", "[pi4]\nFREEZE_VERSION=1", "HTTP_CACERT_HASH=abc", "# " + String(repeating: "a", count: 1000)] { #expect(refusal(text + bad + "\n") != nil, "\(bad)") }
    #expect(refusal("error=1 error_msg=\"x\"") != nil && refusal(text, version: nil) != nil && refusal(text, version: "?") != nil)
    #expect(refusal(text) { $0.set(setting("HTTP_PATH"), to: String(repeating: "a", count: 990)) } != nil)
    // With the same certificate, nothing gets lost.
    let certificate = Data([1, 2, 3])
    #expect(refusal(text + "HTTP_CACERT_HASH=\(EEPROMImage.checksum(of: certificate).uppercased())\n") { $0.use(certificate: certificate) } == nil)
}

@MainActor @Test func putsTheCertificateIntoThePackage() async throws {
    let bench = try Bench(), chip = bench.settings(), certificate = Data(repeating: 5, count: 900)
    defer { bench.close() }
    chip.use(certificate: certificate)
    try await chip.apply()
    let image = try EEPROMImage(try Data(contentsOf: bench.upd))
    #expect(image["cacert.der"] == certificate && String(decoding: image["bootconf.txt"]!, as: UTF8.self).hasSuffix("HTTP_CACERT_HASH=\(EEPROMImage.checksum(of: certificate))\n"))
}

@MainActor @Test func restoresTheDefaults() {
    let other = "[all]\nNEW_KEY=1\nBOOT_UART=0\nBOOT_ORDER=0xf1\nHDMI_DELAY=0\n[pi4]\nBOOT_UART=0\n", chip = ChipSettings(other, version: nil, model: Model.named("pi5")!, start: .card, world: .init(memory: UserDefaults(suiteName: "chip-none")!, folder: { nil }, change: { _ in }))
    chip.restoreDefaults()
    #expect(chip.now["BOOT_ORDER"] == "0xf461" && chip.now["BOOT_UART"] == "1" && chip.now["HDMI_DELAY"] == nil && chip.now["NEW_KEY"] == "1" && chip.now.text.hasSuffix("[pi4]\nBOOT_UART=0\n"))
    #expect(chip.places.filter(\.isOn).map(\.source) == [.card, .nvme, .usb])
    chip.restoreDefaults()
    chip.revert()
    #expect(chip.now.text == other)
}

// MARK: Versions

@Test func readsTheVersionsOfRaspberryPi() {
    let list = """
    # version   build_epoch  fw_git_hash  release  mfg_ver
    2026-12-02  1796195647   8f766213     default  3
    2026-12-15  1797351855   1b63b74c     latest   3
    2026-04-27  1777248418   c2a7b9d3     old      
    2025-01-22  1737504000   0aa1bb2c     old
    broken line
    """
    let notes = """
    # Notes
    ## 2026-12-15: Wake for suspend on CEC <Routing Change> (latest)
    * 2712: One
      more
      and more
    ## 2026-12-02: Promote pieeprom-2026-12-02 to the default release (default)
    ## 2026-12-02: 2712: Fix an intermittent hang (latest)
    * Two
    2026-04-27: HTTP: Improve it (latest)
    * Three
    ## 2025-02-01: Promote 2025-01-22 to the default release (default)
    """
    let all = EEPROMRelease.all(list: list, notes: notes)
    #expect(all.map(\.id) == ["2026-12-15", "2026-12-02", "2026-04-27", "2025-01-22"])
    #expect(all.map(\.isRecommended) == [false, true, false, true] && all.map(\.level) == [3, 3, 0, 0])
    #expect(all.map(\.title) == ["Wake for suspend on CEC <Routing Change>", "Fix an intermittent hang", "HTTP: Improve it", nil])
    #expect(all[0].notes == "• One\nmore and more" && all[1].notes == "• Two" && all[2].notes == "• Three")
    #expect(all[1].version == EEPROMUpdate.Version("2026/12/02 07:14:07 version 8f766213abc (release)"))
    for line in ["## 2025-02-01: Promote 2025-01-22 to default release (default)", "## 2025-02-01: Promote the 2025-01-22 release to default (default)", "## 2025-01-22: Fix it (default) (automatic update)"] {
        #expect(EEPROMRelease.all(list: list, notes: line).filter { $0.id == "2025-01-22" }.map(\.isRecommended) == [true])
    }
    #expect(EEPROMRelease.oldest(for: "pi5", memory: 8 << 30) == "2024-07-30" && EEPROMRelease.oldest(for: "pi5", memory: 16 << 30) == "2025-01-13" && EEPROMRelease.oldest(for: "pi500plus", memory: 16 << 30) == "2025-09-23")
    #expect(EEPROMRelease.all(list: "<html>Not found</html>", notes: "").isEmpty)
}

@MainActor @Test func changesTheVersionAndKeepsTheSettings() async throws {
    let bench = try Bench()
    defer { bench.close() }
    let old = EEPROMUpdate.Version(day: "2026-04-27", time: Date(timeIntervalSince1970: 1_777_248_418), code: "c2a7b9d3")
    try package(code: old.code, time: 1_777_248_418).write(to: bench.place.appending(path: "latest/pieeprom-2026-04-27.bin"))
    var chip = bench.settings()
    let first = chip.version
    chip.target = old
    #expect(chip.canApply && chip.isOlder && chip.needsDownload && chip.changes.map(\.about) == ["Older version"])
    chip.revert()
    #expect(!chip.isChanged)
    // Together with a setting.
    chip.target = old
    chip.set(setting("HDMI_DELAY"), to: "0")
    let goal = chip.now.text
    try await chip.apply()
    #expect(chip.state == .waiting(goal) && !chip.isChanged)
    chip = bench.settings()
    #expect(chip.target == old && !chip.isChanged)
    try bench.restart()
    chip = bench.settings()
    await chip.check()
    #expect(chip.state == .nothing && chip.version == old && bench.chip == goal && bench.files.isEmpty)
    // And forward again, without a setting. The chip needs a newer time, which takes a second.
    bench.last = 0
    chip.target = first
    #expect(!chip.isOlder && chip.changes.map(\.about) == ["Newer version"])
    try await chip.apply()
    try bench.restart()
    chip = bench.settings()
    #expect(chip.state == .nothing && chip.version == first && bench.chip == goal)
}

/// A board can refuse an older version, and then its settings are the same as before.
@MainActor @Test func noticesThatTheVersionStayed() async throws {
    let bench = try Bench()
    defer { bench.close() }
    let old = EEPROMUpdate.Version(day: "2026-04-27", time: Date(timeIntervalSince1970: 1_777_248_418), code: "c2a7b9d3")
    try package(code: old.code, time: 1_777_248_418).write(to: bench.place.appending(path: "latest/pieeprom-2026-04-27.bin"))
    var chip = bench.settings()
    chip.target = old
    try await chip.apply()
    bench.start = "2"
    chip = bench.settings()
    #expect(chip.state == .failed(text) && chip.target == chip.version)
    chip.finishFailure(tryAgain: true)
    #expect(chip.target == old && chip.canApply)
    chip.revert()
    #expect(chip.target == chip.version && !chip.isChanged)
    // Choosing it and cancelling leaves nothing either.
    chip.target = old
    try await chip.apply()
    try await chip.cancel()
    #expect(chip.state == .nothing && chip.target == chip.version && bench.files.isEmpty)
}

@MainActor @Test func downloadsEveryVersionOnlyOnce() async throws {
    let bench = try Bench()
    defer { bench.close() }
    var chip = bench.settings()
    chip.set(setting("HDMI_DELAY"), to: "0")
    #expect(chip.needsDownload)
    try await chip.apply()
    try bench.restart()
    try FileManager.default.removeItem(at: bench.place.appending(path: "latest"))
    chip = bench.settings()
    chip.set(setting("HDMI_DELAY"), to: "4")
    #expect(!chip.needsDownload)
    bench.last = 0
    try await chip.apply()
    try bench.restart()
    #expect(bench.chip == chip.saved.text)
    // A damaged file counts as none.
    let store = bench.place.appending(path: "store"), file = try #require(try FileManager.default.contentsOfDirectory(at: store, includingPropertiesForKeys: nil).first)
    try Data("no".utf8).write(to: file)
    #expect(bench.settings().needsDownload)
}

/// The chip knows only the day of the build.
@MainActor @Test func findsAFileThatIsNamedAfterTheNextDay() async throws {
    let bench = try Bench()
    defer { bench.close() }
    try FileManager.default.moveItem(at: bench.place.appending(path: "latest/pieeprom-2026-12-02.bin"), to: bench.place.appending(path: "latest/pieeprom-2026-12-03.bin"))
    let chip = bench.settings()
    chip.set(setting("HDMI_DELAY"), to: "0")
    try await chip.apply()
    #expect(bench.files.count == 2)
}
