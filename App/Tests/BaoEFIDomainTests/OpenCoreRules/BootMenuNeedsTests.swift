import BaoEFIDomain
import Testing

private let v100 = OpenCoreVersion("1.0.0")!, v102 = OpenCoreVersion("1.0.2")!, v103 = OpenCoreVersion("1.0.3")!
private let v108 = OpenCoreVersion("1.0.8")!, v109 = OpenCoreVersion("1.0.9")!

/// From `Platform/OpenCanopy/GuiApp.c` of OpenCore.
private let icons108 = [
    "Cursor", "Selected", "Selector", "SetDefault", "Left", "Right", "ShutDown", "Restart", "BtnFocus", "Password", "Dot", "Enter", "Lock", "HardDrive", "ExtHardDrive",
]
private let labels102 = ["EFIBoot", "Apple", "AppleRecv", "AppleTM", "Windows", "Other", "Tool", "ResetNVRAM", "Shell", "SIPEnabled", "SIPDisabled", "FirmwareSettings"]
private let goldenGate = "Image/Acidanthera/GoldenGate", chardonnay = "Image/Acidanthera/Chardonnay"

private func icons(_ set: String, _ names: [String] = icons108 + ["CapsLock"]) -> [String] { names.map { "\(set)/\($0).icns" } }
private func labels(_ kind: String, _ names: [String] = labels102 + ["NetworkBoot"]) -> [String] { names.map { "Label/\($0).\(kind)" } }
private func font(_ scale: String) -> [String] { ["Font/Font_\(scale).png", "Font/Font_\(scale).bin"] }
private func path(_ file: String) -> EFIPath { EFIPath("Resources/\(file)") }

private func config(
    mode: String? = "External", variant: String? = "Default", attributes: Int? = 17, scale: Int? = 0, drivers: [ConfigDeclarations.File] = [file("OpenCanopy.efi")]
) -> ConfigDeclarations {
    ConfigDeclarations(drivers: drivers, picker: .init(mode: mode, variant: variant, attributes: attributes, uiScale: scale))
}

@Suite("T10.4 The files that the graphical boot menu needs")
struct BootMenuNeedsTests {
    private func findings(
        _ files: [String], _ config: ConfigDeclarations = config(), openCore: OpenCoreVersion = v109, empty: [String] = []
    ) throws -> (problems: [Problem], warnings: [Warning]) {
        let digests = Dictionary(uniqueKeysWithValues: files.map { ("Resources/\($0)", empty.contains($0) ? FileDigest.emptyFile.description : "1") })
        return try #require(BootMenuNeeds(config)).findings(on: tree(digests), openCore: openCore)
    }

    private func missing(_ files: [String], _ openCore: OpenCoreVersion = v109) -> [Problem] { files.map(path).sorted().map { .missingBootMenuFile($0, needed: openCore) } }

