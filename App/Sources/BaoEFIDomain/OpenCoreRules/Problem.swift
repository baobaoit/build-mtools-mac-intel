/// A reason not to write, with a way to fix it.
public enum Problem: Hashable, Sendable {
    case fileSystemDamaged(details: String)
    case notEnoughSpace(needed: Int, available: Int)
    case nameClash(EFIPath)
    case copyMismatch(EFIPath)
    case emptyFile(EFIPath)
    case emptyKext(EFIPath)
    case damagedFile(EFIPath)
    case undeclaredKext(EFIPath)
    case missingFile(EFIPath)
    case openCoreNotFound
    case openCoreNotRecognized
    case openRuntimeMismatch(EFIPath, found: OpenCoreVersion?, needed: OpenCoreVersion)
    /// Any other driver that comes with OpenCore. Blocks only an upgrade.
    case bundledDriverMismatch(EFIPath, found: OpenCoreVersion?, needed: OpenCoreVersion)
    /// OpenCanopy does not show the boot menu without this file.
    case missingBootMenuFile(EFIPath, needed: OpenCoreVersion)
    case vaultEnabled
    case ocvalidate(String)
    case missingKeys([MissingConfigKey], needed: OpenCoreVersion)
    /// Too much for one default value each.
    case missingSections([ConfigSection], needed: OpenCoreVersion)
    case unusedKeys([UnusedConfigKey], openCore: OpenCoreVersion)

    // The settings of the drive in config.plist.
    case sampleSerials([DriveKey])
    case noSerials([DriveKey])
    case automaticIsOff
    /// Neither side can be used. These are the keys that need a real value.
    case noRealSerials(onEFI: [DriveKey], inFolder: [DriveKey])
    case otherModel(onEFI: String, inFolder: String)
    case unusableSerialsOnEFI([DriveKey])
    /// `Automatic` is off on the EFI.
    case unusedSerialsOnEFI
    case unreadableOnEFI([DriveSetting])
    case unclearSettings([DriveKey])
    case targetIsNot3
    /// About a value that was kept from the EFI.
    case ocvalidateOnKept(String, DriveSetting)

    /// The file the problem is about, relative to `EFI/OC`.
    public var path: EFIPath? {
        switch self {
        case .nameClash(let path), .copyMismatch(let path), .emptyFile(let path), .emptyKext(let path),
             .damagedFile(let path), .undeclaredKext(let path), .missingFile(let path), .openRuntimeMismatch(let path, _, _),
             .bundledDriverMismatch(let path, _, _), .missingBootMenuFile(let path, _): path
        case .fileSystemDamaged, .notEnoughSpace, .openCoreNotFound, .openCoreNotRecognized, .vaultEnabled, .ocvalidate, .missingKeys, .missingSections, .unusedKeys, .sampleSerials, .noSerials,
             .automaticIsOff, .noRealSerials, .otherModel, .unusableSerialsOnEFI, .unusedSerialsOnEFI, .unreadableOnEFI, .unclearSettings, .targetIsNot3,
             .ocvalidateOnKept: nil
        }
    }

