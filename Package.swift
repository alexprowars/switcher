// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Switcher",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Switcher", targets: ["Switcher"])
    ],
    targets: [
        .executableTarget(
            name: "Switcher",
            path: "Sources/Switcher",
            exclude: ["Info.plist", "Resources.xcassets"],
            resources: [.process("Localization")]
        ),
        .testTarget(
            name: "SwitcherTests",
            dependencies: ["Switcher"],
            path: "Tests/SwitcherTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
