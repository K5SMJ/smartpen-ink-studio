// swift-tools-version: 5.9
import Foundation
import PackageDescription

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "NeoLegacyKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "NeoLegacyKit", targets: ["NeoLegacyKit"]),
        .executable(name: "neo-legacy-diagnostic", targets: ["NeoLegacyDiagnostic"]),
        .executable(name: "neo-legacy-monitor", targets: ["NeoLegacyMonitor"]),
    ],
    targets: [
        .target(name: "NeoLegacyKit"),
        .executableTarget(
            name: "NeoLegacyDiagnostic",
            dependencies: ["NeoLegacyKit"],
            linkerSettings: [.unsafeFlags([
                "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                "-Xlinker", "\(packageDirectory)/DiagnosticInfo.plist",
            ])]
        ),
        .executableTarget(name: "NeoLegacyMonitor", dependencies: ["NeoLegacyKit"]),
        .testTarget(name: "NeoLegacyKitTests", dependencies: ["NeoLegacyKit"]),
    ]
)
