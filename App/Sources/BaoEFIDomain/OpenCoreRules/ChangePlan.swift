/// What has to change on the EFI so that it matches the prepared folder (docs/PLAN.md, section 4).
public struct ChangePlan: Hashable, Sendable {
    public enum Action: Hashable, Sendable {
        case replace, update, add, remove, keep, unchanged
        case blocked(BlockReason)
    }

    public enum BlockReason: Hashable, Sendable {
        /// The kext is in the folder, but config.plist does not mention it.
        case notDeclared
        /// config.plist needs it, but it is neither in the folder nor on the EFI.
        case missing
    }

    public struct Change: Hashable, Sendable {
        public let path: EFIPath
        public let action: Action

        public init(path: EFIPath, action: Action) {
            self.path = path
            self.action = action
        }

        public var isBlocked: Bool {
            if case .blocked = action { true } else { false }
        }
    }

    public enum State: Hashable, Sendable {
        case ready, noChanges, blocked
    }

    public static let openCoreFile = EFIPath("OpenCore.efi")

    public let changes: [Change]
    /// Files of the folder that will not be copied because config.plist does not mention them.
    public let ignored: [EFIPath]
    /// Files in `Resources` that differ from the folder and stay as they are on the EFI.
    public let resourcesKept: [EFIPath]

    /// - Parameter openCore: must still be valid for the folder.
    public init(folder: FileTree, efi: FileTree, config: ConfigDeclarations, openCore: OpenCoreChoice = .keep) {
        let configFile = EFIPath("config.plist"), acpi = EFIPath("ACPI"), drivers = EFIPath("Drivers"), kexts = EFIPath("Kexts")

        var changes: [Change] = []
        if case .useFolder(let digest) = openCore, let action = Self.action(new: digest, old: efi[Self.openCoreFile], difference: .update) {
            changes.append(Change(path: Self.openCoreFile, action: action))
        }
        if let action = Self.action(new: folder[configFile], old: efi[configFile], difference: .replace) {
            changes.append(Change(path: configFile, action: action))
        }
        changes += Self.fileChanges(in: acpi, declared: config.acpi, folder: folder, efi: efi)
        changes += Self.fileChanges(in: drivers, declared: config.drivers, folder: folder, efi: efi)
        var resourcesKept: [EFIPath] = []
        if openCore != .keep, let bootMenu = BootMenuNeeds(config) {
            // Pictures on the EFI can be the person's own, so only what is missing is added.
            for path in folder.paths.filter({ bootMenu.canUse($0) && folder.hasContents($0) }).sorted() {
                if !efi.hasContents(path) {
                    changes.append(Change(path: path, action: efi[path] == nil ? .add : .update))
                } else if efi[path] != folder[path] {
                    resourcesKept.append(path)
                }
            }
        }
        changes += Self.kextChanges(in: kexts, config: config, folder: folder, efi: efi)
        self.changes = changes
        self.resourcesKept = resourcesKept

        let declared = Set(config.acpi.map { acpi / $0.path } + config.drivers.map { drivers / $0.path })
        let copied = folder.kexts(in: kexts).map { kexts / $0 }
        ignored = folder.paths.filter { path in
            guard [acpi, drivers, kexts].contains(where: path.isInside) else { return false }
            return !declared.contains(path) && !copied.contains(where: path.isInside)
        }.sorted()
    }

    /// The changes that really modify the EFI.
    public var toWrite: [Change] {
        changes.filter { change in
            switch change.action {
            case .replace, .update, .add, .remove: true
            case .keep, .unchanged, .blocked: false
            }
        }
    }

    public var state: State {
        if changes.contains(where: \.isBlocked) { return .blocked }
        return toWrite.isEmpty ? .noChanges : .ready
    }

    private static func fileChanges(in place: EFIPath, declared: [ConfigDeclarations.File], folder: FileTree, efi: FileTree) -> [Change] {
        Dictionary(grouping: declared, by: \.path).sorted { $0.key < $1.key }.compactMap { file, entries in
            let path = place / file
            let action = action(new: folder[path], old: efi[path], difference: .update)
            return change(path, action, isNeeded: entries.contains(where: \.isEnabled))
        }
    }

    private static func kextChanges(in place: EFIPath, config: ConfigDeclarations, folder: FileTree, efi: FileTree) -> [Change] {
        let inFolder = folder.kexts(in: place)
        let all = inFolder.union(efi.kexts(in: place)).union(config.kexts.map(\.outermostKext))
        return all.sorted().compactMap { kext in
            let path = place / kext
            let use = config.kextUse(of: kext)
            if use == .notDeclared {
                return Change(path: path, action: inFolder.contains(kext) ? .blocked(.notDeclared) : .remove)
            }
            let action = action(new: folder.contents(of: path), old: efi.contents(of: path), difference: .update)
            return change(path, action, isNeeded: use == .enabled)
        }
    }

    /// Something that exists nowhere is a problem only if OpenCore needs it.
    private static func change(_ path: EFIPath, _ action: Action?, isNeeded: Bool) -> Change? {
        (action ?? (isNeeded ? .blocked(.missing) : nil)).map { Change(path: path, action: $0) }
    }

    /// Nil if it is neither in the folder nor on the EFI.
    private static func action<Contents: Equatable>(new: Contents?, old: Contents?, difference: Action) -> Action? {
        switch (new, old) {
        case (nil, nil): nil
        case (nil, _): .keep
        case (_, nil): .add
        default: new == old ? .unchanged : difference
        }
    }
}
