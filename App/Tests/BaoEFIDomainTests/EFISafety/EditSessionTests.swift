import BaoEFIDomain
import Testing

@Suite("T1.11 Edit session")
struct EditSessionTests {
    let connected = PartitionList([.ssd, .usb])
    let image = FileDigest("4567")

    private func session() throws -> EditSession {
        try EditSession(partition: .ssd, backup: .sample())
    }

    private func checkedSession() throws -> EditSession {
        var session = try session()
        let edit = try session.startEdit()
        session.finishEdit(edit, plan: .ready, report: .allPassed, image: image)
        return session
    }

    @Test("When everything is fine, the request describes exactly what was checked")
    func request() throws {
        let request = try checkedSession().writeRequest(connected: connected)
        #expect(request.partition == .ssd)
        #expect(request.backup == .sample())
        #expect(request.image == image)
    }

    @Test("Rule 1: no write while a check fails, did not run, or has not finished")
    func rule1() throws {
        var session = try session()
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: connected) }
        let edit = try session.startEdit()
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: connected) }
        session.finishEdit(edit, plan: .ready, report: CheckReport([:]), image: image)
        #expect(throws: WriteRefusal.checksFailed) { try session.writeRequest(connected: connected) }
    }

    @Test("Rule 1: no write when items are blocked or nothing changed", arguments: [ChangePlan.State.blocked, .noChanges])
    func rule1Plan(plan: ChangePlan.State) throws {
        var session = try session()
        let edit = try session.startEdit()
        session.finishEdit(edit, plan: plan, report: .allPassed, image: image)
        #expect(throws: plan == .blocked ? WriteRefusal.checksFailed : .noChanges) { try session.writeRequest(connected: connected) }
    }

    @Test("Rule 2: there is no session without a backup of the same partition")
    func rule2() {
        #expect(throws: Backup.Unusable.otherPartition) { try EditSession(partition: .ssd, backup: .sample(of: .usb)) }
    }

    @Test("Rule 3: reading the folder again discards the earlier result")
    func rule3() throws {
        var session = try checkedSession()
        _ = try session.startEdit()
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: connected) }
    }

    @Test("Rule 3: a result that arrives late, after another reload, is ignored")
    func lateResult() throws {
        var session = try session()
        let old = try session.startEdit()
        _ = try session.startEdit()
        session.finishEdit(old, plan: .ready, report: .allPassed, image: image)
        #expect(throws: WriteRefusal.notChecked) { try session.writeRequest(connected: connected) }
    }

    @Test("Rule 4: writes only to the partition that was copied, under its current device name")
    func rule4() throws {
        let session = try checkedSession()
        var renamed = EFIPartition.ssd
        renamed.device = "disk1s1"
        #expect(try session.writeRequest(connected: PartitionList([.usb, renamed])).partition.device == "disk1s1")
        #expect(throws: WriteRefusal.notConnected) { try session.writeRequest(connected: PartitionList([.usb])) }
    }

    @Test("Rule 4: refuses when a cloned drive makes the partition ambiguous")
    func clone() throws {
        var clone = EFIPartition.usb
        clone.id = EFIPartition.ssd.id
        let session = try checkedSession()
        #expect(throws: WriteRefusal.sharedID) { try session.writeRequest(connected: PartitionList([.ssd, clone])) }
    }

    @Test("Rule 4: refuses when the drive now follows other rules, because it was copied and checked for the old ones (AT-33)", arguments: [
        (EFIPartition.Connection.usb, EFIPartition.Connection.internal, false), (.usb, .other, false), (.internal, .usb, false), (.other, .usb, false),
        (.internal, .other, true), (.other, .internal, true), (.usb, .usb, true),
    ])
    func otherConnection(copied: EFIPartition.Connection, now: EFIPartition.Connection, isAllowed: Bool) throws {
        var before = EFIPartition.ssd, after = EFIPartition.ssd
        before.connection = copied
        after.connection = now
        var session = try EditSession(partition: before, backup: .sample())
        #expect(session.kind == DriveKind(copied))
        let edit = try session.startEdit()
        session.finishEdit(edit, plan: .ready, report: .allPassed, image: image)
        if isAllowed {
            #expect(try session.writeRequest(connected: PartitionList([after])).partition == after)
        } else {
            #expect(throws: WriteRefusal.connectedDifferently) { try session.writeRequest(connected: PartitionList([after])) }
        }
    }

    @Test("Rule 5: after a successful write the session is over")
    func rule5() throws {
        var session = try checkedSession()
        session.finishWrite(.written)
        #expect(session.state == .ended)
        #expect(throws: WriteRefusal.sessionEnded) { try session.writeRequest(connected: connected) }
        #expect(throws: WriteRefusal.sessionEnded) { try session.startEdit() }
    }

    @Test("What can be done after each outcome", arguments: [
        (WriteOutcome.written, EditSession.State.ended),
        (.notWritten(.changed), .needsNewCopy),
        (.notWritten(.blocked), .open),
        (.notWritten(.busy), .open),
        (.notWritten(.cancelled), .open),
        (.notWritten(.other), .open),
        (.rolledBack, .open),
        (.damaged, .needsRestore),
        (.interrupted, .needsRestore),
        (.restored, .open),
    ])
    func outcomes(outcome: WriteOutcome, state: EditSession.State) throws {
        var session = try checkedSession()
        session.finishWrite(outcome)
        #expect(session.state == state)
        let canWrite = (try? session.writeRequest(connected: connected)) != nil
        #expect(canWrite == (state == .open), "the edits are kept only when writing again is safe")
    }

    @Test("After a failed restore, a later successful restore makes the session usable again")
    func repaired() throws {
        var session = try checkedSession()
        session.finishWrite(.damaged)
        session.finishWrite(.restored)
        #expect(session.state == .open)
    }

    @Test("A cancelled repair does not make the partition safe again", arguments: WriteOutcome.Reason.all)
    func cancelledRepair(reason: WriteOutcome.Reason) throws {
        var session = try checkedSession()
        session.finishWrite(.damaged)
        session.finishWrite(.notWritten(reason))
        #expect(session.state == .needsRestore)
    }

    @Test("Only two outcomes leave the partition in doubt")
    func doubt() {
        let all: [WriteOutcome] = [.written, .restored, .rolledBack, .damaged, .interrupted] + WriteOutcome.Reason.all.map { .notWritten($0) }
        #expect(all.filter(\.mayBeDamaged) == [.damaged, .interrupted])
    }
}
