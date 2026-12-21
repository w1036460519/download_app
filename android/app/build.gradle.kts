plugins {
    id("com.android.application")
    // Apply the Flutter Gradle plugin after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wanglianjiang.downloadApp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // 忽略以前同步到 jniLibs 的旧版引擎，避免同一 APK 包含两套库。
    packaging { jniLibs.excludes += setOf("**/download-android-*.so", "**/download-kernel-android-*.so") }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.wanglianjiang.downloadApp"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 与 Rust 构建使用的 NDK API 28 保持一致。
        minSdk = 28
        // Rust 引擎仅提供这两种 64 位 ABI，不向 32 位设备分发缺少引擎的 APK。
        ndk { abiFilters += setOf("arm64-v8a", "x86_64") }
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
