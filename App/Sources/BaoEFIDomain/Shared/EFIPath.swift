/// A path relative to some folder of the EFI partition. FAT ignores letter case, so two
/// paths that differ only in case are equal; the original spelling is kept for display.
public struct EFIPath: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let components: [String]

    public init(_ text: String) {
        self.init(components: text.split { $0 == "/" || $0 == "\\" }.map(String.init))
    }

    private init(components: [String]) {
        self.components = components
    }

    public var description: String { components.joined(separator: "/") }
    public var first: EFIPath? { components.first.map { EFIPath(components: [$0]) } }
    public var name: String { components.last ?? "" }
    var folder: EFIPath { EFIPath(components: components.dropLast()) }

    /// Files that macOS leaves behind, such as `.DS_Store` and `._Lilu.kext`.
    public var isHidden: Bool { components.contains { $0.hasPrefix(".") } }

    public func isInside(_ folder: EFIPath) -> Bool {
        key.count > folder.key.count && key.starts(with: folder.key)
    }

    /// This path without the leading folder, or nil if it is not inside that folder.
    public func relative(to folder: EFIPath) -> EFIPath? {
        isInside(folder) ? EFIPath(components: Array(components.dropFirst(folder.components.count))) : nil
    }

    /// The outermost kext this path belongs to: `A.kext` for `A.kext/Contents/PlugIns/B.kext`.
    public var outermostKext: EFIPath? {
        kexts.first
    }

    /// Every kext along this path, outermost first.
    public var kexts: [EFIPath] {
        components.indices.filter { components[$0].lowercased().hasSuffix(".kext") }.map { EFIPath(components: Array(components[...$0])) }
    }

    public static func / (folder: EFIPath, path: EFIPath) -> EFIPath {
        EFIPath(components: folder.components + path.components)
    }

    private var key: [String] { components.map { $0.lowercased() } }

    public static func == (left: Self, right: Self) -> Bool { left.key == right.key }
    public static func < (left: Self, right: Self) -> Bool { left.key.lexicographicallyPrecedes(right.key) }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
}
