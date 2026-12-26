// Lets this module build and test on its own: gradle -p android/rules test
// Gradle ignores this file when the module is part of the Android project.
pluginManagement {
    repositories {
        // Google's mirror of Maven Central, which sometimes turns CI runners away.
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        kotlin("jvm") version "2.5.0"
        kotlin("plugin.serialization") version "2.5.0"
    }
}

dependencyResolutionManagement {
    repositories {
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
    }
}

rootProject.name = "rules"
