package com.ngabar.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

/**
 * 4x2 Frosted-Glass Full Split Prayer Schedule + Live Countdown Widget
 * (Supports Home Screen & Lock Screen / Standby).
 */
class QuranScheduleWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        QuranWidgetEngine.updateAllWidgets(context)
    }
}
