// The rules both apps share, in plain Kotlin. The Swift side is LateDeveloperKit.
plugins {
    kotlin("jvm")
    kotlin("plugin.serialization")
}

// 17, so the Android app can use it.
kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    testImplementation("junit:junit:4.13.2")
}

tasks.test {
    // The test data both apps check against (see shared-tests/README.md).
    val shared = layout.projectDirectory.dir("../../shared-tests")
    systemProperty("sharedTests", shared.asFile.absolutePath)
    inputs.dir(shared)
    // SHARED_TESTS_WRITE=1 fills in the colours marked "from": "kotlin".
    environment("SHARED_TESTS_WRITE", providers.environmentVariable("SHARED_TESTS_WRITE").getOrElse(""))
}
