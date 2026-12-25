import BaoEFIApplication
import BaoEFIDomain
import Foundation

// The files on disk have their own types, so that the domain can change without breaking them.

struct BackupInfo: Codable {
    var id: String?
    let partition: String
    let size: Int
    let sha256: String
    let createdAt: Int
    let isKnownGood: Bool

    init(_ backup: Backup) {
        id = backup.id
        partition = backup.partition.description
        size = backup.size
        sha256 = backup.digest.description
        createdAt = backup.createdAt.secondsSince1970
        isKnownGood = backup.isKnownGood
    }

    /// The folder name is the real id: an exported or renamed backup keeps an old one in its file.
    func backup(id: String) -> Backup {
        Backup(id: id, partition: PartitionID(partition), size: size, digest: FileDigest(sha256), createdAt: Timestamp(secondsSince1970: createdAt), isKnownGood: isKnownGood)
    }
}

struct PendingWriteInfo: Codable {
    enum Kind: String, Codable { case edit, restoreOpenCore, restore }
    enum Damage: String, Codable { case damaged, interrupted }

    let backup: BackupInfo
    let kind: Kind
    let damage: Damage?
    /// Earlier versions of the app did not have this one.
    let setsTarget: Bool?

    init(_ write: PendingWrite) {
        backup = BackupInfo(write.backup)
        setsTarget = write.setsTarget ? true : nil
        kind = switch write.kind { case .edit: .edit; case .restoreOpenCore: .restoreOpenCore; case .restore: .restore }
        damage = switch write.damage {
        case nil: nil
        case .damaged: .damaged
        default: .interrupted
        }
    }

    func write() throws -> PendingWrite {
        guard let id = backup.id else { throw CocoaError(.fileReadCorruptFile) }
        let damage: WriteOutcome? = switch damage { case nil: nil; case .damaged: .damaged; case .interrupted: .interrupted }
        let kind: PendingWrite.Kind = switch kind { case .edit: .edit; case .restoreOpenCore: .restoreOpenCore; case .restore: .restore }
        return PendingWrite(backup: backup.backup(id: id), kind: kind, setsTarget: setsTarget ?? false, damage: damage)
    }
}
