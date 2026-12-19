package com.ngabar.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.SystemClock
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.tan

/**
 * Shared native engine for all 4 Mi-Qro Home Screen & Lock Screen (Standby) widgets:
 *  1. Sun-Path Arc Countdown (4x2)
 *  2. Full Split Schedule + Live Countdown (4x2)
 *  3. Daily Quran Ayah Card (2x1 resizable)
 *  4. Compact Lock Screen / Standby Prayer Bar (4x1)
 *
 * Uses the exact same Kemenag solar geometry as Flutter's PrayerScheduleService
 * (-20 deg Fajr, -18 deg Isha, Shafi'i Asr, +2m ihtiyat) so widget times stay 100%
 * synchronized with the in-app schedule even offline or after device reboot.
 */
object QuranWidgetEngine {

    private const val PREFS_NAME = "mi_qro_quran_widgets_v1"
    private const val KEY_CITY_NAME = "city_name"
    private const val KEY_LAT = "lat"
    private const val KEY_LNG = "lng"
    private const val KEY_TZ = "tz"
    private const val KEY_IS_ID = "is_indonesian"
    private const val KEY_AYAH_OFFSET = "ayah_offset"

    const val ACTION_NEXT_AYAH = "com.ngabar.app.WIDGET_NEXT_AYAH"
    const val ACTION_ROLLOVER_REFRESH = "com.ngabar.app.WIDGET_ROLLOVER_REFRESH"

    private const val ROLLOVER_REQ_CODE = 88410

    data class WidgetConfig(
        val cityName: String,
        val latitude: Double,
        val longitude: Double,
        val timezoneHours: Double,
        val isIndonesian: Boolean
    )

    data class PrayerSlot(
        val index: Int, // 0=Subuh, 1=Dzuhur, 2=Ashar, 3=Maghrib, 4=Isya
        val nameId: String,
        val nameEn: String,
        val shortId: String,
        val shortEn: String,
        val epochMs: Long,
        val timeText: String
    ) {
        fun label(isId: Boolean): String = if (isId) nameId else nameEn
        fun shortLabel(isId: Boolean): String = if (isId) shortId else shortEn
    }

    data class PrayerSnapshot(
        val config: WidgetConfig,
        val slots: List<PrayerSlot>, // Always size 5
        val activeIndex: Int, // 0..4 currently elapsed prayer
        val nextIndex: Int, // 0..4 upcoming prayer
        val nextSlotEpochMs: Long,
        val nextSlotTimeText: String,
        val progressFraction: Float, // 0f..1f along the 5-node sun arc
        val shortDateLabel: String
    )

    data class DailyAyah(
        val reference: String,
        val arabic: String,
        val translationId: String,
        val translationEn: String
    )

