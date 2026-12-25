import BaoEFIDomain
import Testing

// Every serial number in the tests is made up, or one of the samples that OpenCore comes with.

extension SerialNumbers {
    static let sample = SerialNumbers(mlb: "M0000000000000001", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "W00000000001", uuid: "00000000-0000-0000-0000-000000000000")
    static let mine = SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0, 1, 2, 3, 4, 5], serialNumber: "C02TESTTEST1", uuid: "11111111-2222-4333-8444-555555555555")
    static let others = SerialNumbers(mlb: "C02OTHEROTHEROT02", rom: [6, 7, 8, 9, 10, 11], serialNumber: "C02OTHEROTH2", uuid: "66666666-7777-4888-9999-000000000000")
    static let onlyROMIsSample = SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "C02TESTTEST1", uuid: "11111111-2222-4333-8444-555555555555")

    static func mine(uuid: String) -> SerialNumbers { SerialNumbers(mlb: "C02TESTTESTTEST01", rom: [0, 1, 2, 3, 4, 5], serialNumber: "C02TESTTEST1", uuid: uuid) }
}

private func values(
    target: Int? = 65, applePanic: Bool? = true, serials: SerialNumbers? = .mine, model: String? = "MacBookPro16,2", automatic: Bool = true, unclear: [DriveKey] = []
) -> DriveValues {
    DriveValues(target: target, applePanic: applePanic, serials: serials, model: model, isAutomatic: automatic, unclearKeys: unclear)
}

private func settings(_ kind: DriveKind, efi: DriveValues, folder: DriveValues, choices: DriveChoices = DriveChoices()) -> DriveSettings {
    DriveSettings(kind, onEFI: efi, inFolder: folder, choices: choices)
}

@Suite("T6.1 Which drives OpenCore may write log files to")
struct DriveKindTests {
    @Test("Only a USB drive. An external drive that is not connected by USB counts as an SSD", arguments: [
        (EFIPartition.Connection.usb, DriveKind.usb), (.internal, .ssd), (.other, .ssd),
    ])
    func kinds(connection: EFIPartition.Connection, kind: DriveKind) {
        #expect(DriveKind(connection) == kind)
    }
}

@Suite("T6.1 Serial numbers")
struct SerialNumberTests {
    @Test("The samples of OpenCore are recognized, each on its own (AT-08)", arguments: [
        (SerialNumbers.sample, [DriveKey.mlb, .rom, .serialNumber, .uuid]), (.mine, []),
        (SerialNumbers(mlb: "M0000000000000001", rom: [1], serialNumber: "a", uuid: "b"), [.mlb]),
        (SerialNumbers(mlb: "a", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "a", uuid: "b"), [.rom]),
        (SerialNumbers(mlb: "a", rom: [1], serialNumber: "W00000000001", uuid: "b"), [.serialNumber]),
        (SerialNumbers(mlb: "a", rom: [1], serialNumber: "a", uuid: "00000000-0000-0000-0000-000000000000"), [.uuid]),
    ])
    func samples(serials: SerialNumbers, keys: [DriveKey]) {
        #expect(serials.sampleKeys == keys)
        #expect(serials.isUsable == keys.isEmpty)
    }

    @Test("Empty and OEM both mean that there is none (AT-09)")
    func empty() {
        #expect(SerialNumbers(mlb: "", rom: [], serialNumber: "", uuid: "").emptyKeys == [.mlb, .rom, .serialNumber])
        #expect(SerialNumbers(mlb: "OEM", rom: Array("OEM".utf8), serialNumber: "OEM", uuid: "OEM").emptyKeys == [.mlb, .rom, .serialNumber])
        #expect(SerialNumbers(mlb: "a", rom: [], serialNumber: " ", uuid: "b").emptyKeys == [.rom, .serialNumber])
        #expect(!SerialNumbers(mlb: "a", rom: [1], serialNumber: "", uuid: "b").isUsable)
        #expect(SerialNumbers.mine.emptyKeys.isEmpty)
    }

    @Test("Without a UUID, or with OEM, OpenCore uses the one that every computer has", arguments: ["", " ", "OEM"])
    func uuidOfTheComputer(uuid: String) {
        let serials = SerialNumbers.mine(uuid: uuid)
        #expect(serials.isUsable)
        #expect(serials.unusableKeys.isEmpty)
    }

