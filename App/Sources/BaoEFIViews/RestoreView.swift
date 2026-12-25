import BaoEFIApplication
import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

struct RestoreView: View {
    let model: AppModel
    let question: AppModel.RestoreQuestion

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                hero
                FactBox(facts: facts)
                if let problem = question.problem {
                    Callout(symbol: "xmark.circle", color: .red, text: problem)
                } else {
                    if let note = question.note { NoteBox(symbol: "exclamationmark.triangle", color: .orange, note: note) }
                    note
                }
            }
            .frame(maxWidth: 480)
        } buttons: {
            Button("Cancel") { model.cancelRestore() }.keyboardShortcut(.cancelAction)
            Spacer()
            // On purpose not the default button: pressing Return must not start a write.
            Button(question.scope == .openCore ? "Restore EFI/OC…" : "Restore Whole Partition…", systemImage: "lock") { Task { await model.restore() } }
                .buttonStyle(.borderedProminent)
                .disabled(!question.canRestore)
        }
    }

    private var partition: EFIPartition? { model.partition(question.backup.partition) }
    private var backupDate: String { question.backup.createdAt.text }

    @ViewBuilder private var hero: some View {
        switch question.scope {
        case .openCore:
            Hero(symbol: "clock.arrow.circlepath", title: "Restore EFI/OC from \(backupDate)", text: "Only the EFI/OC folder goes back to this state.")
        case .wholePartition:
            Hero(
                symbol: "exclamationmark.triangle", color: .orange, title: "The whole EFI partition is damaged",
                text: "EFI/OC cannot be restored on its own. Nothing has been written yet."
            )
        case .repair:
            Hero(symbol: "clock.arrow.circlepath", title: "Restore the backup from \(backupDate)", text: "The whole EFI partition goes back to this state.")
        }
    }

    @ViewBuilder private var note: some View {
        switch question.scope {
        case .openCore:
            Callout(
                symbol: "info.circle",
                text: "Everything outside EFI/OC, such as Windows, stays as it is now. The current EFI is backed up first, so macOS may ask for your password twice."
            )
        case .wholePartition:
            Callout(
                symbol: "exclamationmark.triangle", color: .orange,
                text: "Everything on this partition goes back to this backup, including files of other systems such as Windows."
            )
        case .repair:
            Callout(
                symbol: "exclamationmark.triangle", color: .orange,
                text: "The EFI may be damaged, so it is not backed up first. Files of other systems such as Windows also go back to this backup. macOS asks for your password."
            )
        }
    }

    private var facts: [Fact] {
        let target = Fact(name: "Restore to", value: partition.map { "\($0.driveName), \($0.device)" } ?? "Not connected")
        let openCore = Fact(name: "OpenCore in backup", value: question.openCore.map(Texts.name) ?? "–")
        return switch question.scope {
        case .openCore: [target, openCore] + logSetting + [file, Fact(name: "Files outside EFI/OC", value: "Not changed")]
        case .wholePartition(let damaged): [
            Fact(name: "Found", value: Texts.name(of: damaged.finding)), target, Fact(name: "Backup", value: backupDate),
            Fact(name: "Files outside EFI/OC", value: "Go back to \(question.backup.createdAt.day)", color: .orange),
        ]
        case .repair: [target, openCore, file]
        }
    }

    /// Only if the drive will have another `Target` than the backup, or should have.
    private var logSetting: [Fact] {
        guard let value = Texts.value(of: question.target) else { return [] }
        return [Fact(name: "Target", value: value, color: question.target == .cannotChange ? .orange : .blue)]
    }

    private var file: Fact {
        if question.isChecking { return Fact(name: "Backup file", value: "Checking…", color: .secondary) }
        return question.problem == nil
            ? Fact(name: "Backup file", value: "Unchanged since it was made", color: .green)
            : Fact(name: "Backup file", value: "Cannot be used", color: .red)
    }
}
