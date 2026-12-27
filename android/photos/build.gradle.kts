import java.io.IOException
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
        testInstrumentationRunnerArguments["listener"] = "dk.latedeveloper.photos.StandstillListener"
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

/** Puts files in the app that are too large for the repo. Each is one exact file: another file under the same address fails the build. */
abstract class FetchFiles : DefaultTask() {
    /** File name to "address sha256". */
    @get:Input abstract val files: MapProperty<String, String>
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun fetch() {
        for ((name, source) in files.get()) {
            val (address, expected) = source.split(" ")
            val file = folder.file(name).get().asFile
            if (file.exists() && sha256(file.readBytes()) == expected) continue
            val bytes = download(address)
            val actual = sha256(bytes)
            if (actual != expected) throw GradleException("$name is not the file we chose. Expected $expected, got $actual")
            file.parentFile.mkdirs()
            file.writeBytes(bytes)
        }
    }

    /** The servers are busy now and then, and that shouldn't fail the whole build. */
    private fun download(address: String): ByteArray {
        for (wait in listOf(5L, 20L, 60L)) {
            try {
                return read(address)
            } catch (e: IOException) {
                logger.warn("$e. Trying again in $wait seconds.")
                Thread.sleep(wait * 1000)
            }
        }
        return read(address)
    }

    private fun read(address: String) = URI(address).toURL().openStream().use { it.readBytes() }

    private fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}

// See MODELS.md.
val fetchModels = tasks.register<FetchFiles>("fetchModels") {
    val from = "https://huggingface.co/litert-community"
    files.put("models/yunet.tflite", "$from/YuNet-Face-LiteRT/resolve/5f16f9a5d1dcbe483a441887c5df2a52d2ef41c3/yunet_fp16.tflite ced5f52bef6e76ad4a66d1055b2b404336ceafbae8eeac8fed6aa9c7b2e4d776")
    files.put("models/yolox.tflite", "$from/yolox-nano-litert/resolve/09eb8bb1879324b9d436979147662c35670efc88/yolox_nano.tflite 3a621c40141760da2435891093616e4d8cfa8748000c72ced4e536d694f970e4")
    files.put("models/nima.tflite", "$from/NIMA-LiteRT/resolve/15308061b353e9ef1de4c9d33b8f0fab0a7e350e/nima_aesthetic_fp16.tflite a5051a0fcced735682735e3e0fd58ee54c83ed664282a003f52235b3dbcb9320")
    files.put("models/depth.tflite", "$from/depth-anything-v2-small/resolve/3bcf9458f0491af76e60346ab3cd2d2cd4bbc566/tflite/depth_anything_v2_small_wi8_afp32.tflite f74509422e4a9270a354b249a9193abdd4903354be63701262238a7f4b869611")
    files.put("models/sface.tflite", "https://huggingface.co/czrcbl/sface-mediapipe/resolve/e056d7a0a4d1bd017bea3544640af5b5404ae131/sface_embedder.tflite d4850159cacadd133d07a3200b858db8f22be490c3efecc5b4fd6de5c1e4b34e")
    // "models/who.tflite" is in src/main/assets, because we made it smaller ourselves.
}

// A portrait from NASA, in the public domain, and a cat, given to the public domain (CC0), to see that the models find them. Only in the test.
val fetchPortrait = tasks.register<FetchFiles>("fetchPortrait") {
    files.put("portrait.png", "https://raw.githubusercontent.com/scikit-image/scikit-image/v0.25.0/skimage/data/astronaut.png 88431cd9653ccd539741b555fb0a46b61558b301d4110412b5bc28b5e3ea6cb5")
    files.put("cat.png", "https://raw.githubusercontent.com/scikit-image/scikit-image/v0.25.0/skimage/data/chelsea.png 596aa1e7cb875eb79f437e310381d26b338a81c2da23439704a73c4651e8c4bb")
}

androidComponents {
    onVariants {
        it.sources.assets?.addGeneratedSourceDirectory(fetchModels, FetchFiles::folder)
        it.androidTest?.sources?.assets?.addGeneratedSourceDirectory(fetchPortrait, FetchFiles::folder)
    }
}
