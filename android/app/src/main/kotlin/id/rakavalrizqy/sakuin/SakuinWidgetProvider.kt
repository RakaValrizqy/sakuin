package id.rakavalrizqy.sakuin

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.widget.RemoteViews

class SakuinWidgetProvider : AppWidgetProvider() {
    companion object {
        const val PREFS_NAME = "sakuin_home_widget"
        const val KEY_SAFE_TEXT = "safe_text"
        const val KEY_DAYS_TEXT = "days_text"
        const val KEY_SUBTITLE = "subtitle"
        const val KEY_PERSONAL_BALANCE = "personal_balance"
        const val KEY_IS_OVER_LIMIT = "is_over_limit"
        const val EXTRA_WIDGET_ACTION = "sakuin_widget_action"
        const val ACTION_QUICK_ADD = "quick_add"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, SakuinWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                updateAppWidget(context, manager, id)
            }
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val safeText = prefs.getString(KEY_SAFE_TEXT, "Rp 0") ?: "Rp 0"
            val daysText = prefs.getString(KEY_DAYS_TEXT, "") ?: ""
            val subtitle = prefs.getString(
                KEY_SUBTITLE,
                "Buka Sakuin untuk sinkron data",
            ) ?: "Buka Sakuin untuk sinkron data"
            val personalText = prefs.getString(
                KEY_PERSONAL_BALANCE,
                "Saldo Pribadi: -",
            ) ?: "Saldo Pribadi: -"
            val isOverLimit = prefs.getBoolean(KEY_IS_OVER_LIMIT, false)

            val views = RemoteViews(context.packageName, R.layout.sakuin_home_widget)
            views.setTextViewText(R.id.widget_safe_amount, safeText)
            views.setTextColor(
                R.id.widget_safe_amount,
                Color.parseColor(if (isOverLimit) "#F87171" else "#4ADE80"),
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

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }
}
