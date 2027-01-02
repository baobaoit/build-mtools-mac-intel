import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

struct ReviewView: View {
    let model: AppModel
    let review: AppModel.Review

    var body: some View {
        let list = ChangeList(review.edit)
        ScreenLayout {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Review changes").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("Nothing has been written yet.").foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Box(items: list.toWrite) { ReviewRow(row: $0, note: $0.id == list.config?.id ? list.settingsNote : nil) }
                        Text("What happens when you write").font(.headline)
                        Box(items: steps) { step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(step.id)").foregroundStyle(.secondary)
                                Text(step.text)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Destination").font(.headline)
                        FactBox(facts: facts)
                        if let note = review.startNote { NoteBox(symbol: "externaldrive", color: .orange, note: note) }
                        if let note = review.backupNote { NoteBox(symbol: "clock.arrow.circlepath", color: .secondary, note: note) }
                        Callout(
                            symbol: "powerplug", color: .orange,
                            text: "Keep the Mac plugged in and your rescue USB nearby. Losing power during the write can damage the EFI."
                        )
                    }
                    .frame(width: 250)
                }
            }
        } buttons: {
            Button("Back to Edit") { model.backToEdit() }.keyboardShortcut(.cancelAction)
            Spacer()
            // On purpose not the default button: pressing Return must not start a write.
            Button("Write to \(partition?.driveName ?? "Drive")…", systemImage: "lock") { Task { await model.write() } }
                .buttonStyle(.borderedProminent)
        }
    }

    private var partition: EFIPartition? { model.partition(review.editing.session.backup.partition) }

    private var facts: [Fact] {
        [
            Fact(name: "Drive", value: partition?.driveName ?? "Not connected"),
            Fact(name: "Partition", value: partition?.device ?? "–"),
            Fact(name: "OpenCore", value: review.openCoreText, color: review.edit.openCore.choice == .keep ? .primary : .blue),
            Fact(name: "Checks", value: "All passed", color: .green),
            Fact(name: "Backup", value: review.editing.session.backup.createdAt.text),
        ]
    }

    private struct Step: Identifiable {
        let id: Int
        let text: String
    }

    private var steps: [Step] {
        [
            Step(id: 1, text: "Ask for your password"),
            Step(id: 2, text: "Check that the EFI has not changed since it was copied"),
            Step(id: 3, text: "Write the edited copy to \(partition?.device ?? "the drive")"),
            Step(id: 4, text: "Read it back and compare every byte"),
            Step(id: 5, text: "If anything differs, put the original back"),
        ]
    }
}

private struct ReviewRow: View {
    let row: ChangeList.Row
    let note: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(row.tone.color).frame(width: 16).accessibilityLabel(row.result)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).fontWeight(isOpenCore ? .semibold : .regular)
                Text(row.place).font(.caption).foregroundStyle(.secondary)
                if let note {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "pin").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(note)
                    }
                    .font(.callout)
                    .padding(.top, 2)
                }
            }
            Spacer()
            Text(row.details).fontWeight(isOpenCore ? .semibold : .regular).foregroundStyle(isOpenCore ? row.tone.color : .secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var isOpenCore: Bool { row.path == ChangePlan.openCoreFile }

    private var symbol: String {
        if isOpenCore { return "cpu" }
        return switch row.tone {
        case .add: "plus"
        case .remove: "minus"
        case .neutral, .change, .problem: "arrow.triangle.2.circlepath"
        }
    }
}
