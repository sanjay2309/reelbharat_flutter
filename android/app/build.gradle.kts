import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing secrets live in android/key.properties (gitignored), never
// in this file. See https://flutter.dev/to/reference-keystore
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.reelbharat.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (and some Java 8+ libs).
        isCoreLibraryDesugaringEnabled = true
     }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    defaultConfig {
        applicationId = "com.reelbharat.app"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = 12
        versionName = "1.9"
    }

    buildTypes {
        getByName("release") {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                // Fresh clone / CI without key.properties: local release runs
                // still work, but the build is not uploadable to Play.
                println(
                    "WARNING: android/key.properties not found - release builds are " +
                        "signed with the DEBUG key and cannot be uploaded to Google Play."
                )
                signingConfigs.getByName("debug")
            }

            isMinifyEnabled = false // Usually false unless you use ProGuard/R8
            isShrinkResources = false

            // In Kotlin DSL, crunchPngs is accessed via this property:
            isCrunchPngs = true
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Keep in sync with AGP requirements; latest stable recommended.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // razorpay_flutter 1.4.x needs EventCallback (added in checkout 1.6.40+).
    // Pinning 1.6.39 broke GeneratedPluginRegistrant and stopped sqflite/video_player from loading.
    implementation("com.razorpay:checkout:1.6.41")
}

configurations.all {
    resolutionStrategy.eachDependency {
        if (requested.group == "com.razorpay" && requested.name == "checkout") {
            useVersion("1.6.41")
        }
    }
}
