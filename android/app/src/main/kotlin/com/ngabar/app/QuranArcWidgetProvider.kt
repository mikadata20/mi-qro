package com.ngabar.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent

/**
 * 4x2 Frosted-Glass Sun-Path Arc Prayer Countdown Widget
 * (Supports Home Screen & Lock Screen / Standby).
 */
class QuranArcWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        QuranWidgetEngine.updateAllWidgets(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            QuranWidgetEngine.ACTION_ROLLOVER_REFRESH,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED -> {
                QuranWidgetEngine.updateAllWidgets(context)
            }
        }
    }
}
