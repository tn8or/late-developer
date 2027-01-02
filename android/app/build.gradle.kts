plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "dk.latedeveloper.app"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }   // the lowest that Compose accepts
    }

    defaultConfig {
        applicationId = "dk.latedeveloper.app"
        minSdk = 31   // the first version that says why it stopped a job
        targetSdk = 37
        // Google Play only takes a higher number than last time. Only the Google Play workflow sets it.
        versionCode = providers.gradleProperty("versionCode").getOrElse("1").toInt()
        versionName = "0.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        testInstrumentationRunnerArguments["listener"] = "dk.latedeveloper.photos.StandstillListener"
        // Where the anonymous statistics go. Empty is nowhere, so a debug build and the tests never send any.
        buildConfigField("String", "STATISTICS_ADDRESS", "\"\"")
        // Where an error goes when the user sends it.
        buildConfigField("String", "ERRORS_ADDRESS", "\"\"")
    }

    buildTypes {
        release {
            buildConfigField("String", "STATISTICS_ADDRESS", "\"https://latedeveloper.dk/statistics\"")
            buildConfigField("String", "ERRORS_ADDRESS", "\"https://latedeveloper.dk/error\"")
        }
        // For the internal test on Google Play, which refuses a debug build. Has the button for one more round, and never sends
        // statistics. It can send an error, which is what a test is for. The workflow signs it, see docs/google-play.md. It goes away together with the button (LATE-72).
        create("playtest") {
            initWith(getByName("release"))
            buildConfigField("String", "STATISTICS_ADDRESS", "\"\"")
            matchingFallbacks += "release"
        }
    }
    sourceSets.named("playtest") {
        kotlin.directories.add("src/debug/kotlin")
        res.directories.add("src/debug/res")
    }

    // The store screenshots show the app people get, without what is only for testing. Signed with the debug key, so it can be installed.
    if (providers.gradleProperty("storeScreenshots").isPresent) {
        testBuildType = "release"
        buildTypes.named("release") { signingConfig = signingConfigs.getByName("debug") }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Lets people choose the app's language in Android's own settings.
    androidResources { generateLocaleConfig = true }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    // The photos the tests draw are the same in both modules. The real ones are for the store screenshots.
    sourceSets.named("androidTest") {
        kotlin.directories.add("../photos/src/sharedTest/kotlin")
        assets.directories.add("../../design/photos/originals")
    }

    lint {
        warningsAsErrors = false
        abortOnError = true
    }
}

dependencies {
    implementation(project(":core"))
    implementation(project(":photos"))
    implementation(libs.coroutines.android)
    implementation(libs.androidx.core)
    implementation(libs.androidx.car)
    implementation(libs.androidx.activity.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test)
    androidTestImplementation(libs.exifinterface)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.rules)
    androidTestImplementation(libs.androidx.test.junit)
}

apply(from = "../gradle/nothing-reports-back.gradle.kts")
apply(from = "../gradle/licences.gradle.kts")
