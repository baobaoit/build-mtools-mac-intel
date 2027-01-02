import BaoEFIDomain

public struct PreparedEdit: Hashable, Sendable {
    public let plan: ChangePlan
    public let report: CheckReport
    /// Where the settings of the drive in config.plist come from.
    public let settings: DriveSettings
    /// Empty or damaged files on the EFI that config.plist does not mention. They are harmless and stay where they are.
    public let unusedBrokenFiles: [EFIPath]
    public let openCore: OpenCoreInEdit
    /// What the person should know, although it does not block anything.
    public let warnings: [Warning]
    /// Named like a driver of OpenCore, but not from any release.
    public let unofficialOnEFI: Set<EFIPath>
    public let unofficialInFolder: Set<EFIPath>
    /// Versions of the kexts and of the drivers that come with OpenCore, by path.
    public let versionsOnEFI: [EFIPath: String]
    public let versionsInFolder: [EFIPath: String]
}

/// What happens to OpenCore.efi.
public struct OpenCoreInEdit: Hashable, Sendable {
    public let offer: OpenCoreOffer
    /// The one that counts, which is not always the one that was asked for.
    public let choice: OpenCoreChoice
    /// What to choose for the one in the folder. Nil if it cannot be chosen.
    public let useFolder: OpenCoreChoice?
    public let onEFI: OpenCoreBuild
    /// What the EFI will have after the write.
    public let afterWrite: OpenCoreBuild
    /// Why there is no ocvalidate for the chosen OpenCore. Nil if there is one.
    public let validatorFailure: DownloadFailure?

    /// Whether an upgrade could be better advice than changing the folder.
    public var canUpgrade: Bool { offer.canUpgrade(from: choice) }
}

/// Reads the prepared folder, applies it to a fresh working copy and checks the result.
public struct PrepareEdit: Sendable {
    private let folders: any PreparedFolderReader
    private let images: any ImageStore
    private let configs: any ConfigEditor
    private let releases: any ReleaseCatalogSource
    private let validator: any Validator

    public init(
        folders: any PreparedFolderReader, images: any ImageStore, configs: any ConfigEditor, releases: any ReleaseCatalogSource, validator: any Validator
    ) {
        self.folders = folders
        self.images = images
        self.configs = configs
        self.releases = releases
        self.validator = validator
    }

    /// The returned session replaces the old one even if the result is a failure,
    /// because an earlier result must not be written after the folder was read again.
    /// - Parameters:
    ///   - openCore: the one on the EFI.
    ///   - openCoreChoice: counts only if the folder still has the same OpenCore.efi and it can be used.
    ///   - choices: settings of the drive that should not come from the usual place.
    public func callAsFunction(
        _ session: EditSession, folder: FolderPath, openCore: OpenCoreBuild, openCoreChoice: OpenCoreChoice = .keep, choices: DriveChoices = DriveChoices()
    ) async throws(WriteRefusal) -> (EditSession, Result<PreparedEdit, any Error>) {
        var session = session
        let edit = try session.startEdit()
        do {
            let (prepared, image) = try await prepare(session.backup, session.kind, folder: folder, openCore: openCore, openCoreChoice: openCoreChoice, choices: choices)
            session.finishEdit(edit, plan: prepared.plan.state, report: prepared.report, image: image)
            return (session, .success(prepared))
        } catch {
            return (session, .failure(error))
        }
    }

