import BaoEFIDomain
import BaoEFIPresentation
import SwiftUI

/// The frame of every screen: content that scrolls, with the buttons below it.
struct ScreenLayout<Content: View, Buttons: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) { buttons }
                    .controlSize(.large)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
            .background(.background)
        }
    }
}

/// The symbol, title and explanation at the top of a screen.
struct Hero: View {
    let symbol: String
    var color: Color = .accentColor
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 38))
                .foregroundStyle(color)
                .frame(height: 48)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 520)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 28)
    }
}

/// Rows in a rounded frame, with a line between them.
struct Box<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Divider() }
                row(item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }
}

struct Fact: Identifiable {
    let name: String
    let value: String
    var color: Color = .primary

    var id: String { name }
}

struct FactBox: View {
    let facts: [Fact]

    var body: some View {
        Box(items: facts) { fact in
            HStack(alignment: .firstTextBaseline) {
                Text(fact.name).foregroundStyle(.secondary)
                Spacer()
                Text(fact.value).foregroundStyle(fact.color).multilineTextAlignment(.trailing)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct StepBox: View {
    let steps: [ProgressStep]

    var body: some View {
        Box(items: steps) { step in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StepSymbol(state: step.state)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title)
                        .fontWeight(step.state == .current ? .semibold : .regular)
                        .foregroundStyle(step.state == .waiting ? .secondary : .primary)
                    if let detail = step.detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct StepSymbol: View {
    let state: ProgressStep.State

    var body: some View {
        switch state {
        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary).accessibilityLabel("Waiting")
        case .current: ProgressView().controlSize(.mini).accessibilityLabel("Now")
        case .done: Image(systemName: "checkmark.circle").foregroundStyle(.green).accessibilityLabel("Done")
        case .failed: Image(systemName: "xmark.circle").foregroundStyle(.red).accessibilityLabel("Failed")
        case .warning: Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityLabel("Warning")
        }
    }
}

/// A short text that stands out.
struct Callout: View {
    let symbol: String
    var color: Color = .secondary
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(color.opacity(0.1), in: .rect(cornerRadius: 10))
    }
}

/// A callout that may have a title and a button for what can be done about it.
struct NoteBox<Action: View>: View {
    let symbol: String
    let color: Color
    let title: String?
    let text: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title).fontWeight(.semibold)
                        Text(text).font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text(text)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            action
        }
        .padding(12)
        .background(color.opacity(0.1), in: .rect(cornerRadius: 10))
    }
}

extension NoteBox {
    init(symbol: String, color: Color, note: Note, @ViewBuilder action: () -> Action) {
        self.init(symbol: symbol, color: color, title: note.title, text: note.details, action: action)
    }
}

extension NoteBox where Action == EmptyView {
    init(symbol: String, color: Color, note: Note) {
        self.init(symbol: symbol, color: color, note: note) { EmptyView() }
    }
}

/// A key that config.plist lacks, with the text to paste there.
private struct KeyBox: View {
    let key: KeyToAdd

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(key.name).fontWeight(.semibold)
                    Text(key.place).font(.callout).foregroundStyle(.secondary)
                }
                if let note = key.note { Text(note).font(.callout).foregroundStyle(.secondary) }
                if let xml = key.xml { Text(xml).font(.callout.monospaced()).padding(.top, 2) }
            }
            // Otherwise a text can lose its last line.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let xml = key.xml {
                Button("Copy") { NSPasteboard.general.replaceContents(with: xml) }
                    .accessibilityLabel("Copy \(key.name)")
                    .help("Copies the two lines for config.plist")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.background, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.red.opacity(0.2)) }
    }
}

extension NSPasteboard {
    func replaceContents(with text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}

struct ProblemBox: View {
    let problems: [Problem]
    /// Whether choosing the OpenCore.efi of the folder could be the better way.
    var canUpgrade = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(problems, id: \.self) { problem in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "xmark.circle").foregroundStyle(.red).accessibilityLabel("Problem")
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.title).fontWeight(.semibold)
                            Text(problem.fix(canUpgrade: canUpgrade)).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)   // otherwise the end of a long text can be cut off
                        }
                        .accessibilityElement(children: .combine)
                        ForEach(problem.keysToAdd) { KeyBox(key: $0) }
                    }
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.red.opacity(0.07), in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.red.opacity(0.35)) }
    }
}

/// Copy, Edit, Review, Write.
struct StepIndicator: View {
    let current: AppModel.Step

    var body: some View {
        HStack(spacing: 10) {
            ForEach(AppModel.Step.allCases, id: \.self) { step in
                if step != .copy {
                    Rectangle().fill(.separator).frame(width: 30, height: 1)
                }
                HStack(spacing: 6) {
                    badge(of: step)
                    Text(step.title)
                        .fontWeight(step == current ? .semibold : .regular)
                        .foregroundStyle(step == current ? .primary : .secondary)
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current.rawValue + 1) of \(AppModel.Step.allCases.count), \(current.title)")
    }

    private func badge(of step: AppModel.Step) -> some View {
        let isDone = step.rawValue < current.rawValue
        return Group {
            if isDone { Image(systemName: "checkmark") } else { Text("\(step.rawValue + 1)") }
        }
        .font(.caption.bold())
        .foregroundStyle(isDone ? Color.green : step == current ? Color.white : Color.secondary)
        .frame(width: 18, height: 18)
        .background(isDone ? Color.green.opacity(0.15) : step == current ? Color.accentColor : Color.secondary.opacity(0.15), in: .circle)
    }
}

extension AppModel.Step {
    var title: String {
        switch self {
        case .copy: "Copy"
        case .edit: "Edit"
        case .review: "Review"
        case .write: "Write"
        }
    }
}

extension Tone {
    var color: Color {
        switch self {
        case .neutral: .secondary
        case .change: .blue
        case .add: .green
        case .remove: .orange
        case .problem: .red
        }
    }
}

extension EFIPartition {
    var symbol: String { connection == .internal ? "internaldrive" : "externaldrive" }

    var connectionName: String {
        switch connection {
        case .internal: "Internal"
        case .usb: "USB"
        case .other: "External"
        }
    }
}
