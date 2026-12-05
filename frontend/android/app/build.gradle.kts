import java.io.File
import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
var resolvedReleaseKeystoreFile: File? = null
val hasReleaseKeystore = if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    val storePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
    val alias = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
    val storePass = keystoreProperties.getProperty("storePassword")?.trim().orEmpty()
    val keyPass = keystoreProperties.getProperty("keyPassword")?.trim().orEmpty()
    if (storePath.isNotEmpty() && alias.isNotEmpty() && storePass.isNotEmpty() && keyPass.isNotEmpty()) {
        val candidate = file(storePath).takeIf { it.exists() }
            ?: rootProject.file(storePath).takeIf { it.exists() }
        resolvedReleaseKeystoreFile = candidate
        candidate != null
    } else {
        false
    }
} else {
    false
}
val allowDebugSigning = project.findProperty("allowDebugSigning")
    ?.toString()
    ?.trim()
    ?.let { it.isEmpty() || it.equals("true", ignoreCase = true) }
    ?: false

android {
    namespace = "com.carvigym.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    androidResources {
        // Strip unused 6.14 MB full accurate pose model (app uses the base stream model).
        ignoreAssetsPattern =
            "!*.svn:!.git:!.ds_store:!*.scc:.*:!CVS:!thumbs.db:!picasa.ini:!*~:!*pose_landmark_detector_full_f16_inf.tflite"
    }

    packaging {
        jniLibs {
            // Strip orphan x86/x86_64 plugin native libs that lack libflutter.so
            excludes += setOf("**/x86/**", "**/x86_64/**")
        }
    }

    defaultConfig {
        applicationId = "com.carvigym.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            // Ship ARM ABIs only: eliminates x86_64 UnsatisfiedLinkError mismatch and cuts ~11 MB.
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias").trim()
                keyPassword = keystoreProperties.getProperty("keyPassword").trim()
                storeFile = resolvedReleaseKeystoreFile!!
                storePassword = keystoreProperties.getProperty("storePassword").trim()
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            vcsInfo {
                include = false
            }
            signingConfig = when {
                hasReleaseKeystore -> signingConfigs.getByName("release")
                allowDebugSigning -> signingConfigs.getByName("debug")
                else -> null
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

gradle.taskGraph.whenReady {
    val wantsReleasePackage = allTasks.any { task ->
        val name = task.name
        name.contains("Release", ignoreCase = true) &&
            (name.startsWith("assemble") ||
                name.startsWith("package") ||
                name.startsWith("bundle") ||
                name.startsWith("sign"))
    }
    if (wantsReleasePackage && !hasReleaseKeystore && !allowDebugSigning) {
        throw GradleException(
            "Release signing failed: android/key.properties (with an existing keystore storeFile) " +
                "is required for release builds. Pass -PallowDebugSigning only for local unsigned/debug testing."
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
