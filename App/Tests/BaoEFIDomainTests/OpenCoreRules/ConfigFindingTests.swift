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
