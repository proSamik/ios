// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SubclipComposition",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SubclipComposition", targets: ["SubclipComposition"]),
        .executable(name: "native-render", targets: ["NativeRender"]),
    ],
    targets: [
        .target(name: "SubclipComposition"),
        .executableTarget(name: "NativeRender", dependencies: ["SubclipComposition"]),
        .testTarget(name: "SubclipCompositionTests", dependencies: ["SubclipComposition"]),
    ]
)
