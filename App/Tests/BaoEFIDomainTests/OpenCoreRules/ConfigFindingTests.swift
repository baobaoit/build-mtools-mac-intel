import BaoEFIDomain
import Testing

@Suite("T9.1 Sections of config.plist")
struct ConfigSectionTests {
    @Test("ocvalidate gives only the innermost name, so all places with that name are found", arguments: [
        ("Generic", ["PlatformInfo → Generic"]),
        ("Drivers", ["UEFI → Drivers"]),
        ("Custom", ["Misc → Serial → Custom"]),
        ("Devices", ["PlatformInfo → Memory → Devices"]),
        ("Booter", ["Booter"]),
        ("Quirks", ["ACPI → Quirks", "Booter → Quirks", "Kernel → Quirks", "UEFI → Quirks"]),
        ("Add", ["ACPI → Add", "DeviceProperties → Add", "Kernel → Add", "NVRAM → Add"]),
        ("Patch", ["ACPI → Patch", "Booter → Patch", "Kernel → Patch"]),
        ("Delete", ["ACPI → Delete", "DeviceProperties → Delete", "NVRAM → Delete"]),
    ])
    func places(name: String, expected: [String]) {
        #expect(ConfigSection.places(named: name).map(\.description) == expected)
    }

    @Test("The top level has an empty path")
    func root() {
        #expect(ConfigSection.places(named: "root") == [ConfigSection()])
        #expect(ConfigSection().description == "Top level")
    }

    @Test("A name that is not known stands for itself")
    func unknown() {
        #expect(ConfigSection.places(named: "Foo") == [ConfigSection("Foo")])
    }
}

@Suite("T9.2 Missing and unused keys")
struct ConfigFindingTests {
    private let v107 = OpenCoreVersion("1.0.7")!, v109 = OpenCoreVersion("1.0.9")!
    private let hideVerbose = ConfigFinding.missingKey("HideVerbose", in: "Drivers")
    private let config = ConfigDeclarations(drivers: [
        .init(path: EFIPath("OpenRuntime.efi"), isEnabled: true, lacksHideVerbose: true),
        .init(path: EFIPath("OpenCanopy.efi"), isEnabled: true),
        .init(path: EFIPath("HfsPlus.efi"), isEnabled: false, lacksHideVerbose: true),
    ])

    private func only(_ findings: [ConfigFinding], openCore: OpenCoreVersion? = nil, config: ConfigDeclarations = ConfigDeclarations()) throws -> Problem {
        let problems = findings.problems(openCore: openCore ?? v109, config: config)
        #expect(problems.count == 1)
        return try #require(problems.first)
    }

    private func keys(_ problem: Problem) -> [MissingConfigKey] {
        if case .missingKeys(let keys, _) = problem { keys } else { [] }
    }