    public var title: String {
        switch self {
        case .fileSystemDamaged(let details): "The file system of this EFI has errors: \(details)"
        case .notEnoughSpace(let needed, let available): "The EFI is too small: \(needed) bytes needed, \(available) bytes free"
        case .nameClash(let path): "Two files differ only in letter case: \(path)"
        case .copyMismatch(let path): "\(path) is not the same as in your folder"
        case .emptyFile(let path): "\(path) is empty"
        case .emptyKext(let path): "\(path) is an empty kext"
        case .damagedFile(let path): "\(path) is damaged or incomplete"
        case .undeclaredKext(let path): "\(path) is not in config.plist"
        case .missingFile(let path): "\(path) is in config.plist but does not exist"
        case .openCoreNotFound: "There is no OpenCore on this EFI"
        case .openCoreNotRecognized: "This OpenCore.efi is not an official release"
        case .openRuntimeMismatch(let path, let found?, let needed): "\(path) is from \(found), but this EFI uses OpenCore \(needed)"
        case .openRuntimeMismatch(let path, nil, let needed): "\(path) is not from OpenCore \(needed)"
        case .bundledDriverMismatch(let path, let found?, let needed): "\(path) is from \(found), but this EFI will use OpenCore \(needed)"
        case .bundledDriverMismatch(let path, nil, let needed): "\(path) is not from OpenCore \(needed)"
        case .missingBootMenuFile(let path, let needed): "OpenCanopy \(needed) needs \(path.name)"
        case .vaultEnabled: "Vault is turned on in config.plist"
        case .ocvalidate(let message), .ocvalidateOnKept(let message, _): "ocvalidate: \(message)"
        case .missingKeys(let keys, let needed): "config.plist lacks \(Self.some(keys.map(\.name), "key")) that OpenCore \(needed) expects" + Self.ifOnlyOne(keys.map(\.name))
        case .missingSections(let sections, let needed):
            "config.plist lacks \(Self.some(sections.map(\.description), "section")) that OpenCore \(needed) expects" + Self.ifOnlyOne(sections.map(\.description))
        case .unusedKeys(let keys, let openCore): "config.plist has \(Self.some(keys.map(\.name), "key")) that OpenCore \(openCore) does not use" + Self.ifOnlyOne(keys.map(\.name))
        case .sampleSerials: "config.plist has sample serial numbers"
        case .noSerials: "config.plist has no serial numbers"
        case .automaticIsOff: "PlatformInfo → Automatic is off"
        case .otherModel: "The folder is for another Mac model"
        case .noRealSerials: "Some serial numbers are not real"
        case .unusableSerialsOnEFI: "The serial numbers on the EFI cannot be kept"
        case .unusedSerialsOnEFI: "The serial numbers on the EFI are not in use"
        case .unreadableOnEFI: "Some settings could not be read from the EFI"
        case .unclearSettings: "Some settings in config.plist are missing or doubled"
        case .targetIsNot3: "Target must be 3 on this drive"
        }
    }

    public var fix: String { fix(canUpgrade: false) }

