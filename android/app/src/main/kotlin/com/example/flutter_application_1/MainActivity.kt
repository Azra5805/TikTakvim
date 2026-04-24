package com.example.flutter_application_1

// ============================================================
//  MainActivity.kt
//  Dosya Yolu: android/app/src/main/kotlin/com/example/flutter_application_1/MainActivity.kt
//
//  GÖREV:
//    Flutter tarafından gelen 'updateWidget' MethodChannel çağrısını
//    karşılar ve tüm TakvimWidget örneklerine
//    ACTION_APPWIDGET_UPDATE broadcast'i gönderir.
//
//  GÜNCELLEME (v2):
//    Widget Click Intent desteği: TakvimWidget.kt zaten
//    widget_container'a MainActivity'yi açan bir PendingIntent
//    bağlıyor. Bu Activity singleTop modda tanımlandığından
//    widget tıklaması mevcut instance'ı ön plana getirir.
//    onNewIntent() override'ı eklendi — widget'tan tekrar
//    açılmada Flutter engine yeniden başlatılmaz, doğru çalışır.
//
//  NEDEN GEREKLİ:
//    main.dart'ta renk/font değişince SharedPreferences'a yazılır,
//    ancak Android widget otomatik haberdar olmaz. Bu kanal sayesinde
//    ayar değişir değişmez widget anında yenilenir.
// ============================================================

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.example.flutter_application_1/widget"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidget" -> {
                        try {
                            triggerWidgetUpdate()
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("WIDGET_UPDATE_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Widget'tan veya dışarıdan uygulama tekrar açıldığında
     * (singleTop modda yeni bir instance açılmaz, onNewIntent tetiklenir).
     * Flutter engine sağlıklı kalmak için super çağrısı yeterli.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /**
     * Tüm TakvimWidget örneklerine ACTION_APPWIDGET_UPDATE broadcast'i gönderir.
     * Bu, onUpdate() callback'ini tetikler → widget SharedPreferences'tan
     * yeni renkleri okuyup kendini yeniler.
     */
    private fun triggerWidgetUpdate() {
        val manager = AppWidgetManager.getInstance(this)
        val component = ComponentName(this, TakvimWidget::class.java)
        val widgetIds = manager.getAppWidgetIds(component)

        if (widgetIds.isNotEmpty()) {
            val intent = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, widgetIds)
                setPackage(packageName)
            }
            sendBroadcast(intent)
        }
    }
}