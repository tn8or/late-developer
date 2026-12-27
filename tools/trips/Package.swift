// swift-tools-version: 6.2
import PackageDescription

// A trial of new rules for trips and events. Not part of any app. See README.md.
let package = Package(
    name: "trips",
    platforms: [.macOS("27.0")],
    dependencies: [.package(path: "../../LateDeveloperKit")],
    targets: [.executableTarget(name: "trips", dependencies: [.product(name: "Rules", package: "LateDeveloperKit")])]
)
