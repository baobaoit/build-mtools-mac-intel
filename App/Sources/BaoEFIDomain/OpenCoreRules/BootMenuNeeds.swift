/// The files in `Resources` that the graphical boot menu of OpenCore needs (docs/PLAN.md, section 4).
/// From `Platform/OpenCanopy/GuiApp.c` of OpenCore 1.0.0 to 1.0.9.
public struct BootMenuNeeds: Hashable, Sendable {
    private enum Scale: String {
        case one = "1x", two = "2x"

        var labelSuffix: String { self == .one ? "lbl" : "l2x" }
    }

    private static let resources = EFIPath("Resources")
    private static let newestKnownVersion = OpenCoreVersion("1.0.9")!
    private static let capsLock = OpenCoreVersion("1.0.9")!, networkBoot = OpenCoreVersion("1.0.3")!

    /// The sets of pictures. With more than one, OpenCanopy chooses by the background colour.
    private let sets: [EFIPath]
    /// With more than one, the screen or the NVRAM decides.
    private let scales: [Scale]
    private let usesLabels: Bool

    /// Nil if OpenCore does not use OpenCanopy.
    public init?(_ config: ConfigDeclarations) {
        let picker = config.picker
        guard picker.mode == "External", config.drivers.contains(where: { $0.isEnabled && EFIPath($0.path.name) == EFIPath("OpenCanopy.efi") }) else { return nil }
        sets = switch picker.variant {
        case "Auto", nil: [EFIPath("Acidanthera/GoldenGate"), EFIPath("Acidanthera/Chardonnay")]
        case "Default": [EFIPath("Acidanthera/GoldenGate")]
        case let path?: [EFIPath(path)]
        }
        scales = switch picker.uiScale {
        case 1: [.one]
        case 2: [.two]
        default: [.one, .two]
        }
        usesLabels = (picker.attributes ?? 0) & 4 != 0
    }

    /// Whether OpenCanopy can use this file, needed or not. It looks only directly in these folders.
    func canUse(_ path: EFIPath) -> Bool {
        ([EFIPath("Font"), EFIPath("Label")] + sets.map { EFIPath("Image") / $0 }).contains { path.folder == Self.resources / $0 }
    }

    /// What is missing for this version of OpenCore.
    public func findings(on efi: FileTree, openCore: OpenCoreVersion) -> (problems: [Problem], warnings: [Warning]) {
        guard openCore <= Self.newestKnownVersion else { return ([], [.bootMenuNotChecked(openCore: openCore)]) }
        func missing(_ files: [EFIPath]) -> [EFIPath] { files.map { Self.resources / $0 }.filter { !efi.hasContents($0) }.sorted() }

        var problems: [Problem] = [], mayNeed: [EFIPath] = []
        for choices in [sets.map { missing(pictures(in: $0, openCore)) }, scales.map { missing(texts(in: $0, openCore)) }] {
            if choices.contains(where: \.isEmpty) {
                mayNeed += choices.joined()
            } else {
                problems += (choices.min { $0.count < $1.count } ?? []).map { .missingBootMenuFile($0, needed: openCore) }
            }
        }
        return (problems, mayNeed.isEmpty ? [] : [.mayNeedBootMenuFiles(mayNeed, openCore: openCore)])
    }

    private func pictures(in set: EFIPath, _ openCore: OpenCoreVersion) -> [EFIPath] {
        let names = [
            "Cursor", "Selected", "Selector", "SetDefault", "Left", "Right", "ShutDown", "Restart", "BtnFocus", "Password", "Dot", "Enter", "Lock", "HardDrive", "ExtHardDrive",
        ] + (openCore >= Self.capsLock ? ["CapsLock"] : [])
        return names.map { EFIPath("Image") / set / EFIPath("\($0).icns") }
    }

    /// The font, and the labels that are pictures of a text. Both have the same size.
    private func texts(in scale: Scale, _ openCore: OpenCoreVersion) -> [EFIPath] {
        let labels = [
            "EFIBoot", "Apple", "AppleRecv", "AppleTM", "Windows", "Other", "Tool", "ResetNVRAM", "Shell", "SIPEnabled", "SIPDisabled", "FirmwareSettings",
        ] + (openCore >= Self.networkBoot ? ["NetworkBoot"] : [])
        return ["png", "bin"].map { EFIPath("Font/Font_\(scale.rawValue).\($0)") } + (usesLabels ? labels.map { EFIPath("Label/\($0).\(scale.labelSuffix)") } : [])
    }
}

extension FileTree {
    /// False for a file that is empty or not there.
    func hasContents(_ path: EFIPath) -> Bool { self[path].map { $0 != .emptyFile } ?? false }
}
