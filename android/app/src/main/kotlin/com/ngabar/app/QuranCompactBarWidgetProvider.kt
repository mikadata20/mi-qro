package com.ngabar.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

/**
 * 4x1 Compact Frosted-Glass Lock Screen / Standby Prayer Bar Widget.
 */
class QuranCompactBarWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        QuranWidgetEngine.updateAllWidgets(context)
    }
}
