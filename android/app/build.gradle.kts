// ============================================================
//  build.gradle.kts
//  Dosya Yolu: android/app/build.gradle.kts
//
//  DÜZELTMELER:
//    1. multiDexEnabled = true eklendi.
//       shared_preferences + flutter_local_notifications + home_widget
//       + provider + timezone kombinasyonu 64K DEX method limitini
//       aşıyor. Multidex olmadan uygulama install sonrası açılmıyor
//       veya beyaz ekranda kalıyor (özellikle API 20 ve altında).
//    2. multidex bağımlılığı dependencies{} bloğuna eklendi.
//    3. Diğer tüm ayarlar orijinal haliyle korundu.
// ============================================================

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.flutter_application_1"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    defaultConfig {
        applicationId = "com.example.flutter_application_1"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // ──────────────────────────────────────────────────
        // DÜZELTME 1 — Multidex etkinleştirme
        //
        // Flutter + birden fazla plugin kullanılınca toplam
        // method sayısı 65.536'yı (64K) aşar. Bu durumda
        // Android DEX compiler hata verir veya uygulama
        // runtime'da açılmaz / beyaz ekranda kalır.
        //
        // API 21+ (Android 5.0+) cihazlarda native multidex
        // desteklenir. API 20 ve altı için aşağıdaki
        // androidx.multidex bağımlılığı da gereklidir.
        // ──────────────────────────────────────────────────
        multiDexEnabled = true
    }

    buildTypes {
        getByName("release") {
            // Beyaz ekranı çözen kritik eklemeler:
            isMinifyEnabled = false
            isShrinkResources = false
            
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Core library desugaring (Java 8+ API desteği için)
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // ──────────────────────────────────────────────────
    // DÜZELTME 2 — Multidex bağımlılığı
    //
    // API 20 ve altındaki cihazlar için zorunlu.
    // API 21+ cihazlarda zararı yoktur, sadece ignore edilir.
    // MainApplication.kt'de MultiDex.install() çağrısı
    // gerekmez — FlutterApplication bunu zaten halleder.
    // ──────────────────────────────────────────────────
    implementation("androidx.multidex:multidex:2.0.1")
}