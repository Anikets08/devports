// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Devports",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Devports", targets: ["Devports"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.1")
    ],
    targets: [
        .executableTarget(
            name: "Devports",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Devport",
            linkerSettings: [
                // bundle.sh puts Sparkle.framework here
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DevportTests",
            dependencies: ["Devports"],
            path: "Tests/DevportTests"
        )
    ]
)
