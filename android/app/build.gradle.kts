import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.dali951.dalihub"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.dali951.dalihub"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val sf = keystoreProperties.getProperty("storeFile") ?: "dalihub-release.jks"
            val sp = keystoreProperties.getProperty("storePassword") ?: "dalihub2026"
            val ka = keystoreProperties.getProperty("keyAlias") ?: "dalihub"
            val kp = keystoreProperties.getProperty("keyPassword") ?: "dalihub2026"
            storeFile = file(sf)
            storePassword = sp
            keyAlias = ka
            keyPassword = kp
        }
    }

    buildTypes {
        release {
            val jksFile = signingConfigs.getByName("release").storeFile
            signingConfig = if (jksFile != null && jksFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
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
