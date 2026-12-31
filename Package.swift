// swift-tools-version: 5.9
import Foundation
import PackageDescription

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "SmartpenInkfolio",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "InkfolioKit", targets: ["InkfolioKit"]),
        .executable(name: "inkfolio-diagnostic", targets: ["InkfolioDiagnostic"]),
        .executable(name: "smartpen-inkfolio", targets: ["Inkfolio"]),
    ],
    targets: [
        .target(name: "InkfolioKit"),
        .executableTarget(
            name: "InkfolioDiagnostic",
            dependencies: ["InkfolioKit"],
            linkerSettings: [.unsafeFlags([
                "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                "-Xlinker", "\(packageDirectory)/DiagnosticInfo.plist",
            ])]
        ),
        .executableTarget(name: "Inkfolio", dependencies: ["InkfolioKit"]),
        .testTarget(name: "InkfolioKitTests", dependencies: ["InkfolioKit"]),
    ]
)
