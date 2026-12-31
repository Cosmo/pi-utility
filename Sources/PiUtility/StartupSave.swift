import Foundation

/// A line of config.txt, or a word of cmdline.txt, that applying adds or takes away.
struct StartupChange: Identifiable, Equatable {
    let id: Int, isNew: Bool, text: String

    static func all(from old: String, to new: String, of file: StartupFile) -> [StartupChange] {
        func pieces(_ text: String) -> [String] { file == .options ? text.split(whereSeparator: \.isWhitespace).map(String.init) : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) }
        let before = pieces(old), after = pieces(new), difference = after.difference(from: before)
        var gone = Set<Int>(), added = Set<Int>(), found: [StartupChange] = [], (a, b) = (0, 0)
        for change in difference { switch change { case .remove(let at, _, _): gone.insert(at); case .insert(let at, _, _): added.insert(at) } }
        func add(_ text: String, isNew: Bool) { if !text.allSatisfy(\.isWhitespace) { found.append(StartupChange(id: found.count, isNew: isNew, text: text)) } }
        while a < before.count || b < after.count {
            if gone.contains(a) { add(before[a], isNew: false); a += 1 } else if added.contains(b) { add(after[b], isNew: true); b += 1 } else { (a, b) = (a + 1, b + 1) }
        }
        return found
    }
}

/// Writes the files to the volume. The old file stays in place until the new one is on the drive and can be read again.
enum StartupSave {
    struct Item: Sendable { let file: StartupFile, old: Data, new: Data }
    enum Problem: Error, Equatable {
        /// Someone else changed the file.
        case changed(StartupFile)
        /// The files that were saved before the problem have their new text.
        case failed(String, saved: [StartupFile])
        case damaged(StartupFile)
    }

    /// Names with the time, so that a backup never replaces another one.
    static func backups(of files: [StartupFile], in folder: URL?, at date: Date) -> [StartupFile: String] {
        let time = date.formatted(Date.VerbatimFormatStyle(format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)", timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        return Dictionary(uniqueKeysWithValues: files.map { file in
            let names = ["\(file.rawValue).\(time).bak"] + (2...99).map { "\(file.rawValue).\(time)-\($0).bak" }
            return (file, names.first { name in folder.map { !FileManager.default.fileExists(atPath: $0.appending(path: name).path) } ?? true } ?? names[0])
        })
    }

    static func write(_ items: [Item], to folder: URL, backups: [StartupFile: String]) throws(Problem) {
        for item in items { guard read(folder.appending(path: item.file.rawValue)) == item.old else { throw .changed(item.file) } }
        var made: [URL] = [], ready: [(StartupFile, URL, Data)] = [], saved: [StartupFile] = []
        func give(up reason: String) -> Problem {
            // Only what this function made. A backup stays if its file was saved.
            made.forEach { unlink($0.path) }
            return .failed(reason, saved: saved)
        }
        func put(_ data: Data, _ name: String) throws(Problem) -> URL {
            let url = folder.appending(path: name), file = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            guard file >= 0 else { throw give(up: String(cString: strerror(errno))) }
            made.append(url)
            var left = data[...], error: Int32 = 0
            while !left.isEmpty, error == 0 {
                let count = left.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
                if count > 0 { left = left.dropFirst(count) } else { error = count < 0 ? errno : EIO }
            }
            // Until the drive itself has it.
            if error == 0, fcntl(file, F_FULLFSYNC) != 0, fsync(file) != 0 { error = errno }
            close(file)
            guard error == 0 else { throw give(up: String(cString: strerror(error))) }
            guard read(url) == data else { throw give(up: "The drive didn’t keep the new text.") }
            return url
        }
        for item in items { if let name = backups[item.file] { _ = try put(item.old, name) } }
        for item in items { ready.append((item.file, try put(item.new, ".\(item.file.rawValue).\(UUID().uuidString.prefix(8))"), item.new)) }
        for (file, url, data) in ready {
            let place = folder.appending(path: file.rawValue)
            guard rename(url.path, place.path) == 0 else { throw give(up: String(cString: strerror(errno))) }
            made.removeAll { $0 == url || $0.lastPathComponent == backups[file] }
            guard read(place) == data else { throw .damaged(file) }
            saved.append(file)
        }
        let directory = open(folder.path, O_RDONLY)
        if directory >= 0 { if fcntl(directory, F_FULLFSYNC) != 0 { fsync(directory) }; close(directory) }
    }

    /// From the drive, not from memory.
    private static func read(_ url: URL) -> Data? { try? Data(contentsOf: url, options: .uncached) }
}
