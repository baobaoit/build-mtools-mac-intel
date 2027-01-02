/// What `config.plist` says should be on the EFI. Paths are relative to the folder of their kind.
public struct ConfigDeclarations: Hashable, Sendable {
    public struct File: Hashable, Sendable {
        public let path: EFIPath
        public let isEnabled: Bool
        /// Only for drivers. OpenCore expects this key in every one of them since 1.0.8.
        public let lacksHideVerbose: Bool

        public init(path: EFIPath, isEnabled: Bool, lacksHideVerbose: Bool = false) {
            self.path = path
            self.isEnabled = isEnabled
            self.lacksHideVerbose = lacksHideVerbose
        }
    }

    public struct Kext: Hashable, Sendable {
        public let bundle: EFIPath
        /// Relative to the bundle. Kexts without code have none.
        public let executable: EFIPath?
        public let infoPlist: EFIPath
        public let isEnabled: Bool

        public init(bundle: EFIPath, executable: EFIPath?, infoPlist: EFIPath, isEnabled: Bool) {
            self.bundle = bundle
            self.executable = executable
            self.infoPlist = infoPlist
            self.isEnabled = isEnabled
        }

        public var outermostKext: EFIPath { bundle.outermostKext ?? bundle }
    }

    /// How OpenCore shows its boot menu. Nil stands for a setting that is missing.
    public struct Picker: Hashable, Sendable {
        public let mode: String?
        public let variant: String?
        public let attributes: Int?
        public let uiScale: Int?

        public init(mode: String? = nil, variant: String? = nil, attributes: Int? = nil, uiScale: Int? = nil) {
            self.mode = mode
            self.variant = variant
            self.attributes = attributes
            self.uiScale = uiScale
        }
    }

    /// OpenCore skips disabled entries completely, so their files may be missing.
    public enum Use: Hashable, Sendable {
        case notDeclared, disabled, enabled
    }

    public let kexts: [Kext]
    public let acpi: [File]
    public let drivers: [File]
    public let tools: [File]
    public let usesVault: Bool
    public let picker: Picker

    public init(kexts: [Kext] = [], acpi: [File] = [], drivers: [File] = [], tools: [File] = [], usesVault: Bool = false, picker: Picker = Picker()) {
        self.kexts = kexts
        self.acpi = acpi
        self.drivers = drivers
        self.tools = tools
        self.usesVault = usesVault
        self.picker = picker
    }

    /// How config.plist uses an outermost kext. Its PlugIns count as well, because they are copied with it.
    public func kextUse(of kext: EFIPath) -> Use {
        let entries = kexts.filter { $0.outermostKext == kext }
        if entries.isEmpty { return .notDeclared }
        return entries.contains(where: \.isEnabled) ? .enabled : .disabled
    }
}
