import SwiftUI

/// Shows what applying changes, before it happens.
struct ApplySheet: View {
    private let documents = StartupDocuments.shared, boot = BootVolume.shared
    /// They stay on the sheet until it has closed.
    @State private var files: [StartupDocument]
    @State private var changes: [StartupStep]
    private let folder: URL?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("keepsBackup") private var keeps = true
    @State private var names: [StartupFile: String]
    @State private var showsLines = false
    @State private var isSaving = false
    @State private var problem: (title: String, reason: String)?
    private var place: String { folder.map { "“\($0.lastPathComponent)”" } ?? "BOOT" }

    init() {
        let documents = StartupDocuments.shared, files = documents.files.filter(\.isChanged)
        folder = documents.folder
        _files = State(initialValue: files)
        _changes = State(initialValue: documents.changes)
        _names = State(initialValue: StartupSave.backups(of: files.map(\.file), in: documents.folder ?? BootVolume.shared.folder, at: .now))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("Apply Changes to {value}", tr(StartupDocuments.name(folder)))).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
            Text(tr(folder == nil ? "Changes take effect the next time your Raspberry Pi starts." : "These changes will be saved in this folder.")).foregroundStyle(.secondary).padding(.top, 3)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    list.background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
                    DisclosureGroup(tr("Show Details"), isExpanded: $showsLines) { lines.padding(.top, 8) }.foregroundStyle(.secondary).padding(.top, 12)
                }
            }
            .scrollBounceBehavior(.basedOnSize).frame(maxHeight: 380).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
            Toggle(tr("Create a backup"), isOn: $keeps).toggleStyle(.checkbox).disabled(isSaving).padding(.top, 18)
            // Both have the same place, so that the window keeps its size.
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(files, id: \.file) { Text(names[$0.file] ?? "").font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled) }
                    Text(tr(folder == nil ? "If your Raspberry Pi doesn’t start, open BOOT on another computer and rename the backup files to {value}." : "To go back, rename the backup files to {value}.", files.map(\.file.rawValue).joined(separator: tr(" and "))))
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .opacity(keeps ? 1 : 0).accessibilityHidden(!keeps)
                Text(tr(folder == nil ? "Without a backup, you can’t restore the previous settings if your Raspberry Pi doesn’t start." : "Without a backup, you can’t restore the previous settings.")).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .opacity(keeps ? 0 : 1).accessibilityHidden(keeps)
            }
            .padding(.leading, 20).padding(.top, 5)
            HStack {
                Spacer()
                if isSaving { ProgressView().controlSize(.small).padding(.trailing, 6) }
                Button(tr("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Apply"), action: save).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large).disabled(isSaving).padding(.top, 22)
        }
        .padding(22).frame(width: 580).interactiveDismissDisabled(isSaving)
        .alert(tr(problem?.title ?? ""), isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(tr(problem?.reason ?? "")) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(changes) { change in
                if change.id != changes.first?.id { Divider().padding(.horizontal, 12) }
                HStack(spacing: 7) {
                    VStack(alignment: .leading, spacing: 2) { Text(tr(change.name)); if let boards = change.boards { Text(tr(boards)).font(.subheadline).foregroundStyle(.secondary) } }
                    Spacer()
                    if let old = change.old {
                        Text(tr(old)).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).accessibilityLabel(tr("to"))
                    }
                    Text(tr(change.new))
                }
                .padding(.horizontal, 12).padding(.vertical, 9).accessibilityElement(children: .combine)
            }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(files, id: \.file) { file in
                VStack(alignment: .leading, spacing: 6) {
                    Text(file.file.rawValue).fontWeight(.semibold)
                    VStack(spacing: 0) { ForEach(StartupChange.all(from: file.original, to: file.text, of: file.file)) { line($0, file.file) } }
                        .padding(.vertical, 5).background(.primary.opacity(0.04), in: .rect(cornerRadius: 8))
                }
            }
        }
        .foregroundStyle(.primary)
    }
    private func line(_ change: StartupChange, _ file: StartupFile) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(change.isNew ? "+" : "−").foregroundStyle(change.isNew ? .green : .red).fontWeight(.bold).frame(width: 12).accessibilityLabel(change.isNew ? "New" : "Removed")
            Text(file.colored(change.text)).strikethrough(!change.isNew, color: .secondary).opacity(change.isNew ? 1 : 0.6).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, design: .monospaced)).padding(.horizontal, 10).padding(.vertical, 4).background((change.isNew ? Color.green : .red).opacity(0.07)).accessibilityElement(children: .combine)
    }

    private func save() {
        isSaving = true
        let items = files.map { StartupSave.Item(file: $0.file, old: $0.originalData, new: $0.data) }, backups = keeps ? names : [:]
        Task {
            defer { isSaving = false }
            do throws(StartupSave.Problem) {
                if let folder { try StartupSave.write(items, to: folder, backups: backups) } else { try await boot.save(items, backups: backups) }
                documents.didApply()
                dismiss()
            } catch {
                switch error {
                case .changed(let file): problem = (tr("Another app changed {value}.", file.rawValue), "Nothing was saved. To see the latest settings, click Cancel, then click Revert.")
                case .failed(let reason, let saved): problem = ("The changes couldn’t be saved.", tr(reason) + (saved.isEmpty ? tr(" Your files weren’t changed.") : tr(" Only {value} was saved.", saved[0].rawValue)))
                case .damaged(let file): problem = (tr("{value} may be damaged.", file.rawValue), tr("The new settings weren’t saved correctly on {value}. ", place) + (folder == nil ? tr("Don’t restart your Raspberry Pi yet. ") : "") + tr("Apply them again, or use a backup."))
                }
                names = StartupSave.backups(of: files.map(\.file), in: folder ?? boot.folder, at: .now)
            }
        }
    }
}
