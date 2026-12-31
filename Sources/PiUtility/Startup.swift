import SwiftUI

/// The settings in config.txt and cmdline.txt, on the startup volume or in a folder.
struct StartupPage: View {
    let model: Model, screen: Screen, isShown: Bool, page: Page
    private let documents = StartupDocuments.shared, boot = BootVolume.shared
    @State private var isApplying = false
    /// Another location with settings, which would replace changes. Nothing inside is the startup volume.
    @State private var waiting: URL??
    @State private var problem: (title: String, reason: String)?
    /// Whether another app changed the volume.
    @State private var isOutdated = false
    @State private var isRestarting = false
    private var canApply: Bool { isShown && !documents.files.isEmpty && (documents.isChanged || documents.isNew) }

    var body: some View {
        VStack(spacing: 0) {
            if !documents.files.isEmpty {
                if page == .startup { Text("These settings apply to every Raspberry Pi.").foregroundStyle(.secondary).padding(.horizontal, 10).frame(maxWidth: 704, alignment: .leading).padding(.horizontal, 20).padding(.top, 6) } else { Divider() }
                StartupRows(page: page).id(page)
            } else if boot.exists == false || boot.isRead { nothing.frame(maxHeight: .infinity) } else { Spacer(minLength: 0) }
            Divider()
            LocationBar(model: model, apply: apply, revert: revert, restart: { isRestarting = true }, choose: choose)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { FileCatcher(isActive: isShown, open: drop) }
        .background(.background)
        .onChange(of: canApply, initial: true) { screen.apply = canApply ? { apply() } : nil }
        .onChange(of: documents.wantsBoot, initial: true) {
            guard documents.wantsBoot else { return }
            documents.wantsBoot = false
            if documents.folder != nil { choose(nil) }
        }
        .task(id: isShown) { if isShown { await boot.open() } }
        .sheet(isPresented: $isApplying) { ApplySheet() }
        .alert("Another app changed the settings on BOOT.", isPresented: $isOutdated) {
            Button("Reload", role: .destructive) { documents.open(boot) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("If you reload them, your changes here will be lost.") }
        .confirmationDialog("Open the settings in \(waiting.map(StartupDocuments.name) ?? "")?", isPresented: Binding { waiting != nil } set: { if !$0 { waiting = nil } }, presenting: waiting) { folder in
            Button("Open", role: .destructive) { open(folder) }
        } message: { _ in Text("The changes you made to \(StartupDocuments.name(documents.folder)) haven’t been applied, and will be lost.") }
        .confirmationDialog("Are you sure you want to restart your Raspberry Pi now?", isPresented: $isRestarting) { Button("Restart") { Task { await restart() } } }
        .alert(problem?.title ?? "", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem?.reason ?? "") }
    }

    private var nothing: some View {
        ContentUnavailableView {
            Label("No Settings", systemImage: "switch.2")
        } description: {
            Text(boot.exists == true && boot.folder == nil && documents.folder == nil ? "Mount the boot volume to change its settings." : "Choose a location with a config.txt or cmdline.txt file.")
        }
    }

    // MARK: Location

    /// The only way to another location.
    private func choose(_ folder: URL?) { if documents.loses(to: folder) { waiting = .some(folder) } else { open(folder) } }
    private func open(_ folder: URL?) { if let folder { documents.open(folder) } else { documents.open(boot) } }

    private func drop(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let isFolder = (try? first.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, folder = isFolder ? first : first.deletingLastPathComponent()
        guard isFolder || StartupFile(rawValue: first.lastPathComponent.lowercased()) != nil else { return problem = ("The file couldn’t be opened.", "Choose a config.txt or cmdline.txt file.") }
        let isBoot = boot.folder.map { $0.standardizedFileURL.path == folder.standardizedFileURL.path } ?? false
        choose(isBoot ? nil : folder)
    }
    private func revert() { open(documents.folder) }

    // MARK: Applying

    private func apply() {
        guard !boot.isBusy, !isApplying else { return }
        if documents.isNew {
            do { try documents.create() } catch { problem = ("The settings couldn’t be saved in “\(documents.folder?.lastPathComponent ?? "")”.", error.localizedDescription) }
        } else if documents.folder != nil { isApplying = true } else {
            Task {
                if boot.folder == nil { await boot.mount() } else { await boot.refresh() }
                guard boot.folder != nil else { return }
                isOutdated = documents.files.contains { $0.isChanged && boot.files[$0.file] != $0.originalData }
                isApplying = !isOutdated && documents.isChanged
            }
        }
    }

    /// Pectin asks people to unmount BOOT first. If that fails, the Raspberry Pi keeps running.
    private func restart() async {
        let isAllowed = await Restart.isAllowed()
        await boot.unmount()
        guard boot.problem == nil else { return }
        if isAllowed, await Restart.now() { return }
        problem = ("Your Raspberry Pi is ready to restart.", "Choose Apple menu > Restart to apply the changes.")
    }
}

/// Where the settings are, and what is left to do.
private struct LocationBar: View {
    let model: Model, apply: () -> Void, revert: () -> Void, restart: () -> Void, choose: (URL?) -> Void
    private let documents = StartupDocuments.shared, boot = BootVolume.shared
    /// The last folder stays in the menu.
    @State private var last: URL?
    private var isBoot: Bool { documents.folder == nil }
    private var hasBoot: Bool { boot.exists == true }
    private var isMounted: Bool { !isBoot || boot.folder != nil }

    var body: some View {
        HStack(spacing: 10) {
            Text("Settings Location:")
            Menu {
                if hasBoot { Toggle(isOn: Binding { isBoot } set: { _ in if !isBoot { choose(nil) } }) { Label("Boot Volume", systemImage: "externaldrive") } }
                if let last = documents.folder ?? last { Toggle(isOn: Binding { !isBoot } set: { _ in if isBoot { choose(last) } }) { Label(last.lastPathComponent, systemImage: "folder") } }
                if hasBoot || documents.folder ?? last != nil { Divider() }
                Button("Other…") { pick() }
            } label: { Label(documents.folder?.lastPathComponent ?? (hasBoot ? "Boot Volume" : "None"), systemImage: isBoot ? "externaldrive" : "folder").labelStyle(.titleAndIcon) }
                .fixedSize()
            Spacer(minLength: 16)
            HStack(spacing: 5) {
                if boot.problem != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow) } else if documents.isApplied, !documents.isChanged { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                Text(text).foregroundStyle(.secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Group {
                if boot.isBusy { ProgressView().controlSize(.small) }
                if documents.isNew { if !documents.files.isEmpty { Button("Apply", action: apply).buttonStyle(.borderedProminent) } } else if documents.isChanged {
                    Button("Revert", action: revert)
                    Button("Apply…", action: apply).buttonStyle(.borderedProminent)
                } else if documents.isApplied { if isBoot, Ports.model != nil { Button("Restart…", action: restart).buttonStyle(.borderedProminent) } } else if !isMounted, hasBoot { Button("Mount…") { Task { await boot.mount() } } }
            }
            .buttonBorderShape(.capsule).disabled(boot.isBusy)
        }
        .padding(.horizontal, 20).frame(height: 56)
        .onChange(of: documents.folder) { if let folder = documents.folder { last = folder } }
    }

    /// Only goes on once the panel is closed, so that a question can’t get stuck behind it.
    private func pick() {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        if panel.runModal() == .OK, let folder = panel.url { choose(folder) }
    }

    private var text: String {
        if let problem = boot.problem { return problem }
        if documents.isNew { return "No settings yet" }
        if documents.isChanged { return documents.changes.count == 1 ? "1 change" : "\(documents.changes.count) changes" }
        if documents.isApplied { return isBoot && Ports.model != nil ? "Restart to apply the changes" : "Changes applied" }
        if !isMounted { return hasBoot ? "Mount it to change its settings" : "" }
        return documents.files.isEmpty ? "" : "No changes"
    }
}

/// Opens what someone drops anywhere on the page. A `dropDestination` takes every kind of data.
private struct FileCatcher: NSViewRepresentable {
    let isActive: Bool, open: ([URL]) -> Void
    func makeNSView(context _: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context _: Context) { (view.isActive, view.open) = (isActive, open) }

    final class Catcher: NSView {
        var isActive = false { didSet { if isActive != oldValue { isActive ? registerForDraggedTypes([.fileURL]) : unregisterDraggedTypes() } } }
        var open: (([URL]) -> Void)?
        private func files(_ drag: NSDraggingInfo) -> [URL] { drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
        override func draggingEntered(_ drag: NSDraggingInfo) -> NSDragOperation { files(drag).isEmpty ? [] : .copy }
        override func performDragOperation(_ drag: NSDraggingInfo) -> Bool {
            let files = files(drag)
            guard !files.isEmpty else { return false }
            // Finder waits until this returns, and the app may have a question first.
            DispatchQueue.main.async { [open] in open?(files) }
            return true
        }
    }
}
