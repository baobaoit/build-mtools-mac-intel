import BaoEFIApplication
import BaoEFIDomain

/// How a label stands out.
public enum Tone: Hashable, Sendable {
    case neutral, change, add, remove, problem
}

/// The changes as the Edit and Review screens list them.
public struct ChangeList: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public let path: EFIPath
        /// The version of a kext, or whether the item is there.
        public let onEFI: String
        public let inFolder: String
        public let result: String
        public let tone: Tone
        /// For Review: what changes.
        public let details: String

        public var id: EFIPath { path }
        public var name: String { path.name }
        /// The folder on the EFI partition.
        public var place: String { (["EFI", "OC"] + path.components.dropLast()).joined(separator: "/") }
        public var isKext: Bool { path.outermostKext != nil }
    }

    public struct Group: Hashable, Sendable, Identifiable {
        public let title: String
        public let rows: [Row]

        public var id: String { title }
        public var count: String { ChangeList.count(rows.count, title == "Kexts" ? "item" : "file") }

        public var summary: String {
            let problems = rows.count { $0.tone == .problem }, changes = rows.count { $0.tone != .neutral }
            if problems > 0 { return ChangeList.count(problems, "problem") }
            return changes > 0 ? ChangeList.count(changes, "change") : "Unchanged"
        }

        public var tone: Tone {
            if rows.contains(where: { $0.tone == .problem }) { return .problem }
            return rows.contains { $0.tone != .neutral } ? .change : .neutral
        }
    }

    /// Nil only if config.plist is neither in the folder nor on the EFI.
    public let config: Row?
    /// ACPI, Drivers and Kexts, without the empty ones.
    public let groups: [Group]
    /// Only what will be written.
    public let toWrite: [Row]
    private let hasProblems: Bool
    /// What was found in the folder, such as "config.plist, 3 drivers, 4 kexts".
    public let folderSummary: String

    public init(_ edit: PreparedEdit) {
        let rows = edit.plan.changes.map { Self.row($0, in: edit) }
        config = rows.first { $0.path == Self.configFile }
        groups = ["ACPI", "Drivers", "Kexts"].compactMap { title in
            let inside = rows.filter { $0.path.isInside(EFIPath(title)) }
            return inside.isEmpty ? nil : Group(title: title, rows: inside)
        }
        hasProblems = !edit.report.passed || rows.contains { $0.tone == .problem }
        let written = Set(edit.plan.toWrite.map(\.path))
        toWrite = rows.filter { written.contains($0.path) }

        let found = [("ACPI", "ACPI file"), ("Drivers", "driver"), ("Kexts", "kext")].compactMap { title, noun -> String? in
            let count = edit.plan.changes.count { $0.path.isInside(EFIPath(title)) && $0.isInFolder }
            return count == 0 ? nil : Self.count(count, noun)
        }
        folderSummary = ([Self.configFile.name] + found).joined(separator: ", ")
    }

    /// Groups without changes start closed. While there are problems, only their groups start open,
    /// so that the explanation below the list is in view.
    public func startsOpen(_ group: Group) -> Bool {
        hasProblems ? group.tone == .problem : group.tone != .neutral
    }

    private static let configFile = EFIPath("config.plist")

    private static func row(_ change: ChangePlan.Change, in edit: PreparedEdit) -> Row {
        let old = change.isOnEFI ? edit.versionsOnEFI[change.path] ?? "Present" : "–"
        let new = change.isInFolder ? edit.versionsInFolder[change.path] ?? "Present" : "–"
        let problems = change.isBlocked ? 0 : edit.report.problems.count { $0.belongs(to: change.path) }
        let (result, tone): (String, Tone) = problems > 0 ? (count(problems, "problem"), .problem) : label(of: change.action)
        let details = switch change.action {
        case .remove: "Not in config.plist"
        case .add: new == "Present" ? "New" : new
        default: old == new ? "Changed" : "\(old) → \(new)"
        }
        return Row(path: change.path, onEFI: old, inFolder: new, result: result, tone: tone, details: details)
    }

    private static func label(of action: ChangePlan.Action) -> (String, Tone) {
        switch action {
        case .replace: ("Replace", .change)
        case .update: ("Update", .change)
        case .add: ("Add", .add)
        case .remove: ("Remove", .remove)
        case .keep: ("Keep from EFI", .neutral)
        case .unchanged: ("Unchanged", .neutral)
        case .blocked(.notDeclared): ("Not in config.plist", .problem)
        case .blocked(.missing): ("Missing", .problem)
        }
    }

    static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }
}

private extension ChangePlan.Change {
    var isInFolder: Bool {
        switch action {
        case .replace, .update, .add, .unchanged, .blocked(.notDeclared): true
        case .remove, .keep, .blocked(.missing): false
        }
    }

    /// For a kext that config.plist does not mention, this is not known.
    var isOnEFI: Bool {
        switch action {
        case .replace, .update, .remove, .keep, .unchanged: true
        case .add, .blocked: false
        }
    }
}

private extension Problem {
    /// Whether the problem should mark the row of this file or kext.
    func belongs(to row: EFIPath) -> Bool {
        if let path { return path == row || path.isInside(row) }
        switch self {
        case .ocvalidate, .vaultEnabled: return row == EFIPath("config.plist")
        default: return false
        }
    }
}