    /// - Parameter canUpgrade: whether choosing the OpenCore.efi of the folder could be the better way.
    public func fix(canUpgrade: Bool) -> String {
        switch self {
        // The app does not copy tools, and OpenCore itself only for an upgrade, so a new file in the folder would not help.
        case .emptyFile(let path), .damagedFile(let path), .missingFile(let path):
            if path.isInside(EFIPath("Tools")) { return "Remove its entry from Misc > Tools in config.plist, then choose Reload. This app does not copy tools." }
            if path == EFIPath("OpenCore.efi") { return "Restore a backup in which OpenCore works." }
            if case .missingFile = self { return "Add it to your folder, or remove or disable its entry in config.plist, then choose Reload." }
            return Self.replaceInFolder
        case .fileSystemDamaged: return "Repair the EFI partition or restore a backup, then copy it again."
        case .notEnoughSpace: return "Remove files you no longer need from your folder, such as old kexts."
        case .nameClash: return "The EFI partition ignores letter case. Keep only one of the two files in your folder."
        case .copyMismatch: return "Choose Reload to start again from a fresh copy."
        case .emptyKext: return Self.replaceInFolder
        case .undeclaredKext: return "Add it to Kernel > Add in config.plist, or delete it from your folder, then choose Reload."
        case .openCoreNotFound: return "Choose the EFI partition that starts your Mac."
        case .openCoreNotRecognized: return "Install an official OpenCore release, or check for new versions if this release is recent."
        case .openRuntimeMismatch(_, _, let needed) where canUpgrade: return "\(Self.upgrade), or use OpenRuntime.efi from the \(needed) download."
        case .openRuntimeMismatch(_, _, let needed): return "Use OpenRuntime.efi from the OpenCore \(needed) download. Otherwise the Mac may stop at boot."
        case .bundledDriverMismatch(let path, _, let needed): return "Put \(path.name) from the OpenCore \(needed) download into Drivers, then choose Reload."
        case .missingBootMenuFile: return "It is neither on the EFI nor in your folder. Without it, the graphical boot menu does not load. Get it from OcBinaryData."
        case .vaultEnabled: return "Set Misc > Security > Vault to Optional. With Vault on, the Mac may not start after files change."
        case .ocvalidate where canUpgrade: return "\(Self.upgrade), or correct this setting in config.plist, then choose Reload."
        case .ocvalidate: return "Correct this setting in config.plist, then choose Reload."
        case .missingKeys(let keys, let needed):
            let unknown = keys.count { $0.defaultValue == nil }, isOne = keys.count == 1, download = "Configuration.pdf of the OpenCore \(needed) download"
            if unknown == 0 { return "\(isOne ? "This is the default" : "These are the defaults") of OpenCore. Add \(isOne ? "it" : "them") \(Self.inFolder)" }
            if unknown < keys.count { return "Add them \(Self.inFolder) Look up the ones without a value in \(download)." }
            return isOne ? "BaoEFI does not know its default. Look it up in \(download), add it \(Self.inFolder)"
                : "BaoEFI does not know their defaults. Look them up in \(download), add them \(Self.inFolder)"
        case .missingSections(let sections, let needed):
            let isOne = sections.count == 1
            return "Copy \(isOne ? "it" : Self.list(sections.map(\.description))) from Sample.plist of the OpenCore \(needed) download, "
                + "check every value in \(isOne ? "it" : "them"), then choose Reload."
        case .unusedKeys(let keys, _):
            let places = keys.count == 1 ? keys[0].places.text : Self.list(keys.map { "\($0.name) (\($0.places.text))" })
            let noun = keys.count == 1 ? "key" : "keys"
            if canUpgrade { return "\(places). \(Self.upgrade), or remove the \(noun)." }
            return "\(places). Remove the \(noun) from config.plist in your folder, then choose Reload."
        case .sampleSerials(let keys): return "Still sample values: \(keys.map(\.rawValue).joined(separator: ", ")). \(Self.enterRealSerials)"
        case .noSerials(let keys):
            return "\(Self.list(keys.map(\.rawValue))) \(keys.count == 1 ? "is" : "are") empty or set to OEM, which only works on a real Mac. \(Self.enterRealSerials)"
        case .automaticIsOff: return "OpenCore then ignores the serial numbers that this app checks. Turn it on in config.plist, then choose Reload."
        case .otherModel(let old, let new): return "The serial numbers on the EFI belong to \(old), but the folder has \(new). Choose which serial numbers to use."
        case .noRealSerials(let onEFI, let inFolder):
            return "On the EFI: \(onEFI.map(\.rawValue).joined(separator: ", ")). In the folder: \(inFolder.map(\.rawValue).joined(separator: ", ")). "
                + "These are sample values, empty or set to OEM. Enter all four real ones in config.plist, choose Reload, then Use folder."
        case .unusableSerialsOnEFI(let keys):
            return "\(Self.list(keys.map(\.rawValue))) \(keys.count == 1 ? "is a sample value" : "are sample values"), empty or set to OEM. Choose Use folder for the serial numbers."
        case .unusedSerialsOnEFI: return "PlatformInfo → Automatic is off there, so OpenCore ignores them. Choose which serial numbers to use."
        case .unreadableOnEFI(let settings): return "Choose a value for \(Self.list(settings.map(\.nameInText)))."
        case .unclearSettings(let keys):
            return "\(Self.list(keys.map(\.rawValue))) must \(keys.count == 1 ? "" : "each ")be there exactly once, with a valid value. Correct config.plist, then choose Reload."
        case .targetIsNot3: return "The edited copy has another value, so it cannot be written. Choose Reload."
        case .ocvalidateOnKept(_, .serials): return "This value was kept from the EFI. Enter the real serial numbers in config.plist, choose Reload, then Use folder."
        case .ocvalidateOnKept(_, let setting): return "This value was kept from the EFI. Choose Use folder for \(setting.nameInText)."
        }
    }

    private static let enterRealSerials = "Enter the real ones in config.plist, then choose Reload."

    private static let inFolder = "to config.plist in your folder, then choose Reload."

    /// Such as "A, B and C".
    static func list(_ names: [String], _ last: String = "and") -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " \(last) " + names[names.count - 1]
    }

    /// Such as "a key" or "3 keys".
    private static func some(_ names: [String], _ noun: String) -> String { names.count == 1 ? "a \(noun)" : "\(names.count) \(noun)s" }
    private static func ifOnlyOne(_ names: [String]) -> String { names.count == 1 ? ": \(names[0])" : "" }

    private static let upgrade = "Choose Use folder for OpenCore.efi to upgrade"
    private static let replaceInFolder = "Replace it in your folder with a new copy from its original download, then choose Reload."
}

extension DriveSetting {
    fileprivate var nameInText: String {
        switch self {
        case .target: "Target"
        case .applePanic: "ApplePanic"
        case .serials: "the serial numbers"
        }
    }
}