    private func prepare(
        _ backup: Backup, _ kind: DriveKind, folder: FolderPath, openCore: OpenCoreBuild, openCoreChoice: OpenCoreChoice, choices: DriveChoices
    ) async throws -> (PreparedEdit, FileDigest) {
        let prepared = try await folders.read(folder)
        let efi = try await images.contents(of: .original(backup))
        let configOnEFI = try await images.configFile(in: .original(backup))
        let settings = DriveSettings(kind, onEFI: await values(in: configOnEFI), inFolder: await configs.values(in: prepared.configFile), choices: choices)
        let config = try await adapt(prepared.configFile, to: settings, onEFI: configOnEFI)
        let catalog = try await releases.catalog()
        let offer = catalog.offer(onEFI: efi[Self.openCorePath], inFolder: prepared.openCore, resources: prepared.resourcesProblem)
        let choice = openCoreChoice.valid(for: offer, prepared.openCore), isUpgrade = choice != .keep
        let useFolder: OpenCoreChoice? = if offer.canBeChosen, case .file(let digest) = prepared.openCore { .useFolder(digest) } else { nil }
        let newOpenCore = isUpgrade ? offer.build ?? openCore : openCore
        // Only an upgrade may know about these files. The plan and the comparison with it must see the same ones.
        let files = (isUpgrade ? prepared.files.adding(prepared.upgradeFiles) : prepared.files).replacing(Self.configPath, with: config.digest)
        let plan = ChangePlan(folder: files, efi: efi, config: prepared.config, openCore: choice)

        let image = Image.workingCopy(backup)
        try await images.makeWorkingCopy(of: backup)
        var results: [Check: [Problem]] = [:]
        var unusedBrokenFiles: [EFIPath] = [], warnings: [Warning] = [], validatorFailure: DownloadFailure?
        do {
            try await images.apply(plan.toWrite, from: folder, config: config, toWorkingCopyOf: backup)
            let result = try await images.contents(of: image)
            let damaged = try await images.damagedFiles(in: image)
            unusedBrokenFiles = (prepared.config.unusedEmptyFiles(on: result) + damaged.filter(prepared.config.isUnused)).sorted()
            let drivers = catalog.bundledDriverFindings(on: result, config: prepared.config, openCore: newOpenCore, isUpgrade: isUpgrade)
            let bootMenu = isUpgrade ? BootMenuNeeds(prepared.config)?.findings(on: result, openCore: newOpenCore.version) : nil
            warnings = drivers.warnings + (bootMenu?.warnings ?? [])
            if isUpgrade { validatorFailure = await installValidator(for: newOpenCore.version) }
            results = try await check(
                image, contents: result, damaged: damaged, plan: plan, config: prepared.config, settings: settings,
                validator: validatorFailure == nil ? newOpenCore.version : nil
            )
            results[.bundledDrivers] = drivers.problems
            results[.bootMenuFiles] = bootMenu?.problems ?? []
            let mismatches = plan.mismatches(on: result, folder: files, efi: efi) + (try await configProblems(on: image, folder: prepared.configFile, settings))
            results[.matchesFolder] = mismatches.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            results[.freeSpace] = []
        } catch ApplyFailure.full(let needed, let available) {
            results[.freeSpace] = [.notEnoughSpace(needed: needed, available: available)]
        }

        guard let digest = await images.digest(of: image) else { throw ApplyFailure.other("The working copy cannot be read.") }
        // Without its own OpenCore.efi, the folder is for the one on the EFI.
        let folderVersion = prepared.version(from: catalog) ?? openCore.version
        let edit = PreparedEdit(
            plan: plan, report: CheckReport(results), settings: settings, unusedBrokenFiles: unusedBrokenFiles,
            openCore: OpenCoreInEdit(offer: offer, choice: choice, useFolder: useFolder, onEFI: openCore, afterWrite: newOpenCore, validatorFailure: validatorFailure), warnings: warnings,
            unofficialOnEFI: catalog.unofficialDrivers(in: efi, openCore: openCore.version),
            unofficialInFolder: catalog.unofficialDrivers(in: prepared.files, openCore: folderVersion),
            versionsOnEFI: try await images.kextVersions(in: .original(backup)).merging(catalog.driverVersions(in: efi, openCore: openCore.version)) { $1 },
            versionsInFolder: prepared.kextVersions.merging(catalog.driverVersions(in: prepared.files, openCore: folderVersion)) { $1 }
        )
        return (edit, digest)
    }

