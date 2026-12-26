// swift-tools-version: 6.2
import PackageDescription

// The rules both apps share, in plain Swift. The Kotlin side is android/rules.
let package = Package(
    name: "LateDeveloperKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Rules", targets: ["Rules"])],
    targets: [
        .target(name: "Rules"),
        .testTarget(name: "RulesTests", dependencies: ["Rules"]),
    ]
)
