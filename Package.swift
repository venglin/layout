// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Layout",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Layout",
            path: "Sources/Layout",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
