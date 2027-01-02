/// A key that this version of OpenCore expects in `config.plist`.
public struct MissingConfigKey: Hashable, Sendable {
    public let name: String
    /// More than one if ocvalidate does not tell which one it means.
    public let places: [ConfigSection]
    /// Such as `<false/>`. Nil if this app does not know the key. It never guesses.
    public let defaultValue: String?
    /// The drivers that need the key. Empty if it belongs to the section itself.
    public let drivers: [EFIPath]

    public init(name: String, places: [ConfigSection], defaultValue: String? = nil, drivers: [EFIPath] = []) {
        self.name = name
        self.places = places
        self.defaultValue = defaultValue
        self.drivers = drivers
    }

    /// What to add to `config.plist`.
    public var xml: String? { defaultValue.map { "<key>\(name)</key>\n\($0)" } }
}

/// A key that this version of OpenCore does not have.
public struct UnusedConfigKey: Hashable, Sendable {
    public let name: String
    /// More than one if ocvalidate does not tell which one it means.
    public let places: [ConfigSection]

    public init(name: String, places: [ConfigSection]) {
        self.name = name
        self.places = places
    }

    /// Whether newer versions of OpenCore have this key. Otherwise the name can be any text from the file.
    public var isKnown: Bool { KnownConfigKey.all.contains { $0.name == name && places.contains($0.place) } }
}

extension [ConfigFinding] {
    /// One problem for all missing keys, one for all missing sections and one for all unused keys.
    /// - Parameter config: of the folder, because that is the file to correct.
    /// - Parameter other: the problem for what ocvalidate says about anything else.
    public func problems(openCore: OpenCoreVersion, config: ConfigDeclarations, other: (String) -> Problem = { .ocvalidate($0) }) -> [Problem] {
        var missing: [MissingConfigKey] = [], sections: [ConfigSection] = [], unused: [UnusedConfigKey] = [], others: [Problem] = []
        for finding in self {
            switch finding {
            case .missingKey(let name, let section):
                let places = ConfigSection.places(named: section), found = places.compactMap { $0.section(named: name) }
                if let known = KnownConfigKey.all.first(where: { $0.name == name && places.contains($0.place) }) {
                    let drivers = known == .hideVerbose ? config.drivers.filter(\.lacksHideVerbose).map(\.path) : []
                    missing.appendOnce(MissingConfigKey(name: name, places: [known.place], defaultValue: known.defaultValue, drivers: drivers))
                } else if found.isEmpty {
                    missing.appendOnce(MissingConfigKey(name: name, places: places))
                } else {
                    for section in found { sections.appendOnce(section) }
                }
            case .unusedKey(let name, let section): unused.appendOnce(UnusedConfigKey(name: name, places: ConfigSection.places(named: section)))
            case .other(let message): others.append(other(message))
            }
        }
        return (missing.isEmpty ? [] : [.missingKeys(missing, needed: openCore)]) + (sections.isEmpty ? [] : [.missingSections(sections, needed: openCore)])
            + (unused.isEmpty ? [] : [.unusedKeys(unused, openCore: openCore)]) + others
    }
}

/// A key that was new in a version since 1.0.0, when the EFI may still come from an older one.
private struct KnownConfigKey: Equatable {
    let name: String
    let place: ConfigSection
    /// What OpenCore uses without the key. `Sample.plist` can have another value.
    let defaultValue: String

    static let hideVerbose = KnownConfigKey(name: "HideVerbose", place: ConfigSection("UEFI", "Drivers"), defaultValue: "<false/>")   // 1.0.8

    static let all = [
        KnownConfigKey(name: "Unload", place: ConfigSection("UEFI"), defaultValue: "<array/>"),   // 1.0.2
        KnownConfigKey(name: "ClearTaskSwitchBit", place: ConfigSection("Booter", "Quirks"), defaultValue: "<false/>"),   // 1.0.4
        hideVerbose,
        KnownConfigKey(name: "DeviceColors", place: ConfigSection("PlatformInfo", "Generic"), defaultValue: "<data></data>"),   // 1.0.9
        KnownConfigKey(name: "SimpleTextInputEx", place: ConfigSection("UEFI", "AppleInput"), defaultValue: "<string>Disabled</string>"),   // 1.0.9
    ]
}

private extension Array where Element: Equatable {
    mutating func appendOnce(_ element: Element) { if !contains(element) { append(element) } }
}
