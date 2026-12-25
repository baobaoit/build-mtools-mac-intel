import BaoEFIApplication
import BaoEFIDomain
import Observation

/// The state of the window and everything that can be done in it. An action that does not
/// belong to the current screen does nothing.
@MainActor
@Observable
public final class AppModel {
    /// Nil until the drives have been listed.
    private var drives: ConnectedDrives?
    /// The last attempt to list the drives failed. An older list may still be there.
    public private(set) var cannotListDrives = false
    public private(set) var isRefreshing = false
    public private(set) var selection: PartitionID?
    /// Backups of the selected drive, newest first.
    public private(set) var backups: [Backup] = []
    public private(set) var totalBackupSize = 0
    public private(set) var freeSpace: Int?
    private var exporting: Backup?
    /// The OpenCore of each drive, as far as it has been looked at.
    private var openCore: [PartitionID: OpenCoreIdentification] = [:]
    public private(set) var screen = Screen.starting
    /// Something to tell the person once.
    public var message: String?

    private let useCases: UseCases
    /// Counts up with every new action, so that the result of an abandoned one is recognized.
    @ObservationIgnored private var action = 0
    /// Counts up with every list of drives, so that one that arrives late is recognized.
    @ObservationIgnored private var listing = 0
    /// Where to go back to from the question about restoring.
    @ObservationIgnored private var screenBeforeQuestion = Screen.start
    /// The backup whose edited copy exists.
    @ObservationIgnored private var edited: Backup?
    @ObservationIgnored private(set) var cleanUp: Task<Void, Never>?

    public init(useCases: UseCases) {
        self.useCases = useCases
    }

    // MARK: What the window can ask

    /// Whether to show `message`. Closing the alert forgets it.
    public var hasMessage: Bool {
        get { message != nil }
        set { if !newValue { message = nil } }
    }

    public var partitions: PartitionList? { drives?.partitions }
    public var listedAt: Timestamp? { drives?.listedAt }
    public var selectedPartition: EFIPartition? { selection.flatMap(partition) }

    public func partition(_ id: PartitionID) -> EFIPartition? {
        partitions?.entries.first { $0.partition.id == id }?.partition
    }

    /// For the sidebar, such as "OpenCore 1.0.8 · disk0s1".
    public func subtitle(of partition: EFIPartition) -> String {
        guard let identification = openCore[partition.id] else { return partition.device }
        return "\(Texts.name(of: identification)) · \(partition.device)"
    }

    public var step: Step? {
        switch screen {
        case .starting, .unsettled, .askingToRestore: nil
        case .start, .copying, .identifying, .identified: .copy
        case .editing: .edit
        case .reviewing: .review
        case .writing(let writing): writing.kind == .edit ? .write : nil
        case .finished(let finished): finished.writing.kind == .edit ? .write : nil
        }
    }

    /// Quitting does not stop a write, but then nobody would see how it ends. It would cut off an export.
    public var canClose: Bool { reasonNotToClose == nil }

    private var reasonNotToClose: String? {
        if case .writing = screen { return "Wait until the write has finished before you close the app." }
        return exporting == nil ? nil : "Wait until the export has finished before you close the app."
    }

    /// Call this before closing the window or the app, and stay open if it returns false.
    public func askToClose() -> Bool {
        if let reasonNotToClose { message = reasonNotToClose }
        return canClose
    }

    /// Something is running that cannot be stopped.
    public var isBusy: Bool {
        switch screen {
        case .starting, .copying, .writing: true
        default: false
        }
    }

    /// Until a damaged EFI is repaired, only a restore leads away from the warning.
    private var damage: Finished? {
        if case .finished(let finished) = screen, finished.outcome.mayBeDamaged { finished } else { nil }
    }

    public var canChooseDrive: Bool { !isBusy && unrepaired == nil }

    /// The damage, also while the person is choosing a backup to repair it with.
    private var unrepaired: Finished? {
        if case .askingToRestore = screen, case .finished(let before) = screenBeforeQuestion, before.outcome.mayBeDamaged { before } else { damage }
    }

    /// Not while something is running whose result would get lost.
    public var canAskToRestore: Bool {
        switch screen {
        case .identifying: false
        case .editing(let editing): !editing.isReading
        default: !isBusy
        }
    }

    /// The backup of the current work.
    public var backupInUse: Backup? { backup(of: screen) }

