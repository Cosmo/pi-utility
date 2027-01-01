import Darwin
import Foundation

/// Brings new settings to the chip. Only its own software can write to it, and that takes both files from the boot volume the next time the Raspberry Pi starts.
enum EEPROMUpdate {
    static let image = "pieeprom.upd", signature = "pieeprom.sig"

    enum Problem: Error, Equatable {
        case cancelled, offline, notFound, damaged, tooLong
        /// config.txt keeps the chip from looking for the files.
        case turnedOff
        case failed(String)
    }

    /// The software on the chip, from “2026/12/02 07:14:07 version 8f766213… (release)”.
    struct Version: Codable, Equatable, Sendable {
        let day: String, time: Date, code: String
        init(day: String, time: Date, code: String) { (self.day, self.time, self.code) = (day, time, code) }
        init?(_ text: String) {
            guard let time = EEPROM.date(text), let code = text.firstMatch(of: /version ([0-9a-f]{8})/)?.output.1 else { return nil }
            (day, self.time, self.code) = (String(text.prefix(10)).replacing("/", with: "-"), time, String(code))
        }
        /// A file can have the day after its build in its name, which the chip doesn’t know.
        static func == (one: Self, other: Self) -> Bool { one.code == other.code && one.time == other.time }
        fileprivate var nextDay: String { time.addingTimeInterval(86_400).formatted(.iso8601.year().month().day()) }
    }

    /// Pectin needs it, see its `docs/sleep.md`.
    static let firstWithDeepSleep = "2026-12-02"

    // MARK: Software

    static let source = URL(string: "https://raw.githubusercontent.com/raspberrypi/rpi-eeprom/master/firmware-2712/")!

    /// Settings can only be replaced together with the software, even if its version stays. So the app keeps what it once downloaded.
    static func software(_ version: Version, from source: URL = source, store: URL?) async throws(Problem) -> EEPROMImage {
        if let image = stored(version, in: store) { return image }
        let image = try await download(version, from: source)
        if let store {
            try? FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
            try? image.data.write(to: place(of: version, in: store), options: .atomic)
        }
        return image
    }
    /// Where macOS can delete it if space runs out.
    static let store = URL.cachesDirectory.appending(path: "local.pi-utility/EEPROM")
    private static func place(of version: Version, in store: URL) -> URL { store.appending(path: "pieeprom-\(version.code).bin") }
    static func stored(_ version: Version, in store: URL?) -> EEPROMImage? {
        guard let store, let data = try? Data(contentsOf: place(of: version, in: store)), let image = try? EEPROMImage(data), image.version == version.code, image.date == version.time else { return nil }
        return image
    }

    private static func download(_ version: Version, from source: URL) async throws(Problem) -> EEPROMImage {
        // Raspberry Pi moves older versions from one folder to the next.
        for day in [version.day, version.nextDay] { for folder in ["latest", "default", "old/latest", "old/default"] {
            let data: Data, answer: URLResponse
            do { (data, answer) = try await URLSession.shared.data(from: source.appending(path: "\(folder)/pieeprom-\(day).bin")) } catch let error as URLError {
                if error.code == .fileDoesNotExist { continue }
                throw error.code == .cancelled ? .cancelled : .offline
            } catch { throw .offline }
            if let answer = answer as? HTTPURLResponse, answer.statusCode != 200 { if answer.statusCode == 404 { continue } else { throw .offline } }
            guard let image = try? EEPROMImage(data) else { throw .damaged }
            // Another one from the same day.
            guard image.version == version.code, image.date == version.time else { continue }
            return image
        } }
        throw .notFound
    }

    static func add(_ settings: String, certificate: Data?, to image: EEPROMImage) throws(Problem) -> Data {
        var image = image
        do {
            try image.replace(EEPROMImage.settings, with: Data(settings.utf8))
            if let certificate { try image.replace(EEPROMImage.certificate, with: certificate) }
        } catch { if case .tooLong = error { throw .tooLong } else { throw .damaged } }
        guard image[EEPROMImage.settings] == Data(settings.utf8) else { throw .damaged }
        return image.data
    }

    // MARK: Boot volume

    /// The chip ignores an image without its signature. So that comes last, and an interruption leaves nothing that it would take.
    static func write(_ data: Data, at date: Date, to folder: URL) throws(Problem) {
        if let config = try? String(contentsOf: folder.appending(path: StartupFile.config.rawValue), encoding: .utf8), config.contains(/(?m)^\s*bootloader_update\s*=\s*0/) { throw .turnedOff }
        try remove(from: folder)
        do throws(Problem) {
            try put(data, image, in: folder)
            try put(EEPROMImage.signature(of: data, at: date), signature, in: folder)
        } catch {
            try? remove(from: folder)
            throw error
        }
    }
    static func remove(from folder: URL) throws(Problem) {
        for name in [signature, image] { guard unlink(folder.appending(path: name).path) == 0 || errno == ENOENT else { throw .failed(String(cString: strerror(errno))) } }
        sync(folder)
    }
    /// The checksum of the files that wait there.
    static func waiting(in folder: URL) -> String? {
        guard FileManager.default.fileExists(atPath: folder.appending(path: image).path), let text = try? String(contentsOf: folder.appending(path: signature), encoding: .utf8) else { return nil }
        return text.split(whereSeparator: \.isNewline).first.map(String.init)
    }

    private static func put(_ data: Data, _ name: String, in folder: URL) throws(Problem) {
        let url = folder.appending(path: name), file = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
        guard file >= 0 else { throw .failed(String(cString: strerror(errno))) }
        var left = data[...], error: Int32 = 0
        while !left.isEmpty, error == 0 {
            let count = left.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
            if count > 0 { left = left.dropFirst(count) } else { error = count < 0 ? errno : EIO }
        }
        // Until the drive itself has it.
        if error == 0, fcntl(file, F_FULLFSYNC) != 0, fsync(file) != 0 { error = errno }
        close(file)
        guard error == 0 else { throw .failed(String(cString: strerror(error))) }
        guard (try? Data(contentsOf: url, options: .uncached)) == data else { throw .failed("The drive didn’t keep the new settings.") }
        sync(folder)
    }
    private static func sync(_ folder: URL) {
        let directory = open(folder.path, O_RDONLY)
        if directory >= 0 { if fcntl(directory, F_FULLFSYNC) != 0 { fsync(directory) }; close(directory) }
    }

    // MARK: After the restart

    /// What the app put on the volume, until it knows what became of it.
    struct Record: Codable, Equatable { let settings: String, checksum: String, start: String; var version: Version? }
    enum State: Equatable { case nothing, waiting(String), failed(String) }

    static func state(of record: Record?, settings: String, version: Version?, start: String) -> State {
        guard let record else { return .nothing }
        if record.start == start { return .waiting(record.settings) }
        return isSame(record.settings, settings) && (record.version == nil || record.version == version) ? .nothing : .failed(record.settings)
    }
    static func isSame(_ one: String, _ other: String) -> Bool {
        func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        return lines(one) == lines(other)
    }
    /// A different one after each start. The clock could be wrong.
    static let thisStart: String = {
        var size = 64, text = [UInt8](repeating: 0, count: 64)
        return sysctlbyname("kern.bootsessionuuid", &text, &size, nil, 0) == 0 ? String(decoding: text.prefix { $0 != 0 }, as: UTF8.self) : ""
    }()
}
