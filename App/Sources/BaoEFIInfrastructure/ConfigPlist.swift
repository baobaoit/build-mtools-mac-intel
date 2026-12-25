import BaoEFIApplication
import BaoEFIDomain
import Foundation

/// Edits the text itself. Reading a property list and writing it again would lose comments and change the order of the keys.
public struct ConfigPlistEditor: ConfigEditor {
    /// The key is not there exactly once, or its value cannot be read.
    public struct UnclearKey: Error {
        public let key: DriveKey
    }

    public init() {}

    public func values(in config: ConfigFile) async -> DriveValues {
        let plist = ConfigPlist(config.bytes)
        let mlb = plist[.mlb]?.text, rom = plist[.rom]?.rom, serialNumber = plist[.serialNumber]?.text, uuid = plist[.uuid]?.text
        let serials: SerialNumbers? = if let mlb, let rom, let serialNumber, let uuid { .init(mlb: mlb, rom: rom, serialNumber: serialNumber, uuid: uuid) } else { nil }
        return DriveValues(
            target: plist[.target]?.number, applePanic: plist[.applePanic]?.bool, serials: serials, model: plist[.model]?.text,
            isAutomatic: plist[.automatic]?.bool ?? false,
            // OpenCore itself says what happens without Automatic: it counts as off.
            unclearKeys: DriveKey.allCases.filter { plist[$0] == nil && !($0 == .automatic && plist.isMissing($0)) }
        )
    }

    public func replacing(_ values: [DriveKey: NewConfigValue], in config: ConfigFile) async throws -> ConfigFile {
        let plist = ConfigPlist(config.bytes)
        let changes = try values.map { key, value in
            guard let old = plist[key] else { throw UnclearKey(key: key) }
            switch value {
            case .number(let number): return (old.place, Array("<integer>\(number)</integer>".utf8))
            case .copied(let other):
                guard let new = ConfigPlist(other.bytes)[key] else { throw UnclearKey(key: key) }
                return (old.place, Array(other.bytes[new.place]))
            }
        }
        var bytes = config.bytes
        // From the end, so that the earlier places stay valid.
        for (place, new) in changes.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) { bytes.replaceSubrange(place, with: new) }
        return try await ConfigFile(Data(bytes))
    }

    public func isSame(_ config: ConfigFile, as other: ConfigFile) async -> Bool {
        config.bytes == other.bytes || ConfigPlist(config.bytes).rest == ConfigPlist(other.bytes).rest
    }
}

extension ConfigFile {
    init(_ data: Data) async throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "config.plist")
        try data.write(to: file)
        guard let digest = await BaoEFIInfrastructure.digest(ofFile: file) else { throw ToolFailure(tool: "shasum", message: "config.plist cannot be read") }
        self.init(bytes: Array(data), digest: digest)
    }
}

private extension String {
    /// OpenCore ignores the spaces and line breaks around a text, and Foundation does not.
    var withoutOuterSpaces: String { trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\u{B}\u{C}\r")) }
}

/// Finds the settings of the drive in the text of a config.plist.
private struct ConfigPlist {
    struct Value {
        /// Of the whole element, such as `<integer>3</integer>`.
        let place: Range<Int>
        let element: String
        let content: Any

        // Foundation can turn one kind into another, for example `true` into 1. OpenCore does not.
        var number: Int? { element == "integer" ? content as? Int : nil }
        var bool: Bool? { element == "true" || element == "false" ? element == "true" : nil }
        var text: String? { element == "string" ? (content as? String)?.withoutOuterSpaces : nil }
        /// OpenCore has no room for a string as long as a ROM, so it ignores one. `OEM` fits, and so does nothing at all.
        var rom: [UInt8]? { element == "data" ? (content as? Data).map(Array.init) : text.flatMap { ["OEM", ""].contains($0) ? Array($0.utf8) : nil } }

        func isValid(for key: DriveKey) -> Bool {
            switch key {
            case .target: number != nil
            case .applePanic, .automatic: bool != nil
            case .mlb, .serialNumber, .uuid: text != nil
            case .rom: rom != nil
            case .model: text?.isEmpty == false
            }
        }
    }

    private let bytes: [UInt8]
    private var values: [DriveKey: Value] = [:]
    private var missing: Set<DriveKey> = []

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
        guard let elements = PlistText(bytes).elements(), let root = Self.parse(bytes) as? [String: Any] else { return }
        for key in DriveKey.allCases {
            // The sections around it must be there only once, too.
            let paths = key.path.indices.map { elements[Array(key.path[...$0])] ?? [] }
            if paths.last?.isEmpty == true, Self.value(at: key.path, in: root) == nil { missing.insert(key) }
            guard paths.allSatisfy({ $0.count == 1 }), let found = paths.last?.first, !bytes[found.place].contains(UInt8(ascii: "&")) else { continue }
            // Foundation has the last word on what the text means. If it sees something else here, this app has misread the text.
            guard let content = Self.parse(Self.documentStart + bytes[found.place] + Self.documentEnd), let same = Self.value(at: key.path, in: root),
                  (content as? NSObject) == (same as? NSObject) else { continue }
            let value = Value(place: found.place, element: found.name, content: content)
            if value.isValid(for: key) { values[key] = value }
        }
    }

