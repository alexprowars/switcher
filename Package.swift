// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Switcher",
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
            exclude: ["Info.plist", "Resources.xcassets"]
        ),
        .testTarget(
            name: "SwitcherTests",
            dependencies: ["Switcher"],
            path: "Tests/SwitcherTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
