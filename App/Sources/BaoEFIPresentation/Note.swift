import BaoEFIApplication
import BaoEFIDomain

/// Something the person should know that does not stop them.
public struct Note: Hashable, Sendable {
    public let title: String
    public let details: String

    static let targetCannotChange = Note(
        title: "config.plist goes back exactly as it was",
        details: "It cannot be changed safely, so OpenCore may write a log file to this drive at every start."
    )
}

extension Note {
    /// Nil if nothing happens that the person did not ask for.
    public init?(list: ChangeList) {
        guard list.setsTarget else { return nil }
        self.init(
            title: "Target will be set to 3",
            details: "This drive always gets 3, so OpenCore writes no log file to it. To look into boot problems, start from the USB drive."
        )
    }

    init(_ target: RestoreBackup.UnsuitedTarget) {
        guard let value = target.value else {
            self.init(
                title: "config.plist is exactly as in the backup",
                details: "Its Target could not be read, so OpenCore may write a log file to this drive at every start."
            )
            return
        }
        self.init(
            title: "Target is \(value), as in the backup",
            details: DriveValues.writesLogFile(target: value) ? "OpenCore writes a log file to this drive at every start." : "This drive should have 3."
        )
    }
}