    private func backup(of screen: Screen) -> Backup? {
        switch screen {
        case .identifying(let copied): copied.session.backup
        case .identified(let identified): identified.copied.session.backup
        case .editing(let editing): editing.session.backup
        case .reviewing(let review): review.editing.session.backup
        case .writing(let writing): writing.backup
        case .finished(let finished): finished.outcome.mayBeDamaged || finished.canGoBackToEdit ? finished.writing.backup : nil
        case .askingToRestore(let question): question.backup
        case .starting, .unsettled, .start, .copying: nil
        }
    }

    // MARK: Starting

    /// Finds out how a write ended that was running when the app quit. Call this once, before anything else.
    public func launch() async {
        guard screen == .starting else { return }
        do {
            let pending = try await useCases.resumeWrite.pending()
            var next = Screen.start
            if let pending {
                let writing = Writing(pending)
                screen = .writing(writing)
                let resumed = try await showingStages { try await useCases.resumeWrite(pending, onStage: $0) }
                next = .finished(await finished(writing, resumed.outcome, wasResumed: true))
            }
            await useCases.endEdit.deleteLeftovers()
            screen = next
        } catch is UnreadableRecord {
            screen = .unsettled
        } catch {
            screen = .start
            message = Texts.message(for: error)
        }
    }

    /// For a write that may have damaged an EFI, if the person knows that it did not.
    public func ignoreUnreadableRecord() async {
        guard case .unsettled = screen else { return }
        do {
            try await useCases.forgetDamage.ignoreUnreadableRecord()
            goToStart()
        } catch {
            message = Texts.message(for: error)
        }
    }

    // MARK: List of drives

    /// Keeps the list of drives up to date, for as long as the window is open.
    public func followPartitions() async {
        let changes = await useCases.listPartitions.changes()
        await listDrives()
        for await _ in changes { await listDrives() }
    }

    public var canRefresh: Bool { !isRefreshing && !isBusy }

    /// For the person, if the list does not look right.
    public func refresh() async {
        guard canRefresh else { return }
        await listDrives()
    }

    private func listDrives() async {
        listing += 1
        let listing = listing
        isRefreshing = true
        let found = try? await useCases.listPartitions()
        guard listing == self.listing else { return }
        isRefreshing = false
        cannotListDrives = found == nil
        guard let found else { return }
        drives = found
        await chooseDrive()
    }

    /// Selects a usable drive if the selected one is gone. Work that has begun is not disturbed.
    private func chooseDrive() async {
        let usable = partitions?.entries.filter { $0.lock == nil }.map(\.partition.id) ?? []
        if let damaged = unrepaired?.partition, usable.contains(damaged), damaged != selection {
            selection = damaged
            return await reloadBackups()
        }
        switch screen {
        case .start, .starting, .unsettled: break
        default: if selection != nil { return }
        }
        if let selection, usable.contains(selection) { return }
        selection = usable.first { $0 == backupInUse?.partition } ?? usable.first
        await reloadBackups()
    }

    // MARK: Sidebar

    public func select(_ id: PartitionID) {
        guard id != selection, canChooseDrive, partitions?.entries.contains(where: { $0.partition.id == id && $0.lock == nil }) == true else { return }
        selection = id
        backups = []
        guard work == .unsettled else { return goToStart() }
        _ = begin(.unsettled)
        Task { await reloadBackups() }
    }

    /// The selection as a list sees it.
    public var chosenDrive: PartitionID? {
        get { selection }
        set { if let newValue { select(newValue) } }
    }

    public func reloadBackups() async {
        let selection = selection
        let loaded = selection == nil ? [] : (try? await useCases.manageBackups.backups(of: selection!)) ?? []
        totalBackupSize = (try? await useCases.manageBackups.totalSize()) ?? 0
        freeSpace = await useCases.manageBackups.freeSpace()
        // Another drive may have been chosen in the meantime.
        if selection == self.selection { backups = loaded }
    }

    public func mark(_ backup: Backup, knownGood: Bool) async {
        await managing { _ = try await self.useCases.manageBackups.mark(backup, knownGood: knownGood) }
    }

    /// What the sidebar says below a backup.
    public func note(for backup: Backup) -> String? {
        if backup.id == exporting?.id { return "Exporting…" }
        if backup.id == backupBeforeEdit?.id { return "Before the current work" }
        return backup.isKnownGood ? "Known good" : nil
    }

    /// The screen, or the one that the question whether to restore leads back to.
    private var work: Screen { if case .askingToRestore = screen { screenBeforeQuestion } else { screen } }

    /// The state that the current edit started from. A backup that is being restored is not that.
    private var backupBeforeEdit: Backup? {
        switch work {
        case .writing(let writing) where writing.kind != .edit: nil
        case .finished(let finished) where finished.writing.kind != .edit: nil
        default: self.backup(of: work)
        }
    }