    @Test("A key that several drivers lack is one problem, which names them")
    func drivers() throws {
        let problem = try only([hideVerbose, hideVerbose], config: config)
        #expect(problem == .missingKeys([
            .init(name: "HideVerbose", places: [ConfigSection("UEFI", "Drivers")], defaultValue: "<false/>", drivers: [EFIPath("OpenRuntime.efi"), EFIPath("HfsPlus.efi")]),
        ], needed: v109))
        #expect(keys(problem).first?.xml == "<key>HideVerbose</key>\n<false/>")
        #expect(problem.title == "config.plist lacks a key that OpenCore 1.0.9 expects: HideVerbose")
        #expect(problem.fix == "This is the default of OpenCore. Add it to config.plist in your folder, then choose Reload.")
    }

    @Test("Without a driver that lacks it, the key is still reported")
    func noDriver() throws {
        let problem = try only([hideVerbose])
        #expect(keys(problem).map(\.name) == ["HideVerbose"])
        #expect(keys(problem).first?.drivers == [])
    }

    @Test("Several keys are one problem")
    func several() throws {
        let problem = try only([hideVerbose, .missingKey("SimpleTextInputEx", in: "AppleInput"), .missingKey("DeviceColors", in: "Generic")])
        #expect(problem.title == "config.plist lacks 3 keys that OpenCore 1.0.9 expects")
        #expect(problem.fix == "These are the defaults of OpenCore. Add them to config.plist in your folder, then choose Reload.")
        #expect(keys(problem).map(\.name) == ["HideVerbose", "SimpleTextInputEx", "DeviceColors"])
    }

    @Test("The defaults are the ones of OpenCore, and a known key has one place", arguments: [
        ("Unload", "UEFI", ConfigSection("UEFI"), "<array/>"),
        ("ClearTaskSwitchBit", "Quirks", ConfigSection("Booter", "Quirks"), "<false/>"),
        ("HideVerbose", "Drivers", ConfigSection("UEFI", "Drivers"), "<false/>"),
        ("DeviceColors", "Generic", ConfigSection("PlatformInfo", "Generic"), "<data></data>"),
        ("SimpleTextInputEx", "AppleInput", ConfigSection("UEFI", "AppleInput"), "<string>Disabled</string>"),
    ])
    func defaults(name: String, section: String, place: ConfigSection, value: String) throws {
        let problem = try only([.missingKey(name, in: section)])
        #expect(problem == .missingKeys([.init(name: name, places: [place], defaultValue: value)], needed: v109))
        #expect(keys(problem).first?.xml == "<key>\(name)</key>\n\(value)")
    }

    @Test("For a key that is not known, nothing is guessed")
    func unknown() throws {
        let problem = try only([.missingKey("Foo", in: "Quirks")])
        #expect(keys(problem) == [.init(name: "Foo", places: ["ACPI", "Booter", "Kernel", "UEFI"].map { ConfigSection($0, "Quirks") })])
        #expect(keys(problem).first?.xml == nil)
        #expect(problem.fix == "BaoEFI does not know its default. Look it up in Configuration.pdf of the OpenCore 1.0.9 download, add it to config.plist in your folder, then choose Reload.")
        // The name alone is not enough.
        #expect(keys(try only([.missingKey("HideVerbose", in: "Tools")])).first?.defaultValue == nil)
    }

    @Test("Keys with and without a known default")
    func mixed() throws {
        let problem = try only([hideVerbose, .missingKey("Foo", in: "Output")])
        #expect(problem.fix == "Add them to config.plist in your folder, then choose Reload. Look up the ones without a value in Configuration.pdf of the OpenCore 1.0.9 download.")
    }

    @Test("A whole section has too many values for a default")
    func sections() throws {
        let one = try only([.missingKey("Quirks", in: "Booter")])
        #expect(one == .missingSections([ConfigSection("Booter", "Quirks")], needed: v109))
        #expect(one.title == "config.plist lacks a section that OpenCore 1.0.9 expects: Booter → Quirks")
        #expect(one.fix == "Copy it from Sample.plist of the OpenCore 1.0.9 download, check every value in it, then choose Reload.")
        #expect(try only([.missingKey("NVRAM", in: "root")]) == .missingSections([ConfigSection("NVRAM")], needed: v109))
        let two = try only([.missingKey("NVRAM", in: "root"), .missingKey("Quirks", in: "Booter")])
        #expect(two.title == "config.plist lacks 2 sections that OpenCore 1.0.9 expects")
        #expect(two.fix == "Copy NVRAM and Booter → Quirks from Sample.plist of the OpenCore 1.0.9 download, check every value in them, then choose Reload.")
    }

    @Test("A key that this version does not have")
    func unused() throws {
        let problem = try only(Array(repeating: .unusedKey("HideVerbose", in: "Drivers"), count: 3), openCore: v107)
        #expect(problem == .unusedKeys([.init(name: "HideVerbose", places: [ConfigSection("UEFI", "Drivers")])], openCore: v107))
        #expect(problem.title == "config.plist has a key that OpenCore 1.0.7 does not use: HideVerbose")
        #expect(problem.fix == "UEFI → Drivers. Remove the key from config.plist in your folder, then choose Reload.")

        let two = try only([.unusedKey("Foo", in: "Quirks"), .unusedKey("Bar", in: "root")])
        #expect(two.title == "config.plist has 2 keys that OpenCore 1.0.9 does not use")
        #expect(two.fix == "Foo (ACPI → Quirks, Booter → Quirks, Kernel → Quirks or UEFI → Quirks) and Bar (Top level). Remove the keys from config.plist in your folder, then choose Reload.")
    }

    @Test("Anything else stays as ocvalidate says it, and nothing gets lost")
    func other() {
        let findings: [ConfigFinding] = [.other("Bad key"), .unusedKey("Foo", in: "Output"), .missingKey("NVRAM", in: "root"), hideVerbose, .other("Worse")]
        let problems = findings.problems(openCore: v109, config: config)
        #expect(problems.count == 5)
        #expect(problems.suffix(2) == [.ocvalidate("Bad key"), .ocvalidate("Worse")])
        #expect(findings.problems(openCore: v109, config: config) { .ocvalidateOnKept($0, .target) }.last == .ocvalidateOnKept("Worse", .target))
        #expect([ConfigFinding]().problems(openCore: v109, config: config).isEmpty)
    }
}
