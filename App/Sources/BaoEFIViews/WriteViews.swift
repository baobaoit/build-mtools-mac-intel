import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

struct WritingView: View {
    let model: AppModel
    let writing: AppModel.Writing

    var body: some View {
        let partition = model.partition(writing.backup.partition)
        ScreenLayout {
            VStack(spacing: 16) {
                Hero(
                    symbol: "arrow.up.to.line", title: "\(writing.kind == .edit ? "Writing to" : "Restoring") \(partition?.driveName ?? "the drive")",
                    text: "Do not turn off the Mac or disconnect the drive. The write continues even if this app stops."
                )
                StepBox(steps: ProgressStep.writing(writing, device: partition?.device ?? "the drive"))
            }
            .frame(maxWidth: 440)
        } buttons: {
            Spacer()
            Button("Done") {}.disabled(true)
        }
    }
}

/// The record of the last write cannot be read, and its log does not tell enough.
struct UnsettledView: View {
    let model: AppModel
    @State private var isAskingToIgnore = false

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                Hero(
                    symbol: "questionmark.circle", color: .orange, title: "It is not known how the last write ended",
                    text: "The record of that write cannot be read. If it was cut off, the EFI of that drive may be damaged."
                )
                Callout(symbol: "clock.arrow.circlepath", color: .orange, text: "To be safe, choose the drive and then a backup on the left. The whole EFI partition goes back to that backup.")
                Callout(symbol: "info.circle", text: "If this Mac and your other drives start without problems, you can ignore this.")
            }
            .frame(maxWidth: 480)
        } buttons: {
            Spacer()
            Button("Ignore…") { isAskingToIgnore = true }
        }
        .confirmationDialog("Ignore the last write?", isPresented: $isAskingToIgnore) {
            Button("Ignore", role: .destructive) { Task { await model.ignoreUnreadableRecord() } }
        } message: {
            Text("The app will no longer remember that an EFI may be damaged. Your backups are kept.")
        }
    }
}

struct FinishedView: View {
    let model: AppModel
    let finished: AppModel.Finished
    @State private var log: Log?
    @State private var isExporting = false
    @State private var isAskingToGiveUp = false

    private struct Log: Identifiable {
        let id = 0
        let text: String
    }

    var body: some View {
        ScreenLayout {
            VStack(spacing: 16) {
                Hero(symbol: symbol, color: color, title: Texts.title(of: finished.outcome, kind), text: Texts.details(of: finished.outcome, finished.writing, drive: drive))
                StepBox(steps: ProgressStep.finished(finished, device: partition?.device ?? "the drive"))
                if finished.wasResumed {
                    Callout(symbol: "info.circle", text: "This is the result of a write from the last time the app was open.")
                }
                if let note = finished.note {
                    NoteBox(symbol: "exclamationmark.triangle", color: .orange, note: note) {
                        if finished.canSetTarget { Button("Set to 3…") { Task { await model.setTarget() } } }
                    }
                }
                note
            }
            .frame(maxWidth: 480)
        } buttons: {
            Button("Show Log") { Task { log = await model.log().map { Log(text: $0) } } }
            if finished.outcome == .written {
                Button("Export Backup…") { isExporting = true }.disabled(!model.canExport)
            }
            Spacer()
            if finished.canGoBackToEdit { Button("Back to Edit") { model.backToEdit() } }
            if finished.outcome.mayBeDamaged {
                if model.canGiveUpDrive { Button("Give Up This Drive…") { isAskingToGiveUp = true } }
                Button("Restore Backup Now…", systemImage: "lock") { Task { await model.repair() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.canGiveUpDrive)
            } else {
                Button("Done") { model.done() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .exportsBackup(finished.writing.backup, isPresented: $isExporting, model: model)
        .sheet(item: $log) { LogView(text: $0.text) }
        .confirmationDialog("Give up repairing this drive?", isPresented: $isAskingToGiveUp) {
            Button("Give Up", role: .destructive) { Task { await model.giveUpDrive() } }
        } message: {
            Text("The app will no longer remember that its EFI may be damaged. The backup is kept.")
        }
    }

    private var kind: AppModel.Writing.Kind { finished.writing.kind }
    private var partition: EFIPartition? { model.partition(finished.partition) }
    private var drive: String { partition?.driveName ?? "the drive" }

    private var symbol: String {
        switch finished.outcome {
        case .written, .restored: "checkmark.circle"
        case .notWritten: "minus.circle"
        case .rolledBack: "arrow.uturn.backward"
        case .damaged, .interrupted: "exclamationmark.triangle"
        }
    }

    private var color: Color {
        switch finished.outcome {
        case .written, .restored: .green
        case .notWritten, .rolledBack: .orange
        case .damaged, .interrupted: .red
        }
    }

    @ViewBuilder private var note: some View {
        if finished.outcome == .written {
            Callout(symbol: "info.circle", text: "Restart to test the new files. If the Mac does not start, boot from your rescue USB and restore the backup from \(finished.writing.backup.createdAt.text) here.")
        } else if model.canGiveUpDrive {
            Callout(symbol: "externaldrive.badge.xmark", color: .red, text: "The drive is not connected. Connect it again to restore the backup.")
        }
    }
}

private struct LogView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Log").font(.headline)
            ScrollView {
                Text(text.isEmpty ? "The log is empty." : text)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 420)
    }
}
