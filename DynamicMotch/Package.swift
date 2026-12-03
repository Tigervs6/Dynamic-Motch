// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DynamicMotch",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DynamicMotch",
            path: "Sources/DynamicMotch",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("EventKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("LocalAuthenticationEmbeddedUI"),
                .linkedFramework("Security"),
            ]
        )
    ]
)