    @Test("Those that need a real value are named in the usual order")
    func unusable() {
        #expect(SerialNumbers(mlb: "", rom: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66], serialNumber: "OEM", uuid: "OEM").unusableKeys == [.mlb, .rom, .serialNumber])
        #expect(SerialNumbers.sample.unusableKeys == [.mlb, .rom, .serialNumber, .uuid])
        #expect(SerialNumbers.mine.unusableKeys.isEmpty)
    }

    @Test("They never appear in a text, however deep they are inside something else (AT-21)")
    func hidden() {
        let settings = settings(.ssd, efi: values(serials: .mine), folder: values(serials: .others))
        var dumped = ""
        dump(settings, to: &dumped)
        for text in ["\(SerialNumbers.mine)", "\(settings)", String(reflecting: settings), "\(settings.expected)", dumped] {
            for secret in ["C02TEST", "C02OTHER", "1111-2222", "66666666", "[0, 1, 2"] { #expect(!text.contains(secret), "\(secret)") }
        }
    }
}

@Suite("T6.1 Where the settings of a drive come from")
struct DriveSettingsTests {
    @Test("SSD: Target stays 3 and the serial numbers stay, whatever the folder has (AT-01)")
    func ssd() {
        let settings = settings(.ssd, efi: values(target: 3), folder: values(target: 65, serials: .sample))
        #expect(settings.result(of: .target) == .keep)
        #expect(settings.result(of: .applePanic) == .unchanged)
        #expect(settings.result(of: .serials) == .keep)
        #expect(settings.expected == values(target: 3))
        #expect(settings.serialProblems(on: settings.expected).isEmpty)
        #expect(settings.logProblems(on: settings.expected).isEmpty)
    }

    @Test("SSD: Target becomes 3 whatever the EFI and the folder have (AT-14, AT-15, AT-16)", arguments: [65, 0, 64, 67, nil], [65, 0, 3])
    func setTo3(old: Int?, new: Int) {
        let settings = settings(.ssd, efi: values(target: old), folder: values(target: new))
        #expect(settings.result(of: .target) == .setTo(3))
        #expect(settings.expected.target == 3)
        #expect(settings.logProblems(on: settings.expected).isEmpty)
    }

    @Test("SSD: there is no way to choose another Target (AT-06)", arguments: [3, 65, nil], [DriveSettingSource.efi, .folder])
    func noChoice(old: Int?, source: DriveSettingSource) {
        let folder = values(target: 65)
        var choices = DriveChoices()
        choices.choose(source, for: .target, in: folder)
        let settings = settings(.ssd, efi: values(target: old), folder: folder, choices: choices)
        #expect(settings.expected.target == 3)
        #expect(settings.options(for: .target).isEmpty)
    }

    @Test("USB: Target and ApplePanic follow the folder, the serial numbers stay (AT-02, AT-17)")
    func usb() {
        let settings = settings(.usb, efi: values(target: 65), folder: values(target: 0, applePanic: false, serials: .sample))
        #expect(settings.result(of: .target) == .useFolder)
        #expect(settings.result(of: .applePanic) == .useFolder)
        #expect(settings.result(of: .serials) == .keep)
        #expect(settings.expected == values(target: 0, applePanic: false))
        #expect(settings.logProblems(on: settings.expected).isEmpty, "any Target is fine on a USB drive")
        #expect(self.settingsAreUnchanged(.usb, values(target: 65)))
    }

    @Test("Only what differs is replaced in config.plist, so that everything else stays as it is (AT-03, AT-04)")
    func replacements() {
        let ssd = settings(.ssd, efi: values(target: 3), folder: values(target: 65, serials: .sample))
        #expect(ssd.keysToKeep == [.target, .mlb, .rom, .serialNumber, .uuid])
        #expect(ssd.targetToSet == nil)
        #expect(settings(.ssd, efi: values(target: 65), folder: values(target: 0)).targetToSet == 3)
        #expect(settings(.ssd, efi: values(target: 65), folder: values(target: 3)).targetToSet == nil, "the folder has it already")
        #expect(settings(.usb, efi: values(target: 3), folder: values(target: 65)).keysToKeep.isEmpty)
    }

    @Test("Settings that are the same on both sides are unchanged and offer no choice")
    func unchanged() {
        #expect(settingsAreUnchanged(.ssd, values(target: 3)))
    }

