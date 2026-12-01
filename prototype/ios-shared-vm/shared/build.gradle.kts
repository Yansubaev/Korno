import java.net.URLClassLoader

plugins {
    kotlin("multiplatform")
    id("com.google.devtools.ksp")
    id("androidx.room3")
    id("co.touchlab.skie")
}

val skieLinker: Configuration by configurations.creating {
    isCanBeConsumed = false
    attributes.attribute(Attribute.of("co.touchlab.skie.kotlin.compiler.version", String::class.java), "2.4.20")
    attributes.attribute(org.gradle.api.attributes.Usage.USAGE_ATTRIBUTE, objects.named("java-runtime"))
}
dependencies { skieLinker("co.touchlab.skie:kotlin-compiler-linker-plugin:0.10.16") }
val skiePluginClasspath: Set<File> by lazy { skieLinker.resolve() }

kotlin {
    iosArm64 {
        binaries.framework {
            baseName = "Shared"
            isStatic = false
            export("co.touchlab.skie:runtime-kotlin:0.10.16") // на Mac это делает SKIE-плагин
            // ПРОТОТИП: SKIE на Linux выключен (hostIsMac), поэтому подключаем его компиляторный
            // плагин к линковке build-framework.sh руками.
            freeCompilerArgs += skiePluginClasspath.filterNot { it.name.startsWith("kotlin-stdlib") }.map { "-Xplugin=${it.absolutePath}" }
            freeCompilerArgs += listOf("-P", "plugin:co.touchlab.skie:skieBuildDirectory=${layout.buildDirectory.dir("skie-linux").get().asFile}")
        }
    }
    sourceSets {
        commonMain.dependencies {
            implementation("androidx.room3:room3-runtime:3.0.3")
            implementation("androidx.sqlite:sqlite-bundled:2.7.1")
            implementation("androidx.lifecycle:lifecycle-viewmodel:2.11.0")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
        }
        iosMain.dependencies {
            // То, что SKIE-плагин добавил бы сам на Mac.
            api("co.touchlab.skie:runtime-kotlin:0.10.16")
        }
    }
}

dependencies {
    add("kspIosArm64", "androidx.room3:room3-compiler:3.0.3")
}

room3 {
    schemaDirectory("$projectDir/schemas")
}

// ПРОТОТИП: что SKIE навешивает на задачу линковки (на Linux она не запускается).
tasks.register("dumpSkieLink") {
    doLast {
        val link = tasks.getByName("linkDebugFrameworkIosArm64") as org.jetbrains.kotlin.gradle.tasks.KotlinNativeLink
        println("CP " + link.compilerPluginClasspath?.files)
        println("OPTS " + link.compilerPluginOptions.arguments)
        println("FREE " + link.toolOptions.freeCompilerArgs.get())
        println("DEPS " + link.taskDependencies.getDependencies(link).map { it.name })
    }
}

// ПРОТОТИП: на Mac этот файл пишет CreateSkieConfigurationTask, на Linux SKIE выключен — пишем сами.
layout.buildDirectory.dir("skie-linux").get().asFile.run {
    // Каталоги — тем же кодом SKIE, что на Mac зовёт задача createSkieBuildDirectory.
    val loader = URLClassLoader(skiePluginClasspath.map { it.toURI().toURL() }.toTypedArray(), null)
    val dirs: Any = loader.loadClass("co.touchlab.skie.util.directory.SkieDirectories").getConstructor(File::class.java).newInstance(this)
    val build: Any = dirs.javaClass.getMethod("getBuildDirectory").invoke(dirs)
    build.javaClass.getMethod("createDirectories").invoke(build)
    resolve("configuration.json").writeText(
        """{"enabledConfigurationFlags":["Feature_CoroutinesInterop","Feature_FlowCombineConvertor",""" +
            """"Feature_FutureCombineExtension","Feature_SwiftUIObserving","Build_ParallelSwiftCompilation"]}""",
    )
}
