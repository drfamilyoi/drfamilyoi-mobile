plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Requires google-services.json in this directory (android/app/) — added
    // when the Android app is registered in the Firebase console. The build
    // fails without that file once this plugin is applied.
    id("com.google.gms.google-services")
}

android {
    namespace = "com.drfamilyoi.drfamilyoi_mobile_pharmacist"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.drfamilyoi.drfamilyoi_mobile_pharmacist"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Debug keystore dùng chung cho cả nhóm, thay vì mỗi máy một cái.
        //
        // Đăng nhập Google dạng native chỉ chạy khi cặp package name + SHA-1
        // của bản build đã được đăng ký làm Android OAuth client trong project
        // Google Cloud. Google bắt cặp đó là duy nhất trên toàn hệ thống, nên
        // mỗi dev một debug keystore riêng nghĩa là chỉ một người đăng nhập
        // Google được. Một keystore dùng chung: đăng ký một lần, cả nhóm chạy.
        //
        // Mật khẩu ở đây đúng là mặc định công khai của Android debug keystore
        // — nó không bảo vệ gì cả, và keystore này chỉ ký bản debug.
        getByName("debug") {
            storeFile = file("../keystore/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            //
            // ponytail: bản release đang ký bằng debug key để `flutter run
            // --release` chạy được. TRẦN: khoá ký KHÔNG đổi được sau lần đầu
            // upload lên Play, nên phải có signingConfig release thật trước
            // khi phát hành — xem mục 8 trong
            // docs/superpowers/plans/2026-09-21-pharmacist-merge.md.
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
