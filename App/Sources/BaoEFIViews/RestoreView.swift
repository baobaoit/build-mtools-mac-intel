import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

struct RestoreView: View {
    let model: AppModel
    let question: AppModel.RestoreQuestion

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                Hero(symbol: "clock.arrow.circlepath", title: "Restore the backup from \(question.backup.createdAt.text)", text: "The whole EFI partition goes back to this state.")
                FactBox(facts: facts)
                if let problem = question.problem {
                    Callout(symbol: "xmark.circle", color: .red, text: problem)
                } else {
                    Callout(symbol: "exclamationmark.triangle", color: .orange, text: warning)
                }
            }
            .frame(maxWidth: 480)
        } buttons: {
            Button("Cancel") { model.cancelRestore() }.keyboardShortcut(.cancelAction)
            Spacer()
            // On purpose not the default button: pressing Return must not start a write.
            Button("Restore to \(partition?.driveName ?? "Drive")…", systemImage: "lock") { Task { await model.restore() } }
                .buttonStyle(.borderedProminent)
                .disabled(!question.canRestore)
        }
    }

    private var partition: EFIPartition? { model.partition(question.backup.partition) }

    private var warning: String {
        question.isRepair
            ? "The EFI may be damaged, so it is not backed up first. macOS asks for your password."
            : "Changes made to this EFI after this backup will be replaced. The current EFI is backed up first, so macOS may ask for your password twice."
    }

    private var facts: [Fact] {
        let file = if question.isChecking { Fact(name: "Backup file", value: "Checking…", color: .secondary) }
            else if question.problem == nil { Fact(name: "Backup file", value: "Unchanged since it was made", color: .green) }
            else { Fact(name: "Backup file", value: "Cannot be used", color: .red) }
        return [
            Fact(name: "Restore to", value: partition.map { "\($0.driveName), \($0.device)" } ?? "Not connected"),
            Fact(name: "OpenCore in backup", value: question.openCore.map(Texts.name) ?? "–"),
            file,
        ]
    }
}
