// swift-tools-version: 6.2
import PackageDescription

// The rules both apps share, in plain Swift. The Kotlin side is android/rules.
let package = Package(
    name: "LateDeveloperKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Rules", targets: ["Rules"])],
    targets: [
        // Optimised in debug builds too. Without it, drawing a photo is about eight times slower,
        // and the app's own tests don't finish in time on a busy machine.
        .target(name: "Rules", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "RulesTests", dependencies: ["Rules"]),
    ]
)
