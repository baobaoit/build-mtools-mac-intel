// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EFISafe",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "EFISafeDomain"),
        .target(name: "EFISafeApplication", dependencies: ["EFISafeDomain"]),
        .target(name: "EFISafeInfrastructure", dependencies: ["EFISafeDomain", "EFISafeApplication"]),
        .target(name: "EFISafePresentation", dependencies: ["EFISafeDomain", "EFISafeApplication"]),
        .testTarget(name: "ArchitectureTests"),
        .testTarget(name: "EFISafeDomainTests", dependencies: ["EFISafeDomain"]),
        .testTarget(name: "EFISafeApplicationTests", dependencies: ["EFISafeDomain", "EFISafeApplication"]),
    ]
)
