// swift-tools-version: 5.9
import Foundation
import PackageDescription

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "SmartPenInkStudio",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "InkStudioKit", targets: ["InkStudioKit"]),
        .executable(name: "ink-studio-diagnostic", targets: ["InkStudioDiagnostic"]),
        .executable(name: "smartpen-ink-studio", targets: ["InkStudio"]),
    ],
    targets: [
        .target(name: "InkStudioKit"),
        // Neo's SDK, copied with the small changes listed in Vendor/NISDK3/README.md.
        .target(name: "NISDK3", path: "Vendor/NISDK3/Classes",
                swiftSettings: [.unsafeFlags(["-suppress-warnings"])]),
        .target(name: "InkStudioNeo", dependencies: ["InkStudioKit", "NISDK3"]),
        .executableTarget(name: "InkStudioNeoChecks", dependencies: ["InkStudioNeo", "NISDK3"], path: "Checks/Neo"),
        .executableTarget(
            name: "InkStudioDiagnostic",
            dependencies: ["InkStudioKit"],
            linkerSettings: [.unsafeFlags([
                "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                "-Xlinker", "\(packageDirectory)/DiagnosticInfo.plist",
            ])]
        ),
        .executableTarget(name: "InkStudio", dependencies: ["InkStudioKit", "InkStudioNeo"]),
        .testTarget(name: "InkStudioKitTests", dependencies: ["InkStudioKit"]),
    ]
)
