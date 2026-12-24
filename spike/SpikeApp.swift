// Throwaway code for task T0.8. Not part of the app, not written test-first.
import SwiftUI

@main
struct SpikeApp: App {
    var body: some Scene {
        Window("EFI Safe Spike", id: "main") { SpikeView() }
    }
}

struct SpikeView: View {
    @State private var partitions: [Partition] = []
    @State private var selected: Partition?
    @State private var copies: [String: URL] = [:]
    @State private var log = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test version. It can only write to drives connected by USB.").font(.headline)
            Picker("EFI partition", selection: $selected) {
                Text("Choose…").tag(Partition?.none)
                ForEach(partitions) { partition in
                    Text("\(partition.drive), \(partition.id), \(partition.bus)").tag(Partition?.some(partition))
                }
            }
            HStack {
                Button("Refresh") { perform { await refresh() } }
                Button("1. Copy to This Mac") { perform { await copy() } }
                    .disabled(selected == nil)
                Button("2. Write Test File to USB") { perform { await writeTestFile() } }
                    .disabled(!canWrite)
                Button("3. Restore USB from Copy") { perform { await restore() } }
                    .disabled(!canWrite)
                if busy { ProgressView().controlSize(.small) }
            }
            .disabled(busy)
            ScrollView {
                Text(log).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 300)
        }
        .padding(20)
        .frame(minWidth: 760)
        .task { await refresh() }
    }

    private var canWrite: Bool {
        guard let selected else { return false }
        return selected.isUSB && copies[selected.id] != nil
    }

    private func perform(_ action: @escaping @MainActor () async -> Void) {
        busy = true
        Task {
            await action()
            busy = false
        }
    }

    private func refresh() async {
        partitions = await Engine.partitions()
        if let current = selected, !partitions.contains(current) { selected = nil }
        log += "Found \(partitions.count) EFI partition(s).\n"
    }

    private func copy() async {
        guard let selected else { return }
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "-")
        let parent = URL.applicationSupportDirectory.appendingPathComponent("EFI Safe Spike")
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let folder = parent.appendingPathComponent("\(selected.id) \(stamp)")
        let result = await Engine.efiSafe(["pull", selected.id, folder.path])
        log += "\n[Copy \(selected.id)] exit \(result.code)\n\(result.output)\n"
        if result.code == 0 { copies[selected.id] = folder }
    }

    private func writeTestFile() async {
        guard let selected, selected.isUSB, let folder = copies[selected.id] else { return }
        let added = await Engine.addTestFile(to: folder)
        log += "\n[Add test file] exit \(added.code)\n\(added.output)\n"
        guard added.code == 0 else { return }
        await write("push", selected, folder)
    }

    private func restore() async {
        guard let selected, selected.isUSB, let folder = copies[selected.id] else { return }
        await write("restore", selected, folder)
    }

    private func write(_ command: String, _ partition: Partition, _ folder: URL) async {
        let result = await Engine.efiSafe([command, folder.path])
        log += "\n[\(command) \(partition.id)] exit \(result.code)\n\(result.output)\n"
    }
}
