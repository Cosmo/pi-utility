import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Changes are only in the app until someone applies them.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard StartupDocuments.shared.isChanged || ChipSettings.shared?.isChanged == true else { return .terminateNow }
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = (tr("Are you sure you want to quit?"), tr("Changes you haven’t applied will be lost."))
        alert.addButton(withTitle: tr("Cancel"))
        alert.addButton(withTitle: tr("Quit")).hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
