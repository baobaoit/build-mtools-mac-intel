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
                case .lookingForReleases: ProgressView("Looking for new OpenCore releases").frame(maxWidth: .infinity).padding(60)
                case .failed(let message): Callout(symbol: "xmark.circle", color: .red, text: message)
                case .read(let edit): Comparison(model: model, edit: edit)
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
        Callout(symbol: "checkmark.shield", color: .green, text: "Your folder is only read, never changed. OpenCore.efi and Resources are copied only if you choose to. Tools are ignored.")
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
    let model: AppModel
    let edit: PreparedEdit

    var body: some View {
        let list = ChangeList(edit)
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 14) {
                ChangeTable(model: model, list: list)
                if let note = OpenCoreNote(edit.openCore) { OpenCoreNoteBox(model: model, note: note) }
                if let note = list.resourcesNote { Callout(symbol: "info.circle", text: note) }
                if let note = Note(list: list) { NoteBox(symbol: "info.circle", color: .blue, note: note) }
                if !edit.report.problems.isEmpty { ProblemBox(problems: edit.report.problems, canUpgrade: edit.openCore.canUpgrade) }
                ForEach(edit.warnings, id: \.self) { Callout(symbol: "exclamationmark.triangle", color: .orange, text: $0.text) }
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
                StepBox(steps: ProgressStep.checks(edit))
            }
            .frame(width: 250)
        }
    }

    private func names(_ paths: [EFIPath]) -> String {
        paths.map(\.description).joined(separator: ", ")
    }
}

private struct OpenCoreNoteBox: View {
    let model: AppModel
    let note: OpenCoreNote

    var body: some View {
        NoteBox(symbol: symbol, color: color, title: note.title, text: note.text) {
            switch note.action {
            case .upgrade(let version): Button("Upgrade to \(version)") { Task { await model.chooseOpenCore(from: .folder) } }
            case .lookForReleases: Button("Check for New Releases", systemImage: "arrow.clockwise") { Task { await model.lookForReleases() } }
            case .tryAgain: Button("Try Again", systemImage: "arrow.clockwise") { Task { await model.reload() } }
            case nil: EmptyView()
            }
        }
    }

    private var symbol: String {
        switch note.kind {
        case .info, .suggestion: "info.circle"
        case .warning: "exclamationmark.triangle"
        case .problem: "xmark.circle"
        }
    }

    private var color: Color {
        switch note.kind {
        case .info: .secondary
        case .suggestion: .blue
        case .warning: .orange
        case .problem: .red
        }
    }
}

private struct ChangeTable: View {
    let model: AppModel
    let list: ChangeList
    /// The groups that the person opened or closed.
    @State private var toggled: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Columns { Text("Item") } onEFI: { Text("On EFI") } inFolder: { Text("In folder") } result: { Text("Result") }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Divider()
            OpenCoreRowView(model: model, row: list.openCore)
            if let config = list.config {
                let isOpen = list.startsWithSettingsOpen != toggled.contains(config.name)
                Divider()
                GroupHeader(title: config.name, details: "Drive-specific settings", result: config.result, tone: config.tone, isOpen: isOpen) { toggle(config.name) }
                if isOpen {
                    ForEach(list.settings) { setting in
                        Divider()
                        SettingRow(model: model, row: setting)
                    }
                }
            }
            ForEach(list.groups) { group in
                Divider()
                GroupHeader(title: group.title, details: group.count, result: group.summary, tone: group.tone, isOpen: isOpen(group)) { toggle(group.id) }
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

    private func toggle(_ id: String) {
        toggled.formSymmetricDifference([id])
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
            result.frame(width: 126, alignment: .trailing)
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
            NameAndPlace(name: row.name, place: row.subfolder, symbol: symbol).help(row.subfolder.map { "\($0)/\(row.name)" } ?? row.name)
        } onEFI: {
            Text(row.onEFI).foregroundStyle(.secondary)
        } inFolder: {
            Text(row.inFolder)
        } result: {
            Text(row.result).fontWeight(row.tone.weight).foregroundStyle(row.tone.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), on EFI: \(row.onEFI), in folder: \(row.inFolder), \(row.result)")
    }
}

/// The name is worth more than the place, which gives way if there is no room for both.
private struct NameAndPlace: View {
    let name: String
    let place: String?
    let symbol: String
    var weight = Font.Weight.regular