    subscript(key: DriveKey) -> Value? { values[key] }

    func isMissing(_ key: DriveKey) -> Bool { missing.contains(key) }

    /// What is around the settings of the drive, and which ones they are.
    var rest: [[UInt8]] {
        let settings = values.filter { $0.key.setting != nil }.sorted { $0.value.place.lowerBound < $1.value.place.lowerBound }
        var parts: [[UInt8]] = [], position = 0
        for (key, value) in settings {
            parts += [Array(bytes[position..<value.place.lowerBound]), Array(key.rawValue.utf8)]
            position = value.place.upperBound
        }
        return parts + [Array(bytes[position...])]
    }

    private static let documentStart = Array("<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\">".utf8)
    private static let documentEnd = Array("</plist>".utf8)

    private static func parse(_ bytes: [UInt8]) -> Any? {
        try? PropertyListSerialization.propertyList(from: Data(bytes), format: nil)
    }

    private static func value(at path: [String], in root: [String: Any]) -> Any? {
        path.reduce(root as Any?) { ($0 as? [String: Any])?[$1] }
    }
}

/// Knows just enough XML to tell where the elements of a property list begin and end.
private struct PlistText {
    struct Element {
        let name: String
        let place: Range<Int>
    }

    private struct Tag {
        enum Kind { case start, end, whole }
        let kind: Kind
        let name: String
        let place: Range<Int>
    }

    private let bytes: [UInt8]

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The values in the dictionaries, by the keys that lead to them. Nil if the text is not well-formed.
    func elements() -> [[String]: [Element]]? {
        // Values in an array have no key, so they are never found by one.
        var open: [(name: String, key: String?, start: Int)] = []
        var found: [[String?]: [Element]] = [:]
        var key: String?, position = 0

        while let start = bytes[position...].firstIndex(of: UInt8(ascii: "<")) {
            guard let next = skippingNoTag(at: start) else { return nil }
            guard next == start else { position = next; continue }
            guard let tag = tag(at: start) else { return nil }
            position = tag.place.upperBound
            switch (tag.name, tag.kind) {
            case ("plist", _): continue
            case ("key", .start):
                guard let end = bytes[position...].firstIndex(of: UInt8(ascii: "<")), let closing = self.tag(at: end), closing.name == "key", closing.kind == .end else { return nil }
                let name = String(decoding: bytes[position..<end], as: UTF8.self).withoutOuterSpaces
                // OpenCore reads `T&#97;rget` as it is written, and Foundation as `Target`.
                if name.contains("&#") { return nil }
                key = name
                position = closing.place.upperBound
            case ("key", _): return nil
            case (_, .start):
                open.append((tag.name, key, start))
                key = nil
            case (_, .whole):
                found[open.dropFirst().map(\.key) + [key], default: []].append(Element(name: tag.name, place: tag.place))
                key = nil
            case (_, .end):
                guard let last = open.popLast(), last.name == tag.name else { return nil }
                if !open.isEmpty { found[open.dropFirst().map(\.key) + [last.key], default: []].append(Element(name: last.name, place: last.start..<position)) }
                key = nil
            }
        }
        guard open.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: found.compactMap { path, elements in path.contains(nil) ? nil : (path.compactMap(\.self), elements) })
    }

    /// The end of a comment, a CDATA section or an instruction. `start` if none of them is there, nil if it does not end.
    private func skippingNoTag(at start: Int) -> Int? {
        for (opening, closing) in [("<!--", "-->"), ("<![CDATA[", "]]>"), ("<?", "?>")] where bytes[start...].starts(with: opening.utf8) {
            return end(of: closing, after: start + opening.utf8.count)
        }
        guard bytes[start...].starts(with: "<!".utf8) else { return start }
        // A document type that defines something of its own could change the meaning of the text.
        guard let end = end(of: ">", after: start), !bytes[start..<end].contains(UInt8(ascii: "[")) else { return nil }
        return end
    }

    private func end(of text: String, after start: Int) -> Int? {
        let text = Array(text.utf8)
        var position = start
        while position + text.count <= bytes.count {
            if bytes[position] == text[0], bytes[position...].starts(with: text) { return position + text.count }
            position += 1
        }
        return nil
    }

    private func tag(at start: Int) -> Tag? {
        guard let end = end(of: ">", after: start) else { return nil }
        var content = bytes[(start + 1)..<(end - 1)]
        var kind = Tag.Kind.start
        if content.first == UInt8(ascii: "/") { kind = .end; content.removeFirst() } else if content.last == UInt8(ascii: "/") { kind = .whole; content.removeLast() }
        let name = content.prefix { UInt8(ascii: "a")...UInt8(ascii: "z") ~= $0 }
        return name.isEmpty ? nil : Tag(kind: kind, name: String(decoding: name, as: UTF8.self), place: start..<end)
    }
}
