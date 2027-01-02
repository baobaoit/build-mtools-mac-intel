/// One thing that ocvalidate found in `config.plist`, in the words of this app.
public enum ConfigFinding: Hashable, Sendable {
    /// The section is only the innermost name, such as `Quirks`. ocvalidate tells no more.
    case missingKey(String, in: String)
    /// This version of OpenCore has no such key.
    case unusedKey(String, in: String)
    /// Anything else, exactly as ocvalidate says it.
    case other(String)
}

extension [ConfigSection] {
    /// Such as `ACPI → Quirks or UEFI → Quirks`.
    public var text: String { Problem.list(map(\.description), "or") }
}

/// A place in `config.plist`, such as `PlatformInfo → Generic`.
public struct ConfigSection: Hashable, Sendable, CustomStringConvertible {
    /// Empty for the top level.
    public let path: [String]

    public init(_ path: String...) {
        self.init(path: path)
    }

    private init(path: [String]) {
        self.path = path
    }

    public var description: String { path.isEmpty ? "Top level" : path.joined(separator: " → ") }

    /// Every section that has this name. A name that is not known stands for itself.
    public static func places(named name: String) -> [ConfigSection] {
        let places = all.filter { ($0.path.last ?? "root") == name }
        return places.isEmpty ? [ConfigSection(name)] : places
    }

    /// The part of this section with that name, if it is a section and not a single key.
    func section(named name: String) -> ConfigSection? {
        Self.all.first { $0.path == path + [name] }
    }

    /// From `Library/OcConfigurationLib/OcConfigurationLib.c` of OpenCore 1.0.9.
    private static let all: [ConfigSection] = [ConfigSection()] + [
        ("ACPI", ["Add", "Delete", "Patch", "Quirks"]),
        ("Booter", ["MmioWhitelist", "Patch", "Quirks"]),
        ("DeviceProperties", ["Add", "Delete"]),
        ("Kernel", ["Add", "Block", "Emulate", "Force", "Patch", "Quirks", "Scheme"]),
        ("Misc", ["BlessOverride", "Boot", "Debug", "Entries", "Security", "Serial", "Serial/Custom", "Tools"]),
        ("NVRAM", ["Add", "Delete", "LegacySchema"]),
        ("PlatformInfo", ["DataHub", "Generic", "Memory", "Memory/Devices", "PlatformNVRAM", "SMBIOS"]),
        ("UEFI", ["APFS", "AppleInput", "Audio", "Drivers", "Input", "Output", "ProtocolOverrides", "Quirks", "ReservedMemory", "Unload"]),
    ].flatMap { name, parts in
        [ConfigSection(name)] + parts.map { ConfigSection(path: [name] + $0.split(separator: "/").map(String.init)) }
    }
}