    var body: some View {
        Label {
            if let place {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(name).fontWeight(weight)
                        Text(place).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(name).fontWeight(weight)
                }
            } else {
                Text(name).fontWeight(weight)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .truncationMode(.middle)
    }
}

/// OpenCore.efi, which stands out when it could be upgraded.
private struct OpenCoreRowView: View {
    @Bindable var model: AppModel
    let row: ChangeList.OpenCoreRow

    var body: some View {
        if row.options.isEmpty {
            columns { Text(row.result).fontWeight(row.tone.weight).foregroundStyle(row.tone.color) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        } else {
            columns {
                ResultMenu(result: row.result, tone: row.tone, label: label) {
                    ForEach(row.options) { Toggle($0.title, isOn: $model[usesOpenCoreFrom: $0.source]) }
                }
            }
            .background(Color.accentColor.opacity(0.05))
        }
    }

    private func columns<Result: View>(@ViewBuilder result: () -> Result) -> some View {
        Columns {
            NameAndPlace(name: row.name, place: row.details, symbol: "cpu", weight: .semibold).accessibilityHidden(true)
        } onEFI: {
            Text(row.onEFI).foregroundStyle(.secondary).accessibilityHidden(true)
        } inFolder: {
            Text(row.inFolder).accessibilityHidden(true)
        } result: {
            result()
        }
    }

    private var label: String { "\(row.name), \(row.details), on EFI: \(row.onEFI), in folder: \(row.inFolder), \(row.result)" }
}

/// The result of a row that can be changed right there.
private struct ResultMenu<Options: View>: View {
    let result: String
    let tone: Tone
    let label: String
    @ViewBuilder let options: Options

    var body: some View {
        Menu {
            options
        } label: {
            // With its own colors and the plain style, like the menu of a backup.
            HStack(spacing: 4) {
                Text(result).fontWeight(tone.weight)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .foregroundStyle(tone.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tone.color.opacity(0.12), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        // As high as the other rows.
        .padding(.vertical, -2)
        .accessibilityLabel(label)
    }
}

private extension Tone {
    var weight: Font.Weight { self == .neutral ? .regular : .semibold }
}

/// A setting in config.plist that belongs to the drive.
private struct SettingRow: View {
    @Bindable var model: AppModel
    let row: ChangeList.Setting

    var body: some View {
        if row.options.isEmpty {
            columns { Text(row.result).fontWeight(row.tone.weight).foregroundStyle(row.tone.color) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
        } else {
            columns {
                ResultMenu(result: row.result, tone: row.tone, label: label) {
                    ForEach(row.options) { option in
                        // Shows a checkmark at the current one.
                        Toggle(option.title, isOn: $model[uses: option.source, for: row.setting]).disabled(!option.isUsable)
                    }
                }
            }
        }
    }

    private func columns<Result: View>(@ViewBuilder result: () -> Result) -> some View {
        Columns {
            NameAndPlace(name: row.name, place: row.details, symbol: "slider.horizontal.3").accessibilityHidden(true)
        } onEFI: {
            Text(row.onEFI).foregroundStyle(.secondary).accessibilityHidden(true)
        } inFolder: {
            Text(row.inFolder).accessibilityHidden(true)
        } result: {
            result()
        }
    }

    private var label: String { "\(row.name), on EFI: \(row.onEFI), in folder: \(row.inFolder), \(row.result)" }
}

private struct GroupHeader: View {
    let title: String
    let details: String
    let result: String
    let tone: Tone
    let isOpen: Bool
    let toggle: @MainActor () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).foregroundStyle(.secondary).frame(width: 16)
                Text(title).fontWeight(.semibold)
                Text(details).foregroundStyle(.secondary)
                Spacer()
                Text(result).fontWeight(tone.weight).foregroundStyle(tone.color)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.08))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(details), \(result)")
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }
}
