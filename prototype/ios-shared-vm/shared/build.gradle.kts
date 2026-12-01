plugins {
    kotlin("multiplatform")
    id("com.google.devtools.ksp")
    id("androidx.room3")
}

kotlin {
    iosArm64 {
        binaries.framework {
            baseName = "Shared"
            isStatic = false
        }
    }
    sourceSets {
        commonMain.dependencies {
            implementation("androidx.room3:room3-runtime:3.0.3")
            implementation("androidx.sqlite:sqlite-bundled:2.7.1")
            implementation("androidx.lifecycle:lifecycle-viewmodel:2.11.0")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
        }
    }
}

dependencies {
    add("kspIosArm64", "androidx.room3:room3-compiler:3.0.3")
}

room3 {
    schemaDirectory("$projectDir/schemas")
}
