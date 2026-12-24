import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Where BaoEFI keeps its files. Each backup is a folder that `efi-safe` understands on its own.
public struct AppFolders: Sendable {
    static let originalName = "original.img"
    static let workName = "work.img"
    static let logName = "efi-safe.log"

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var backups: URL { root.appending(path: "Backups") }
    public var drafts: URL { root.appending(path: "Drafts") }
    var pendingWrite: URL { root.appending(path: "pending-write.json") }
    /// Releases that are newer than the known ones.
    var releases: URL { root.appending(path: "releases.json") }

    public func backup(_ id: String) -> URL { backups.appending(path: id) }
    func validator(_ version: OpenCoreVersion) -> URL { root.appending(path: "ocvalidate/\(version)/ocvalidate") }
    func draft(_ id: String) -> URL { drafts.appending(path: id) }
    public func log(of backup: Backup) -> URL { self.backup(backup.id).appending(path: Self.logName) }
    /// Messages of earlier writes.
    func history(of backup: Backup) -> URL { self.backup(backup.id).appending(path: "history.log") }

    public func image(_ image: Image) -> URL {
        switch image {
        case .original(let backup): self.backup(backup.id).appending(path: Self.originalName)
        case .workingCopy(let backup): self.backup(backup.id).appending(path: Self.workName)
        }
    }
}
