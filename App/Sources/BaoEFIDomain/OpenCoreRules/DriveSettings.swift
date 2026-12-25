public enum DriveSettingSource: Hashable, Sendable {
    case efi, folder
}

/// What the person has chosen instead of the usual source of a setting.
public struct DriveChoices: Hashable, Sendable {
    private struct Choice: Hashable {
        let source: DriveSettingSource
        /// The folder at that time.
        let folder: DriveValues
    }

    private var choices: [DriveSetting: Choice] = [:]

    public init() {}

    public mutating func choose(_ source: DriveSettingSource, for setting: DriveSetting, in folder: DriveValues) {
        choices[setting] = Choice(source: source, folder: folder)
    }

    /// Nil if nothing was chosen, or for another value than the folder has now.
    func source(of setting: DriveSetting, in folder: DriveValues) -> DriveSettingSource? {
        guard let choice = choices[setting], choice.folder.hasSame(setting, as: folder),
              setting != .serials || choice.folder.model == folder.model else { return nil }
        return choice.source
    }
}

/// Where the settings of a drive come from when config.plist is copied to it (docs/PLAN.md, section 4).
public struct DriveSettings: Hashable, Sendable {
    public enum Result: Hashable, Sendable {
        case unchanged, keep, useFolder
        /// `Target` on an SSD, if it had another value.
        case setTo(Int)
        /// Nothing is written until the person has chosen.
        case undecided
        /// Neither side has a valid value. A problem says what is wrong with the one in the folder.
        case unusable
    }

    public struct Option: Hashable, Sendable {
        public let source: DriveSettingSource
        public let isUsable: Bool

        public init(source: DriveSettingSource, isUsable: Bool) {
            self.source = source
            self.isUsable = isUsable
        }
    }

    public let kind: DriveKind
    public let onEFI: DriveValues
    public let inFolder: DriveValues
    private let choices: DriveChoices

    public init(_ kind: DriveKind, onEFI: DriveValues, inFolder: DriveValues, choices: DriveChoices = DriveChoices()) {
        self.kind = kind
        self.onEFI = onEFI
        self.inFolder = inFolder
        self.choices = choices
    }

    /// Then config.plist cannot be adapted to the drive at all. The app never guesses which value counts.
    public var hasUnclearFolder: Bool { !inFolder.unclearKeys.isEmpty }

    public func result(of setting: DriveSetting) -> Result {
        // The model and Automatic decide what the serial numbers mean.
        if inFolder.unclearKeys.contains(where: { ($0.setting ?? .serials) == setting }) { return .unusable }
        if setting == .target, kind == .ssd, onEFI.target != DriveKind.targetOfSSD { return .setTo(DriveKind.targetOfSSD) }

        let old = onEFI.isUsable(setting), new = inFolder.isUsable(setting)
        if !old && !new { return .unusable }
        if onEFI.hasSame(setting, as: inFolder) { return .unchanged }
        if hasChoice(setting) {
            switch choices.source(of: setting, in: inFolder) {
            case .efi? where old: return .keep
            case .folder? where new: return .useFolder
            default: break
            }
        }
        if setting != .serials, kind == .usb { return .useFolder }
        // Without Automatic, OpenCore ignores the ones on the EFI. Keeping them would give this Mac other serial numbers than it has now.
        if setting == .serials, onEFI.model != inFolder.model || !onEFI.isAutomatic { return .undecided }
        return old ? .keep : .undecided
    }

    /// Both sources, if the person can or must choose between them.
    public func options(for setting: DriveSetting) -> [Option] {
        let options = [Option(source: .efi, isUsable: onEFI.isUsable(setting)), Option(source: .folder, isUsable: inFolder.isUsable(setting))]
        return switch result(of: setting) {
        case .undecided: options
        case .keep, .useFolder: hasChoice(setting) && options.allSatisfy(\.isUsable) ? options : []
        case .unchanged, .setTo, .unusable: []
        }
    }

    /// Which of the options is in use. Nil if none is, or if there are no options.
    public func source(of setting: DriveSetting) -> DriveSettingSource? {
        switch result(of: setting) {
        case .keep: .efi
        case .useFolder: .folder
        case .unchanged, .setTo, .undecided, .unusable: nil
        }
    }

    /// `Target` is always the same on an SSD.
    private func hasChoice(_ setting: DriveSetting) -> Bool { setting != .target || kind == .usb }

    /// The keys that get their value from the EFI.
    public var keysToKeep: [DriveKey] {
        DriveKey.allCases.filter { key in key.setting.map { result(of: $0) == .keep } ?? false }
    }

