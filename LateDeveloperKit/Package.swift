// swift-tools-version: 6.2
import PackageDescription

// The rules both apps share, in plain Swift. The Kotlin side is android/rules.
let package = Package(
    name: "LateDeveloperKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Rules", targets: ["Rules"])],
    targets: [
        // Fast in debug builds too. Drawing a photo takes about ten times as long without, and the simulator tests run out of time.
        .target(name: "Rules", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "RulesTests", dependencies: ["Rules"]),
    ]
)
