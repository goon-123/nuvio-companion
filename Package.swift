// swift-tools-version:5.9
import PackageDescription

let settings: [SwiftSetting] = [.enableUpcomingFeature("BareSlashRegexLiterals")]

let package = Package(
    name: "CompanionKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "CompanionKit", targets: ["CompanionKit"])],
    targets: [
        .target(name: "CompanionKit", swiftSettings: settings),
        .testTarget(name: "CompanionKitTests", dependencies: ["CompanionKit"], swiftSettings: settings),
    ]
)
