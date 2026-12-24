// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BaoEFI",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "BaoEFIDomain"),
        .target(name: "BaoEFIApplication", dependencies: ["BaoEFIDomain"]),
        .target(name: "BaoEFIInfrastructure", dependencies: ["BaoEFIDomain", "BaoEFIApplication"]),
        .target(name: "BaoEFIPresentation", dependencies: ["BaoEFIDomain", "BaoEFIApplication"]),
        .testTarget(name: "ArchitectureTests"),
        .testTarget(name: "BaoEFIDomainTests", dependencies: ["BaoEFIDomain"]),
        .testTarget(name: "BaoEFIApplicationTests", dependencies: ["BaoEFIDomain", "BaoEFIApplication"]),
        .testTarget(name: "BaoEFIInfrastructureTests", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIInfrastructure"]),
    ]
)
