import BaoEFIDomain

/// A key that config.plist lacks, as the explanation of the problem shows it.
public struct KeyToAdd: Hashable, Sendable, Identifiable {
    public let name: String
    /// Such as `UEFI → Drivers`.
    public let place: String
    public let note: String?
    /// To copy into config.plist. Nil if the app does not know the default.
    public let xml: String?

    public var id: String { "\(place) → \(name)" }
}

extension Problem {
    /// Empty for every other kind of problem.
    public var keysToAdd: [KeyToAdd] {
        guard case .missingKeys(let keys, _) = self else { return [] }
        return keys.map { KeyToAdd(name: $0.name, place: $0.places.text, note: $0.note, xml: $0.xml) }
    }
}

private extension MissingConfigKey {
    var note: String? {
        if defaultValue == nil { return "Its default is not known" }
        if drivers.isEmpty { return nil }
        return "Missing for " + (drivers.count == 1 ? "" : "\(drivers.count) drivers: ") + drivers.map(\.description).joined(separator: ", ")
    }
}
