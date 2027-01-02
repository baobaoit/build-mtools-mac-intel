/// Something the person should know that does not stop them. It is not part of the check report.
public enum Warning: Hashable, Sendable {
    /// Only without an upgrade, when the EFI already works like this.
    case bundledDriverMismatch(EFIPath, found: OpenCoreVersion?, openCore: OpenCoreVersion)
    /// A RELEASE driver with a DEBUG OpenCore, or the other way round.
    case bundledDriverOfOtherBuild(EFIPath, openCore: OpenCoreBuild)

    /// Which of its files OpenCanopy uses depends on the screen or on settings in the NVRAM.
    case mayNeedBootMenuFiles([EFIPath], openCore: OpenCoreVersion)
    /// This version is newer than what the app knows about OpenCanopy.
    case bootMenuNotChecked(openCore: OpenCoreVersion)

    /// The file it is about, relative to `EFI/OC`.
    public var path: EFIPath? {
        switch self {
        case .bundledDriverMismatch(let path, _, _), .bundledDriverOfOtherBuild(let path, _): path
        case .mayNeedBootMenuFiles, .bootMenuNotChecked: nil
        }
    }

    public var text: String {
        switch self {
        case .bundledDriverMismatch(let path, let found, let openCore):
            "\(path) is \(found.map { "from \($0)" } ?? "not from an official release"). "
                + (EFIPath(path.name) == EFIPath("OpenCanopy.efi") ? "OpenCore \(openCore) may show its boot menu wrongly." : "It may not work with OpenCore \(openCore).")
        case .bundledDriverOfOtherBuild(let path, let openCore):
            "\(path) is \(openCore.type == .release ? "DEBUG" : "RELEASE"), but OpenCore \(openCore.version) is \(openCore.type.rawValue.uppercased()). "
                + "It is best to take both from the same download."
        case .mayNeedBootMenuFiles(let files, let openCore):
            "OpenCanopy \(openCore) may also need \(Self.list(files)), depending on the Mac. Without them, its boot menu would not load."
        case .bootMenuNotChecked(let openCore):
            "BaoEFI does not know yet which files the graphical boot menu of OpenCore \(openCore) needs, so they were not checked."
        }
    }

    private static func list(_ files: [EFIPath]) -> String {
        guard files.count > 3, let first = files.first else { return Problem.list(files.map(\.name)) }
        let folder = files.allSatisfy { $0.folder == first.folder } ? first.folder : EFIPath("Resources")
        return "\(files.count) files in \(folder), such as \(first.name)"
    }
}
