import BaoEFIDomain

public struct ResumedWrite: Hashable, Sendable {
    public let write: PendingWrite
    public let outcome: WriteOutcome

    public init(write: PendingWrite, outcome: WriteOutcome) {
        self.write = write
        self.outcome = outcome
    }
}

/// When the app opens: finds out how a write ended that was running when the app quit.
public struct ResumeWrite: Sendable {
    private let device: any EFIDevice
    private let backups: any BackupStore
    private let time: any TimeSource

    public init(device: any EFIDevice, backups: any BackupStore, time: any TimeSource) {
        self.device = device
        self.backups = backups
        self.time = time
    }

    /// The write to follow, if there is one.
    public func pending() async throws -> PendingWrite? {
        try await backups.pendingWrite()
    }

    public func callAsFunction(onStage: @escaping StageHandler = { _ in }) async throws -> ResumedWrite? {
        guard let write = try await backups.pendingWrite() else { return nil }
        var outcome = try await outcome(of: write, onStage: onStage)
        try await WriteJournal(backups: backups).end(write, outcome)
        if case .notWritten = outcome, let damage = write.damage { outcome = damage }
        return ResumedWrite(write: write, outcome: outcome)
    }

    private func outcome(of write: PendingWrite, onStage: StageHandler) async throws -> WriteOutcome {
        while true {
            switch await device.status(of: write) {
            case .notStarted: return .notWritten(.other)
            case .finished(let outcome): return outcome
            case .cutOff: return .interrupted
            case .running(let stage):
                onStage(stage)
                try await time.waitBeforeAskingAgain()
            }
        }
    }
}