    /// Nil if the backup can be deleted.
    public func reasonNotToDelete(_ backup: Backup) -> String? {
        if !backup.canBeDeleted { return "Remove the Known Good mark first." }
        if backup.id == exporting?.id { return "This backup is being exported." }
        var inUse = [backupInUse]
        if case .askingToRestore(let question) = screen {
            inUse.append(self.backup(of: screenBeforeQuestion))
            if case .wholePartition(let damaged) = question.scope { inUse.append(damaged.current) }
        }
        return inUse.contains { $0?.id == backup.id } ? "You are working with this backup." : nil
    }

    public func delete(_ backup: Backup) async {
        guard reasonNotToDelete(backup) == nil else { return }
        await managing { try await self.useCases.manageBackups.delete(backup) }
    }

    public var canExport: Bool { exporting == nil }

    public func export(_ backup: Backup, to folder: FolderPath) async {
        guard canExport else { return }
        exporting = backup
        await managing {
            defer { self.exporting = nil }
            try await self.useCases.manageBackups.export(backup, to: folder)
            self.message = "The backup was exported and compared with the original. If it is on another drive, eject that drive in Finder before you unplug it."
        }
    }

    private func managing(_ work: () async throws -> Void) async {
        do { try await work() } catch { message = Texts.message(for: error) }
        await reloadBackups()
    }

    // MARK: Copy

    public func copy() async {
        guard case .start = screen, let selection else { return }
        let action = begin(.copying(.checking))
        do {
            let copied = try await showingStages { try await useCases.copyEFI(selection, onStage: $0) }
            await reloadBackups()
            guard action == self.action else { return }
            await identify(copied)
        } catch {
            guard action == self.action else { return }
            screen = .start
            message = Texts.message(for: error)
        }
    }

    private func identify(_ copied: CopiedEFI, lookForNewReleases: Bool = false) async {
        let previous = screen
        let action = begin(.identifying(copied))
        do {
            let readiness = try await useCases.prepareOpenCore(for: copied.session.backup, lookForNewReleases: lookForNewReleases)
            guard action == self.action else { return }
            openCore[copied.session.backup.partition] = readiness.identification
            screen = .identified(Identified(copied: copied, readiness: readiness))
        } catch {
            guard action == self.action else { return }
            if case .identified = previous { screen = previous } else { screen = .start }
            message = Texts.message(for: error)
        }
    }

    /// After the version was not recognized, or ocvalidate could not be downloaded.
    public func tryAgain() async {
        guard case .identified(let identified) = screen, !identified.canContinue else { return }
        await identify(identified.copied, lookForNewReleases: identified.readiness == .notRecognized)
    }

    public func continueToEdit() async {
        guard case .identified(let identified) = screen, let build = identified.build else { return }
        let action = begin(.editing(Editing(session: identified.copied.session, openCore: build, warnings: identified.copied.warnings)))
        guard let folder = await useCases.preferences.folder(), action == self.action else { return }
        await chooseFolder(folder)
    }

    /// Ends the current work. The backup and the person's folder stay.
    public func discard() {
        switch screen {
        case .identifying, .identified, .editing, .reviewing: goToStart()
        default: return
        }
    }

    // MARK: Edit

    public func chooseFolder(_ folder: FolderPath) async {
        guard case .editing(var editing) = screen, !editing.isReading else { return }
        editing.folder = folder
        editing.choices = DriveChoices()
        await read(editing, folder)
    }

    public func reload() async {
        guard case .editing(var editing) = screen, !editing.isReading, let folder = editing.folder else { return }
        editing.choices = DriveChoices()
        await read(editing, folder)
    }

    /// Takes a setting of the drive from the other place. Everything is read and checked again.
    public func choose(_ source: DriveSettingSource, for setting: DriveSetting) async {
        guard case .editing(var editing) = screen, let settings = editing.edit?.settings, let folder = editing.folder,
              settings.options(for: setting).contains(.init(source: source, isUsable: true)), settings.source(of: setting) != source else { return }
        editing.choices.choose(source, for: setting, in: settings.inFolder)
        await read(editing, folder)
    }

    /// For the menu that marks the current source. Setting it, to either value, chooses this one.
    public subscript(uses source: DriveSettingSource, for setting: DriveSetting) -> Bool {
        get { if case .editing(let editing) = screen { editing.edit?.settings.source(of: setting) == source } else { false } }
        set { Task { await choose(source, for: setting) } }
    }

