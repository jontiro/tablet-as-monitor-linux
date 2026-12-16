plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "io.github.jontiro.tabletmonitor"
    compileSdk = 35

    defaultConfig {
        applicationId = "io.github.jontiro.tabletmonitor"
        // Android 11: needed for MediaFormat.KEY_LOW_LATENCY and WindowInsetsController.
        minSdk = 30
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

// No dependencies: the app only uses the Android platform APIs.
