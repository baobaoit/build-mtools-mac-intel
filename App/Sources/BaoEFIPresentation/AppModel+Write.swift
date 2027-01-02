import BaoEFIApplication
import BaoEFIDomain

/// Reviewing the changes, writing them, and the log of a write.
extension AppModel {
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
        let device = device(of: writing.backup)
        events.add(.started(writing, device, details: [review.edit.openCore.logged].compactMap(\.self)))
        do {
            let (session, outcome) = try await showingStages { try await useCases.writeEFI(review.editing.session, onStage: $0) }
            events.add(.ended(writing, outcome, device))
            if outcome == .written { openCore[writing.backup.partition] = .identified(review.edit.openCore.afterWrite) }
            var editing = review.editing
            editing.session = session
            screen = if outcome == .notWritten(.cancelled) {
                .reviewing(review)
            } else {
                .finished(Finished(writing: writing, outcome: outcome, wasResumed: false, editing: editing))
            }
        } catch {
            events.add(.failure(.write, "\(device): write", error, backup: writing.backup.id))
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

    /// The steps of a write in the log window.
    public func writeLog(of entry: LogEntry) async -> String? {
        guard let backup = entry.event.backup else { return nil }
        return await useCases.log(ofBackup: backup) ?? "The backup has been deleted, and the log of its writes with it."
    }
}
