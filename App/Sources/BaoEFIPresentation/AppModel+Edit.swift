import BaoEFIApplication
import BaoEFIDomain

/// Reading the person's folder, and choosing where the settings of the drive come from.
extension AppModel {
    public func chooseFolder(_ folder: FolderPath) async {
        guard case .editing(var editing) = screen, !editing.isReading else { return }
        editing.folder = folder
        editing.choices = DriveChoices()
        editing.openCoreChoice = .keep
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

    /// Keeps OpenCore.efi of the EFI or takes the one in the folder. Everything is read and checked again.
    public func chooseOpenCore(from source: DriveSettingSource) async {
        guard case .editing(var editing) = screen, let openCore = editing.edit?.openCore, let folder = editing.folder, let useFolder = openCore.useFolder else { return }
        let choice = source == .folder ? useFolder : .keep
        guard choice != openCore.choice else { return }
        editing.openCoreChoice = choice
        await read(editing, folder)
    }

    /// For the menu of OpenCore.efi, like the one of a setting.
    public subscript(usesOpenCoreFrom source: DriveSettingSource) -> Bool {
        get {
            guard case .editing(let editing) = screen, let choice = editing.edit?.openCore.choice else { return false }
            return (choice == .keep) == (source == .efi)
        }
        set { Task { await chooseOpenCore(from: source) } }
    }

    /// After OpenCore.efi in the folder was not recognized. It may belong to a release that is newer than this app.
    public func lookForReleases() async {
        guard case .editing(let previous) = screen, previous.edit?.openCore.offer == .notRecognized, let folder = previous.folder else { return }
        var editing = previous
        editing.reading = .lookingForReleases
        let action = begin(.editing(editing)), outcome = await useCases.lookForReleases()
        guard action == self.action else { return }
        events.add(.looked(outcome))
        guard case .found(let versions) = outcome else {
            screen = .editing(previous)
            message = Texts.text(for: outcome)
            return
        }
        await read(previous, folder)
        if case .editing(let now) = screen, now.edit?.openCore.offer == .notRecognized { message = Texts.text(for: .found(versions)) }
    }

    private func read(_ editing: Editing, _ folder: FolderPath) async {
        var editing = editing
        editing.reading = .reading
        let action = begin(.editing(editing))
        var found: [LogEvent] = []
        do {
            let (session, result) = try await useCases.prepareEdit(editing.session, folder: folder, openCore: editing.openCore, openCoreChoice: editing.openCoreChoice, choices: editing.choices)
            editing.session = session
            switch result {
            case .success(let edit):
                editing.reading = .read(edit)
                editing.openCoreChoice = edit.openCore.choice
                found = [.read(edit, folder), .checked(edit.report, openCore: editing.openCore.version)]
                await useCases.preferences.remember(folder)
            case .failure(let error):
                editing.reading = .failed(Texts.message(for: error) ?? "")
                found = [.failure(.edit, "Reading \(folder.path)", error)]
            }
        } catch {
            found = [.failure(.edit, "Reading \(folder.path)", error)]
            editing.reading = .failed(Texts.message(for: error) ?? "")
        }
        guard action == self.action else { return await useCases.endEdit(editing.session.backup) }
        found.forEach(events.add)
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
}