    /// The config.plist of the folder with the settings of the drive in it.
    private func adapt(_ config: ConfigFile, to settings: DriveSettings, onEFI: ConfigFile?) async throws -> ConfigFile {
        if settings.hasUnclearFolder { return config }
        var values: [DriveKey: NewConfigValue] = [:]
        if let onEFI { for key in settings.keysToKeep { values[key] = .copied(from: onEFI) } }
        if let target = settings.targetToSet { values[.target] = .number(target) }
        return values.isEmpty ? config : try await configs.replacing(values, in: config)
    }

    private func values(in config: ConfigFile?) async -> DriveValues {
        if let config { await configs.values(in: config) } else { .unreadable }
    }

    /// The one for the OpenCore on the EFI is already there.
    private func installValidator(for version: OpenCoreVersion) async -> DownloadFailure? {
        do throws(DownloadFailure) {
            if await !validator.isInstalled(for: version) { try await validator.install(for: version) }
            return nil
        } catch { return error }
    }

    /// Everything is checked on the image that will be written, not on the folder.
    /// - Parameter version: of the ocvalidate to use. Nil if there is none: another one would not find the same mistakes.
    private func check(
        _ image: Image, contents result: FileTree, damaged: [EFIPath], plan: ChangePlan, config: ConfigDeclarations, settings: DriveSettings,
        validator version: OpenCoreVersion?
    ) async throws -> [Check: [Problem]] {
        let undeclaredOrMissing = plan.problems
        let values = await values(in: try await images.configFile(in: image))
        var results: [Check: [Problem]] = [
            .declaredFiles: undeclaredOrMissing + config.missingFiles(on: result).filter { !undeclaredOrMissing.contains($0) },
            .vault: config.usesVault ? [.vaultEnabled] : [],
            .serials: settings.serialProblems(on: values),
            .logSetting: settings.logProblems(on: values),
        ]
        results[.fileSystem] = try await images.fileSystemError(in: image).map { [.fileSystemDamaged(details: $0)] } ?? []
        results[.undamagedFiles] = config.emptyFiles(on: result) + damaged.filter { !config.isUnused($0) }.map { .damagedFile($0) }
        // If ocvalidate cannot run, this check is missing from the report, which blocks writing.
        if let version {
            results[.ocvalidate] = try? await validator.validateConfig(in: image, version: version)
                .problems(openCore: version, config: config, other: settings.problem(fromValidator:))
        }
        return results
    }

    /// The digest only tells that the copy got the config.plist it should get. This tells whether that one was right:
    /// the settings of the drive are the ones the person has seen, and everything else is as in the folder.
    private func configProblems(on image: Image, folder: ConfigFile, _ settings: DriveSettings) async throws -> [Problem] {
        guard let config = try await images.configFile(in: image), await configs.values(in: config) == settings.expected,
              await configs.isSame(config, as: folder) else { return [.copyMismatch(Self.configPath)] }
        return []
    }

    private static let configPath = EFIPath("config.plist"), openCorePath = EFIPath("OpenCore.efi")
}

extension PreparedFolder {
    /// Of OpenCore.efi, if it is an official one.
    fileprivate func version(from catalog: ReleaseCatalog) -> OpenCoreVersion? {
        if case .file(let digest) = openCore, case .identified(let build) = catalog.identify(digest) { build.version } else { nil }
    }
}

extension ReleaseCatalog {
    fileprivate func unofficialDrivers(in files: FileTree, openCore: OpenCoreVersion) -> Set<EFIPath> {
        Set(files.paths.filter { path in path.isInside(EFIPath("Drivers")) && files[path].map { isUnofficial(driver: path, $0, openCore: openCore) } == true })
    }

    /// - Parameter openCore: what a file counts as that belongs to several versions.
    fileprivate func driverVersions(in files: FileTree, openCore: OpenCoreVersion) -> [EFIPath: String] {
        let drivers = files.paths.filter { $0.isInside(EFIPath("Drivers")) }.compactMap { path in
            files[path].flatMap { version(ofDriver: path, $0, openCore: openCore) }.map { (path, "\($0)") }
        }
        return Dictionary(uniqueKeysWithValues: drivers)
    }
}
