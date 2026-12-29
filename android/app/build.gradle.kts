
import java.io.FileInputStream
import java.util.Properties

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()

if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use {
        keystoreProperties.load(it)
    }
}

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.ffta"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.ffta"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                val requiredProperties = listOf(
                    "storePassword",
                    "keyPassword",
                    "keyAlias",
                    "storeFile",
                )

                val missingProperties = requiredProperties.filter {
                    keystoreProperties.getProperty(it).isNullOrBlank()
                }

                if (missingProperties.isNotEmpty()) {
                    throw GradleException(
                        "Missing release signing properties: " +
                            missingProperties.joinToString(", ")
                    )
                }

                val releaseKeystoreFile =
                    file(keystoreProperties.getProperty("storeFile"))

                if (!releaseKeystoreFile.isFile) {
                    throw GradleException(
                        "Release keystore does not exist: " +
                            releaseKeystoreFile.absolutePath
                    )
                }

                storePassword = keystoreProperties.getProperty("storePassword")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                storeFile = releaseKeystoreFile
            }
        }
    }

    buildTypes {
        release {
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

// A missing keystore should not block debug builds (including CI), but release
// artifacts must never silently build without the app's release signing key.
tasks.configureEach {
    if (name.contains("Release", ignoreCase = true)) {
        doFirst {
            if (!keystorePropertiesFile.exists()) {
                throw GradleException(
                    "Release signing is not configured. Create android/key.properties " +
                        "from android/key.properties.example and provide the release keystore."
                )
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget =
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
