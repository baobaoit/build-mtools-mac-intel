/// Something the person should know that does not stop them. It is not part of the check report.
public enum Warning: Hashable, Sendable {
    /// Only without an upgrade, when the EFI already works like this.
    case bundledDriverMismatch(EFIPath, found: OpenCoreVersion?, openCore: OpenCoreVersion)
    /// A RELEASE driver with a DEBUG OpenCore, or the other way round.
    case bundledDriverOfOtherBuild(EFIPath, openCore: OpenCoreBuild)

    /// The file it is about, relative to `EFI/OC`.
    public var path: EFIPath? {
        switch self {
        case .bundledDriverMismatch(let path, _, _), .bundledDriverOfOtherBuild(let path, _): path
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
        }
    }
}