    @Test("Without OpenCanopy or with another picker, nothing is needed")
    func notUsed() {
        #expect(BootMenuNeeds(config()) != nil)
        #expect(BootMenuNeeds(config(drivers: [file("Gui/opencanopy.EFI")])) != nil)
        for mode in ["Builtin", "Apple", nil] { #expect(BootMenuNeeds(config(mode: mode)) == nil) }
        #expect(BootMenuNeeds(config(drivers: [])) == nil)
        #expect(BootMenuNeeds(config(drivers: [file("OpenCanopy.efi", enabled: false)])) == nil)
    }

    @Test("With every file, nothing is reported, and the ones that can be left out are not missed")
    func complete() throws {
        let result = try findings(icons(goldenGate) + font("1x") + font("2x"))
        #expect(result.problems.isEmpty && result.warnings.isEmpty)
    }

    @Test("CapsLock is new in 1.0.9")
    func capsLock() throws {
        let files = icons(goldenGate, icons108) + font("1x") + font("2x")
        #expect(try findings(files).problems == missing(["\(goldenGate)/CapsLock.icns"]))
        for version in [v100, v108] { #expect(try findings(files, openCore: version).problems.isEmpty) }
    }

    @Test("Every single picture is needed", arguments: icons108 + ["CapsLock"])
    func picture(name: String) throws {
        let file = "\(goldenGate)/\(name).icns", all = icons(goldenGate) + font("1x") + font("2x")
        #expect(try findings(all.filter { $0 != file }).problems == missing([file]))
        #expect(try findings(all, empty: [file]).problems == missing([file]), "an empty file is no picture")
    }

    @Test("One size is enough if the app cannot know which one is used", arguments: [0, -1, nil, 7])
    func unknownScale(scale: Int?) throws {
        let one = try findings(icons(goldenGate) + font("1x"), config(scale: scale))
        #expect(one.problems.isEmpty)
        #expect(one.warnings == [.mayNeedBootMenuFiles(font("2x").sorted().map(path), openCore: v109)])
        #expect(try findings(icons(goldenGate) + ["Font/Font_1x.png", "Font/Font_2x.bin"], config(scale: scale)).problems.count == 1)
        #expect(try findings(icons(goldenGate), config(scale: scale)).problems == missing(font("1x").sorted()))
    }

    @Test("With a fixed size, only that one counts")
    func fixedScale() throws {
        let files = icons(goldenGate) + font("1x")
        let right = try findings(files, config(scale: 1)), wrong = try findings(files, config(scale: 2))
        #expect(right.problems.isEmpty && right.warnings.isEmpty)
        #expect(wrong.problems == missing(font("2x").sorted()))
        #expect(wrong.warnings.isEmpty)
    }

    @Test("Labels are needed only if PickerAttributes has the number 4", arguments: [(17, false), (21, true), (4, true), (0, false), (nil, false)] as [(Int?, Bool)])
    func labelsNeeded(attributes: Int?, isNeeded: Bool) throws {
        let result = try findings(icons(goldenGate) + font("1x"), config(attributes: attributes, scale: 1))
        #expect(result.problems == (isNeeded ? missing(labels("lbl").sorted()) : []))
    }

    @Test("NetworkBoot is new in 1.0.3")
    func networkBoot() throws {
        let files = icons(goldenGate) + font("1x") + labels("lbl", labels102), config = config(attributes: 21, scale: 1)
        #expect(try findings(files, config, openCore: v102).problems.isEmpty)
        #expect(try findings(files, config, openCore: v103).problems == missing(["Label/NetworkBoot.lbl"], v103))
    }

    @Test("Font and labels use the same size")
    func sameScale() throws {
        let problems = try findings(icons(goldenGate) + font("1x") + labels("l2x"), config(attributes: 21)).problems
        #expect(problems == missing(font("2x").sorted()), "the size that lacks less")
        let one = try findings(icons(goldenGate) + font("2x") + labels("l2x"), config(attributes: 21))
        #expect(one.problems.isEmpty)
        #expect(one.warnings == [.mayNeedBootMenuFiles((font("1x") + labels("lbl")).map(path).sorted(), openCore: v109)])
    }

    @Test("Auto uses one of two sets of pictures, and is also what OpenCore uses without the setting", arguments: ["Auto", nil])
    func auto(variant: String?) throws {
        let fonts = font("1x") + font("2x"), config = config(variant: variant)
        let one = try findings(icons(goldenGate) + fonts, config)
        #expect(one.problems.isEmpty)
        #expect(one.warnings == [.mayNeedBootMenuFiles(icons(chardonnay).map(path).sorted(), openCore: v109)])
        #expect(try findings(icons(goldenGate, icons108) + icons(chardonnay, ["Cursor"]) + fonts, config).problems == missing(["\(goldenGate)/CapsLock.icns"]))
        let both = try findings(icons(goldenGate) + icons(chardonnay) + fonts, config)
        #expect(both.problems.isEmpty && both.warnings.isEmpty)
    }

    @Test("Another set is a path in Image")
    func ownSet() throws {
        let fonts = font("1x") + font("2x")
        #expect(try findings(icons("Image/Vendor/Set") + fonts, config(variant: #"Vendor\Set"#)).problems.isEmpty)
        #expect(try findings(icons(goldenGate) + fonts, config(variant: #"Vendor\Set"#)).problems.count == 16)
    }

    @Test("What a newer OpenCore needs is not known")
    func newer() throws {
        let version = try #require(OpenCoreVersion("1.1.0")), result = try findings([], openCore: version)
        #expect(result.problems.isEmpty)
        #expect(result.warnings == [.bootMenuNotChecked(openCore: version)])
    }

    @Test("The texts name the files")
    func texts() {
        let problem = Problem.missingBootMenuFile(path("\(goldenGate)/CapsLock.icns"), needed: v109)
        #expect(problem.title == "OpenCanopy 1.0.9 needs CapsLock.icns")
        #expect(problem.fix == "It is neither on the EFI nor in your folder. Without it, the graphical boot menu does not load. Get it from OcBinaryData.")
        #expect(Warning.mayNeedBootMenuFiles(font("2x").map(path), openCore: v109).text
            == "OpenCanopy 1.0.9 may also need Font_2x.png and Font_2x.bin, depending on the Mac. Without them, its boot menu would not load.")
        #expect(Warning.mayNeedBootMenuFiles(icons(chardonnay).map(path), openCore: v109).text
            == "OpenCanopy 1.0.9 may also need 16 files in Resources/Image/Acidanthera/Chardonnay, such as Cursor.icns, depending on the Mac. Without them, its boot menu would not load.")
        #expect(Warning.mayNeedBootMenuFiles((font("1x") + labels("lbl")).map(path), openCore: v109).text
            == "OpenCanopy 1.0.9 may also need 15 files in Resources, such as Font_1x.png, depending on the Mac. Without them, its boot menu would not load.")
        #expect(Warning.bootMenuNotChecked(openCore: v109).text == "BaoEFI does not know yet which files the graphical boot menu of OpenCore 1.0.9 needs, so they were not checked.")
    }
}
