import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI
import UniformTypeIdentifiers

struct EditView: View {
    let model: AppModel
    let editing: AppModel.Editing
    @State private var isChoosingFolder = false

    var body: some View {
        ScreenLayout {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Edit EFI files").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("The folder is compared with a copy of the EFI. The drive has not been changed.").foregroundStyle(.secondary)
                }
                if let folder = editing.folder {
                    FolderBar(folder: folder, edit: editing.edit, isReading: editing.isReading, reload: { Task { await model.reload() } }, change: { isChoosingFolder = true })
                }
                switch editing.reading {
                case .noFolder: ChooseFolder { isChoosingFolder = true }
                case .reading: ProgressView("Reading and checking your folder").frame(maxWidth: .infinity).padding(60)
                case .failed(let message): Callout(symbol: "xmark.circle", color: .red, text: message)
                case .read(let edit): Comparison(edit: edit, openCore: editing.openCore.version)
                }
            }
        } buttons: {
            Button(editing.edit == nil ? "Discard Copy" : "Discard Changes") { model.discard() }.keyboardShortcut(.cancelAction)
            Spacer()
            if let hint = model.reviewHint {
                Text(hint).foregroundStyle(editing.edit?.report.passed == false ? Color.red : Color.secondary)
            }
            Button("Review Changes") { model.review() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canReview)
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            Task { await model.chooseFolder(FolderPath(folder.path)) }
        }
        .fileDialogConfirmationLabel("Choose")
        .fileDialogMessage("Choose the folder that contains config.plist.")
    }
}

private struct ChooseFolder: View {
    let choose: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder").font(.system(size: 34)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text("Choose the folder that contains config.plist").font(.headline)
            Text("Kexts, ACPI and Drivers are read from the folders next to it. ACPI and Drivers may be missing.").foregroundStyle(.secondary)
            Button("Choose Folder…", action: choose).buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
        Callout(symbol: "checkmark.shield", color: .green, text: "Your folder is only read, never changed. OpenCore.efi, Tools and Resources in the folder are ignored.")
    }
}

private struct FolderBar: View {
    let folder: FolderPath
    let edit: PreparedEdit?
    let isReading: Bool
    let reload: @MainActor () -> Void
    let change: @MainActor () -> Void

    var body: some View {
        HStack {
            Image(systemName: "folder").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.shortened).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                if let edit { Text(ChangeList(edit).folderSummary).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("Reload", systemImage: "arrow.clockwise", action: reload).keyboardShortcut("r")
            Button("Change…", action: change)
        }
        .disabled(isReading)
        .padding(12)
        .background(Color.secondary.opacity(0.1), in: .rect(cornerRadius: 10))
    }
}

/// The changes on the left, the checks on the right.
private struct Comparison: View {
    let edit: PreparedEdit
    let openCore: OpenCoreVersion

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 14) {
                ChangeTable(list: ChangeList(edit))
                if !edit.report.problems.isEmpty { ProblemBox(problems: edit.report.problems) }
                if !edit.unusedBrokenFiles.isEmpty {
                    Callout(symbol: "exclamationmark.triangle", color: .orange, text: "Empty or damaged, but not used by config.plist, so they are not copied: \(names(edit.unusedBrokenFiles))")
                }
                if !edit.plan.ignored.isEmpty {
                    Callout(symbol: "info.circle", text: "Not mentioned in config.plist, so they are not copied: \(names(edit.plan.ignored))")
                }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                Text("Checks").font(.headline)
                StepBox(steps: ProgressStep.checks(edit.report, openCore: openCore))
            }
            .frame(width: 250)
        }
    }

    private func names(_ paths: [EFIPath]) -> String {
        paths.map(\.description).joined(separator: ", ")
    }
}

private struct ChangeTable: View {
    let list: ChangeList
    /// The groups that the person opened or closed.
    @State private var toggled: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Columns { Text("Item") } onEFI: { Text("On EFI") } inFolder: { Text("In folder") } result: { Text("Result") }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if let config = list.config {
                Divider()
                ChangeRow(row: config, symbol: "doc.text")
            }
            ForEach(list.groups) { group in
                Divider()
                GroupHeader(group: group, isOpen: isOpen(group)) { toggled.formSymmetricDifference([group.id]) }
                if isOpen(group) {
                    ForEach(group.rows) { row in
                        Divider()
                        ChangeRow(row: row, symbol: row.isKext ? "shippingbox" : "doc")
                    }
                }
            }
        }
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
        .clipShape(.rect(cornerRadius: 10))
    }

    private func isOpen(_ group: ChangeList.Group) -> Bool {
        list.startsOpen(group) != toggled.contains(group.id)
    }
}

private struct Columns<Item: View, OnEFI: View, InFolder: View, Result: View>: View {
    @ViewBuilder let item: Item
    @ViewBuilder let onEFI: OnEFI
    @ViewBuilder let inFolder: InFolder
    @ViewBuilder let result: Result

    var body: some View {
        HStack(spacing: 8) {
            item.frame(maxWidth: .infinity, alignment: .leading)
            onEFI.frame(width: 64, alignment: .leading)
            inFolder.frame(width: 64, alignment: .leading)
            result.frame(width: 118, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct ChangeRow: View {
    let row: ChangeList.Row
    let symbol: String

    var body: some View {
        Columns {
            Label(row.name, systemImage: symbol).truncationMode(.middle).help(row.name)
        } onEFI: {
            Text(row.onEFI).foregroundStyle(.secondary)
        } inFolder: {
            Text(row.inFolder)
        } result: {
            Text(row.result).fontWeight(row.tone == .neutral ? .regular : .semibold).foregroundStyle(row.tone.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), on EFI: \(row.onEFI), in folder: \(row.inFolder), \(row.result)")
    }
}

private struct GroupHeader: View {
    let group: ChangeList.Group
    let isOpen: Bool
    let toggle: @MainActor () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).foregroundStyle(.secondary).frame(width: 16)
                Text(group.title).fontWeight(.semibold)
                Text(group.count).foregroundStyle(.secondary)
                Spacer()
                Text(group.summary).fontWeight(group.tone == .neutral ? .regular : .semibold).foregroundStyle(group.tone.color)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.08))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.title), \(group.count), \(group.summary)")
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }
}
