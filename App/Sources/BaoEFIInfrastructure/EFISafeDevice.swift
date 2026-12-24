import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Reads and writes real partitions, always through `efi-safe`.
public struct EFISafeDevice: EFIDevice {
    private let tools: Toolbox
    private let folders: AppFolders

    public init(tools: Toolbox, folders: AppFolders) {
        self.tools = tools
        self.folders = folders
    }

    // MARK: Copying

    public func copy(_ partition: EFIPartition, to draft: BackupDraft, onStage: @escaping StageHandler) async throws(CopyFailure) -> FileDigest {
        let folder = folders.draft(draft.id)
        let log = LogFile(folder.appending(path: AppFolders.logName))
        let result = await run(["pull", partition.device, folder.path], following: log, onStage)
        switch result?.exitCode {
        case 0: break
        case 3: throw .cancelled
        case 4: throw .notEnoughDiskSpace
        case 5: throw .unstableReads
        default: throw .other(Self.message(in: result?.errors ?? ""))
        }
        // The device name can be given to another drive at any time; the UUID cannot.
        guard let record = PartitionRecord(in: folder), record.id == partition.id, record.size == partition.size else {
            throw .other("\(partition.device) is now another partition")
        }
        return record.digest
    }

    private static func message(in errors: String) -> String {
        let prefix = "efi-safe: "
        let line = errors.split(separator: "\n").last { $0.hasPrefix(prefix) }
        return line.map { String($0.dropFirst(prefix.count)) } ?? errors
    }

    /// What `efi-safe` found in the image, or why else it did not even ask for the password.
    private static func refusal(in errors: String) -> String {
        let findings = errors.split(separator: "\n").filter { !$0.hasPrefix("efi-safe: ") }
        return findings.isEmpty ? message(in: errors) : findings.prefix(5).joined(separator: "\n")
    }

    // MARK: Writing

    public func write(_ request: WriteRequest, onStage: @escaping StageHandler) async -> WriteOutcome {
        var environment = ["EFI_SAFE_EXPECT": request.image.description]
        if request.isRestore { environment["EFI_SAFE_FROM_BACKUP"] = "1" }
        return await write("push", request.backup, to: request.partition, environment: environment, onStage)
    }

    public func restore(_ backup: Backup, to partition: EFIPartition, onStage: @escaping StageHandler) async -> WriteOutcome {
        await write("restore", backup, to: partition, onStage)
    }

    private func write(_ verb: String, _ backup: Backup, to partition: EFIPartition, environment: [String: String] = [:], _ onStage: @escaping StageHandler) async -> WriteOutcome {
        let folder = folders.backup(backup.id)
        // The file may be missing or name the device of an earlier start of the Mac.
        try? PartitionRecord(id: backup.partition, size: backup.size, digest: backup.digest, device: partition.device).write(in: folder)
        let log = LogFile(folders.log(of: backup))
        let result = await run([verb, folder.path], environment: environment, following: log, onStage)
        if result?.exitCode == 3 { return .notWritten(.cancelled) }

        // Usually the writer has finished by now. If only the contact with it was lost, it goes on by itself.
        while log.contents.outcome == nil, isBeingWritten(backup.partition) { try? await Task.sleep(for: Self.pause) }
        let contents = log.contents
        if let outcome = contents.outcome { return outcome }
        if contents.mayHaveWritten { return .interrupted }
        guard let result, !result.errors.isEmpty, !log.hasNewWrite else { return .notWritten(.other) }
        return .notWritten(.refused(Self.refusal(in: result.errors)))
    }

    // MARK: State

    public func status(of write: PendingWrite) async -> WriteStatus {
        // The lock is removed after the last line of the log, so it has to be looked at first.
        let isRunning = isBeingWritten(write.backup.partition)
        let log = WriteLog(text(of: folders.log(of: write.backup)))
        if let outcome = log.outcome { return .finished(outcome) }
        if isRunning { return .running(log.stage ?? .checking) }
        return log.mayHaveWritten ? .cutOff : .notStarted
    }

    public func log(of backup: Backup) async -> String {
        text(of: folders.history(of: backup)) + text(of: folders.log(of: backup))
    }

    private func isBeingWritten(_ partition: PartitionID) -> Bool {
        let file = tools.locks.appending(path: "efi-safe-\(partition).lock/pid")
        guard let writer = pid_t(text(of: file).trimmingCharacters(in: .whitespacesAndNewlines)), writer > 0 else { return false }
        // Not being allowed to signal it means that it is there, and belongs to root.
        return kill(writer, 0) == 0 || errno == EPERM
    }

    // MARK: Running efi-safe

    private static let pause = Duration.milliseconds(200)

    /// Nothing that `efi-safe` has started may be stopped half way, so this cannot be cancelled.
    private func run(_ arguments: [String], environment: [String: String] = [:], following log: LogFile, _ onStage: @escaping StageHandler) async -> CommandResult? {
        let follower = Task {
            var last = Stage.checking
            onStage(last)
            while true {
                let isOver = Task.isCancelled
                if let stage = log.stage, stage != last {
                    last = stage
                    onStage(stage)
                }
                if isOver { return }
                try? await Task.sleep(for: Self.pause)
            }
        }
        let base = tools.environment.merging([
            "EFI_SAFE_DIALOG": "1", "EFI_SAFE_YES": "1", "EFI_SAFE_APP": "\(ProcessInfo.processInfo.processIdentifier)",
        ]) { $1 }
        let result = try? await Command("/bin/bash", [tools.efiSafe] + arguments, environment: base.merging(environment) { $1 }).run(isCancellable: false)
        follower.cancel()
        await follower.value
        return result
    }
}

/// What `efi-safe` adds to its log from now on.
private struct LogFile: Sendable {
    private let file: URL
    private let start: Int

    init(_ file: URL) {
        self.file = file
        start = text(of: file).utf8.count
    }

    private var newText: String { String(decoding: text(of: file).utf8.dropFirst(start), as: UTF8.self) }
    var contents: WriteLog { WriteLog(newText) }
    var hasNewWrite: Bool { newText.isWriteLog }

    /// Nil until the log is there. `efi-safe` creates it right before it asks for the password.
    var stage: Stage? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        if start > 0, newText.isEmpty { return nil }
        return contents.stage ?? .waitingForPassword
    }
}

extension String {
    /// Each write begins with a line like this one, a copy does not.
    var isWriteLog: Bool { split(separator: "\n").contains { $0.hasPrefix("--- ") } }
}

func text(of file: URL) -> String {
    (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
}
