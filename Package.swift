// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MacZip",
    platforms: [.macOS(.v15)],
    targets: [
        // Eigene Deklarationen für die in macOS eingebaute libarchive (/usr/lib/libarchive.2.dylib).
        .target(name: "CArchive", path: "Sources/CArchive",
                linkerSettings: [.linkedLibrary("archive")]),
        .executableTarget(name: "MacZip", dependencies: ["CArchive"], path: "Sources/MacZip")
    ],
    swiftLanguageModes: [.v5]
)
