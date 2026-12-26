import java.net.URI
import java.security.MessageDigest

// What :darkroom needs from Android: the photo library, the models, the previews and the album.
buildscript {
    // The Android plugin brings an older Kotlin of its own, which can't read what the other modules are built with.
    dependencies { classpath(libs.kotlin.gradle) }
}

plugins {
    alias(libs.plugins.android.library)
}

android {
    namespace = "dk.latedeveloper.photos"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        minSdk = 31
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Shared with the tests of :app.
    sourceSets.named("androidTest") { kotlin.directories.add("src/sharedTest/kotlin") }

    lint {
        abortOnError = true
    }
}

dependencies {
    api(project(":darkroom"))
    implementation(libs.coroutines.android)
    implementation(libs.exifinterface)
    implementation(libs.litert)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.rules)
    androidTestImplementation(libs.androidx.test.junit)
}

apply(from = "../gradle/nothing-reports-back.gradle.kts")

/** Puts the models in the app. Each is one exact file: another file under the same address fails the build. */
abstract class FetchModels : DefaultTask() {
    /** File name to "address sha256". */
    @get:Input abstract val models: MapProperty<String, String>
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun fetch() {
        for ((name, source) in models.get()) {
            val (address, expected) = source.split(" ")
            val file = folder.file("models/$name").get().asFile
            if (file.exists() && sha256(file.readBytes()) == expected) continue
            val bytes = URI(address).toURL().openStream().use { it.readBytes() }
            val actual = sha256(bytes)
            if (actual != expected) throw GradleException("$name is not the file we chose. Expected $expected, got $actual")
            file.parentFile.mkdirs()
            file.writeBytes(bytes)
        }
    }

    private fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}

// See MODELS.md.
val fetchModels = tasks.register<FetchModels>("fetchModels") {
    val from = "https://huggingface.co/litert-community"
    models.put("yunet.tflite", "$from/YuNet-Face-LiteRT/resolve/5f16f9a5d1dcbe483a441887c5df2a52d2ef41c3/yunet_fp16.tflite ced5f52bef6e76ad4a66d1055b2b404336ceafbae8eeac8fed6aa9c7b2e4d776")
    models.put("yolox.tflite", "$from/yolox-nano-litert/resolve/09eb8bb1879324b9d436979147662c35670efc88/yolox_nano.tflite 3a621c40141760da2435891093616e4d8cfa8748000c72ced4e536d694f970e4")
    models.put("nima.tflite", "$from/NIMA-LiteRT/resolve/15308061b353e9ef1de4c9d33b8f0fab0a7e350e/nima_aesthetic_fp16.tflite a5051a0fcced735682735e3e0fd58ee54c83ed664282a003f52235b3dbcb9320")
}

androidComponents {
    onVariants { it.sources.assets?.addGeneratedSourceDirectory(fetchModels, FetchModels::folder) }
}
