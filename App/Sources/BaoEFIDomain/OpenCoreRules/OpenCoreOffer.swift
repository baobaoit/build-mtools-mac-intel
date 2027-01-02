/// A file of the prepared folder that cannot be copied.
public struct UnusableFile: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        case empty, damaged, link, unreadable
        /// Another name differs only in letter case.
        case nameClash
    }

    public let path: EFIPath
    public let reason: Reason

    public init(_ path: EFIPath, _ reason: Reason) {
        self.path = path
        self.reason = reason
    }
}

/// The OpenCore.efi of the prepared folder.
public enum FolderOpenCore: Hashable, Sendable {
    case none
    case file(FileDigest)
    case unusable(UnusableFile.Reason)
}

/// Whether the OpenCore.efi of the folder can go to the EFI, and if not, why (docs/PLAN.md, section 4).
public enum OpenCoreOffer: Hashable, Sendable {
    case notInFolder
    case same
    case upgrade(OpenCoreBuild)
    /// The same version, but RELEASE instead of DEBUG or the other way round.
    case otherBuild(OpenCoreBuild)
    case older(OpenCoreVersion)
    case notRecognized
    case unusable(UnusableFile)
    /// Too many settings have changed since then.
    case tooOldOnEFI

    public var canBeChosen: Bool { build != nil }

    /// The one in the folder, if it can be chosen.
    public var build: OpenCoreBuild? {
        switch self {
        case .upgrade(let build), .otherBuild(let build): build
        case .notInFolder, .same, .older, .notRecognized, .unusable, .tooOldOnEFI: nil
        }
    }

    /// Whether the EFI stays on an older version than the folder has.
    public func canUpgrade(from choice: OpenCoreChoice) -> Bool {
        if case .upgrade = self { choice == .keep } else { false }
    }
}

/// Whether OpenCore.efi stays as it is on the EFI or comes from the folder.
public enum OpenCoreChoice: Hashable, Sendable {
    case keep
    /// Counts only for the file that the person has seen.
    case useFolder(FileDigest)

    /// The choice as it is now, when the folder may have changed since it was made.
    public func valid(for offer: OpenCoreOffer, _ folder: FolderOpenCore) -> OpenCoreChoice {
        if case .useFolder(let digest) = self, offer.canBeChosen, folder == .file(digest) { self } else { .keep }
    }
}

extension ReleaseCatalog {
    /// - Parameter resources: what stands in the way of reading `Resources`, which an upgrade may need.
    public func offer(onEFI: FileDigest?, inFolder: FolderOpenCore, resources: UnusableFile? = nil) -> OpenCoreOffer {
        if inFolder == .none { return .notInFolder }
        if case .file(onEFI) = inFolder { return .same }
        guard case .identified(let old) = identify(onEFI) else { return .notRecognized }
        if old.version < Self.oldestToUpgrade { return .tooOldOnEFI }
        switch inFolder {
        case .none: return .notInFolder
        case .unusable(let reason): return .unusable(UnusableFile(ChangePlan.openCoreFile, reason))
        case .file(let digest):
            guard case .identified(let new) = identify(digest) else { return .notRecognized }
            if new.version < old.version { return .older(new.version) }
            if let resources { return .unusable(resources) }
            return new.version == old.version ? .otherBuild(new) : .upgrade(new)
        }
    }

    private static let oldestToUpgrade = OpenCoreVersion("1.0.0")!
}
