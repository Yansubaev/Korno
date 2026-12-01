// ПРОТОТИП, на выброс. Отдельный билд, к основному Korno не подключён.
// Тикет: «Общая ViewModel на SwiftUI» (Yansubaev/Korno#25).
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "korno-proto-vm"
include(":shared")
