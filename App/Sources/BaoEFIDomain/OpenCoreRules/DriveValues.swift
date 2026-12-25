/// Which rules a drive follows for the settings in config.plist that are its own (docs/PLAN.md, section 4).
public enum DriveKind: Hashable, Sendable {
    /// For looking into boot problems, so OpenCore may write log files to it.
    case usb
    /// Every other drive, also an external one that is not connected by USB. OpenCore must not write log files to it.
    case ssd

    /// The `Target` of every SSD: messages appear on the screen, and no file is written.
    static let targetOfSSD = 3

    public init(_ connection: EFIPartition.Connection) {
        self = connection == .usb ? .usb : .ssd
    }
}

/// A setting that belongs to the drive and not to the prepared folder.
public enum DriveSetting: Hashable, Sendable, CaseIterable {
    case target, applePanic
    /// Four keys that only make sense together.
    case serials
}

/// The keys of config.plist that these settings are made of, or depend on.
public enum DriveKey: String, Hashable, Sendable, CaseIterable {
    case target = "Target", applePanic = "ApplePanic"
    case mlb = "MLB", rom = "ROM", serialNumber = "SystemSerialNumber", uuid = "SystemUUID"
    case model = "SystemProductName", automatic = "Automatic"

    /// Where the key is in config.plist.
    public var path: [String] {
        switch self {
        case .target, .applePanic: ["Misc", "Debug", rawValue]
        case .mlb, .rom, .serialNumber, .uuid, .model: ["PlatformInfo", "Generic", rawValue]
        case .automatic: ["PlatformInfo", rawValue]
        }
    }

    /// Nil for keys that are read but always come from the prepared folder.
    public var setting: DriveSetting? {
        switch self {
        case .target: .target
        case .applePanic: .applePanic
        case .mlb, .rom, .serialNumber, .uuid: .serials
        case .model, .automatic: nil
        }
    }

    var isAboutLogFiles: Bool { self == .target || self == .applePanic }
}

/// They identify a Mac to Apple, so they are compared but never shown, not even in an error message.
public struct SerialNumbers: Hashable, Sendable, CustomStringConvertible, CustomReflectable {
    private let mlb: String, rom: [UInt8], serialNumber: String, uuid: String

    public init(mlb: String, rom: [UInt8], serialNumber: String, uuid: String) {
        self.mlb = mlb
        self.rom = rom
        self.serialNumber = serialNumber
        self.uuid = uuid
    }

    public var description: String { "hidden" }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }

    /// Values from the sample that comes with every release of OpenCore. A Mac with these cannot use iMessage or FaceTime.
    public var sampleKeys: [DriveKey] {
        var keys: [DriveKey] = []
        if mlb == "M0000000000000001" { keys.append(.mlb) }
        if rom == [0x11, 0x22, 0x33, 0x44, 0x55, 0x66] { keys.append(.rom) }
        if serialNumber == "W00000000001" { keys.append(.serialNumber) }
        if uuid == "00000000-0000-0000-0000-000000000000" { keys.append(.uuid) }
        return keys
    }

    /// With an empty value or `OEM`, OpenCore uses the one of the computer itself, which only a real Mac has.
    /// `SystemUUID` is never among these keys, because every computer has a UUID. A drive without one keeps working as it is.
    public var emptyKeys: [DriveKey] {
        func isEmpty(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) || text == "OEM" }

        var keys: [DriveKey] = []
        if isEmpty(mlb) { keys.append(.mlb) }
        if rom.isEmpty || rom == Array("OEM".utf8) { keys.append(.rom) }
        if isEmpty(serialNumber) { keys.append(.serialNumber) }
        return keys
    }

    /// Those that need a real value.
    public var unusableKeys: [DriveKey] {
        let keys = Set(sampleKeys + emptyKeys)
        return DriveKey.allCases.filter(keys.contains)
    }

    public var isUsable: Bool { unusableKeys.isEmpty }

    var problems: [Problem] {
        (sampleKeys.isEmpty ? [] : [.sampleSerials(sampleKeys)]) + (emptyKeys.isEmpty ? [] : [.noSerials(emptyKeys)])
    }
}

/// What a config.plist says about the drive it is on. A value is nil if it cannot be read for certain.
public struct DriveValues: Hashable, Sendable {
    public let target: Int?
    public let applePanic: Bool?
    public let serials: SerialNumbers?
    /// The Mac that the serial numbers belong to.
    public let model: String?
    /// If this is off, OpenCore ignores `serials`.
    public let isAutomatic: Bool
    /// Keys that are missing, appear more than once or have a value of the wrong kind.
    public let unclearKeys: [DriveKey]

    public init(target: Int?, applePanic: Bool?, serials: SerialNumbers?, model: String?, isAutomatic: Bool, unclearKeys: [DriveKey] = []) {
        self.target = target
        self.applePanic = applePanic
        // Without a model, nobody can tell whether they fit the folder.
        self.serials = model == nil ? nil : serials
        self.model = model
        self.isAutomatic = isAutomatic
        self.unclearKeys = unclearKeys
    }

    /// Of a config.plist that is missing or damaged.
    public static let unreadable = DriveValues(target: nil, applePanic: nil, serials: nil, model: nil, isAutomatic: false, unclearKeys: DriveKey.allCases)

    /// `Target` is a sum of bits: 1 turns messages on, and 64 writes them to a file.
    public static func writesLogFile(target: Int) -> Bool { target & 1 != 0 && target & 64 != 0 }

    func hasSame(_ setting: DriveSetting, as other: DriveValues) -> Bool {
        switch setting {
        case .target: target == other.target
        case .applePanic: applePanic == other.applePanic
        case .serials: serials == other.serials
        }
    }

    /// Whether this drive could keep or take this value.
    func isUsable(_ setting: DriveSetting) -> Bool {
        switch setting {
        case .target: target != nil
        case .applePanic: applePanic != nil
        case .serials: serials?.isUsable == true
        }
    }
}
