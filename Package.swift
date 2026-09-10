// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockPalette",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DockPalette", targets: ["DockPalette"])],
    targets: [
        .target(name: "DockPaletteCore"),
        .executableTarget(name: "DockPalette", dependencies: ["DockPaletteCore"]),
        .testTarget(name: "DockPaletteCoreTests", dependencies: ["DockPaletteCore"]),
        .testTarget(name: "DockPaletteTests", dependencies: ["DockPalette", "DockPaletteCore"])
    ],
    swiftLanguageModes: [.v5]
)