    /// Nil if the folder already has the right one, or if it comes from the EFI.
    public var targetToSet: Int? {
        if case .setTo(let target) = result(of: .target), target != inFolder.target { target } else { nil }
    }

    /// What the edited config.plist should say. As long as something is undecided, it has the value of the folder.
    public var expected: DriveValues {
        if hasUnclearFolder { return inFolder }
        let target = switch result(of: .target) {
        case .setTo(let value): value
        case .keep: onEFI.target
        default: inFolder.target
        }
        return DriveValues(
            target: target, applePanic: result(of: .applePanic) == .keep ? onEFI.applePanic : inFolder.applePanic,
            serials: result(of: .serials) == .keep ? onEFI.serials : inFolder.serials, model: inFolder.model, isAutomatic: inFolder.isAutomatic
        )
    }
}

// MARK: Problems

extension DriveSettings {
    /// - Parameter result: what the config.plist on the edited copy really says.
    public func serialProblems(on result: DriveValues) -> [Problem] {
        let unclear = (hasUnclearFolder ? inFolder : result).unclearKeys.filter { !$0.isAboutLogFiles }
        if !unclear.isEmpty { return [.unclearSettings(unclear)] }
        let problems: [Problem] = switch self.result(of: .serials) {
        // Another problem explains what has to be chosen. The value that is there until then is of no interest.
        case .undecided: [choiceOfSerials].compactMap(\.self)
        case .unusable: noRealSerials
        // An unclear folder is not adapted, so the copy still has the ones of the folder.
        case .keep where hasUnclearFolder: []
        default: result.serials?.problems ?? []
        }
        return problems + (result.isAutomatic ? [] : [.automaticIsOff])
    }

    /// The folder may have samples, so the ones on the EFI that are not real have to be named, too.
    private var noRealSerials: [Problem] {
        guard let old = onEFI.serials, let new = inFolder.serials else { return inFolder.serials?.problems ?? [] }
        return [.noRealSerials(onEFI: old.unusableKeys, inFolder: new.unusableKeys)]
    }

    /// Nil if the one about unreadable settings already says it.
    private var choiceOfSerials: Problem? {
        guard let serials = onEFI.serials, let old = onEFI.model, let new = inFolder.model else {
            return result(of: .applePanic) == .undecided ? nil : .unreadableOnEFI([.serials])
        }
        if !serials.isUsable { return .unusableSerialsOnEFI(serials.unusableKeys) }
        return onEFI.isAutomatic ? .otherModel(onEFI: old, inFolder: new) : .unusedSerialsOnEFI
    }

    /// - Parameter result: what the config.plist on the edited copy really says.
    public func logProblems(on result: DriveValues) -> [Problem] {
        let unclear = inFolder.unclearKeys.filter(\.isAboutLogFiles)
        if !unclear.isEmpty { return [.unclearSettings(unclear)] }
        var problems: [Problem] = []
        if self.result(of: .applePanic) == .undecided {
            let isSerialUnreadable = self.result(of: .serials) == .undecided && onEFI.serials == nil
            problems.append(.unreadableOnEFI([.applePanic] + (isSerialUnreadable ? [.serials] : [])))
        }
        // An unclear folder is not adapted yet.
        if kind == .ssd, !hasUnclearFolder, result.target != DriveKind.targetOfSSD { problems.append(.targetIsNot3) }
        return problems
    }

    /// ocvalidate does not know that a value came from the EFI, where a change to the folder would not help.
    public func problem(fromValidator message: String) -> Problem {
        let words = Set(message.split { !$0.isLetter }.map(String.init))
        let kept = DriveKey.allCases.filter { words.contains($0.rawValue) }.compactMap(\.setting).first { result(of: $0) == .keep }
        return kept.map { .ocvalidateOnKept(message, $0) } ?? .ocvalidate(message)
    }
}

/// What happens to `Target` when `EFI/OC` of a backup goes back to a drive.
public enum RestoredTarget: Hashable, Sendable {
    case asInBackup
    case setTo3(from: Int)
    /// Changing config.plist is not safe, and a drive that starts is worth more than one without log files.
    case cannotChange

    /// - Parameter values: nil if the backup has no config.plist.
    public init(_ kind: DriveKind, inBackup values: DriveValues?) {
        guard kind == .ssd, let values, values.target != DriveKind.targetOfSSD else { self = .asInBackup; return }
        self = values.target.map { .setTo3(from: $0) } ?? .cannotChange
    }

    /// The new value, nil if it stays.
    public var newTarget: Int? { if case .setTo3 = self { DriveKind.targetOfSSD } else { nil } }
}
