package com.example.flutter_application_1

// ============================================================
//  MainApplication.kt
//  Dosya Yolu: android/app/src/main/kotlin/com/example/flutter_application_1/MainApplication.kt
//
//  NEDEN GEREKLİ:
//    AndroidManifest.xml'de android:name="${applicationName}" yerine
//    android:name=".MainApplication" kullandık. Bu placeholder bazı
//    build ortamlarında ve OEM launcher'larında (Casper, Reeder vb.)
//    resolve edilemeyerek beyaz ekrana / açılmamaya yol açıyor.
//
//    FlutterApplication'ı extend etmek Flutter embedding v2 için
//    resmi önerilen yaklaşımdır.
// ============================================================

import io.flutter.app.FlutterApplication

class MainApplication : FlutterApplication() {
    // Ekstra init gerekmez — FlutterApplication tüm bootstrap'i halleder.
    // İleride Firebase, WorkManager vb. eklenirse buraya init kodu gelebilir.
}