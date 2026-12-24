import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.chosenDrive) {
            Section {
                if model.cannotListDrives, let listedAt = model.listedAt { OldListNote(model: model, listedAt: listedAt) }
                ForEach(model.partitions?.entries ?? [], id: \.partition.device) { entry in
                    PartitionRow(partition: entry.partition, subtitle: model.subtitle(of: entry.partition), lock: entry.lock)
                        .tag(entry.partition.id)
                        // The selected drive stays highlighted, also while no other can be chosen.
                        .selectionDisabled(entry.lock != nil || !model.canChooseDrive && entry.partition.id != model.selection)
                        .opacity(model.cannotListDrives ? 0.5 : 1)
                }
            } header: {
                HStack {
                    Text("EFI Partitions")
                    Spacer()
                    // In line with the buttons next to the backups.
                    RefreshButton(model: model).padding(.trailing, 18)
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

private struct RefreshButton: View {
    let model: AppModel

    var body: some View {
        Button {
            Task { await model.refresh() }
        } label: {
            // Both take the same place, so that nothing moves.
            ZStack {
                Image(systemName: "arrow.clockwise").opacity(model.isRefreshing ? 0 : 1)
                if model.isRefreshing { ProgressView().controlSize(.mini) }
            }
        }
        .buttonStyle(.borderless)
        .disabled(!model.canRefresh)
        .help("List the drives again")
        .accessibilityLabel(model.isRefreshing ? "Refreshing the list of drives" : "Refresh the list of drives")
    }
}

private struct OldListNote: View {
    let model: AppModel
    let listedAt: Timestamp

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                // Without a limit of its own, a text in a sidebar gets only one line.
                Text("The drives could not be listed. This list is from \(listedAt.time).").foregroundStyle(.orange).lineLimit(5)
                Button("Try Again") { Task { await model.refresh() } }
                    .buttonStyle(.link)
                    .disabled(!model.canRefresh)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .font(.caption)
        .selectionDisabled()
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
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text("\(partition.connectionName), \(partition.size.asFileSize)").font(.caption).foregroundStyle(.secondary)
                if let lock {
                    Text(Texts.reason(for: lock)).font(.caption).foregroundStyle(.orange).lineLimit(6)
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
                        if let note = model.note(for: backup) { Text(note).font(.caption).foregroundStyle(.secondary) }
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
            Menu {
                actions
            } label: {
                // With its own color and the plain style, because the borderless one was invisible in Dark Mode.
                Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 20, height: 20).contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for the backup from \(backup.createdAt.text)")
        }
        .contextMenu { actions }
        .exportsBackup(backup, isPresented: $isExporting, model: model)
        .confirmationDialog("Delete the backup from \(backup.createdAt.text)?", isPresented: $isAskingToDelete) {
            Button("Delete", role: .destructive) { Task { await model.delete(backup) } }
        } message: {
            Text("You cannot restore the EFI to this state afterwards.")
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Restore…") { Task { await model.askToRestore(backup) } }.disabled(!model.canAskToRestore)
        Button("Export…") { isExporting = true }.disabled(!model.canExport)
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
