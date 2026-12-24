import BaoEFIDomain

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

    /// The write to follow, if there is one. Throws `UnreadableRecord` if only the person can tell.
    public func pending() async throws -> PendingWrite? {
        do {
            return try await backups.pendingWrite()
        } catch is UnreadableRecord {
            return try await newestWrite()
        }
    }

    /// The log of the newest write usually settles what the record was about.
    private func newestWrite() async throws -> PendingWrite? {
        guard let write = await backups.newestWrite() else { throw UnreadableRecord() }
        switch await device.status(of: write) {
        case .finished(.written), .finished(.restored), .finished(.rolledBack):
            try await backups.setPendingWrite(nil)
            return nil
        // It wrote nothing, so the record may have been about an earlier write.
        case .finished(.notWritten), .notStarted: throw UnreadableRecord()
        case .finished(.damaged), .finished(.interrupted), .running, .cutOff: return write
        }
    }

    public func callAsFunction(_ write: PendingWrite, onStage: @escaping StageHandler = { _ in }) async throws -> FinishedWrite {
        var outcome = try await outcome(of: write, onStage: onStage)
        try await WriteJournal(backups: backups).end(write, outcome)
        if case .notWritten = outcome, let damage = write.damage { outcome = damage }
        return FinishedWrite(write: write, outcome: outcome)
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
