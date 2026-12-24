import EFISafeDomain

/// Builds a folder like EFI/OC from paths and made-up contents. A path that ends in "/" is an empty folder.
func tree(_ files: [String: String]) throws -> FileTree {
    try FileTree(
        files: files.filter { !$0.key.hasSuffix("/") }.map { (EFIPath($0.key), FileDigest($0.value)) },
        folders: files.keys.filter { $0.hasSuffix("/") }.map { EFIPath($0) }
    )
}

func kext(_ path: String, enabled: Bool = true) -> ConfigDeclarations.Kext {
    .init(bundle: EFIPath(path), executable: nil, infoPlist: EFIPath("Contents/Info.plist"), isEnabled: enabled)
}

func file(_ path: String, enabled: Bool = true) -> ConfigDeclarations.File {
    .init(path: EFIPath(path), isEnabled: enabled)
}
