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
        /// Where a file of the boot menu belongs, such as "Image/Acidanthera/GoldenGate".
        public var subfolder: String? {
            path.isInside(ChangeList.resources) ? path.components.dropFirst().dropLast().joined(separator: "/") : nil
        }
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

    /// A line below config.plist: a setting that belongs to the drive.
    public struct Setting: Hashable, Sendable, Identifiable {
        public struct Option: Hashable, Sendable, Identifiable {
            public let source: DriveSettingSource
            public let title: String
            public let isUsable: Bool

            public var id: DriveSettingSource { source }
        }

        public let setting: DriveSetting
        public let name: String
        /// Where it is in config.plist, or what it consists of.
        public let details: String
        public let onEFI: String
        public let inFolder: String
        public let result: String
        public let tone: Tone
        /// Empty if there is nothing to choose.
        public let options: [Option]

        public var id: DriveSetting { setting }
    }

    public let openCore: OpenCoreRow
    /// Nil only if config.plist is neither in the folder nor on the EFI.
    public let config: Row?
    /// The settings of the drive in config.plist.
    public let settings: [Setting]
    /// `Target` gets a value that is not the one of the EFI, whatever the folder has.
    let setsTarget: Bool
    /// For Review: which settings are not simply those of the folder. Nil if there are none.
    public let settingsNote: String?
    /// ACPI, Drivers, Resources and Kexts, without the empty ones.
    public let groups: [Group]
    /// Only what will be written.
    public let toWrite: [Row]
    private let hasProblems: Bool
    /// Pictures and fonts of the boot menu that the folder has differently. Nil if there are none.
    public let resourcesNote: String?
    /// What was found in the folder, such as "OpenCore 1.0.9, config.plist, 3 drivers, 4 kexts".
    public let folderSummary: String

    public init(_ edit: PreparedEdit) {
        let rows = edit.plan.changes.map { Self.row($0, in: edit) }
        openCore = OpenCoreRow(edit)
        config = rows.first { $0.path == Self.configFile }
        settings = DriveSetting.allCases.map { Setting($0, in: edit) }
        setsTarget = if case .setTo = edit.settings.result(of: .target) { true } else { false }
        settingsNote = edit.settings.note
        // No change stands for a file that is neither here nor there.
        let missing = edit.report.problems(of: .bootMenuFiles).compactMap(\.path).filter { path in !rows.contains { $0.path == path } }
            .map { Row(path: $0, onEFI: "–", inFolder: "–", result: Self.label(of: .blocked(.missing)).0, tone: .problem, details: "") }
        groups = ["ACPI", "Drivers", "Resources", "Kexts"].compactMap { title in
            let inside = (rows + missing).filter { $0.path.isInside(EFIPath(title)) }
            return inside.isEmpty ? nil : Group(title: title, rows: inside)
        }
        hasProblems = !edit.report.passed || rows.contains { $0.tone == .problem }
        let written = Set(edit.plan.toWrite.map(\.path))
        toWrite = rows.filter { written.contains($0.path) }

        let found = [("ACPI", "ACPI file"), ("Drivers", "driver"), ("Kexts", "kext")].compactMap { title, noun -> String? in
            let count = edit.plan.changes.count { $0.path.isInside(EFIPath(title)) && $0.isInFolder }
            return count == 0 ? nil : Self.count(count, noun)
        }
        let kept = edit.plan.resourcesKept.map(\.name).joined(separator: ", ")
        resourcesNote = switch edit.plan.resourcesKept.count {
        case 0: nil
        case 1: "1 file in Resources differs from your folder. The one on the EFI is kept: \(kept)"
        case let count: "\(count) files in Resources differ from your folder. The ones on the EFI are kept: \(kept)"
        }
        folderSummary = ((edit.openCore.nameInFolder.map { [$0] } ?? []) + [Self.configFile.name] + found).joined(separator: ", ")
    }

    /// Groups without changes start closed. While there are problems, only their groups start open,
    /// so that the explanation below the list is in view.
    public func startsOpen(_ group: Group) -> Bool {
        hasProblems ? group.tone == .problem : group.tone != .neutral
    }

    /// The same goes for the settings below config.plist.
    public var startsWithSettingsOpen: Bool {
        settings.contains { hasProblems ? $0.tone == .problem : $0.result != Self.label(of: .unchanged).0 }
    }

    private static let configFile = EFIPath("config.plist")
    private static let resources = EFIPath("Resources")
    static let present = "Present", unofficial = "Unofficial"

    private static func row(_ change: ChangePlan.Change, in edit: PreparedEdit) -> Row {
        if change.path == ChangePlan.openCoreFile {
            let row = OpenCoreRow(edit)
            return Row(path: change.path, onEFI: row.onEFI, inFolder: row.inFolder, result: row.result, tone: row.tone, details: edit.openCore.changeDetails)
        }
        func text(_ versions: [EFIPath: String], _ unofficialFiles: Set<EFIPath>) -> String {
            versions[change.path] ?? (unofficialFiles.contains(change.path) ? unofficial : present)
        }
        let old = change.isOnEFI ? text(edit.versionsOnEFI, edit.unofficialOnEFI) : "–"
        let new = change.isInFolder ? text(edit.versionsInFolder, edit.unofficialInFolder) : "–"
        let problems = change.isBlocked ? [] : edit.report.problems.filter { $0.belongs(to: change.path) }
        let (result, tone): (String, Tone) = problems.isEmpty ? label(of: change.action) : (label(of: problems), .problem)
        let details = switch change.action {
        case .remove: "Not in config.plist"
        case .add: new == present ? "New" : new
        default: old == new ? "Changed" : "\(old) → \(new)"
        }
        return Row(path: change.path, onEFI: old, inFolder: new, result: result, tone: tone, details: details)
    }

    /// A wrong driver must not look like an upgrade, so this says what is wrong with it.
    private static func label(of problems: [Problem]) -> String {
        guard problems.count == 1 else { return count(problems.count, "problem") }
        return switch problems[0] {
        case .openRuntimeMismatch(_, let found, _), .bundledDriverMismatch(_, let found, _): found == nil ? unofficial : "Wrong version"
        default: count(1, "problem")
        }
    }

    fileprivate static func label(of action: ChangePlan.Action) -> (String, Tone) {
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
        case .fileSystemDamaged, .notEnoughSpace, .openCoreNotFound, .openCoreNotRecognized: return false
        // The rest is about what config.plist says.
        default: return row == EFIPath("config.plist")
        }
    }

    /// Whether the problem should mark the row of this setting.
    func belongs(to setting: DriveSetting) -> Bool {
        switch self {
        case .sampleSerials, .noSerials, .automaticIsOff, .noRealSerials, .otherModel, .unusableSerialsOnEFI, .unusedSerialsOnEFI: setting == .serials
        case .unreadableOnEFI(let settings): settings.contains(setting)
        // The model and Automatic decide what the serial numbers mean.
        case .unclearSettings(let keys): keys.contains { ($0.setting ?? .serials) == setting }
        case .targetIsNot3: setting == .target
        case .ocvalidateOnKept(_, let kept): kept == setting
        default: false
        }
    }
}

