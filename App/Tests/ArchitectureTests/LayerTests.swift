import Foundation
import Testing

/// Dependencies must always point towards the domain (docs/PLAN.md, section 3).
@Suite("Layers")
struct LayerTests {
    struct Layer: CustomTestStringConvertible {
        let module: String
        let mayImport: Set<String>
        var testDescription: String { module }
    }

    static let layers = [
        Layer(module: "BaoEFIDomain", mayImport: []),
        Layer(module: "BaoEFIApplication", mayImport: ["BaoEFIDomain"]),
        Layer(module: "BaoEFIInfrastructure", mayImport: [
            "BaoEFIDomain", "BaoEFIApplication", "Foundation", "FoundationNetworking", "Synchronization", "DiskArbitration",
        ]),
        Layer(module: "BaoEFIPresentation", mayImport: ["BaoEFIDomain", "BaoEFIApplication", "Observation"]),
        Layer(module: "BaoEFIViews", mayImport: [
            "BaoEFIDomain", "BaoEFIApplication", "BaoEFIPresentation", "Foundation", "SwiftUI", "UniformTypeIdentifiers",
        ]),
    ]

    @Test("Each layer imports only what it is allowed to", arguments: layers)
    func allowedImports(layer: Layer) throws {
        let forbidden = try importedModules(in: layer.module).subtracting(layer.mayImport)
        #expect(forbidden.isEmpty, "\(layer.module) must not import \(forbidden.sorted())")
    }

    private func importedModules(in module: String) throws -> Set<String> {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = package.appending(path: "Sources/\(module)")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        try #require(!files.isEmpty, "\(module) has no source files")

        var modules: Set<String> = []
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
                let words = line.split(separator: " ")
                if let index = words.firstIndex(of: "import"), index <= 1, index + 1 < words.count {
                    modules.insert(String(words[index + 1]))
                }
            }
        }
        return modules
    }
}
