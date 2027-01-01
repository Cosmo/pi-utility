import AppKit
import DiskArbitration
import Foundation
import IOKit

/// The small volume with config.txt and cmdline.txt. macOS leaves it closed, and only an administrator can open it.
@MainActor @Observable final class BootVolume {
    typealias Files = [StartupFile: Data]
    static let shared = BootVolume()
    /// Nothing until the app has looked for it.
    private(set) var exists: Bool?
    /// What is on the volume now. Empty while it isn’t mounted.
    private(set) var files = Files()
    /// Whether the files are known. They stay closed until someone opens the page, because macOS may ask for permission first.
    private(set) var isRead = false
    private var readsFiles = false
    /// Where Finder shows the volume. Nothing while it isn’t mounted.
    private(set) var folder: URL?
    struct Facts: Equatable, Sendable {
        /// The drive it is on.
        var drive: String?, size: Int64?, free: Int64?
    }
    private(set) var facts = Facts()
    /// Whether it is being mounted or unmounted.
    private(set) var isBusy = false
    /// Why the last step didn’t work.
    private(set) var problem: String?

    /// Reads the files if the volume is mounted already.
    func refresh() async {
        let reads = readsFiles
        let (volume, files, free) = await Task.detached { let volume = Self.find(); return (volume, reads ? volume?.path.map(Self.read) ?? [:] : [:], volume?.path.flatMap(Self.free)) }.value
        // The page may have opened in the meantime.
        guard reads == readsFiles else { return }
        (exists, folder, self.files, isRead) = (volume != nil, volume?.path, files, reads)
        facts = Facts(drive: volume?.drive, size: volume?.size, free: free)
    }

    /// Opens the files for the page.
    func open() async {
        readsFiles = true
        await refresh()
        StartupDocuments.shared.follow(self)
    }

