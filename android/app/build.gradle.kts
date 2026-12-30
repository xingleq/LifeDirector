plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.lifedirector.mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Keep the V0.5 trial installed during encrypted migration.
        applicationId = "app.lifedirector.journal"
        manifestPlaceholders["appLabel"] = "Life Director 手记"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("production") {
            storeFile = System.getenv("LD_SIGNING_STORE")?.let { file(it) }
            storeType = "PKCS12"
            storePassword = System.getenv("LD_SIGNING_PASSWORD")
            keyAlias = "lifedirector"
            keyPassword = storePassword
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "Life Director 开发"
        }
        release {
            proguardFiles("proguard-rules.pro")
            signingConfig = signingConfigs.getByName("production")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(!System.getenv("LD_SIGNING_STORE").isNullOrBlank() &&
            !System.getenv("LD_SIGNING_PASSWORD").isNullOrBlank()) {
            "Release signing is required. Run tool/release.ps1 with the original key."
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

dependencies {
    implementation(files("libs/vault.aar"))
    implementation("androidx.exifinterface:exifinterface:1.4.2")
}
