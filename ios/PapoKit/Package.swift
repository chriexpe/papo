// swift-tools-version: 6.2
// Papo's iOS code that is not the app itself. PapoFFI and papo_ffiFFI hold files that
// scripts/papo-ios-bindings.sh generates; the rest is written by hand and also builds on Linux,
// where scripts/papo-ios-check.sh tests it against the real SDK.

import PackageDescription

let package = Package(
    name: "PapoKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "PapoModel", targets: ["PapoModel"])
    ],
    targets: [
        .systemLibrary(name: "papo_ffiFFI"),
        .target(
            name: "PapoFFI",
            dependencies: ["papo_ffiFFI"],
            // UniFFI 0.32.2's Swift does not compile in Swift 6 mode. Its types are still Sendable.
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("papo_ffi", .when(platforms: [.linux]))]
        ),
        .target(name: "PapoModel", dependencies: ["PapoFFI"]),
        .testTarget(name: "PapoModelTests", dependencies: ["PapoModel"]),
    ]
)
