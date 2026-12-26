pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        maven("https://maven-central.storage-download.googleapis.com/maven2/")   // a copy of Maven Central, which often answers GitHub's machines with 429
        mavenCentral()
        gradlePluginPortal()
    }
    // :rules names no versions, because it can also be built on its own.
    plugins {
        kotlin("jvm") version "2.5.0"
        kotlin("plugin.serialization") version "2.5.0"
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        maven("https://maven-central.storage-download.googleapis.com/maven2/")   // a copy of Maven Central, which often answers GitHub's machines with 429
        mavenCentral()
    }
}

rootProject.name = "LateDeveloper"
include(":app")
include(":core")
include(":rules")
include(":darkroom")
include(":photos")
