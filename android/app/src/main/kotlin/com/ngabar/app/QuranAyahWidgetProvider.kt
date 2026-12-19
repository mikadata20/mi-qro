package com.ngabar.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent

/**
 * 2x1 Resizable Frosted-Glass Daily Quran Ayah Card Widget
 * (Supports Home Screen & Lock Screen / Standby + 1-tap verse refresh).
 */
class QuranAyahWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        QuranWidgetEngine.updateAllWidgets(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == QuranWidgetEngine.ACTION_NEXT_AYAH) {
            QuranWidgetEngine.advanceAyah(context)
            QuranWidgetEngine.updateAllWidgets(context)
        }
    }
}
