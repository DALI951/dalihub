import java.util.Properties
import java.io.FileInputStream
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val isReleaseTaskRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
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
            val sf = keystoreProperties.getProperty("storeFile")?.trim()
            val sp = keystoreProperties.getProperty("storePassword")?.trim()
            val ka = keystoreProperties.getProperty("keyAlias")?.trim()
            val kp = keystoreProperties.getProperty("keyPassword")?.trim()

            if (!sf.isNullOrEmpty() && !sp.isNullOrEmpty() && !ka.isNullOrEmpty() && !kp.isNullOrEmpty()) {
                val resolved = file(sf)
                storeFile = if (resolved.exists()) resolved else rootProject.file(sf)
                storePassword = sp
                keyAlias = ka
                keyPassword = kp
            }
        }
    }

    buildTypes {
        release {
            val relCfg = signingConfigs.getByName("release")
            val jksFile = relCfg.storeFile
            if (isReleaseTaskRequested && (jksFile == null || !jksFile.exists())) {
                throw GradleException(
                    "Release signing is required! Missing valid android/key.properties or keystore file. " +
                        "Never fall back to debug signing for release APKs."
                )
            }
            if (jksFile != null && jksFile.exists()) {
                signingConfig = relCfg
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
