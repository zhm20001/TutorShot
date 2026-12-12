// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TutorShot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TutorShotCore",
            targets: ["TutorShotCore"]
        ),
        .executable(
            name: "TutorShot",
            targets: ["TutorShotApp"]
        ),
        .executable(
            name: "tutorshot-cli",
            targets: ["TutorShotCLI"]
        )
    ],
    targets: [
        .target(
            name: "TutorShotCore",
            path: "Sources/TutorShotCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "TutorShotApp",
            dependencies: ["TutorShotCore"],
            path: "Sources/TutorShotApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "TutorShotCLI",
            dependencies: ["TutorShotCore"],
            path: "Sources/TutorShotCLI"
        ),
        .executableTarget(
            name: "TutorShotCoreTests",
            dependencies: ["TutorShotCore"],
            path: "Tests/TutorShotCoreTests"
        )
    ]
)
