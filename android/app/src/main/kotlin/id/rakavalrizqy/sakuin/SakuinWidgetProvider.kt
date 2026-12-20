package id.rakavalrizqy.sakuin

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.widget.RemoteViews
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Calendar
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

class SakuinWidgetProvider : AppWidgetProvider() {
    companion object {
        const val PREFS_NAME = "sakuin_home_widget"
        const val KEY_SAFE_TEXT = "safe_text"
        const val KEY_DAYS_TEXT = "days_text"
        const val KEY_SUBTITLE = "subtitle"
        const val KEY_PERSONAL_BALANCE = "personal_balance"
        const val KEY_IS_OVER_LIMIT = "is_over_limit"
        const val KEY_SNAPSHOT_DAY_KEY = "snapshot_day_key"
        const val KEY_PERIOD_END_DAY_KEY = "period_end_day_key"
        const val KEY_PERIOD_START_DAY = "period_start_day"
        const val KEY_REMAINING_POOL = "remaining_pool"
        const val KEY_SOURCE_LABEL = "source_label"
        const val KEY_HIDE_BALANCES = "hide_balances"

        const val EXTRA_WIDGET_ACTION = "sakuin_widget_action"
        const val ACTION_QUICK_ADD = "quick_add"
        const val ACTION_MIDNIGHT_REFRESH = "id.rakavalrizqy.sakuin.WIDGET_MIDNIGHT_REFRESH"

        private const val REQ_MIDNIGHT_ALARM = 4199

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, SakuinWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                updateAppWidget(context, manager, id)
            }
            scheduleMidnightRefresh(context)
        }

        /**
         * Jadwalkan refresh otomatis tepat setelah tengah malam (00:00:05 waktu lokal)
         * agar widget layar utama langsung menyesuaikan angka jatah harian & sisa hari
         * saat ganti hari meskipun aplikasi Sakuin belum dibuka.
         */
        fun scheduleMidnightRefresh(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, SakuinWidgetProvider::class.java),
                )
                if (ids.isEmpty()) return

                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    ?: return
                val intent = Intent(context, SakuinWidgetProvider::class.java).apply {
                    action = ACTION_MIDNIGHT_REFRESH
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                val pending = PendingIntent.getBroadcast(context, REQ_MIDNIGHT_ALARM, intent, flags)

                val nextMidnight = Calendar.getInstance().apply {
                    add(Calendar.DAY_OF_YEAR, 1)
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 5)
                    set(Calendar.MILLISECOND, 0)
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC,
                        nextMidnight.timeInMillis,
                        pending,
                    )
                } else {
                    alarmManager.set(
                        AlarmManager.RTC,
                        nextMidnight.timeInMillis,
                        pending,
                    )
                }
            } catch (_: Throwable) {
                // Abaikan jika OEM membatasi alarm; fallback via DATE_CHANGED & updatePeriodMillis.
            }
        }

        fun cancelMidnightRefresh(context: Context) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                    ?: return
                val intent = Intent(context, SakuinWidgetProvider::class.java).apply {
                    action = ACTION_MIDNIGHT_REFRESH
                }
                val flags = PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                val pending = PendingIntent.getBroadcast(context, REQ_MIDNIGHT_ALARM, intent, flags)
                if (pending != null) {
                    alarmManager.cancel(pending)
                    pending.cancel()
                }
            } catch (_: Throwable) {
            }
        }

        private fun toDayKey(cal: Calendar): Int {
            val y = cal.get(Calendar.YEAR)
            val m = cal.get(Calendar.MONTH) + 1
            val d = cal.get(Calendar.DAY_OF_MONTH)
            return y * 10000 + m * 100 + d
        }

        private fun fromDayKey(dayKey: Int): Calendar {
            val y = dayKey / 10000
            val m = ((dayKey % 10000) / 100) - 1
            val d = dayKey % 100
            return Calendar.getInstance().apply {
                set(Calendar.YEAR, y)
                set(Calendar.MONTH, m)
                set(Calendar.DAY_OF_MONTH, d)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
        }

        private fun daysInMonth(year: Int, monthZeroBased: Int): Int {
            val c = Calendar.getInstance().apply {
                set(Calendar.YEAR, year)
                set(Calendar.MONTH, monthZeroBased)
                set(Calendar.DAY_OF_MONTH, 1)
            }
            return c.getActualMaximum(Calendar.DAY_OF_MONTH)
        }

        /**
         * Hitung tanggal akhir periode bulanan berdasarkan [periodStartDay] (1..28),
         * identik dengan `AppDateUtils.periodForDate` di Dart.
         */
        private fun computePeriodEndForDate(today: Calendar, periodStartDay: Int): Calendar {
            val startDay = periodStartDay.coerceIn(1, 28)
            val year = today.get(Calendar.YEAR)
            val month = today.get(Calendar.MONTH)
            val day = today.get(Calendar.DAY_OF_MONTH)

            val startCal = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (day >= startDay) {
                    set(Calendar.YEAR, year)
                    set(Calendar.MONTH, month)
                    set(Calendar.DAY_OF_MONTH, min(startDay, daysInMonth(year, month)))
                } else {
                    val prevMonth = month - 1
                    set(Calendar.YEAR, year)
                    set(Calendar.MONTH, prevMonth)
                    val pY = get(Calendar.YEAR)
                    val pM = get(Calendar.MONTH)
                    set(Calendar.DAY_OF_MONTH, min(startDay, daysInMonth(pY, pM)))
                }
            }

            // Akhir periode = sehari sebelum tanggal mulai bulan berikutnya
            val endCal = (startCal.clone() as Calendar).apply {
                add(Calendar.MONTH, 1)
                val nY = get(Calendar.YEAR)
                val nM = get(Calendar.MONTH)
                set(Calendar.DAY_OF_MONTH, min(startDay, daysInMonth(nY, nM)))
                add(Calendar.DAY_OF_MONTH, -1)
            }
            return endCal
        }

        private fun daysInclusive(start: Calendar, end: Calendar): Int {
            val diffMs = end.timeInMillis - start.timeInMillis
            val diffDays = Math.round(diffMs.toDouble() / 86_400_000.0).toInt()
            return max(1, diffDays + 1)
        }

        private fun formatRupiah(amount: Long): String {
            val symbols = DecimalFormatSymbols(Locale("id", "ID")).apply {
                groupingSeparator = '.'
                decimalSeparator = ','
            }
            val df = DecimalFormat("#,###", symbols)
            val sign = if (amount < 0) "-" else ""
            return "${sign}Rp ${df.format(abs(amount))}"
        }

        private fun formatCompactRupiah(amount: Long): String {
            val absVal = abs(amount)
            val sign = if (amount < 0) "-" else ""
            return when {
                absVal >= 1_000_000L -> {
                    val jt = absVal.toDouble() / 1_000_000.0
                    val s = String.format(Locale("id", "ID"), "%.1f", jt).replace(",0", "")
                    "${sign}Rp $s jt"
                }
                absVal >= 1_000L -> {
                    val rb = absVal.toDouble() / 1_000.0
                    val s = String.format(Locale("id", "ID"), "%.1f", rb).replace(",0", "")
                    "${sign}Rp $s rb"
                }
                else -> formatRupiah(amount)
            }
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            var safeText = prefs.getString(KEY_SAFE_TEXT, "Rp 0") ?: "Rp 0"
            var daysText = prefs.getString(KEY_DAYS_TEXT, "") ?: ""
            var subtitle = prefs.getString(
                KEY_SUBTITLE,
                "Buka Sakuin untuk sinkron data",
            ) ?: "Buka Sakuin untuk sinkron data"
            val personalText = prefs.getString(
                KEY_PERSONAL_BALANCE,
                "Saldo Pribadi: -",
            ) ?: "Saldo Pribadi: -"
            var isOverLimit = prefs.getBoolean(KEY_IS_OVER_LIMIT, false)

            // Jika hari sudah berganti sejak snapshot terakhir disimpan dari Flutter,
            // hitung ulang jatah aman hari ini secara lokal di Android tanpa perlu buka aplikasi!
            val snapshotDayKey = prefs.getInt(KEY_SNAPSHOT_DAY_KEY, 0)
            if (snapshotDayKey > 0) {
                val todayCal = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                val todayKey = toDayKey(todayCal)
                if (todayKey > snapshotDayKey) {
                    val hideBalances = prefs.getBoolean(KEY_HIDE_BALANCES, false)
                    val remainingPool = prefs.getLong(KEY_REMAINING_POOL, 0L)
                    val periodEndDayKey = prefs.getInt(KEY_PERIOD_END_DAY_KEY, 0)
                    val periodStartDay = prefs.getInt(KEY_PERIOD_START_DAY, 1)
                    val sourceLabel = prefs.getString(KEY_SOURCE_LABEL, "Pos Uang Harian")
                        ?: "Pos Uang Harian"

                    val effectiveEnd = if (periodEndDayKey >= todayKey) {
                        fromDayKey(periodEndDayKey)
                    } else {
                        computePeriodEndForDate(todayCal, periodStartDay)
                    }
                    val daysRemaining = daysInclusive(todayCal, effectiveEnd)
                    val dailyAllowance = if (remainingPool <= 0L) 0L else remainingPool / daysRemaining

                    daysText = "$daysRemaining hari lagi"
                    isOverLimit = false
                    if (hideBalances) {
                        safeText = "Rp ••••••"
                        subtitle = "$sourceLabel • Mode privat"
                    } else {
                        safeText = formatRupiah(dailyAllowance)
                        subtitle = "Jatah ${formatCompactRupiah(dailyAllowance)}/hari • $sourceLabel"
                    }
                }
            }

            val views = RemoteViews(context.packageName, R.layout.sakuin_home_widget)
            views.setTextViewText(R.id.widget_safe_amount, safeText)
            views.setTextColor(
                R.id.widget_safe_amount,
                Color.parseColor(if (isOverLimit) "#FB7185" else "#34D399"),
            )
            views.setTextViewText(R.id.widget_days_left, daysText)
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setTextViewText(R.id.widget_personal_balance, personalText)

            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

            // Ketuk kartu -> buka Sakuin
            val openIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            val openPending = PendingIntent.getActivity(context, 4101, openIntent, flags)
            views.setOnClickPendingIntent(R.id.widget_root, openPending)

            // Ketuk "+ Catat" -> langsung buka Sakuin + form Catat Transaksi
            val quickAddIntent = Intent(context, MainActivity::class.java).apply {
                action = "id.rakavalrizqy.sakuin.WIDGET_QUICK_ADD"
                putExtra(EXTRA_WIDGET_ACTION, ACTION_QUICK_ADD)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            val addPending = PendingIntent.getActivity(context, 4102, quickAddIntent, flags)
            views.setOnClickPendingIntent(R.id.widget_quick_add_btn, addPending)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        scheduleMidnightRefresh(context)
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        cancelMidnightRefresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_MIDNIGHT_REFRESH,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> updateAllWidgets(context)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
        scheduleMidnightRefresh(context)
    }
}