    private func read(_ editing: Editing, _ folder: FolderPath) async {
        var editing = editing
        editing.reading = .reading
        let action = begin(.editing(editing))
        do {
            let (session, result) = try await useCases.prepareEdit(editing.session, folder: folder, openCore: editing.openCore, choices: editing.choices)
            editing.session = session
            switch result {
            case .success(let edit):
                editing.reading = .read(edit)
                await useCases.preferences.remember(folder)
            case .failure(let error): editing.reading = .failed(Texts.message(for: error) ?? "")
            }
        } catch {
            editing.reading = .failed(Texts.message(for: error) ?? "")
        }
        guard action == self.action else { return await useCases.endEdit(editing.session.backup) }
        edited = editing.session.backup
        screen = .editing(editing)
    }

    public var canReview: Bool {
        guard case .editing(let editing) = screen else { return false }
        return Review(editing, connected: partitions) != nil
    }

    /// Next to the Review button: how many changes there are, or why it is off.
    public var reviewHint: String? {
        guard case .editing(let editing) = screen, let edit = editing.edit else { return nil }
        let problems = edit.report.problems.count
        if problems > 0 { return "Fix \(problems) \(problems == 1 ? "problem" : "problems") to continue" }
        if !edit.report.passed { return "Some checks could not run" }
        if edit.plan.state == .noChanges { return "No changes" }
        if !canReview { return isConnectedDifferently ? "The drive is connected in another way, so copy the EFI again" : "The drive is not connected" }
        let changes = edit.plan.toWrite.count
        return "\(changes) \(changes == 1 ? "change" : "changes")"
    }

    private var isConnectedDifferently: Bool {
        guard case .editing(let editing) = screen, let partitions else { return false }
        do { _ = try editing.session.writeRequest(connected: partitions); return false } catch { return error == .connectedDifferently }
    }

    // MARK: Review and write

    public func review() {
        guard case .editing(let editing) = screen, let review = Review(editing, connected: partitions) else { return }
        _ = begin(.reviewing(review))
    }

    public func backToEdit() {
        switch screen {
        case .reviewing(let review): _ = begin(.editing(review.editing))
        case .finished(let finished) where finished.canGoBackToEdit:
            if let editing = finished.editing { _ = begin(.editing(editing)) }
        default: return
        }
    }

    public func write() async {
        guard case .reviewing(let review) = screen else { return }
        let writing = Writing(backup: review.editing.session.backup, kind: .edit)
        _ = begin(.writing(writing))
        do {
            let (session, outcome) = try await showingStages { try await useCases.writeEFI(review.editing.session, onStage: $0) }
            var editing = review.editing
            editing.session = session
            screen = if outcome == .notWritten(.cancelled) {
                .reviewing(review)
            } else {
                .finished(Finished(writing: writing, outcome: outcome, wasResumed: false, editing: editing))
            }
        } catch {
            screen = .reviewing(review)
            message = Texts.message(for: error)
        }
        await reloadBackups()
    }

    public func done() {
        guard case .finished = screen, damage == nil else { return }
        goToStart()
    }

    public func log() async -> String? {
        guard case .finished(let finished) = screen else { return nil }
        return await useCases.log(of: finished.writing.backup)
    }

    // MARK: Restore

    public func askToRestore(_ backup: Backup) async {
        guard canAskToRestore else { return }
        if case .askingToRestore = screen {} else { screenBeforeQuestion = screen }
        let isRepair = screenBeforeQuestion == .unsettled || unrepaired?.partition == backup.partition
        var question = RestoreQuestion(backup: backup, scope: isRepair ? .repair : .openCore)
        let action = begin(.askingToRestore(question))
        do {
            // The use case knows better than the screen before what has to be restored.
            switch try await useCases.restoreBackup.check(backup) {
            case .openCore(let target):
                question.scope = .openCore
                question.target = target
            case .repair, .wholePartition: question.scope = .repair
            }
            question.openCore = (try? await useCases.prepareOpenCore.identify(backup)) ?? .notRecognized
        } catch {
            question.problem = Texts.message(for: error)
        }
        if action == self.action { screen = .askingToRestore(question) }
    }

    public func cancelRestore() {
        guard case .askingToRestore = screen else { return }
        action += 1
        screen = screenBeforeQuestion
        if case .start = screen { goToStart() }
    }

    public func restore() async {
        guard case .askingToRestore(let question) = screen, question.canRestore else { return }
        await restore(question.backup, question.scope, question.target)
    }

    /// After the whole partition was restored: the same backup once more, but only `EFI/OC` and with the `Target` for this drive.
    public func setTarget() async {
        guard case .finished(let finished) = screen, finished.canSetTarget else { return }
        await askToRestore(finished.writing.backup)
    }