    private func settingsAreUnchanged(_ kind: DriveKind, _ both: DriveValues) -> Bool {
        let settings = settings(kind, efi: both, folder: both)
        return DriveSetting.allCases.allSatisfy { settings.result(of: $0) == .unchanged && settings.options(for: $0).isEmpty } && settings.expected == both
    }

    @Test("What differs and could come from either side can be switched, one by one (R6)")
    func choose() {
        let efi = values(target: 3, applePanic: true), folder = values(target: 65, applePanic: false, serials: .others)
        let usual = settings(.ssd, efi: efi, folder: folder)
        #expect(usual.options(for: .applePanic) == [.init(source: .efi, isUsable: true), .init(source: .folder, isUsable: true)])
        #expect(usual.options(for: .serials).count == 2)
        #expect(usual.result(of: .applePanic) == .keep)

        var choices = DriveChoices()
        choices.choose(.folder, for: .applePanic, in: folder)
        let one = settings(.ssd, efi: efi, folder: folder, choices: choices)
        #expect(one.expected == values(target: 3, applePanic: false))
        choices.choose(.folder, for: .serials, in: folder)
        choices.choose(.efi, for: .applePanic, in: folder)
        let other = settings(.ssd, efi: efi, folder: folder, choices: choices)
        #expect(other.expected == values(target: 3, serials: .others))

        var onUSB = DriveChoices()
        onUSB.choose(.efi, for: .target, in: folder)
        #expect(settings(.usb, efi: efi, folder: folder, choices: onUSB).expected == values(target: 3, applePanic: false))
    }

    @Test("A choice counts only as long as the folder has the value that was seen when choosing (AT-35)")
    func outdatedChoice() {
        let efi = values(target: 3), seen = values(applePanic: false, serials: .others)
        var choices = DriveChoices()
        for setting in DriveSetting.allCases { choices.choose(.folder, for: setting, in: seen) }
        let new = SerialNumbers(mlb: "C02NEWNEWNEWNEW03", rom: [9], serialNumber: "C02NEWNEWNE3", uuid: "99999999-2222-4333-8444-555555555555")
        let changed = settings(.ssd, efi: efi, folder: values(applePanic: false, serials: new), choices: choices)
        #expect(changed.result(of: .serials) == .keep)
        #expect(changed.result(of: .applePanic) == .useFolder, "this one did not change")
        // Another model gives the same serial numbers another meaning.
        var kept = DriveChoices()
        kept.choose(.efi, for: .serials, in: values(serials: .others, model: "MacBookPro16,4"))
        #expect(settings(.ssd, efi: efi, folder: values(serials: .others, model: "MacBookPro16,1"), choices: kept).result(of: .serials) == .undecided)
    }
}

@Suite("T6.1 When the person has to choose or to correct something")
struct UnclearDriveSettingsTests {
    /// The problems if the edited copy holds what these settings lead to.
    private func problems(_ settings: DriveSettings) -> [Problem] {
        settings.serialProblems(on: settings.expected) + settings.logProblems(on: settings.expected)
    }

    @Test("Sample serial numbers on both sides (AT-07)")
    func samples() {
        let settings = settings(.ssd, efi: values(target: 3, serials: .sample), folder: values(serials: .sample))
        #expect(settings.result(of: .serials) == .unusable)
        #expect(settings.options(for: .serials).isEmpty)
        #expect(problems(settings) == [.noRealSerials(onEFI: [.mlb, .rom, .serialNumber, .uuid], inFolder: [.mlb, .rom, .serialNumber, .uuid])])
    }

    @Test("The one on the EFI that is not real is named, because the folder may have samples", arguments: [DriveKind.ssd, .usb])
    func onlyOneSample(kind: DriveKind) {
        let both = settings(kind, efi: values(target: 3, serials: .onlyROMIsSample), folder: values(target: 3, serials: .sample))
        #expect(problems(both) == [.noRealSerials(onEFI: [.rom], inFolder: [.mlb, .rom, .serialNumber, .uuid])])
        let one = settings(kind, efi: values(target: 3, serials: .onlyROMIsSample), folder: values(target: 3))
        #expect(problems(one) == [.unusableSerialsOnEFI([.rom])])
    }