    /// Follows the volume from the start, so that its row is there when the page opens. Finder and other apps can unmount it too.
    func watch() async {
        await refresh()
        if isRead { StartupDocuments.shared.follow(self) }
        let changes = AsyncStream<Void> { stream in
            let center = NSWorkspace.shared.notificationCenter
            let watchers = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification].map { center.addObserver(forName: $0, object: nil, queue: nil) { _ in stream.yield() } }
            // Someone may have put new files on it.
            let front = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in stream.yield() }
            nonisolated(unsafe) let all = watchers, other = front
            stream.onTermination = { _ in all.forEach(center.removeObserver); NotificationCenter.default.removeObserver(other) }
        }
        for await _ in changes where !isBusy {
            await refresh()
            if isRead { StartupDocuments.shared.follow(self) }
        }
    }

    /// Needs no password. The caller has the names of the backups, because people see them first.
    func save(_ items: [StartupSave.Item], backups: [StartupFile: String]) async throws(StartupSave.Problem) {
        guard !isBusy else { throw .failed("BOOT is in use. Try again.", saved: []) }
        (isBusy, problem) = (true, nil)
        defer { isBusy = false }
        // Finder may have unmounted it.
        await refresh()
        guard let folder else { throw .failed("BOOT isn’t mounted.", saved: []) }
        let result = await Task.detached { Result { () throws(StartupSave.Problem) in try StartupSave.write(items, to: folder, backups: backups) } }.value
        await refresh()
        try result.get()
    }

    /// Mounts the volume if needed, and lets it change only after that.
    func change(_ work: @escaping @Sendable (URL) throws(EEPROMUpdate.Problem) -> Void) async throws(EEPROMUpdate.Problem) {
        guard !isBusy else { throw .failed("BOOT is in use. Try again.") }
        // Finder may have unmounted it.
        await refresh()
        if folder == nil { await mount() }
        guard let folder else { if exists == false { throw .failed("The boot volume wasn’t found.") } else if let problem { throw .failed(problem) } else { throw .cancelled } }
        (isBusy, problem) = (true, nil)
        defer { isBusy = false }
        let result = await Task.detached { Result { () throws(EEPROMUpdate.Problem) in try work(folder) } }.value
        await refresh()
        try result.get()
    }

    /// Asks for the password. After that, the app and Finder can change its files.
    /// Like pectin-boot, it keeps the volume out of the sidebar. Otherwise Spotlight indexes it and keeps it from being unmounted for a while.
    func mount() async {
        (isBusy, problem) = (true, nil)
        defer { isBusy = false }
        guard let volume = await Task.detached(operation: { Self.find() }).value else { return exists = false }
        if volume.path == nil, case .failure(let error) = await Self.run("/usr/sbin/diskutil mount nobrowse " + volume.disk, to: "mount BOOT") {
            if error == .other { problem = "BOOT couldn’t be mounted." }
            return
        }
        await refresh()
        StartupDocuments.shared.follow(self)
    }

    /// Needs no password. The page keeps the settings.
    func unmount() async {
        (isBusy, problem) = (true, nil)
        defer { isBusy = false }
        await refresh()
        guard folder != nil, let disk = await Task.detached(operation: { Self.find()?.disk }).value else { return }
        if await !Self.unmount(disk) { problem = "BOOT couldn’t be unmounted because it’s in use. Close any open files, then try again." }
        await refresh()
    }

    @concurrent nonisolated private static func unmount(_ disk: String) async -> Bool {
        let tool = Process()
        (tool.executableURL, tool.arguments, tool.standardOutput, tool.standardError) = (URL(filePath: "/usr/sbin/diskutil"), ["unmount", disk], FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? tool.run()) != nil else { return false }
        tool.waitUntilExit()
        return tool.terminationStatus == 0
    }

    // MARK: Files

    nonisolated private static func read(_ folder: URL) -> Files {
        Files(uniqueKeysWithValues: StartupFile.allCases.compactMap { file in (try? Data(contentsOf: folder.appending(path: file.rawValue))).map { (file, $0) } })
    }

    nonisolated private static func free(_ folder: URL) -> Int64? {
        var disk = statfs()
        return statfs(folder.path, &disk) == 0 ? Int64(disk.f_bavail) * Int64(disk.f_bsize) : nil
    }

    private enum Problem: Error { case cancelled, other }
    /// The window for the password blocks its thread, so it gets one of its own.
    nonisolated private static func run(_ script: String, to purpose: String) async -> Result<String, Problem> {
        let quoted = script.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
        let source = "do shell script \"\(quoted)\" with prompt \"Pi Utility wants to \(purpose).\" with administrator privileges without altering line endings"
        return await withCheckedContinuation { next in
            Thread.detachNewThread {
                var error: NSDictionary?
                let text = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
                next.resume(returning: text.map(Result.success) ?? .failure(error?[NSAppleScript.errorNumber] as? Int == userCanceledErr ? .cancelled : .other))
            }
        }
    }
    nonisolated private static let userCanceledErr = -128

    // MARK: Disks

    private struct Partition { let name: String, isWhole: Bool }

    /// The disks below a folder, from the volume down to the drive.
    nonisolated private static func partitions(of folder: String) -> [Partition] {
        var disk = statfs()
        guard statfs(folder, &disk) == 0 else { return [] }
        let name = withUnsafeBytes(of: disk.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }.replacing("/dev/", with: "")
        var service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, name)), found: [Partition] = []
        while service != 0 {
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            // The volume and its container are not partitions of a drive.
            if IOObjectConformsTo(service, "IOMedia") != 0, let name = value("BSD Name") as? String { found.append(Partition(name: name, isWhole: value("Whole") as? Bool ?? false)) }
            var parent: io_registry_entry_t = 0
            IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent)
            IOObjectRelease(service)
            service = parent
        }
        guard let drive = found.last(where: \.isWhole)?.name else { return [] }
        return found.filter { $0.name.wholeMatch(of: /disk\d+(s\d+)?/) != nil && ($0.name == drive || $0.name.hasPrefix(drive + "s")) }
    }

    private struct Volume { let disk: String, path: URL?, drive: String?, size: Int64? }
    /// On the drive of the running macOS, or the only one on any drive.
    nonisolated private static func find() -> Volume? {
        var services: io_iterator_t = 0
        guard let drive = partitions(of: "/").last?.name, let session = DASessionCreate(nil),
              IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMedia"), &services) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(services) }
        var found: [Volume] = []
        while case let service = IOIteratorNext(services), service != 0 {
            defer { IOObjectRelease(service) }
            func value(_ key: String) -> String? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String }
            guard value("Content") == "C12A7328-F81F-11D2-BA4B-00A0C93EC93B", let name = value("BSD Name"), name.wholeMatch(of: /disk\d+s\d+/) != nil,
                  let disk = DADiskCreateFromBSDName(nil, session, name), let about = DADiskCopyDescription(disk) as? [String: Any],
                  about[kDADiskDescriptionVolumeNameKey as String] as? String == "BOOT" else { continue }
            let model = (about[kDADiskDescriptionDeviceModelKey as String] as? String)?.trimmingCharacters(in: .whitespaces)
            found.append(Volume(disk: name, path: about[kDADiskDescriptionVolumePathKey as String] as? URL, drive: model?.isEmpty == true ? nil : model, size: (about[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value))
        }
        let own = found.filter { $0.disk.hasPrefix(drive + "s") }
        return own.count == 1 ? own[0] : own.isEmpty && found.count == 1 ? found[0] : nil
    }
}
