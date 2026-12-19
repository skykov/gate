import com.android.build.api.variant.LibraryAndroidComponentsExtension

allprojects {
    repositories {
        google()
        // Flutter's engine artefacts (io.flutter:*_debug, flutter_embedding_*)
        // live on Flutter's own Maven repository. Maven Central only mirrors
        // them and answers 429 under CI bursts, which once left the Android
        // unit tests without a debug engine. Ask Flutter's repository first.
        maven("https://storage.googleapis.com/download.flutter.io")
        maven("https://maven-central.storage-download.googleapis.com/maven2")
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

subprojects {
    if (name == "jni") {
        pluginManager.withPlugin("com.android.library") {
            extensions.configure<LibraryAndroidComponentsExtension> {
                // The preferences JNI plugin inherits Flutter's older NDK by
                // default. Keep its native build on Gate's pinned toolchain.
                finalizeDsl {
                    it.ndkVersion = "29.0.14206865"
                    it.externalNativeBuild.cmake.version = "3.22.1"
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