    @Test("A drive that uses the UUID of the computer keeps it", arguments: ["", "OEM"], [DriveKind.ssd, .usb])
    func uuidOfTheComputer(uuid: String, kind: DriveKind) {
        let settings = settings(kind, efi: values(target: 3, serials: .mine(uuid: uuid)), folder: values(target: 3, serials: .sample))
        #expect(settings.result(of: .serials) == .keep)
        #expect(settings.expected.serials == .mine(uuid: uuid))
        #expect(problems(settings).isEmpty)
    }

    @Test("Serial numbers that cannot be read from the EFI, and samples in the folder: there is nothing to choose (AT-31)")
    func unreadableAndSample() {
        let settings = settings(.ssd, efi: .unreadable, folder: values(applePanic: true, serials: .sample))
        #expect(settings.result(of: .serials) == .unusable)
        #expect(settings.options(for: .serials).isEmpty)
        #expect(problems(settings) == [.sampleSerials([.mlb, .rom, .serialNumber, .uuid]), .unreadableOnEFI([.applePanic])])
    }

    @Test("Empty ones, and Automatic turned off (AT-09, AT-10)")
    func empty() {
        let none = SerialNumbers(mlb: "", rom: [], serialNumber: "C02TESTTEST1", uuid: "OEM")
        #expect(problems(settings(.ssd, efi: values(target: 3, serials: none), folder: values(serials: none))) == [.noRealSerials(onEFI: [.mlb, .rom], inFolder: [.mlb, .rom])])
        #expect(problems(settings(.usb, efi: values(), folder: values(automatic: false))) == [.automaticIsOff])
        let mixed = SerialNumbers(mlb: "", rom: [1], serialNumber: "W00000000001", uuid: "a")
        #expect(problems(settings(.usb, efi: .unreadable, folder: values(serials: mixed))) == [.sampleSerials([.serialNumber]), .noSerials([.mlb])])
    }

    @Test("Real serial numbers only in the folder have to be chosen (AT-11)")
    func onlyInFolder() {
        let folder = values(serials: .mine)
        let before = settings(.ssd, efi: values(target: 3, serials: .sample), folder: folder)
        #expect(before.result(of: .serials) == .undecided)
        #expect(before.options(for: .serials) == [.init(source: .efi, isUsable: false), .init(source: .folder, isUsable: true)])
        #expect(problems(before) == [.unusableSerialsOnEFI([.mlb, .rom, .serialNumber, .uuid])])

        var choices = DriveChoices()
        choices.choose(.folder, for: .serials, in: folder)
        let after = settings(.ssd, efi: values(target: 3, serials: .sample), folder: folder, choices: choices)
        #expect(after.result(of: .serials) == .useFolder)
        #expect(problems(after).isEmpty)
        choices.choose(.efi, for: .serials, in: folder)
        #expect(settings(.ssd, efi: values(serials: .sample), folder: folder, choices: choices).result(of: .serials) == .undecided, "samples cannot be chosen")
    }

    @Test("The folder is for another Mac model (AT-12, AT-13)", arguments: [SerialNumbers.sample, .others], [DriveKind.ssd, .usb])
    func otherModel(serials: SerialNumbers, kind: DriveKind) {
        let efi = values(target: 3), folder = values(serials: serials, model: "MacBookPro16,4")
        let before = settings(kind, efi: efi, folder: folder)
        #expect(before.result(of: .serials) == .undecided)
        #expect(before.options(for: .serials) == [.init(source: .efi, isUsable: true), .init(source: .folder, isUsable: serials == .others)])
        #expect(problems(before) == [.otherModel(onEFI: "MacBookPro16,2", inFolder: "MacBookPro16,4")])

        var choices = DriveChoices()
        choices.choose(.efi, for: .serials, in: folder)
        let after = settings(kind, efi: efi, folder: folder, choices: choices)
        #expect(after.expected.serials == .mine)
        #expect(after.expected.model == "MacBookPro16,4", "the model is not a setting of the drive")
        #expect(problems(after).isEmpty)
    }

    @Test("The same serial numbers on both sides leave nothing to choose, even for another model")
    func sameSerials() {
        #expect(settings(.usb, efi: values(), folder: values(model: "MacBookPro16,4")).result(of: .serials) == .unchanged)
        #expect(settings(.usb, efi: values(automatic: false), folder: values()).result(of: .serials) == .unchanged)
    }

