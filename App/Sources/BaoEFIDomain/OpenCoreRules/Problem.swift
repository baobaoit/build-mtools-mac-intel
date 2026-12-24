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
    case vaultEnabled
    case ocvalidate(String)

    /// The file the problem is about, relative to `EFI/OC`.
    public var path: EFIPath? {
        switch self {
        case .nameClash(let path), .copyMismatch(let path), .emptyFile(let path), .emptyKext(let path),
             .damagedFile(let path), .undeclaredKext(let path), .missingFile(let path), .openRuntimeMismatch(let path, _, _): path
        case .fileSystemDamaged, .notEnoughSpace, .openCoreNotFound, .openCoreNotRecognized, .vaultEnabled, .ocvalidate: nil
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
        case .vaultEnabled: "Vault is turned on in config.plist"
        case .ocvalidate(let message): "ocvalidate: \(message)"
        }
    }

    public var fix: String {
        switch self {
        // The app copies neither tools nor OpenCore itself, so a new file in the folder would not help.
        case .emptyFile(let path), .damagedFile(let path), .missingFile(let path):
            if path.isInside(EFIPath("Tools")) { return "Remove its entry from Misc > Tools in config.plist, then choose Reload. This app does not copy tools." }
            if path == EFIPath("OpenCore.efi") { return "Restore a backup in which OpenCore works. This app does not replace OpenCore.efi." }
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
        case .openRuntimeMismatch(_, _, let needed): return "Use OpenRuntime.efi from the OpenCore \(needed) download. Otherwise the Mac may stop at boot."
        case .vaultEnabled: return "Set Misc > Security > Vault to Optional. With Vault on, the Mac may not start after files change."
        case .ocvalidate: return "Correct this setting in config.plist, then choose Reload."
        }
    }

    private static let replaceInFolder = "Replace it in your folder with a new copy from its original download, then choose Reload."
}
