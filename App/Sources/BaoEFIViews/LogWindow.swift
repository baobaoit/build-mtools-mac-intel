import BaoEFIApplication
import BaoEFIPresentation
import SwiftUI

/// Everything the app has done, newest first. Opened from the Window menu.
public struct LogWindow: View {
    private let model: AppModel
    @State private var filter = LogBook.Filter.all
    @State private var search = ""
    @State private var selection: LogBook.Row.ID?
    @State private var writeLog: WriteLogText?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        let rows = model.events.rows(filter, matching: search)
        VStack(spacing: 0) {
            table(rows)
            if let selected = rows.first(where: { $0.id == selection }) {
                Divider()
                details(of: selected.entry)
            }
            Divider()
            footer(rows)
        }
        .frame(minWidth: 620, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
        .navigationTitle("Log")
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $filter) {
                    ForEach(LogBook.Filter.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .searchable(text: $search, prompt: "Search")
        .task {
            await model.events.load()
            if selection == nil { selection = model.events.rows().first?.id }
        }
        .sheet(item: $writeLog) { LogView(text: $0.text) }
    }

    private func table(_ rows: [LogBook.Row]) -> some View {
        Table(rows, selection: $selection) {
            TableColumn("") { LevelSymbol(level: $0.entry.event.level) }.width(18)
            TableColumn("Time") { Text($0.entry.time.logText).monospacedDigit().foregroundStyle(.secondary) }.width(min: 70, ideal: 150, max: 160)
            TableColumn("Area") { Text($0.entry.event.area.rawValue).foregroundStyle(.secondary) }.width(min: 60, ideal: 76, max: 90)
            TableColumn("Message") { Text($0.entry.event.text).lineLimit(1).truncationMode(.tail) }
        }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView("Nothing to show", systemImage: "text.magnifyingglass", description: Text("No events match this filter or search."))
            }
        }
    }

    private func details(of entry: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.event.text).fontWeight(.semibold)
                    Text(([entry.time.fullText] + entry.event.details).joined(separator: "\n"))
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if entry.event.backup != nil {
                Button("Show Write Log") { Task { writeLog = await model.writeLog(of: entry).map { WriteLogText(text: $0) } } }
            }
        }
        .padding(12)
        .frame(height: 104)
        .background(Color.secondary.opacity(0.08))
    }

    private func footer(_ rows: [LogBook.Row]) -> some View {
        HStack(spacing: 10) {
            Text("\(rows.count) \(rows.count == 1 ? "event" : "events") · Serial numbers are never logged")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: model.events.path)]) }
            Button("Copy") { NSPasteboard.general.replaceContents(with: rows.textToCopy) }
            .disabled(rows.isEmpty)
            .help("Copies the events in this list")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

private struct WriteLogText: Identifiable {
    let id = UUID()
    let text: String
}

private struct LevelSymbol: View {
    let level: LogEvent.Level

    var body: some View {
        switch level {
        case .info: Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityLabel("Info")
        case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Warning")
        case .error: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Error")
        }
    }
}

/// The steps of the writes with one backup, as `efi-safe` has logged them.
struct LogView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Write Log").font(.headline)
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

private extension LogBook.Filter {
    var title: String {
        switch self {
        case .all: "All"
        case .warnings: "Warnings"
        case .errors: "Errors"
        }
    }
}

private extension [LogBook.Row] {
    /// Oldest first, like the file.
    var textToCopy: String {
        reversed().map { row in
            let event = row.entry.event
            return (["\(row.entry.time.fullText)  \(event.level.rawValue)  \(event.area.rawValue)  \(event.text)"] + event.details.map { "    \($0)" }).joined(separator: "\n")
        }
        .joined(separator: "\n")
    }
}