    @Test("Serial numbers that OpenCore ignores, because Automatic is off on the EFI, are not kept without asking",
          arguments: [SerialNumbers.sample, .others], [DriveKind.ssd, .usb])
    func unusedOnEFI(serials: SerialNumbers, kind: DriveKind) {
        let efi = values(target: 3, automatic: false), folder = values(target: 3, serials: serials)
        let before = settings(kind, efi: efi, folder: folder)
        #expect(before.result(of: .serials) == .undecided)
        #expect(before.options(for: .serials) == [.init(source: .efi, isUsable: true), .init(source: .folder, isUsable: serials == .others)])
        #expect(problems(before) == [.unusedSerialsOnEFI])
        #expect(problems(settings(kind, efi: efi, folder: values(target: 3, serials: serials, model: "MacBookPro16,4"))) == [.unusedSerialsOnEFI], "the more important reason")

        var choices = DriveChoices()
        choices.choose(.efi, for: .serials, in: folder)
        let after = settings(kind, efi: efi, folder: folder, choices: choices)
        #expect(after.result(of: .serials) == .keep)
        #expect(after.expected == values(target: 3))
        #expect(problems(after).isEmpty)
    }

    @Test("Automatic off on the EFI, and serial numbers there that are not real: only the folder can be used")
    func unusedAndUnusable() {
        let folderIsFine = settings(.ssd, efi: values(target: 3, serials: .onlyROMIsSample, automatic: false), folder: values())
        #expect(problems(folderIsFine) == [.unusableSerialsOnEFI([.rom])])
        let neither = settings(.ssd, efi: values(target: 3, serials: .onlyROMIsSample, automatic: false), folder: values(serials: .sample))
        #expect(problems(neither) == [.noRealSerials(onEFI: [.rom], inFolder: [.mlb, .rom, .serialNumber, .uuid])])
    }

    @Test("Values that cannot be read from the EFI (AT-14)")
    func unreadable() {
        let onSSD = settings(.ssd, efi: .unreadable, folder: values())
        #expect(onSSD.result(of: .target) == .setTo(3))
        #expect(onSSD.result(of: .applePanic) == .undecided)
        #expect(onSSD.result(of: .serials) == .undecided)
        #expect(problems(onSSD) == [.unreadableOnEFI([.applePanic, .serials])], "one problem for both")
        let onUSB = settings(.usb, efi: .unreadable, folder: values())
        #expect(onUSB.result(of: .target) == .useFolder)
        #expect(onUSB.result(of: .applePanic) == .useFolder)
        #expect(onUSB.options(for: .target).isEmpty)
        #expect(problems(onUSB) == [.unreadableOnEFI([.serials])])
    }

    @Test("Serial numbers without a model cannot be kept, because nobody knows which Mac they are for")
    func withoutModel() {
        #expect(values(model: nil).serials == nil)
    }

    @Test("A setting that the folder has never or twice blocks, and is named (AT-32)")
    func unclearInFolder() {
        let target = settings(.ssd, efi: values(target: 3), folder: values(target: nil, unclear: [.target]))
        #expect(target.result(of: .target) == .unusable)
        #expect(target.hasUnclearFolder)
        #expect(problems(target) == [.unclearSettings([.target])])
        let both = settings(.ssd, efi: values(target: 3), folder: values(target: nil, serials: nil, unclear: [.target, .rom, .automatic]))
        #expect(problems(both) == [.unclearSettings([.rom, .automatic]), .unclearSettings([.target])])
        #expect(both.result(of: .serials) == .unusable)
        #expect(!settings(.ssd, efi: .unreadable, folder: values()).hasUnclearFolder)
    }

    /// The copy still has the config.plist of the folder then. What the app will do about it later is no problem.
    @Test("As long as a key in the folder is unclear, nothing is reported that will be adapted anyway", arguments: [DriveKind.ssd, .usb])
    func onlyUnclear(kind: DriveKind) {
        let efi = values(target: 3)
        #expect(problems(settings(kind, efi: efi, folder: values(target: nil, serials: .sample, unclear: [.target]))) == [.unclearSettings([.target])])
        #expect(problems(settings(kind, efi: efi, folder: values(target: 65, applePanic: nil, serials: .sample, unclear: [.applePanic]))) == [.unclearSettings([.applePanic])])
        #expect(problems(settings(kind, efi: efi, folder: values(target: 65, serials: nil, unclear: [.mlb]))) == [.unclearSettings([.mlb])])
    }

