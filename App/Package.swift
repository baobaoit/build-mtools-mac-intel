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
        .target(name: "BaoEFITestSupport", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIPresentation"], path: "Tests/BaoEFITestSupport"),
        .testTarget(name: "BaoEFIApplicationTests", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFITestSupport"]),
        .testTarget(name: "BaoEFIPresentationTests", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIPresentation", "BaoEFITestSupport"]),
        .testTarget(name: "BaoEFIInfrastructureTests", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIInfrastructure"]),
    ]
)

// SwiftUI exists only on macOS. Everything else is also tested on Linux.
#if os(macOS)
package.targets += [
    .target(name: "BaoEFIViews", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIPresentation"]),
    .executableTarget(name: "BaoEFI", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIInfrastructure", "BaoEFIPresentation", "BaoEFIViews"]),
    .executableTarget(name: "BaoEFIScreens", dependencies: ["BaoEFIDomain", "BaoEFIApplication", "BaoEFIPresentation", "BaoEFIViews", "BaoEFITestSupport"]),
]
#endif