    /// Puts a damaged EFI back to the backup it was damaged with.
    public func repair() async {
        guard let damage else { return }
        await restore(damage.writing.backup, .repair)
    }

    private func restore(_ backup: Backup, _ scope: RestoreQuestion.Scope, _ target: RestoredTarget = .asInBackup) async {
        let origin = screen
        let (kind, useCaseScope): (Writing.Kind, RestoreBackup.Scope) = switch scope {
        case .openCore: (.restoreOpenCore, .openCore(target))
        case .wholePartition(let damaged): (.restore, .wholePartition(current: damaged.current))
        case .repair: (.repair, .repair)
        }
        _ = begin(.writing(Writing(backup: backup, kind: kind)))
        do {
            let result = try await showingStages { try await useCases.restoreBackup(backup, useCaseScope, onStage: $0) }
            if result.outcome == .restored { openCore[backup.partition] = try? await useCases.prepareOpenCore.identify(backup) }
            // A damaged EFI stays damaged if nothing was written.
            if case .notWritten(let reason) = result.outcome, scope == .repair || reason == .cancelled {
                screen = origin
                if reason != .cancelled { message = Texts.title(of: result.outcome, kind) }
                if screenBeforeQuestion == .unsettled, let damage = result.write.damage {
                    screenBeforeQuestion = .finished(Finished(writing: Writing(result.write), outcome: damage, wasResumed: true, editing: nil))
                }
            } else {
                screen = .finished(await finished(Writing(backup: result.write.backup, kind: kind, setsTarget: result.write.setsTarget), result.outcome))
                endEdit()
            }
        } catch let damaged as RestoreBackup.WholePartitionDamaged {
            guard case .askingToRestore(var question) = origin else { return screen = origin }
            question.scope = .wholePartition(damaged)
            screen = .askingToRestore(question)
        } catch {
            screen = origin
            message = Texts.message(for: error)
        }
        await reloadBackups()
    }

    private func finished(_ writing: Writing, _ outcome: WriteOutcome, wasResumed: Bool = false) async -> Finished {
        var finished = Finished(writing: writing, outcome: outcome, wasResumed: wasResumed, editing: nil)
        if outcome == .restored, writing.kind != .restoreOpenCore { finished.unsuitedTarget = await useCases.restoreBackup.unsuitedTarget(after: writing.backup) }
        return finished
    }

    public var canGiveUpDrive: Bool {
        guard let damage, partitions != nil else { return false }
        return partition(damage.partition) == nil
    }

    /// For a damaged drive that is gone for good, so that it no longer blocks the others.
    public func giveUpDrive() async {
        guard canGiveUpDrive else { return }
        do {
            try await useCases.forgetDamage()
            goToStart()
            await chooseDrive()
        } catch {
            message = Texts.message(for: error)
        }
    }

    // MARK: Moving between screens

    private func begin(_ screen: Screen) -> Int {
        action += 1
        self.screen = screen
        return action
    }

    private func endEdit() {
        guard let backup = edited else { return }
        edited = nil
        cleanUp = Task { await useCases.endEdit(backup) }
    }

    private func goToStart() {
        _ = begin(.start)
        endEdit()
        let usable = partitions?.entries.filter { $0.lock == nil }.map(\.partition.id) ?? []
        if let selection, !usable.contains(selection) { self.selection = usable.first }
        Task { await reloadBackups() }
    }

    /// Runs a copy or a write and shows each stage it reports, in order.
    private func showingStages<Result: Sendable>(_ work: (@escaping StageHandler) async throws -> Result) async throws -> Result {
        let (stages, reporter) = AsyncStream.makeStream(of: Stage.self)
        let action = action
        let display = Task { for await stage in stages where action == self.action { show(stage) } }
        defer { reporter.finish() }
        let result = try await work { reporter.yield($0) }
        reporter.finish()
        await display.value
        return result
    }

    private func show(_ stage: Stage) {
        switch screen {
        case .copying: screen = .copying(stage)
        case .writing(var writing):
            writing.advance(to: stage)
            screen = .writing(writing)
        default: return
        }
    }
}

private extension AppModel.Writing {
    init(_ write: PendingWrite) {
        let kind: Kind = switch write.kind { case .edit: .edit; case .restoreOpenCore: .restoreOpenCore; case .restore: .restore }
        self.init(backup: write.backup, kind: kind, setsTarget: write.setsTarget)
    }
}

private extension OpenCoreReadiness {
    var identification: OpenCoreIdentification {
        switch self {
        case .ready(let build), .validatorUnavailable(let build, _): .identified(build)
        case .notInstalled: .notInstalled
        case .notRecognized: .notRecognized
        }
    }
}
