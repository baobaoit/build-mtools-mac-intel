extension ConfigDeclarations {
    /// Enabled entries of config.plist whose files are not on the EFI.
    public func missingFiles(on efi: FileTree) -> [Problem] {
        var needed = kexts.filter(\.isEnabled).flatMap { kext in
            let bundle = EFIPath("Kexts") / kext.bundle
            guard efi.contents(of: bundle) != nil else { return [bundle] }
            return [kext.infoPlist, kext.executable].compactMap { $0.map { bundle / $0 } }
        }
        for (folder, files) in [("ACPI", acpi), ("Drivers", drivers), ("Tools", tools)] {
            needed += files.filter(\.isEnabled).map { EFIPath(folder) / $0.path }
        }
        return Set(needed).filter { efi[$0] == nil }.sorted().map { .missingFile($0) }
    }
}

extension ConfigDeclarations {
    /// Empty files and kexts, except the unused ones.
    public func emptyFiles(on efi: FileTree) -> [Problem] {
        let unused = Set(unusedEmptyFiles(on: efi))
        return efi.emptyFiles.filter { $0.path.map(unused.contains) != true }
    }

    public func unusedEmptyFiles(on efi: FileTree) -> [EFIPath] {
        efi.emptyFiles.compactMap(\.path).filter(isUnused)
    }

    /// OpenCore never loads a file from these folders that config.plist does not mention, so its contents do not matter.
    public func isUnused(_ path: EFIPath) -> Bool {
        let folders = [("ACPI", acpi), ("Drivers", drivers), ("Tools", tools)].map { (EFIPath($0), $1) }
        return folders.contains { path.isInside($0.0) } && !folders.contains { folder, files in files.contains { folder / $0.path == path } }
    }
}

extension FileTree {
    /// Empty kexts, and empty files of the kinds that OpenCore or macOS load.
    public var emptyFiles: [Problem] {
        let files = paths.filter { self[$0] == .emptyFile && $0.isLoadable }.sorted()
        let kexts = allKexts.filter { self[$0 / EFIPath("Contents/Info.plist")] == nil }.sorted()
        return files.map { .emptyFile($0) } + kexts.map { .emptyKext($0) }
    }
}

extension EFIPath {
    fileprivate var isLoadable: Bool {
        let folders = components.dropLast().map { $0.lowercased() }
        return [".efi", ".aml", ".plist"].contains(where: name.lowercased().hasSuffix)
            || (folders.last == "macos" && folders.contains { $0.hasSuffix(".kext") })
    }
}

extension ChangePlan {
    /// Compares an edited EFI with what this plan should have produced.
    public func mismatches(on result: FileTree, folder: FileTree, efi: FileTree) -> [Problem] {
        func isPlanned(_ path: EFIPath) -> Bool { toWrite.contains { path == $0.path || path.isInside($0.path) } }

        var expected: [EFIPath: FileDigest] = [:]
        for path in efi.paths where !isPlanned(path) { expected[path] = efi[path] }
        // Kexts to remove are not in the folder, so this adds only what must be copied.
        for path in folder.paths where isPlanned(path) { expected[path] = folder[path] }

        let lost = toWrite.filter { $0.action != .remove && folder[$0.path] == nil && folder.contents(of: $0.path) == nil }.map(\.path)
        return result.paths.union(expected.keys).filter { result[$0] != expected[$0] }.union(lost).sorted().map { .copyMismatch($0) }
    }

    public var problems: [Problem] {
        changes.compactMap { change in
            switch change.action {
            case .blocked(.notDeclared): .undeclaredKext(change.path)
            case .blocked(.missing): .missingFile(change.path)
            default: nil
            }
        }
    }
}

extension ReleaseCatalog {
    /// OpenCore stops at boot when OpenRuntime.efi comes from an incompatible version.
    /// Several releases may share the same file.
    public func openRuntimeProblems(on efi: FileTree, config: ConfigDeclarations, openCore: OpenCoreVersion) -> [Problem] {
        config.drivers.filter { $0.isEnabled && $0.path.name.lowercased() == "openruntime.efi" }.compactMap { driver in
            let path = EFIPath("Drivers") / driver.path
            guard let digest = efi[path] else { return nil }
            let versions = releases.filter { $0.openRuntime == digest }.map(\.build.version)
            return versions.contains(openCore) ? nil : .openRuntimeMismatch(path, found: versions.max(), needed: openCore)
        }
    }
}
