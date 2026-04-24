package com.example.flutter_application_1

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.util.Log
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.*

class TakvimWidget : AppWidgetProvider() {

    companion object {
        private const val TAG = "TakvimWidget"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"

        // ACTION_TIME_TICK statik receiver'lara Android 8+ iletilmiyor.
        // Kendi özel action'ımızı AlarmManager ile dakikada bir tetikliyoruz.
        const val ACTION_MINUTE_TICK = "com.example.flutter_application_1.MINUTE_TICK"

        private const val KEY_BG   = "flutter.widget_bg"
        private const val KEY_AC   = "flutter.widget_ac"
        private const val KEY_TX   = "flutter.widget_tx"
        private const val KEY_FONT = "flutter.fontIndex"

        private const val DEF_BG: Int = 0xFFFFF0F5.toInt()
        private const val DEF_AC: Int = 0xFFE91E8C.toInt()
        private const val DEF_TX: Int = 0xFF5C2D44.toInt()

        private val CAL_IDS = intArrayOf(
            R.id.cal_0,  R.id.cal_1,  R.id.cal_2,  R.id.cal_3,  R.id.cal_4,  R.id.cal_5,  R.id.cal_6,
            R.id.cal_7,  R.id.cal_8,  R.id.cal_9,  R.id.cal_10, R.id.cal_11, R.id.cal_12, R.id.cal_13,
            R.id.cal_14, R.id.cal_15, R.id.cal_16, R.id.cal_17, R.id.cal_18, R.id.cal_19, R.id.cal_20,
            R.id.cal_21, R.id.cal_22, R.id.cal_23, R.id.cal_24, R.id.cal_25, R.id.cal_26, R.id.cal_27,
            R.id.cal_28, R.id.cal_29, R.id.cal_30, R.id.cal_31, R.id.cal_32, R.id.cal_33, R.id.cal_34,
            R.id.cal_35, R.id.cal_36, R.id.cal_37, R.id.cal_38, R.id.cal_39, R.id.cal_40, R.id.cal_41
        )

        private data class Theme(val bg: Int, val ac: Int, val tx: Int, val fontIndex: Int)

        private data class CalData(
            val dayNum: String,
            val monthYear: String,
            val dayName: String,
            val timeStr: String,
            val firstDayOfWeek: Int,
            val daysInMonth: Int,
            val todayOfMonth: Int
        )

        private fun readTheme(context: Context): Theme {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val bg        = prefs.getLong(KEY_BG,   DEF_BG.toLong()).toInt()
            val ac        = prefs.getLong(KEY_AC,   DEF_AC.toLong()).toInt()
            val tx        = prefs.getLong(KEY_TX,   DEF_TX.toLong()).toInt()
            val fontIndex = prefs.getLong(KEY_FONT, 2L).toInt()
            return Theme(
                bg        = if (bg == 0) DEF_BG else bg,
                ac        = if (ac == 0) DEF_AC else ac,
                tx        = if (tx == 0) DEF_TX else tx,
                fontIndex = fontIndex.coerceIn(0, 2)
            )
        }

        private fun buildCalData(): CalData {
            val cal   = Calendar.getInstance(Locale("tr", "TR"))
            val today = cal.get(Calendar.DAY_OF_MONTH)
            val now   = Calendar.getInstance()

            val monthFmt = SimpleDateFormat("MMMM yyyy", Locale("tr", "TR"))
            val dayFmt   = SimpleDateFormat("EEEE",      Locale("tr", "TR"))
            val timeFmt  = SimpleDateFormat("HH:mm",     Locale("tr", "TR"))

            val daysInMonth = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
            cal.set(Calendar.DAY_OF_MONTH, 1)
            var firstDay = cal.get(Calendar.DAY_OF_WEEK) - Calendar.MONDAY
            if (firstDay < 0) firstDay += 7

            return CalData(
                dayNum         = today.toString(),
                monthYear      = monthFmt.format(cal.time).uppercase(Locale("tr", "TR")),
                dayName        = dayFmt.format(now.time),
                timeStr        = timeFmt.format(now.time),
                firstDayOfWeek = firstDay,
                daysInMonth    = daysInMonth,
                todayOfMonth   = today
            )
        }

        private fun gridTextSp(fi: Int): Float  = if (fi == 0) 13f else if (fi == 1) 16f else 19f
        private fun dayNumSp(fi: Int): Float     = if (fi == 0) 36f else if (fi == 1) 44f else 52f
        private fun monthYearSp(fi: Int): Float  = if (fi == 0) 13f else if (fi == 1) 15f else 18f
        private fun dayNameSp(fi: Int): Float    = if (fi == 0) 11f else if (fi == 1) 13f else 15f
        private fun timeSp(fi: Int): Float       = if (fi == 0) 24f else if (fi == 1) 29f else 34f
        private fun weekHeaderSp(fi: Int): Float = if (fi == 0) 10f else if (fi == 1) 12f else 14f

        private fun contrastColor(bg: Int): Int {
            val lum = 0.2126 * (Color.red(bg) / 255.0) +
                      0.7152 * (Color.green(bg) / 255.0) +
                      0.0722 * (Color.blue(bg) / 255.0)
            return if (lum > 0.35) Color.BLACK else Color.WHITE
        }

        private fun buildLaunchPendingIntent(context: Context, widgetId: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("launched_from_widget", true)
            }
            return PendingIntent.getActivity(
                context, widgetId, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        // ─────────────────────────────────────────────────────────────────
        // AlarmManager: bir sonraki tam dakikada tetiklenecek alarmı kur.
        //
        // Neden setExactAndAllowWhileIdle?
        //   • setRepeating() → Android 6+ 1 dk aralığı garanti etmez, geciktirir.
        //   • setExact()     → Doze modunda (ekran kapalı) gecikir veya atlanır.
        //   • setExactAndAllowWhileIdle() → Doze'da bile tam zamanında çalışır.
        //     Saat widget'ı için bu şart.
        //
        // Zincirleme mantık: her tetiklenme sonunda yeni alarm kurulur →
        // sistem rebootta alarmları silse de BOOT_COMPLETED ile yeniden başlar.
        // ─────────────────────────────────────────────────────────────────
        fun scheduleNextMinuteAlarm(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

            val intent = Intent(context, TakvimWidget::class.java).apply {
                action = ACTION_MINUTE_TICK
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // Bir sonraki tam dakikayı hesapla (örn: 14:23:47 → 14:24:00.000)
            val now     = System.currentTimeMillis()
            val nextMin = ((now / 60_000L) + 1L) * 60_000L

            try {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC, nextMin, pendingIntent
                )
                Log.d(TAG, "Alarm kuruldu → ${java.util.Date(nextMin)}")
            } catch (e: SecurityException) {
                // SCHEDULE_EXACT_ALARM izni yoksa (nadiren) setWindow ile fallback
                alarmManager.setWindow(
                    AlarmManager.RTC, nextMin, 30_000L, pendingIntent
                )
                Log.w(TAG, "Fallback setWindow: ${e.message}")
            }
        }

        fun cancelMinuteAlarm(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, TakvimWidget::class.java).apply {
                action = ACTION_MINUTE_TICK
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pendingIntent)
            Log.d(TAG, "Dakika alarmı iptal edildi")
        }

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids     = manager.getAppWidgetIds(ComponentName(context, TakvimWidget::class.java))
            for (id in ids) updateAppWidget(context, manager, id)
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val theme = readTheme(context)
            val cal   = buildCalData()
            val views = RemoteViews(context.packageName, R.layout.widget_takvim)

            safeSetBg(views, R.id.widget_container, theme.bg)
            safeSetBg(views, R.id.view_divider,     theme.ac)

            safeSetText     (views, R.id.tv_day_num,    cal.dayNum)
            safeSetTextColor(views, R.id.tv_day_num,    theme.ac)
            safeSetTextSize (views, R.id.tv_day_num,    dayNumSp(theme.fontIndex))

            safeSetText     (views, R.id.tv_month_year, cal.monthYear)
            safeSetTextColor(views, R.id.tv_month_year, theme.tx)
            safeSetTextSize (views, R.id.tv_month_year, monthYearSp(theme.fontIndex))

            safeSetText     (views, R.id.tv_day_name,   cal.dayName)
            safeSetTextColor(views, R.id.tv_day_name,   theme.tx)
            safeSetTextSize (views, R.id.tv_day_name,   dayNameSp(theme.fontIndex))

            safeSetText     (views, R.id.tv_time,       cal.timeStr)
            safeSetTextColor(views, R.id.tv_time,       theme.ac)
            safeSetTextSize (views, R.id.tv_time,       timeSp(theme.fontIndex))

            val whIds = intArrayOf(R.id.th_0, R.id.th_1, R.id.th_2, R.id.th_3,
                                   R.id.th_4, R.id.th_5, R.id.th_6)
            for (id in whIds) {
                safeSetTextColor(views, id, theme.tx)
                safeSetTextSize (views, id, weekHeaderSp(theme.fontIndex))
            }

            val offset = cal.firstDayOfWeek
            val total  = cal.daysInMonth
            for (i in 0 until 42) {
                val cellId = CAL_IDS[i]
                val day    = i - offset + 1
                if (i < offset || day > total) {
                    safeSetText(views, cellId, "")
                    safeSetBg  (views, cellId, Color.TRANSPARENT)
                } else {
                    safeSetText    (views, cellId, day.toString())
                    safeSetTextSize(views, cellId, gridTextSp(theme.fontIndex))
                    if (day == cal.todayOfMonth) {
                        safeSetBg       (views, cellId, theme.ac)
                        safeSetTextColor(views, cellId, contrastColor(theme.ac))
                    } else {
                        safeSetBg       (views, cellId, Color.TRANSPARENT)
                        safeSetTextColor(views, cellId, theme.tx)
                    }
                }
            }

            views.setOnClickPendingIntent(
                R.id.widget_container,
                buildLaunchPendingIntent(context, appWidgetId)
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun safeSetText(v: RemoteViews, id: Int, t: String) {
            try { v.setTextViewText(id, t) } catch (_: Exception) {}
        }
        private fun safeSetTextColor(v: RemoteViews, id: Int, c: Int) {
            try { v.setTextColor(id, c) } catch (_: Exception) {}
        }
        private fun safeSetTextSize(v: RemoteViews, id: Int, s: Float) {
            try { v.setTextViewTextSize(id, android.util.TypedValue.COMPLEX_UNIT_SP, s) } catch (_: Exception) {}
        }
        private fun safeSetBg(v: RemoteViews, id: Int, c: Int) {
            try { v.setInt(id, "setBackgroundColor", c) } catch (_: Exception) {}
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) updateAppWidget(context, appWidgetManager, id)
        scheduleNextMinuteAlarm(context)
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        scheduleNextMinuteAlarm(context)
        Log.d(TAG, "onEnabled → alarm başlatıldı")
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        cancelMinuteAlarm(context)
        Log.d(TAG, "onDisabled → alarm durduruldu")
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_MINUTE_TICK -> {
                Log.d(TAG, "MINUTE_TICK → güncelleniyor")
                updateAllWidgets(context)
                scheduleNextMinuteAlarm(context)   // Zincirleme: bir sonraki dakika
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                Log.d(TAG, "${intent.action} → alarm yeniden kuruluyor")
                updateAllWidgets(context)
                scheduleNextMinuteAlarm(context)
            }
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED -> {
                updateAllWidgets(context)
                scheduleNextMinuteAlarm(context)
            }
        }
    }
}