    private val DAILY_AYAHS: List<DailyAyah> = listOf(
        DailyAyah(
            "Al-Baqarah 2:152",
            "فَٱذْكُرُونِىٓ أَذْكُرْكُمْ",
            "Ingatlah kepada-Ku, niscaya Aku ingat kepadamu.",
            "Remember Me; I will remember you."
        ),
        DailyAyah(
            "Asy-Syarh 94:5-6",
            "فَإِنَّ مَعَ ٱلْعُسْرِ يُسْرًا",
            "Sesungguhnya sesudah kesulitan itu ada kemudahan.",
            "Indeed, with hardship comes ease."
        ),
        DailyAyah(
            "Ar-Ra'd 13:28",
            "أَلَا بِذِكْرِ ٱللَّهِ تَطْمَئِنُّ ٱلْقُلُوبُ",
            "Ingatlah, hanya dengan mengingat Allah hati menjadi tenteram.",
            "Unquestionably, by the remembrance of Allah hearts are assured."
        ),
        DailyAyah(
            "Al-Baqarah 2:286",
            "لَا يُكَلِّفُ ٱللَّهُ نَفْسًا إِلَّا وُسْعَهَا",
            "Allah tidak membebani seseorang melainkan sesuai kesanggupannya.",
            "Allah does not burden a soul beyond what it can bear."
        ),
        DailyAyah(
            "At-Talaq 65:3",
            "وَمَن يَتَوَكَّلْ عَلَى ٱللَّهِ فَهُوَ حَسْبُهُۥ",
            "Barang siapa bertawakal kepada Allah, niscaya Allah mencukupkannya.",
            "Whoever relies upon Allah — then He is sufficient for him."
        ),
        DailyAyah(
            "Ibrahim 14:7",
            "لَئِن شَكَرْتُمْ لَأَزِيدَنَّكُمْ",
            "Sesungguhnya jika kamu bersyukur, niscaya Aku tambah nikmat kepadamu.",
            "If you are grateful, I will surely increase you in favor."
        ),
        DailyAyah(
            "Al-Baqarah 2:186",
            "فَإِنِّى قَرِيبٌ ۖ أُجِيبُ دَعْوَةَ ٱلدَّاعِ",
            "Sesungguhnya Aku dekat; Aku mengabulkan doa orang yang berdoa.",
            "Indeed, I am near. I respond to the call of the supplicant."
        ),
        DailyAyah(
            "Al-Ankabut 29:45",
            "إِنَّ ٱلصَّلَوٰةَ تَنْهَىٰ عَنِ ٱلْفَحْشَآءِ وَٱلْمُنكَرِ",
            "Sesungguhnya sholat itu mencegah dari perbuatan keji dan mungkar.",
            "Indeed, prayer prohibits immorality and wrongdoing."
        ),
        DailyAyah(
            "Ad-Duha 93:4",
            "وَلَلْـَٔاخِرَةُ خَيْرٌ لَّكَ مِنَ ٱلْأُولَىٰ",
            "Dan sungguh, yang kemudian itu lebih baik bagimu daripada yang permulaan.",
            "And the Hereafter is better for you than the first life."
        ),
        DailyAyah(
            "Ali 'Imran 3:139",
            "وَلَا تَهِنُوا۟ وَلَا تَحْزَنُوا۟",
            "Janganlah kamu bersikap lemah dan janganlah pula bersedih hati.",
            "Do not weaken and do not grieve."
        ),
        DailyAyah(
            "Az-Zumar 39:53",
            "لَا تَقْنَطُوا۟ مِن رَّحْمَةِ ٱللَّهِ",
            "Janganlah kamu berputus asa dari rahmat Allah.",
            "Do not despair of the mercy of Allah."
        ),
        DailyAyah(
            "Al-Baqarah 2:153",
            "إِنَّ ٱللَّهَ مَعَ ٱلصَّـٰبِرِينَ",
            "Sesungguhnya Allah beserta orang-orang yang sabar.",
            "Indeed, Allah is with the patient."
        ),
        DailyAyah(
            "At-Tawbah 9:40",
            "لَا تَحْزَنْ إِنَّ ٱللَّهَ مَعَنَا",
            "Janganlah engkau bersedih, sesungguhnya Allah bersama kita.",
            "Do not grieve; indeed Allah is with us."
        ),
        DailyAyah(
            "Al-Qamar 54:17",
            "وَلَقَدْ يَسَّرْنَا ٱلْقُرْءَانَ لِلذِّكْرِ",
            "Sungguh, telah Kami mudahkan Al-Qur'an untuk pelajaran.",
            "And We have certainly made the Quran easy for remembrance."
        ),
        DailyAyah(
            "Ta-Ha 20:114",
            "رَّبِّ زِدْنِى عِلْمًا",
            "Ya Tuhanku, tambahkanlah kepadaku ilmu pengetahuan.",
            "My Lord, increase me in knowledge."
        ),
        DailyAyah(
            "Al-Isra' 17:78",
            "إِنَّ قُرْءَانَ ٱلْفَجْرِ كَانَ مَشْهُودًا",
            "Sesungguhnya sholat Subuh itu disaksikan oleh para malaikat.",
            "Indeed, the recitation of dawn is ever witnessed."
        ),
        DailyAyah(
            "Al-Muzzammil 73:4",
            "وَرَتِّلِ ٱلْقُرْءَانَ تَرْتِيلًا",
            "Dan bacalah Al-Qur'an itu dengan perlahan-lahan (tartil).",
            "And recite the Quran with measured recitation."
        ),
        DailyAyah(
            "Al-Baqarah 2:201",
            "رَبَّنَآ ءَاتِنَا فِى ٱلدُّنْيَا حَسَنَةً",
            "Ya Tuhan kami, berilah kami kebaikan di dunia dan kebaikan di akhirat.",
            "Our Lord, give us in this world good and in the Hereafter good."
        ),
        DailyAyah(
            "Ar-Rahman 55:13",
            "فَبِأَىِّ ءَالَآءِ رَبِّكُمَا تُكَذِّبَانِ",
            "Maka nikmat Tuhanmu yang manakah yang kamu dustakan?",
            "So which of the favors of your Lord would you deny?"
        ),
        DailyAyah(
            "Al-Anbiya 21:87",
            "لَآ إِلَـٰهَ إِلَّآ أَنتَ سُبْحَـٰنَكَ",
            "Tidak ada tuhan selain Engkau, Mahasuci Engkau.",
            "There is no deity except You; exalted are You."
        ),
        DailyAyah(
            "Ghafir 40:60",
            "ٱدْعُونِىٓ أَسْتَجِبْ لَكُمْ",
            "Berdoalah kepada-Ku, niscaya akan Aku perkenankan bagimu.",
            "Call upon Me; I will respond to you."
        ),
        DailyAyah(
            "Al-Hasyr 59:18",
            "وَلْتَنظُرْ نَفْسٌ مَّا قَدَّمَتْ لِغَدٍ",
            "Hendaklah setiap orang memperhatikan apa yang telah diperbuatnya untuk esok.",
            "Let every soul look to what it has put forth for tomorrow."
        ),
        DailyAyah(
            "Al-Fatihah 1:5",
            "إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ",
            "Hanya kepada Engkaulah kami menyembah dan hanya kepada Engkaulah kami mohon pertolongan.",
            "It is You we worship and You we ask for help."
        ),
        DailyAyah(
            "Al-Hadid 57:4",
            "وَهُوَ مَعَكُمْ أَيْنَ مَا كُنتُمْ",
            "Dan Dia bersama kamu di mana saja kamu berada.",
            "And He is with you wherever you are."
        ),
        DailyAyah(
            "As-Sajdah 32:16",
            "يَدْعُونَ رَبَّهُمْ خَوْفًا وَطَمَعًا",
            "Mereka berdoa kepada Tuhannya dengan rasa takut dan penuh harap.",
            "They supplicate their Lord in fear and aspiration."
        ),
        DailyAyah(
            "Al-Furqan 25:74",
            "هَبْ لَنَا مِنْ أَزْوَٰجِنَا وَذُرِّيَّـٰتِنَا قُرَّةَ أَعْيُنٍ",
            "Anugerahkanlah kepada kami pasangan dan keturunan sebagai penyejuk mata.",
            "Grant us from our spouses and offspring comfort to our eyes."
        ),
        DailyAyah(
            "Luqman 31:17",
            "وَأَقِمِ ٱلصَّلَوٰةَ وَٱصْبِرْ عَلَىٰ مَآ أَصَابَكَ",
            "Dirikanlah sholat dan bersabarlah terhadap apa yang menimpamu.",
            "Establish prayer and be patient over what befalls you."
        ),
        DailyAyah(
            "Al-Asr 103:2-3",
            "إِلَّا ٱلَّذِينَ ءَامَنُوا۟ وَعَمِلُوا۟ ٱلصَّـٰلِحَـٰتِ",
            "Kecuali orang-orang yang beriman dan mengerjakan kebajikan.",
            "Except for those who have believed and done righteous deeds."
        ),
        DailyAyah(
            "Al-Anfal 8:46",
            "وَٱصْبِرُوٓا۟ ۚ إِنَّ ٱللَّهَ مَعَ ٱلصَّـٰبِرِينَ",
            "Dan bersabarlah; sungguh Allah beserta orang-orang sabar.",
            "And be patient. Indeed, Allah is with the patient."
        ),
        DailyAyah(
            "Al-Ahzab 33:41",
            "ٱذْكُرُوا۟ ٱللَّهَ ذِكْرًا كَثِيرًا",
            "Berzikirlah kepada Allah dengan zikir yang sebanyak-banyaknya.",
            "Remember Allah with much remembrance."
        )
    )

