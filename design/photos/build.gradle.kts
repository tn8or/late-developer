// Develops the demo photos with the app's own rules: gradle -p design/photos run
plugins {
    kotlin("jvm") version "2.5.0"
    kotlin("plugin.serialization") version "2.5.0"
    application
}

val android = layout.projectDirectory.dir("../../android")

sourceSets.main {
    kotlin.setSrcDirs(listOf("src", android.dir("rules/src/main/kotlin"), android.dir("darkroom/src/main/kotlin")))
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
}

application { mainClass = "MainKt" }

tasks.named<JavaExec>("run") { workingDir = projectDir }
