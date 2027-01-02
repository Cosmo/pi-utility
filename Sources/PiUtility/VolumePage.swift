import SwiftUI
import UniformTypeIdentifiers

/// The volume that the Raspberry Pi starts from. macOS hides it, so this is the way to its files.
struct VolumePage: View {
    let go: (Page) -> Void
    private let boot = BootVolume.shared

    /// Nothing until the app has looked for it, or if there is none.
    @MainActor static func state(of boot: BootVolume) -> String { boot.exists == true ? boot.folder == nil ? "Not Mounted" : "Mounted" : "" }

    var body: some View {
        if boot.exists == false {
            ContentUnavailableView(tr("No Boot Volume"), systemImage: "externaldrive", description: Text(tr("Connect a drive with Pectin to see its boot volume.")))
        } else if boot.exists == true {
            Form {
                Section { volume } footer: {
                    Text(tr(boot.folder == nil ? "Mount this volume to view and change startup files. An administrator password is required." : "Your Raspberry Pi starts from the files on this volume. Unmount it before you restart or disconnect the drive.")).foregroundStyle(.secondary)
                }
                if boot.folder != nil {
                    Section(tr("Settings Files")) {
                        file(.config, .hardware)
                        file(.options, .startup)
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(nsImage: Self.icon).resizable().frame(width: 36, height: 36).opacity(boot.folder == nil ? 0.5 : 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("BOOT")
                HStack(spacing: 4) {
                    if boot.problem != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow) }
                    Text(tr(boot.problem ?? Self.state(of: boot))).foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if boot.isBusy { ProgressView().controlSize(.small) }
            Group {
                if let folder = boot.folder {
                    Button(tr("Show in Finder")) { NSWorkspace.shared.open(folder) }
                    Button(tr("Unmount")) { Task { await boot.unmount() } }
                } else { Button(tr("Mount…")) { Task { await boot.mount() } } }
            }
            .disabled(boot.isBusy)
        }
    }

    private func file(_ file: StartupFile, _ page: Page) -> some View {
        Button {
            StartupDocuments.shared.wantsBoot = true
            go(page)
        } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(tr(page.rawValue))
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            } label: { Text(file.rawValue).monospaced() }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The drive in Finder.
    private static let icon = NSImage(contentsOfFile: "/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/Internal.icns") ?? NSWorkspace.shared.icon(for: .volume)
}
