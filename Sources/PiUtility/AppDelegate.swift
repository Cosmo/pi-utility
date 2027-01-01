import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Changes are only in the app until someone applies them.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard StartupDocuments.shared.isChanged || ChipSettings.shared?.isChanged == true else { return .terminateNow }
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = ("Are you sure you want to quit?", "Changes you haven’t applied will be lost.")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit").hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
