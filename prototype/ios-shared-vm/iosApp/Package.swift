// swift-tools-version: 6.0
// ПРОТОТИП, на выброс. Тикет «Общая ViewModel на SwiftUI» (Yansubaev/Korno#25).
import PackageDescription

let package = Package(
    name: "KornoProto",
    platforms: [.iOS("17.0")],
    products: [.library(name: "KornoProto", targets: ["KornoProto"])],
    dependencies: [
        .package(url: "https://github.com/maplibre/maplibre-gl-native-distribution", exact: "7.1.0"),
    ],
    targets: [
        // Собирается: ../build.sh (build-framework.sh --module :shared --dynamic --xcframework)
        .binaryTarget(name: "Shared", path: "Frameworks/Shared.xcframework"),
        .target(name: "KornoProto", dependencies: [
            "Shared",
            .product(name: "MapLibre", package: "maplibre-gl-native-distribution"),
        ]),
    ]
)
