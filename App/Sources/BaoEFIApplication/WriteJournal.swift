import BaoEFIDomain

/// An earlier write is still running, damaged a partition or was cut off. Settle it before writing anything else.
public struct UnresolvedWrite: Error, Hashable {
    public init() {}
}

/// Remembers writes across app launches, and damage until it is repaired.
struct WriteJournal: Sendable {
    let backups: any BackupStore

    func begin(_ backup: Backup, _ kind: PendingWrite.Kind, setsTarget: Bool = false) async throws -> PendingWrite {
        let write = PendingWrite(backup: backup, kind: kind, setsTarget: setsTarget, damage: try await earlierDamage())
        try await backups.setPendingWrite(write)
        return write
    }

    private func earlierDamage() async throws -> WriteOutcome? {
        do {
            return try await backups.pendingWrite()?.damage
        } catch is UnreadableRecord {
            return .interrupted
        }
    }

    func end(_ write: PendingWrite, _ outcome: WriteOutcome) async throws {
        if outcome.mayBeDamaged {
            try await backups.setPendingWrite(PendingWrite(backup: write.backup, kind: write.kind, setsTarget: write.setsTarget, damage: outcome))
        } else if case .notWritten = outcome, write.damage != nil {
            // The repair did not happen, so the damage is still there.
        } else {
            try await backups.setPendingWrite(nil)
        }
    }
}
