import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.chosenDrive) {
            Section("EFI Partitions") {
                ForEach(model.partitions?.entries ?? [], id: \.partition.device) { entry in
                    PartitionRow(partition: entry.partition, subtitle: model.subtitle(of: entry.partition), lock: entry.lock)
                        .tag(entry.partition.id)
                        .selectionDisabled(entry.lock != nil || !model.canChooseDrive)
                }
            }
            if model.selection != nil {
                Section("Backups") {
                    if model.backups.isEmpty {
                        Text("None yet").foregroundStyle(.secondary).selectionDisabled()
                    }
                    ForEach(model.backups, id: \.id) { backup in
                        BackupRow(model: model, backup: backup).selectionDisabled()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("All backups use \(model.totalBackupSize.asFileSize)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
        }
    }
}

private struct PartitionRow: View {
    let partition: EFIPartition
    let subtitle: String
    let lock: PartitionList.Lock?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(partition.driveName).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                Text("\(partition.connectionName), \(partition.size.asFileSize)").font(.caption).foregroundStyle(.secondary)
                if let lock {
                    Text(Texts.reason(for: lock)).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        } icon: {
            Image(systemName: lock == nil ? partition.symbol : "lock")
        }
        .accessibilityElement(children: .combine)
    }
}

private struct BackupRow: View {
    let model: AppModel
    let backup: Backup
    @State private var isExporting = false
    @State private var isAskingToDelete = false

    var body: some View {
        HStack {
            Button {
                Task { await model.askToRestore(backup) }
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(backup.createdAt.text).lineLimit(1)
                        if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: backup.isKnownGood ? "checkmark.seal" : "clock.arrow.circlepath")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!model.canAskToRestore)
            .help("Restore this backup")
            Menu("Actions for the backup from \(backup.createdAt.text)", systemImage: "ellipsis") { actions }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
        }
        .contextMenu { actions }
        .exportsBackup(backup, isPresented: $isExporting, model: model)
        .confirmationDialog("Delete the backup from \(backup.createdAt.text)?", isPresented: $isAskingToDelete) {
            Button("Delete", role: .destructive) { Task { await model.delete(backup) } }
        } message: {
            Text("You cannot restore the EFI to this state afterwards.")
        }
    }

    private var note: String? {
        if backup.id == model.backupInUse?.id { return "Before the current work" }
        return backup.isKnownGood ? "Known good" : nil
    }

    @ViewBuilder private var actions: some View {
        Button("Restore…") { Task { await model.askToRestore(backup) } }.disabled(!model.canAskToRestore)
        Button("Export…") { isExporting = true }
        Button(backup.isKnownGood ? "Remove Known Good Mark" : "Mark as Known Good") {
            Task { await model.mark(backup, knownGood: !backup.isKnownGood) }
        }
        Divider()
        if let reason = model.reasonNotToDelete(backup) {
            Button("Delete… (\(reason))") {}.disabled(true)
        } else {
            Button("Delete…", role: .destructive) { isAskingToDelete = true }
        }
    }
}

extension View {
    /// Asks where to export the backup to.
    func exportsBackup(_ backup: Backup, isPresented: Binding<Bool>, model: AppModel) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            Task { await model.export(backup, to: FolderPath(folder.path)) }
        }
        .fileDialogConfirmationLabel("Export Here")
        .fileDialogMessage("Choose where to keep a copy of the backup, such as another drive.")
    }
}