    fun saveConfig(
        context: Context,
        cityName: String,
        latitude: Double,
        longitude: Double,
        timezoneHours: Double,
        isIndonesian: Boolean
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_CITY_NAME, cityName.ifBlank { "Jakarta" })
            .putLong(KEY_LAT, java.lang.Double.doubleToRawLongBits(latitude))
            .putLong(KEY_LNG, java.lang.Double.doubleToRawLongBits(longitude))
            .putLong(KEY_TZ, java.lang.Double.doubleToRawLongBits(timezoneHours))
            .putBoolean(KEY_IS_ID, isIndonesian)
            .apply()
    }

    fun loadConfig(context: Context): WidgetConfig {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val city = prefs.getString(KEY_CITY_NAME, null) ?: "Jakarta"
        val defaultLat = java.lang.Double.doubleToRawLongBits(-6.2088)
        val defaultLng = java.lang.Double.doubleToRawLongBits(106.8456)
        val defaultTz = java.lang.Double.doubleToRawLongBits(
            TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 3_600_000.0
        )
        val lat = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_LAT, defaultLat))
        val lng = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_LNG, defaultLng))
        val tz = java.lang.Double.longBitsToDouble(prefs.getLong(KEY_TZ, defaultTz))
        val isId = prefs.getBoolean(KEY_IS_ID, true)
        return WidgetConfig(city, lat, lng, tz, isId)
    }

    fun advanceAyah(context: Context): DailyAyah {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val nextOffset = (prefs.getInt(KEY_AYAH_OFFSET, 0) + 1) % DAILY_AYAHS.size
        prefs.edit().putInt(KEY_AYAH_OFFSET, nextOffset).apply()
        return currentAyah(context)
    }

    fun currentAyah(context: Context): DailyAyah {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val offset = prefs.getInt(KEY_AYAH_OFFSET, 0)
        // Day-of-year starts at Al-Baqarah 2:152 on offset 0 by rotating daily
        val cal = Calendar.getInstance()
        val dayIndex = (cal.get(Calendar.DAY_OF_YEAR) - 1).coerceAtLeast(0)
        val idx = ((dayIndex + offset) % DAILY_AYAHS.size + DAILY_AYAHS.size) % DAILY_AYAHS.size
        return DAILY_AYAHS[idx]
    }

    /** Updates all active instances of all 4 Mi-Qro widgets & arms next rollover alarm. */
    fun updateAllWidgets(context: Context) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext)
        val snapshot = computeSnapshot(appContext)

        val arcIds = manager.getAppWidgetIds(ComponentName(appContext, QuranArcWidgetProvider::class.java))
        for (id in arcIds) {
            manager.updateAppWidget(id, buildArcViews(appContext, snapshot))
        }

        val schedIds = manager.getAppWidgetIds(ComponentName(appContext, QuranScheduleWidgetProvider::class.java))
        for (id in schedIds) {
            manager.updateAppWidget(id, buildScheduleViews(appContext, snapshot))
        }

        val ayahIds = manager.getAppWidgetIds(ComponentName(appContext, QuranAyahWidgetProvider::class.java))
        for (id in ayahIds) {
            manager.updateAppWidget(id, buildAyahViews(appContext, snapshot.config.isIndonesian))
        }

        val barIds = manager.getAppWidgetIds(ComponentName(appContext, QuranCompactBarWidgetProvider::class.java))
        for (id in barIds) {
            manager.updateAppWidget(id, buildCompactBarViews(appContext, snapshot))
        }

        if (arcIds.isNotEmpty() || schedIds.isNotEmpty() || barIds.isNotEmpty()) {
            scheduleNextRollover(appContext, snapshot.nextSlotEpochMs)
        }
    }

    fun canPinWidgets(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            AppWidgetManager.getInstance(context).isRequestPinAppWidgetSupported
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * Triggers Android 8+ native "Add to Home Screen" pin prompt for the requested widget type.
     * Types: "arc", "schedule", "ayah", "compact_bar".
     */
    fun requestPinWidget(context: Context, widgetType: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false

        val providerClass = when (widgetType) {
            "arc" -> QuranArcWidgetProvider::class.java
            "schedule" -> QuranScheduleWidgetProvider::class.java
            "ayah" -> QuranAyahWidgetProvider::class.java
            "compact_bar" -> QuranCompactBarWidgetProvider::class.java
            else -> QuranArcWidgetProvider::class.java
        }

        return try {
            val component = ComponentName(context, providerClass)
            manager.requestPinAppWidget(component, null, null)
        } catch (_: Throwable) {
            false
        }
    }

    // ──────────────────────────────────────────────────────────────────────────
    // RemoteViews Builders
    // ──────────────────────────────────────────────────────────────────────────

    fun buildArcViews(context: Context, snapshot: PrayerSnapshot): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_quran_arc)
        val isId = snapshot.config.isIndonesian
        val nextSlot = snapshot.slots[snapshot.nextIndex]

        views.setTextViewText(R.id.widget_arc_city, snapshot.config.cityName)
        val prefix = if (isId) "${nextSlot.label(true)} dalam  " else "${nextSlot.label(false)} in  "
        views.setTextViewText(R.id.widget_arc_next_label, prefix)

        applyCountdownChronometer(views, R.id.widget_arc_chronometer, snapshot.nextSlotEpochMs)

        val arcBitmap = renderSunArcBitmap(snapshot)
        views.setImageViewBitmap(R.id.widget_arc_canvas, arcBitmap)

        views.setOnClickPendingIntent(R.id.widget_root, createOpenAppIntent(context, 101))
        return views
    }

    fun buildScheduleViews(context: Context, snapshot: PrayerSnapshot): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_quran_schedule)
        val isId = snapshot.config.isIndonesian
        val nextSlot = snapshot.slots[snapshot.nextIndex]

        views.setTextViewText(R.id.widget_sched_next_name, nextSlot.label(isId))
        views.setTextViewText(R.id.widget_sched_next_time, snapshot.nextSlotTimeText)
        views.setTextViewText(
            R.id.widget_sched_city_date,
            "${snapshot.config.cityName} • ${snapshot.shortDateLabel}"
        )
        applyCountdownChronometer(views, R.id.widget_sched_chronometer, snapshot.nextSlotEpochMs)

        val rowIds = intArrayOf(
            R.id.widget_row_subuh,
            R.id.widget_row_dzuhur,
            R.id.widget_row_ashar,
            R.id.widget_row_maghrib,
            R.id.widget_row_isya
        )
        val lblIds = intArrayOf(
            R.id.widget_lbl_subuh,
            R.id.widget_lbl_dzuhur,
            R.id.widget_lbl_ashar,
            R.id.widget_lbl_maghrib,
            R.id.widget_lbl_isya
        )
        val timeIds = intArrayOf(
            R.id.widget_time_subuh,
            R.id.widget_time_dzuhur,
            R.id.widget_time_ashar,
            R.id.widget_time_maghrib,
            R.id.widget_time_isya
        )

        val activeTextColor = Color.WHITE
        val normalTextColor = Color.parseColor("#B8FFFFFF")

        for (i in 0 until 5) {
            val slot = snapshot.slots[i]
            val isHighlighted = i == snapshot.nextIndex
            views.setTextViewText(lblIds[i], slot.label(isId))
            views.setTextViewText(timeIds[i], slot.timeText)
            views.setTextColor(lblIds[i], if (isHighlighted) activeTextColor else normalTextColor)
            views.setTextColor(timeIds[i], if (isHighlighted) activeTextColor else normalTextColor)
            views.setInt(
                rowIds[i],
                "setBackgroundResource",
                if (isHighlighted) R.drawable.bg_widget_row_active else 0
            )
        }

        views.setOnClickPendingIntent(R.id.widget_root, createOpenAppIntent(context, 102))
        return views
    }

    fun buildAyahViews(context: Context, isIndonesian: Boolean): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_quran_ayah)
        val ayah = currentAyah(context)

        views.setTextViewText(R.id.widget_ayah_ref, ayah.reference)
        views.setTextViewText(R.id.widget_ayah_ar, ayah.arabic)
        views.setTextViewText(
            R.id.widget_ayah_text,
            if (isIndonesian) ayah.translationId else ayah.translationEn
        )

        // Tap card to open app
        views.setOnClickPendingIntent(R.id.widget_root, createOpenAppIntent(context, 103))

        // Tap refresh icon to cycle to next inspiring verse immediately
        val nextIntent = Intent(context, QuranAyahWidgetProvider::class.java).apply {
            action = ACTION_NEXT_AYAH
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val nextPending = PendingIntent.getBroadcast(context, 104, nextIntent, flags)
        views.setOnClickPendingIntent(R.id.widget_ayah_refresh, nextPending)

        return views
    }

    fun buildCompactBarViews(context: Context, snapshot: PrayerSnapshot): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_quran_compact_bar)
        val isId = snapshot.config.isIndonesian
        val nextSlot = snapshot.slots[snapshot.nextIndex]

        views.setTextViewText(R.id.widget_bar_city, "▸ ${snapshot.config.cityName}")
        views.setTextViewText(R.id.widget_bar_next_lbl, "${nextSlot.label(isId)}  ")
        applyCountdownChronometer(views, R.id.widget_bar_chronometer, snapshot.nextSlotEpochMs)

        val lblIds = intArrayOf(
            R.id.widget_bar_lbl_0,
            R.id.widget_bar_lbl_1,
            R.id.widget_bar_lbl_2,
            R.id.widget_bar_lbl_3,
            R.id.widget_bar_lbl_4
        )
        val timeIds = intArrayOf(
            R.id.widget_bar_time_0,
            R.id.widget_bar_time_1,
            R.id.widget_bar_time_2,
            R.id.widget_bar_time_3,
            R.id.widget_bar_time_4
        )

        val brightColor = Color.WHITE
        val mutedLabel = Color.parseColor("#99FFFFFF")
        val mutedTime = Color.parseColor("#CCFFFFFF")

        for (i in 0 until 5) {
            val slot = snapshot.slots[i]
            val isNext = i == snapshot.nextIndex
            views.setTextViewText(lblIds[i], slot.shortLabel(isId))
            views.setTextViewText(timeIds[i], slot.timeText)
            views.setTextColor(lblIds[i], if (isNext) brightColor else mutedLabel)
            views.setTextColor(timeIds[i], if (isNext) brightColor else mutedTime)
        }

        views.setOnClickPendingIntent(R.id.widget_root, createOpenAppIntent(context, 105))
        return views
    }

    private fun applyCountdownChronometer(
        views: RemoteViews,
        viewId: Int,
        targetEpochMs: Long
    ) {
        val remainingMs = max(0L, targetEpochMs - System.currentTimeMillis())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val base = SystemClock.elapsedRealtime() + remainingMs
            views.setChronometerCountDown(viewId, true)
            views.setChronometer(viewId, base, null, true)
        } else {
            val totalSec = remainingMs / 1000L
            val h = totalSec / 3600L
            val m = (totalSec % 3600L) / 60L
            val s = totalSec % 60L
            val text = if (h > 0) String.format(Locale.US, "%d:%02d:%02d", h, m, s)
            else String.format(Locale.US, "%02d:%02d", m, s)
            views.setChronometer(viewId, SystemClock.elapsedRealtime(), text, false)
        }
    }

    private fun createOpenAppIntent(context: Context, reqCode: Int): PendingIntent {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(context, reqCode, launch, flags)
    }

    private fun scheduleNextRollover(context: Context, nextSlotEpochMs: Long) {
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, QuranArcWidgetProvider::class.java).apply {
                action = ACTION_ROLLOVER_REFRESH
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pending = PendingIntent.getBroadcast(context, ROLLOVER_REQ_CODE, intent, flags)
            val triggerAt = max(System.currentTimeMillis() + 60_000L, nextSlotEpochMs + 12_000L)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            }
        } catch (_: Throwable) {
            // Safe fallback: Android updatePeriodMillis (30 min) still refreshes widgets
        }
    }

    // ──────────────────────────────────────────────────────────────────────────
    // High-DPI Curved Sun-Path Arc Renderer (760x210px ≈ 638 KB)
    // ──────────────────────────────────────────────────────────────────────────

    private fun renderSunArcBitmap(snapshot: PrayerSnapshot): Bitmap {
        val width = 760
        val height = 210
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val startX = width * 0.085f
        val endX = width * 0.915f
        val baseY = height * 0.56f
        val archLift = height * 0.34f

        // Parabolic curve: y(t) = baseY - 4 * archLift * t * (1 - t)
        fun arcPoint(t: Float): Pair<Float, Float> {
            val clamped = t.coerceIn(0f, 1f)
            val x = startX + (endX - startX) * clamped
            val y = baseY - 4f * archLift * clamped * (1f - clamped)
            return Pair(x, y)
        }

        // 1. Background translucent full arc
        val bgArcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4.5f
            strokeCap = Paint.Cap.ROUND
            color = Color.parseColor("#4DFFFFFF")
        }
        val bgPath = Path()
        val steps = 80
        for (s in 0..steps) {
            val t = s.toFloat() / steps.toFloat()
            val (px, py) = arcPoint(t)
            if (s == 0) bgPath.moveTo(px, py) else bgPath.lineTo(px, py)
        }
        canvas.drawPath(bgPath, bgArcPaint)

        // 2. Highlighted progress arc up to current / next node
        val activeT = (snapshot.progressFraction).coerceIn(0f, 1f)
        if (activeT > 0.01f) {
            val activeGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 10f
                strokeCap = Paint.Cap.ROUND
                color = Color.parseColor("#33FFFFFF")
            }
            val activeArcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 5.5f
                strokeCap = Paint.Cap.ROUND
                color = Color.WHITE
            }
            val activePath = Path()
            val activeSteps = max(2, (steps * activeT).roundToInt())
            for (s in 0..activeSteps) {
                val t = (s.toFloat() / steps.toFloat()).coerceAtMost(activeT)
                val (px, py) = arcPoint(t)
                if (s == 0) activePath.moveTo(px, py) else activePath.lineTo(px, py)
            }
            canvas.drawPath(activePath, activeGlowPaint)
            canvas.drawPath(activePath, activeArcPaint)
        }

        // 3. Draw 5 prayer nodes + icons + time labels
        val nodeTs = floatArrayOf(0.0f, 0.25f, 0.50f, 0.75f, 1.0f)

        val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = Color.parseColor("#38FFFFFF")
        }
        val solidWhitePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = Color.WHITE
        }
        val glassNodePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = Color.parseColor("#42FFFFFF")
        }
        val glassBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2.2f
            color = Color.parseColor("#66FFFFFF")
        }
        val timeTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
        }

        val darkIconColor = Color.parseColor("#162336")
        val lightIconColor = Color.parseColor("#E6FFFFFF")

        for (i in 0 until 5) {
            val slot = snapshot.slots[i]
            val (nx, ny) = arcPoint(nodeTs[i])
            val isNext = i == snapshot.nextIndex
            val isPassed = i == snapshot.activeIndex || (i < snapshot.nextIndex && snapshot.nextIndex > 0)

            val radius = if (isNext) 27f else 21f

            if (isNext) {
                // Soft luminous halo behind the featured next prayer node
                canvas.drawCircle(nx, ny, radius + 9f, haloPaint)
                canvas.drawCircle(nx, ny, radius, solidWhitePaint)
                drawPrayerGlyph(canvas, i, nx, ny, 13.5f, darkIconColor)
            } else if (isPassed) {
                canvas.drawCircle(nx, ny, radius, solidWhitePaint)
                drawPrayerGlyph(canvas, i, nx, ny, 10.5f, darkIconColor)
            } else {
                canvas.drawCircle(nx, ny, radius, glassNodePaint)
                canvas.drawCircle(nx, ny, radius, glassBorderPaint)
                drawPrayerGlyph(canvas, i, nx, ny, 10.5f, lightIconColor)
            }

            // Time label under each node
            timeTextPaint.textSize = if (isNext) 27f else 23f
            timeTextPaint.color = if (isNext) Color.WHITE else Color.parseColor("#CCFFFFFF")
            val labelY = ny + radius + (if (isNext) 36f else 34f)
            canvas.drawText(slot.timeText, nx, labelY, timeTextPaint)
        }

        return bitmap
    }

    /** Draws clean minimalist vector prayer glyphs inside each node circle. */
    private fun drawPrayerGlyph(
        canvas: Canvas,
        index: Int,
        cx: Float,
        cy: Float,
        size: Float,
        color: Int
    ) {
        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = max(2.2f, size * 0.19f)
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.FILL
        }

        when (index) {
            0 -> {
                // Subuh: rising half-sun above horizon
                canvas.drawLine(cx - size, cy + size * 0.42f, cx + size, cy + size * 0.42f, strokePaint)
                val arcRect = RectF(cx - size * 0.58f, cy - size * 0.16f, cx + size * 0.58f, cy + size * 1.0f)
                canvas.drawArc(arcRect, 180f, 180f, true, fillPaint)
                canvas.drawLine(cx, cy - size * 0.78f, cx, cy - size * 0.40f, strokePaint)
                canvas.drawLine(cx - size * 0.65f, cy - size * 0.45f, cx - size * 0.42f, cy - size * 0.22f, strokePaint)
                canvas.drawLine(cx + size * 0.65f, cy - size * 0.45f, cx + size * 0.42f, cy - size * 0.22f, strokePaint)
            }
            1 -> {
                // Dzuhur: full radiant midday sun
                canvas.drawCircle(cx, cy, size * 0.45f, fillPaint)
                for (k in 0 until 8) {
                    val angle = k * (Math.PI / 4.0)
                    val x1 = cx + (cos(angle) * size * 0.68f).toFloat()
                    val y1 = cy + (sin(angle) * size * 0.68f).toFloat()
                    val x2 = cx + (cos(angle) * size * 1.02f).toFloat()
                    val y2 = cy + (sin(angle) * size * 1.02f).toFloat()
                    canvas.drawLine(x1, y1, x2, y2, strokePaint)
                }
            }
            2 -> {
                // Ashar: afternoon sun + soft cloud
                canvas.drawCircle(cx + size * 0.28f, cy - size * 0.28f, size * 0.34f, fillPaint)
                val cloudRect = RectF(cx - size * 0.85f, cy - size * 0.05f, cx + size * 0.48f, cy + size * 0.62f)
                canvas.drawRoundRect(cloudRect, size * 0.34f, size * 0.34f, fillPaint)
                canvas.drawCircle(cx - size * 0.28f, cy - size * 0.05f, size * 0.34f, fillPaint)
            }
            3 -> {
                // Maghrib: setting sun on horizon line
                canvas.drawLine(cx - size, cy + size * 0.35f, cx + size, cy + size * 0.35f, strokePaint)
                val arcRect = RectF(cx - size * 0.56f, cy - size * 0.22f, cx + size * 0.56f, cy + size * 0.90f)
                canvas.drawArc(arcRect, 180f, 180f, true, fillPaint)
                canvas.drawLine(cx - size * 0.52f, cy + size * 0.72f, cx + size * 0.52f, cy + size * 0.72f, strokePaint)
            }
            else -> {
                // Isya: clean crescent moon using clip/path
                val outerPath = Path().apply {
                    addCircle(cx, cy, size * 0.78f, Path.Direction.CW)
                }
                val cutPath = Path().apply {
                    addCircle(cx + size * 0.36f, cy - size * 0.24f, size * 0.68f, Path.Direction.CW)
                }
                outerPath.op(cutPath, Path.Op.DIFFERENCE)
                canvas.drawPath(outerPath, fillPaint)
            }
        }
    }

    // ──────────────────────────────────────────────────────────────────────────
    // Kemenag / MWL Solar Prayer Time Calculator (Exact parity with Flutter)
    // ──────────────────────────────────────────────────────────────────────────

    fun computeSnapshot(context: Context, nowMs: Long = System.currentTimeMillis()): PrayerSnapshot {
        val cfg = loadConfig(context)
        val cal = Calendar.getInstance()
        cal.timeInMillis = nowMs

        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)

        val jd = julianDay(year, month, day) - (cfg.timezoneHours / 24.0)
        val (declMid, eotHours) = sunPosition(jd + 0.5)
        val solarNoonHours = 12.0 + cfg.timezoneHours - (cfg.longitude / 15.0) - eotHours

        val fajrAngleRad = degToRad(-20.0)
        val sunriseAngleRad = degToRad(-0.8333)
        val ishaAngleRad = degToRad(-18.0)
        val latRad = degToRad(cfg.latitude)

        val asrAltRad = atan(1.0 / (1.0 + tan(abs(latRad - declMid))))

        val fajrDiff = hourAngleHours(latRad, declMid, fajrAngleRad)
        val sunriseDiff = hourAngleHours(latRad, declMid, sunriseAngleRad)
        val asrDiff = hourAngleHours(latRad, declMid, asrAltRad)
        val ishaDiff = hourAngleHours(latRad, declMid, ishaAngleRad)

        val ihtiyatMin = 2.0 / 60.0

        val fajrMs = hoursToEpochMs(year, month, day, solarNoonHours - fajrDiff + ihtiyatMin)
        val dhuhrMs = hoursToEpochMs(year, month, day, solarNoonHours + ihtiyatMin)
        val asrMs = hoursToEpochMs(year, month, day, solarNoonHours + asrDiff + ihtiyatMin)
        val maghribMs = hoursToEpochMs(year, month, day, solarNoonHours + sunriseDiff + ihtiyatMin)
        val ishaMs = hoursToEpochMs(year, month, day, solarNoonHours + ishaDiff + ihtiyatMin)

        val slots = listOf(
            PrayerSlot(0, "Subuh", "Fajr", "Subuh", "Fajr", fajrMs, formatTime(fajrMs)),
            PrayerSlot(1, "Dzuhur", "Dhuhr", "Dzuhur", "Dhuhr", dhuhrMs, formatTime(dhuhrMs)),
            PrayerSlot(2, "Ashar", "Asr", "Ashar", "Asr", asrMs, formatTime(asrMs)),
            PrayerSlot(3, "Maghrib", "Maghrib", "MGB", "MGB", maghribMs, formatTime(maghribMs)),
            PrayerSlot(4, "Isya", "Isha", "Isya", "Isha", ishaMs, formatTime(ishaMs))
        )

        val activeIndex: Int
        val nextIndex: Int
        val nextEpochMs: Long
        val progress: Float

        when {
            nowMs < fajrMs -> {
                activeIndex = 4
                nextIndex = 0
                nextEpochMs = fajrMs
                progress = 0.0f
            }
            nowMs < dhuhrMs -> {
                activeIndex = 0
                nextIndex = 1
                nextEpochMs = dhuhrMs
                progress = interpolateArcProgress(nowMs, fajrMs, dhuhrMs, 0.0f, 0.25f)
            }
            nowMs < asrMs -> {
                activeIndex = 1
                nextIndex = 2
                nextEpochMs = asrMs
                progress = interpolateArcProgress(nowMs, dhuhrMs, asrMs, 0.25f, 0.50f)
            }
            nowMs < maghribMs -> {
                activeIndex = 2
                nextIndex = 3
                nextEpochMs = maghribMs
                progress = interpolateArcProgress(nowMs, asrMs, maghribMs, 0.50f, 0.75f)
            }
            nowMs < ishaMs -> {
                activeIndex = 3
                nextIndex = 4
                nextEpochMs = ishaMs
                progress = interpolateArcProgress(nowMs, maghribMs, ishaMs, 0.75f, 1.0f)
            }
            else -> {
                activeIndex = 4
                nextIndex = 0
                nextEpochMs = fajrMs + 86_400_000L
                progress = 1.0f
            }
        }

        val locale = if (cfg.isIndonesian) Locale("id", "ID") else Locale.ENGLISH
        val dateStr = try {
            SimpleDateFormat("EEE, d MMM", locale).format(Date(nowMs))
        } catch (_: Throwable) {
            SimpleDateFormat("EEE, d MMM", Locale.US).format(Date(nowMs))
        }

        return PrayerSnapshot(
            config = cfg,
            slots = slots,
            activeIndex = activeIndex,
            nextIndex = nextIndex,
            nextSlotEpochMs = nextEpochMs,
            nextSlotTimeText = slots[nextIndex].timeText,
            progressFraction = progress,
            shortDateLabel = dateStr
        )
    }

    private fun interpolateArcProgress(
        nowMs: Long,
        startMs: Long,
        endMs: Long,
        tStart: Float,
        tEnd: Float
    ): Float {
        val span = max(1L, endMs - startMs)
        val frac = ((nowMs - startMs).toFloat() / span.toFloat()).coerceIn(0f, 1f)
        return tStart + (tEnd - tStart) * frac
    }

    private fun formatTime(epochMs: Long): String {
        val cal = Calendar.getInstance()
        cal.timeInMillis = epochMs
        return String.format(
            Locale.US,
            "%02d:%02d",
            cal.get(Calendar.HOUR_OF_DAY),
            cal.get(Calendar.MINUTE)
        )
    }

    private fun degToRad(deg: Double): Double = deg * (Math.PI / 180.0)
    private fun radToDeg(rad: Double): Double = rad * (180.0 / Math.PI)

    private fun fixAngle(deg: Double): Double {
        val res = deg % 360.0
        return if (res < 0) res + 360.0 else res
    }

    private fun fixHour(a: Double): Double {
        val res = a % 24.0
        return if (res < 0) res + 24.0 else res
    }

    private fun julianDay(year: Int, month: Int, day: Int): Double {
        var y = year
        var m = month
        if (m <= 2) {
            y -= 1
            m += 12
        }
        val a = y / 100
        val b = 2 - a + (a / 4)
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + day + b - 1524.5
    }

    private fun sunPosition(jd: Double): Pair<Double, Double> {
        val d = jd - 2451545.0
        val g = degToRad(fixAngle(357.529 + 0.98560028 * d))
        val q = fixAngle(280.459 + 0.98564736 * d)
        val l = degToRad(fixAngle(q + 1.915 * sin(g) + 0.020 * sin(2.0 * g)))
        val e = degToRad(23.439 - 0.00000036 * d)
        val sinDecl = (sin(e) * sin(l)).coerceIn(-1.0, 1.0)
        val decl = asin(sinDecl)

        val raHours = fixHour(radToDeg(atan2(cos(e) * sin(l), cos(l))) / 15.0)
        var eot = fixHour(q / 15.0) - raHours
        if (eot > 12.0) eot -= 24.0
        if (eot < -12.0) eot += 24.0
        return Pair(decl, eot)
    }

    private fun hourAngleHours(latRad: Double, declRad: Double, altRad: Double): Double {
        val cosH = (sin(altRad) - sin(latRad) * sin(declRad)) / (cos(latRad) * cos(declRad))
        val clamped = cosH.coerceIn(-0.999999, 0.999999)
        return radToDeg(acos(clamped)) / 15.0
    }

    private fun hoursToEpochMs(year: Int, month: Int, day: Int, hoursFloat: Double): Long {
        val totalMinutes = (hoursFloat * 60.0).roundToInt()
        val dayOffset = if (totalMinutes < 0) -1 else 0
        val normMin = ((totalMinutes % 1440) + 1440) % 1440
        val h = normMin / 60
        val m = normMin % 60
        val cal = Calendar.getInstance()
        cal.set(year, month - 1, day + dayOffset, h, m, 0)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }
}