// MARK: Settings of the drive

private extension ChangeList.Setting {
    init(_ setting: DriveSetting, in edit: PreparedEdit) {
        let settings = edit.settings
        self.setting = setting
        name = setting.name
        details = setting == .serials ? "4 settings" : "Misc → Debug"
        let onEFI = settings.onEFI.text(for: setting), inFolder = settings.inFolder.text(for: setting)
        self.onEFI = onEFI
        self.inFolder = inFolder
        options = settings.options(for: setting).map { option in
            let isEFI = option.source == .efi, value = isEFI ? onEFI : inFolder
            let remark = value == DriveValues.hidden ? "" : " (\(setting == .serials ? value.lowercased() : value))"
            return Option(source: option.source, title: (isEFI ? "Keep from EFI" : "Use folder") + remark, isUsable: option.isUsable)
        }

        let result = settings.result(of: setting), problems = edit.report.problems.count { $0.belongs(to: setting) }
        (self.result, tone) = switch result {
        case .undecided: ("Choose…", .problem)
        case _ where problems > 0: (ChangeList.count(problems, "problem"), .problem)
        case .unchanged: ("Unchanged", .neutral)
        case .keep: ("Keep from EFI", .neutral)
        case .useFolder: ("Use folder", .change)
        case .setTo(let value): ("Set to \(value)", .change)
        // Its problem was not found, because the checks could not run.
        case .unusable: ("Not checked", .problem)
        }
    }
}

private extension DriveSetting {
    var name: String {
        switch self {
        case .target: "Target"
        case .applePanic: "ApplePanic"
        case .serials: "Serial numbers"
        }
    }
}

private extension DriveValues {
    static let hidden = "Hidden", unknown = "–"

    func text(for setting: DriveSetting) -> String {
        switch setting {
        case .target: target.map(String.init) ?? Self.unknown
        case .applePanic: applePanic.map { $0 ? "On" : "Off" } ?? Self.unknown
        case .serials: serials.map { !$0.sampleKeys.isEmpty ? "Sample" : !$0.emptyKeys.isEmpty ? "Empty" : Self.hidden } ?? Self.unknown
        }
    }
}

private extension DriveSettings {
    var note: String? {
        var sentences: [String] = []
        if case .setTo(let value) = result(of: .target) {
            let other = inFolder.target != value ? "folder has \(inFolder.text(for: .target))" : onEFI.target.map { "EFI has \($0)" }
            sentences.append("Target set to \(value)" + (other.map { " (\($0))" } ?? ""))
        }
        func list(_ source: DriveSettingSource, _ intro: String) {
            let settings = DriveSetting.allCases.filter { setting in
                // That a USB drive takes these from the folder is nothing special.
                self.source(of: setting) == source && !(source == .folder && kind == .usb && setting != .serials)
            }
            let (from, other, place) = source == .efi ? (onEFI, inFolder, "folder") : (inFolder, onEFI, "EFI")
            let names = settings.map { $0 == .serials ? "serial numbers" : "\($0.name) \(from.text(for: $0)) (\(place) has \(other.text(for: $0)))" }
            if !names.isEmpty { sentences.append("\(intro): \(names.joined(separator: ", "))") }
        }
        list(.efi, "Kept from the EFI")
        list(.folder, "From the folder")
        // Even the same serial numbers are new to this Mac then. A folder without Automatic is never written.
        if onEFI.serials != nil, !onEFI.isAutomatic {
            sentences.append("Automatic turned on (EFI has it off), so OpenCore will use the serial numbers")
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: ". ")
    }
}
