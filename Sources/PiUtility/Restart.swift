import Carbon

/// Restarts like the Apple menu, so that other apps can still ask about their changes.
enum Restart {
    private static var system: NSAppleEventDescriptor { NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow") }

    /// Pectin asks people to unmount BOOT first. If that fails, the Raspberry Pi keeps running. False if only the Apple menu can restart it.
    @MainActor static func unmountAndRestart(_ boot: BootVolume) async -> Bool {
        let isAllowed = await isAllowed()
        await boot.unmount()
        guard boot.problem == nil else { return true }
        return isAllowed ? await now() : false
    }

    /// macOS asks people the first time.
    private static func isAllowed() async -> Bool {
        await onItsOwn { system.aeDesc.map { AEDeterminePermissionToAutomateTarget($0, AEEventClass(kCoreEventClass), AEEventID(kAERestart), true) } == noErr }
    }
    private static func now() async -> Bool {
        await onItsOwn {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAERestart), targetDescriptor: system, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            return (try? event.sendEvent(options: .noReply, timeout: 60)) != nil
        }
    }
    /// The question holds up the thread that asks.
    private static func onItsOwn(_ work: @escaping @Sendable () -> Bool) async -> Bool {
        await withCheckedContinuation { next in Thread.detachNewThread { next.resume(returning: work()) } }
    }
}
