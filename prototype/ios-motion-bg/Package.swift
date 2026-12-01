// swift-tools-version: 6.0
// СТЕНД, на выброс. Тикет «Проверка на iPhone: CoreMotion в фоне под геолокацией» (Yansubaev/Korno#31).
import PackageDescription

let package = Package(
    name: "MotionBg",
    platforms: [.iOS("17.0")],
    products: [.library(name: "MotionBg", targets: ["MotionBg"])],
    targets: [.target(name: "MotionBg", swiftSettings: [.swiftLanguageMode(.v5)])]
)