    @Test("What is wrong besides an unclear key is still reported")
    func unclearAndMore() {
        let off = settings(.ssd, efi: values(target: 3), folder: values(target: nil, automatic: false, unclear: [.target]))
        #expect(problems(off) == [.automaticIsOff, .unclearSettings([.target])])
        let samples = settings(.ssd, efi: values(target: 3, serials: .onlyROMIsSample), folder: values(target: nil, serials: .sample, unclear: [.target]))
        #expect(problems(samples) == [.noRealSerials(onEFI: [.rom], inFolder: [.mlb, .rom, .serialNumber, .uuid]), .unclearSettings([.target])])
        let otherModel = settings(.ssd, efi: values(target: 3), folder: values(target: nil, model: "MacBookPro16,4", unclear: [.target]))
        #expect(otherModel.result(of: .serials) == .unchanged)
    }

    @Test("Without a clear model or Automatic in the folder there is no use in choosing serial numbers", arguments: [DriveKey.model, .automatic], [DriveKind.ssd, .usb])
    func unclearMeaning(key: DriveKey, kind: DriveKind) {
        let folder = values(target: 65, serials: .others, model: key == .model ? nil : "MacBookPro16,2", automatic: key != .automatic, unclear: [key])
        let settings = settings(kind, efi: values(target: 3), folder: folder)
        #expect(settings.result(of: .serials) == .unusable)
        #expect(settings.options(for: .serials).isEmpty)
        #expect(problems(settings) == [.unclearSettings([key])])
    }

    @Test("The edited copy is judged by what it really holds, not by what was planned (AT-24)")
    func secondCheck() {
        let settings = settings(.ssd, efi: values(target: 3), folder: values(serials: .sample))
        for wrong in [65, 0, nil] { #expect(settings.logProblems(on: values(target: wrong)) == [.targetIsNot3]) }
        #expect(settings.serialProblems(on: values(target: 3, serials: .sample)) == [.sampleSerials([.mlb, .rom, .serialNumber, .uuid])])
        #expect(settings.serialProblems(on: values(target: 3, automatic: false)) == [.automaticIsOff])
        #expect(settings.serialProblems(on: .unreadable) == [.unclearSettings([.mlb, .rom, .serialNumber, .uuid, .model, .automatic])])
    }

    @Test("When ocvalidate complains about a value that was kept from the EFI, the advice is not to look for it in the folder (AT-18)")
    func validator() {
        let message = "PlatformInfo->Generic->SystemUUID is borked (Can only be empty, special string OEM or valid UUID)!"
        let kept = settings(.ssd, efi: values(target: 3), folder: values(serials: .sample))
        #expect(kept.problem(fromValidator: message) == .ocvalidateOnKept(message, .serials))
        #expect(kept.problem(fromValidator: "Kernel->Quirks->SetApfsTrimTimeout is invalid value 1!") == .ocvalidate("Kernel->Quirks->SetApfsTrimTimeout is invalid value 1!"))
        let same = settings(.ssd, efi: values(target: 3), folder: values())
        #expect(same.problem(fromValidator: message) == .ocvalidate(message), "the folder has the same value")
    }
}

@Suite("T6.1 Target when a backup is restored")
struct RestoredTargetTests {
    @Test("Becomes 3 on every drive but USB, if the backup says clearly what it is (AT-22, AT-26, AT-28)", arguments: [
        (DriveKind.ssd, 65 as Int?, RestoredTarget.setTo3(from: 65)), (.ssd, 0, .setTo3(from: 0)), (.ssd, 3, .asInBackup), (.ssd, nil, .cannotChange),
        (.usb, 65, .asInBackup), (.usb, nil, .asInBackup),
    ])
    func target(kind: DriveKind, inBackup: Int?, result: RestoredTarget) {
        #expect(RestoredTarget(kind, inBackup: values(target: inBackup)) == result)
    }

    @Test("A backup without config.plist has nothing to change")
    func withoutConfig() {
        #expect(RestoredTarget(.ssd, inBackup: nil) == .asInBackup)
    }

    @Test("Only some values make OpenCore write a log file", arguments: [(65, true), (67, true), (3, false), (0, false), (64, false), (1, false)])
    func logFiles(target: Int, writes: Bool) {
        #expect(DriveValues.writesLogFile(target: target) == writes)
    }
}
