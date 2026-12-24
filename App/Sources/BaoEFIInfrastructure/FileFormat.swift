import BaoEFIDomain
import Foundation

/// Finds files that were cut off or lost their contents, by comparing their size with
/// the sizes their own headers mention.
public enum FileFormat: Hashable, Sendable {
    case plist, machO, efi, aml

    /// Nil for files that neither OpenCore nor macOS loads as one of these formats.
    public init?(of path: EFIPath) {
        let name = path.name.lowercased(), folders = path.components.dropLast().map { $0.lowercased() }
        let isInKext = folders.contains { $0.hasSuffix(".kext") }
        if path == EFIPath("config.plist") || (isInKext && name == "info.plist") {
            self = .plist
        } else if isInKext, folders.last == "macos" {
            self = .machO
        } else if name.hasSuffix(".efi") {
            self = .efi
        } else if name.hasSuffix(".aml") {
            self = .aml
        } else {
            return nil
        }
    }

    public func isDamaged(_ data: Data) -> Bool {
        let bytes = Bytes(data)
        switch self {
        case .plist: return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) == nil
        case .machO: return !(bytes.isCompleteMachO ?? false)
        case .efi: return !(bytes.isCompletePE ?? false)
        case .aml: return !(bytes.isCompleteAML ?? false)
        }
    }
}

/// Reading past the end gives nil, so every check below fails by itself on a cut off header.
private struct Bytes {
    private let data: Data

    init(_ data: Data) { self.data = data }

    private func number(_ offset: Int, _ size: Int, bigEndian: Bool = false) -> Int? {
        guard contains(offset, size) else { return nil }
        let bytes = data[data.startIndex + offset ..< data.startIndex + offset + size]
        let value = (bigEndian ? Array(bytes) : bytes.reversed()).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return Int(exactly: value)
    }

    private func contains(_ offset: Int, _ size: Int) -> Bool {
        let (end, overflow) = offset.addingReportingOverflow(size)
        return offset >= 0 && size >= 0 && !overflow && end <= data.count
    }

    var isCompleteAML: Bool? {
        guard let length = number(4, 4), length >= 36 else { return false }
        return contains(0, length)
    }

    var isCompletePE: Bool? {
        // A few files from Apple hold one program for each kind of Mac.
        if number(0, 4) == 0x0ef1fab9 { return areCompleteParts(bigEndian: false) { $0.isCompletePE } }
        guard number(0, 2) == 0x5a4d, let start = number(60, 4), number(start, 4) == 0x4550,
              let sections = number(start + 6, 2), let optionalHeader = number(start + 20, 2) else { return false }
        for index in 0..<sections {
            let section = start + 24 + optionalHeader + index * 40
            guard let size = number(section + 16, 4), let offset = number(section + 20, 4), size == 0 || contains(offset, size) else { return false }
        }
        return true
    }

    var isCompleteMachO: Bool? {
        switch number(0, 4) {
        case 0xbebafeca: return areCompleteParts(bigEndian: true) { $0.isCompleteMachO }
        case 0xfeedfacf: return areCompleteCommands(from: 32)
        case 0xfeedface: return areCompleteCommands(from: 28)
        default: return false
        }
    }

    /// A header with a list of programs: kind (8 bytes), offset, size and alignment of each.
    /// Old kexts also contain one for PowerPC, in a layout that no Mac with OpenCore uses.
    private func areCompleteParts(bigEndian: Bool, _ isComplete: (Bytes) -> Bool?) -> Bool? {
        guard let count = number(4, 4, bigEndian: bigEndian), count > 0 else { return false }
        var isUsable = false
        for index in 0..<count {
            guard let kind = number(8 + index * 20, 4, bigEndian: bigEndian),
                  let offset = number(8 + index * 20 + 8, 4, bigEndian: bigEndian), let size = number(8 + index * 20 + 12, 4, bigEndian: bigEndian),
                  contains(offset, size) else { return false }
            if [18, 0x01000012].contains(kind) { continue }
            isUsable = true
            guard isComplete(Bytes(data[data.startIndex + offset ..< data.startIndex + offset + size])) ?? false else { return false }
        }
        return isUsable
    }

    private func areCompleteCommands(from start: Int) -> Bool? {
        guard let count = number(16, 4), count > 0 else { return false }
        var command = start
        for _ in 0..<count {
            guard let kind = number(command, 4), let size = number(command + 4, 4), size >= 8, contains(command, size) else { return false }
            let parts: [(offset: Int?, size: Int?)] = switch kind {
            case 0x19: [(number(command + 40, 8), number(command + 48, 8))]
            case 0x1: [(number(command + 32, 4), number(command + 36, 4))]
            // Symbols (16 bytes each, 12 in old 32-bit files) and their names.
            case 0x2: [(number(command + 8, 4), number(command + 12, 4).map { $0 * 12 }), (number(command + 16, 4), number(command + 20, 4))]
            default: []
            }
            for part in parts {
                guard let offset = part.offset, let size = part.size, contains(offset, size) else { return false }
            }
            command += size
        }
        return true
    }
}
