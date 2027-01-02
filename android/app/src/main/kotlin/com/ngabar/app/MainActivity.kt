package com.ngabar.app

import android.app.Activity
import android.app.KeyguardManager
import android.app.SearchManager
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.graphics.RectF
import android.graphics.drawable.Icon
import android.print.pdf.PrintedPdfDocument
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaMetadata
import android.media.projection.MediaProjectionManager
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.MediaStore
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.DisplayMetrics
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import android.view.WindowManager
import androidx.activity.enableEdgeToEdge
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
// TODO(playstore-fgs): Restore AudioServiceActivity when re-enabling FOREGROUND_SERVICE_MEDIA_PLAYBACK.
// import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.Locale
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.ngabar.app/playstore"
    private val MAGLIS_SERVICE_CHANNEL = "com.ngabar.app/maglis_service"
    private val LIFECYCLE_CHANNEL = "com.ngabar.app/audio_lifecycle"
    private val SCREEN_RECORD_CHANNEL = "com.ngabar.app/screen_record"
    private val IQRO_TTS_CHANNEL = "com.ngabar.app/iqro_tts"
    private val TRANSLATION_TTS_CHANNEL = "com.ngabar.app/translation_tts"
    private val TV_REMOTE_CHANNEL = "com.ngabar.app/tv_remote"
    private val PROXIMITY_CHANNEL = "com.ngabar.app/proximity"
    private val PROXIMITY_EVENTS_CHANNEL = "com.ngabar.app/proximity_events"
    private val LIGHT_CHANNEL = "com.ngabar.app/light"
    private val LIGHT_EVENTS_CHANNEL = "com.ngabar.app/light_events"
    private val COMPASS_CHANNEL = "com.ngabar.app/compass"
    private val COMPASS_EVENTS_CHANNEL = "com.ngabar.app/compass_events"
    private val AUDIO_IMPORT_CHANNEL = "com.ngabar.app/audio_import"
    private val KITABAH_PRINT_CHANNEL = "com.ngabar.app/kitabah_print"
    private val HAFIZ_REMINDER_CHANNEL = "com.ngabar.app/hafiz_reminder"
    private val QURAN_WIDGET_CHANNEL = "com.ngabar.app/quran_widget"
    private val SPEECH_COMMAND_CHANNEL = "com.ngabar.app/speech_command"
    private val VOICE_ASSISTANT_CHANNEL = "com.ngabar.app/voice_assistant"
    private val WEARABLE_MEDIA_CHANNEL = "com.ngabar.app/wearable_media"
    private val PRAYER_RING_CHANNEL = "com.ngabar.app/prayer_ring"

    private var proximitySensorManager: SensorManager? = null
    private var proximitySensorListener: SensorEventListener? = null
    private var lightSensorManager: SensorManager? = null
    private var lightSensorListener: SensorEventListener? = null
    private var compassSensorManager: SensorManager? = null
    private var compassSensorListener: SensorEventListener? = null

    companion object {
        private const val REQ_SCREEN_RECORD = 9401
        private const val REQ_AUDIO_IMPORT = 9402
    }

    private var pendingAudioImportResult: MethodChannel.Result? = null

    private var screenRecordChannel: MethodChannel? = null
    private var iqroTtsChannel: MethodChannel? = null
    private var translationTtsChannel: MethodChannel? = null
    private var tvRemoteChannel: MethodChannel? = null
    private var speechCommandChannel: MethodChannel? = null
    private var voiceAssistantChannel: MethodChannel? = null
    private var wearableMediaChannel: MethodChannel? = null
    private var wearableMediaSession: MediaSession? = null
    private var wearableSessionEnabled: Boolean = true
    private var wearableLastPlaying: Boolean = false
    private var prayerRingChannel: MethodChannel? = null
    private var prayerRingCaptureEnabled: Boolean = false
    private var prayerRingBlockVolume: Boolean = true
    private var prayerRingBlockBack: Boolean = true
    private var prayerRingCapturePointerSwipe: Boolean = true
    private var lastRingJoystickDir: String? = null
    private var btPointerActive: Boolean = false
    private var btPointerSource: Int = 0
    private var btPointerStartX: Float = 0f
    private var btPointerStartY: Float = 0f
    private var btPointerLastX: Float = 0f
    private var btPointerLastY: Float = 0f
    private var btPointerDeviceName: String = "Bluetooth TikTok Remote"
    private var pendingVoiceCommandUri: String? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var speechRecognizerActive: Boolean = false
    private var tvModeOverrideFromFlutter: Boolean = false
    private var tvScoStartedByBridge: Boolean = false
    private var iqroTts: TextToSpeech? = null
    private var iqroTtsReady: Boolean = false
    private var iqroTtsInitializing: Boolean = false
    private val pendingTtsCallbacks = mutableListOf<(Boolean) -> Unit>()
    private var pendingScreenRecordResult: MethodChannel.Result? = null
    private var pendingOutputPath: String = ""
    private var pendingRtmpUrl: String = ""
    private var pendingEncoderProfile: String = "recording"
    private var pendingCaptureMic: Boolean = true
    private var pendingInMaglis: Boolean = false
    private var pendingExternalMicActive: Boolean = false

    private var isScreenOff = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> isScreenOff = true
                Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> isScreenOff = false
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android 15 (SDK 35) compliant Edge-to-Edge with full backward compatibility
        enableEdgeToEdge()
        requestedOrientation = if (isTelevisionDevice() || isTabletOrLargeDevice()) {
            ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        } else {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        super.onCreate(savedInstanceState)
        // Keep screen awake continuously while app is in foreground (Standard Android Window Flag)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        ContextCompat.registerReceiver(this, screenReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)

        handleVoiceAssistantIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleVoiceAssistantIntent(intent)
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {}
        try {
            proximitySensorListener?.let { proximitySensorManager?.unregisterListener(it) }
        } catch (_: Exception) {}
        proximitySensorListener = null
        proximitySensorManager = null
        try {
            lightSensorListener?.let { lightSensorManager?.unregisterListener(it) }
        } catch (_: Exception) {}
        lightSensorListener = null
        lightSensorManager = null
        try {
            compassSensorListener?.let { compassSensorManager?.unregisterListener(it) }
        } catch (_: Exception) {}
        compassSensorListener = null
        compassSensorManager = null
        ScreenRecordService.onStateChanged = null
        try {
            iqroTts?.stop()
            iqroTts?.shutdown()
        } catch (_: Throwable) {}
        iqroTts = null
        iqroTtsReady = false
        iqroTtsInitializing = false
        pendingTtsCallbacks.clear()
        destroySpeechCommandRecognizer()
        releaseWearableMediaSession()
        if (isFinishing && ScreenRecordService.isCurrentlyRecording) {
            try {
                val stopIntent = Intent(this, ScreenRecordService::class.java).apply {
                    action = ScreenRecordService.ACTION_STOP
                }
                startService(stopIntent)
            } catch (_: Exception) {}
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                "com.ngabar.app/video_player",
                NgabarVideoPlayerFactory(flutterEngine.dartExecutor.binaryMessenger)
            )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "isPlayStoreInstalled") {
                Thread {
                    val isInstalled = isPackageInstalled("com.android.vending")
                    runOnUiThread {
                        result.success(isInstalled)
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_IMPORT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickAndDecodeAudio16kHz" -> {
                    if (pendingAudioImportResult != null) {
                        result.error("BUSY", "Audio picker already open", null)
                        return@setMethodCallHandler
                    }
                    pendingAudioImportResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*"))
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_AUDIO_IMPORT)
                }
                "decodeLocalAudio16kHz" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrBlank()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val decoded = AudioImportHelper.decodeFilePathTo16kPcmFile(
                            filePath = filePath,
                            cacheDir = cacheDir
                        )
                        runOnUiThread {
                            result.success(decoded)
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, KITABAH_PRINT_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "printPngImage") {
                val filePath = call.argument<String>("filePath")
                val jobTitle = call.argument<String>("jobTitle") ?: "Kitabah A4"
                if (filePath.isNullOrBlank() || !File(filePath).exists()) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    val printManager = getSystemService(Context.PRINT_SERVICE) as? PrintManager
                    if (printManager == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val adapter = object : PrintDocumentAdapter() {
                        private var pdfDoc: PrintedPdfDocument? = null

                        override fun onLayout(
                            oldAttributes: PrintAttributes?,
                            newAttributes: PrintAttributes,
                            cancellationSignal: CancellationSignal?,
                            callback: LayoutResultCallback,
                            extras: Bundle?
                        ) {
                            pdfDoc = PrintedPdfDocument(this@MainActivity, newAttributes)
                            if (cancellationSignal?.isCanceled == true) {
                                callback.onLayoutCancelled()
                                return
                            }
                            val info = PrintDocumentInfo.Builder("$jobTitle.pdf")
                                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                                .setPageCount(1)
                                .build()
                            callback.onLayoutFinished(info, true)
                        }

                        override fun onWrite(
                            pages: Array<out PageRange>,
                            destination: ParcelFileDescriptor,
                            cancellationSignal: CancellationSignal?,
                            callback: WriteResultCallback
                        ) {
                            val doc = pdfDoc ?: run {
                                callback.onWriteFailed("PDF document not initialized")
                                return
                            }
                            try {
                                val bitmap = BitmapFactory.decodeFile(filePath)
                                if (bitmap == null) {
                                    callback.onWriteFailed("Failed to decode image")
                                    return
                                }
                                val page = doc.startPage(0)
                                val canvas = page.canvas
                                val pageW = page.info.pageWidth.toFloat()
                                val pageH = page.info.pageHeight.toFloat()
                                val scale = min(pageW / bitmap.width.toFloat(), pageH / bitmap.height.toFloat())
                                val drawW = bitmap.width * scale
                                val drawH = bitmap.height * scale
                                val left = (pageW - drawW) / 2f
                                val top = (pageH - drawH) / 2f
                                canvas.drawBitmap(bitmap, null, RectF(left, top, left + drawW, top + drawH), null)
                                doc.finishPage(page)
                                bitmap.recycle()
                                java.io.FileOutputStream(destination.fileDescriptor).use { out ->
                                    doc.writeTo(out)
                                }
                                callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                            } catch (e: Exception) {
                                callback.onWriteFailed(e.message ?: "Print error")
                            } finally {
                                doc.close()
                                pdfDoc = null
                            }
                        }
                    }
                    val attrs = PrintAttributes.Builder()
                        .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                        .setColorMode(PrintAttributes.COLOR_MODE_COLOR)
                        .build()
                    printManager.print(jobTitle, adapter, attrs)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIFECYCLE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isScreenOffOrLocked" -> {
                    val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val keyguardManager = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    val isInteractive = powerManager?.isInteractive ?: true
                    val isLocked = keyguardManager?.isKeyguardLocked ?: false
                    result.success((!isInteractive) || isLocked || isScreenOff)
                }
                "getDeviceFormFactorInfo" -> {
                    result.success(
                        mapOf(
                            "isTv" to isTelevisionDevice(),
                            "hasLeanback" to packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK),
                            "hasTouchscreen" to packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN),
                            "smallestScreenWidthDp" to resources.configuration.smallestScreenWidthDp
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }

        val tvChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TV_REMOTE_CHANNEL)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PROXIMITY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    result.success(sm?.getDefaultSensor(Sensor.TYPE_PROXIMITY) != null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, PROXIMITY_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    val sensor = sm?.getDefaultSensor(Sensor.TYPE_PROXIMITY)
                    if (sm == null || sensor == null || events == null) {
                        return
                    }
                    proximitySensorListener?.let { sm.unregisterListener(it) }
                    val maxRange = sensor.maximumRange
                    val listener = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            val dist = event.values.firstOrNull() ?: return
                            val isNear = dist < maxRange && dist <= 5.0f
                            runOnUiThread {
                                try {
                                    events.success(isNear)
                                } catch (_: Exception) {}
                            }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }
                    proximitySensorManager = sm
                    proximitySensorListener = listener
                    sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
                }

                override fun onCancel(arguments: Any?) {
                    try {
                        proximitySensorListener?.let { proximitySensorManager?.unregisterListener(it) }
                    } catch (_: Exception) {}
                    proximitySensorListener = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIGHT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    result.success(sm?.getDefaultSensor(Sensor.TYPE_LIGHT) != null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, LIGHT_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    val sensor = sm?.getDefaultSensor(Sensor.TYPE_LIGHT)
                    if (sm == null || sensor == null || events == null) {
                        return
                    }
                    lightSensorListener?.let { sm.unregisterListener(it) }
                    var lastEmittedLux = -1.0f
                    val listener = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            val lux = event.values.firstOrNull() ?: return
                            val shouldEmit = lastEmittedLux < 0f ||
                                abs(lux - lastEmittedLux) >= 1.0f ||
                                (lastEmittedLux > 0f && abs(lux - lastEmittedLux) / lastEmittedLux >= 0.15f)
                            if (!shouldEmit) return
                            lastEmittedLux = lux
                            runOnUiThread {
                                try {
                                    events.success(lux.toDouble())
                                } catch (_: Exception) {}
                            }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }
                    lightSensorManager = sm
                    lightSensorListener = listener
                    sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
                }

                override fun onCancel(arguments: Any?) {
                    try {
                        lightSensorListener?.let { lightSensorManager?.unregisterListener(it) }
                    } catch (_: Exception) {}
                    lightSensorListener = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COMPASS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    val hasRot = sm?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) != null
                    val hasMag = sm?.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null
                    val hasAcc = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null
                    result.success(hasRot || (hasMag && hasAcc))
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, COMPASS_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
                    if (sm == null || events == null) {
                        return
                    }
                    compassSensorListener?.let { sm.unregisterListener(it) }

                    val rotSensor = sm.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
                    val accSensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
                    val magSensor = sm.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
                    if (rotSensor == null && (accSensor == null || magSensor == null)) {
                        return
                    }

                    val rotationMatrix = FloatArray(9)
                    val orientation = FloatArray(3)
                    val accelVals = FloatArray(3)
                    val magVals = FloatArray(3)
                    var hasAccel = false
                    var hasMag = false
                    var currentAccuracy = SensorManager.SENSOR_STATUS_ACCURACY_HIGH
                    var lastEmitMs = 0L

                    val listener = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent) {
                            var ready = false
                            if (event.sensor.type == Sensor.TYPE_ROTATION_VECTOR) {
                                SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                                ready = true
                            } else if (event.sensor.type == Sensor.TYPE_ACCELEROMETER) {
                                System.arraycopy(event.values, 0, accelVals, 0, min(3, event.values.size))
                                hasAccel = true
                                if (hasMag) {
                                    ready = SensorManager.getRotationMatrix(rotationMatrix, null, accelVals, magVals)
                                }
                            } else if (event.sensor.type == Sensor.TYPE_MAGNETIC_FIELD) {
                                System.arraycopy(event.values, 0, magVals, 0, min(3, event.values.size))
                                currentAccuracy = event.accuracy
                                hasMag = true
                                if (hasAccel) {
                                    ready = SensorManager.getRotationMatrix(rotationMatrix, null, accelVals, magVals)
                                }
                            }

                            if (!ready) return
                            val now = System.currentTimeMillis()
                            if (now - lastEmitMs < 33L) return
                            lastEmitMs = now

                            SensorManager.getOrientation(rotationMatrix, orientation)
                            val azimuthDeg = ((Math.toDegrees(orientation[0].toDouble()) + 360.0) % 360.0)
                            val pitchDeg = Math.toDegrees(orientation[1].toDouble())
                            val rollDeg = Math.toDegrees(orientation[2].toDouble())
                            val payload = mapOf(
                                "heading" to azimuthDeg,
                                "pitch" to pitchDeg,
                                "roll" to rollDeg,
                                "accuracy" to currentAccuracy
                            )
                            runOnUiThread {
                                try {
                                    events.success(payload)
                                } catch (_: Exception) {}
                            }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
                            if (sensor?.type == Sensor.TYPE_MAGNETIC_FIELD ||
                                sensor?.type == Sensor.TYPE_ROTATION_VECTOR) {
                                currentAccuracy = accuracy
                            }
                        }
                    }

                    compassSensorManager = sm
                    compassSensorListener = listener
                    if (rotSensor != null) {
                        sm.registerListener(listener, rotSensor, SensorManager.SENSOR_DELAY_UI)
                    } else if (accSensor != null && magSensor != null) {
                        sm.registerListener(listener, accSensor, SensorManager.SENSOR_DELAY_UI)
                        sm.registerListener(listener, magSensor, SensorManager.SENSOR_DELAY_UI)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    try {
                        compassSensorListener?.let { compassSensorManager?.unregisterListener(it) }
                    } catch (_: Exception) {}
                    compassSensorListener = null
                }
            }
        )
        tvRemoteChannel = tvChannel
        tvChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setTvModeActive" -> {
                    tvModeOverrideFromFlutter = call.argument<Boolean>("enabled") ?: false
                    result.success(true)
                }
                "getAudioInputDiagnostics" -> {
                    result.success(collectAudioInputDiagnostics())
                }
                "prepareRemoteVoiceRoute" -> {
                    val preferSco = call.argument<Boolean>("preferSco") ?: false
                    result.success(prepareTvRemoteAudioRoute(preferSco))
                }
                "releaseRemoteVoiceRoute" -> {
                    releaseTvRemoteAudioRoute()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MAGLIS_SERVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    // TODO(playstore-fgs): Temporarily no-op while FOREGROUND_SERVICE_MICROPHONE is disabled.
                    result.success(true)
                }
                "stopService" -> {
                    // TODO(playstore-fgs): Temporarily no-op while FOREGROUND_SERVICE_MICROPHONE is disabled.
                    result.success(true)
                }
                "resetAudioToNormal" -> {
                    try {
                        AudioSwitchManager.instance?.stop()
                    } catch (_: Throwable) {
                    }
                    Handler(Looper.getMainLooper()).post {
                        try {
                            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                            if (am != null) {
                                @Suppress("DEPRECATION")
                                am.isSpeakerphoneOn = false
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    try {
                                        am.clearCommunicationDevice()
                                    } catch (_: Throwable) {
                                    }
                                }
                                try {
                                    @Suppress("DEPRECATION")
                                    if (am.isBluetoothScoOn) {
                                        am.stopBluetoothSco()
                                        am.isBluetoothScoOn = false
                                    }
                                } catch (_: Throwable) {
                                }
                                am.mode = AudioManager.MODE_NORMAL
                            }
                        } catch (_: Throwable) {
                        }
                        result.success(true)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        val srChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_RECORD_CHANNEL)
        screenRecordChannel = srChannel
        ScreenRecordService.onStateChanged = { isRecording, filePath, durationMs, error ->
            srChannel.invokeMethod(
                "onStateChanged",
                mapOf(
                    "isRecording" to isRecording,
                    "filePath" to filePath,
                    "durationMs" to durationMs,
                    "error" to error
                )
            )
        }
        ScreenRecordService.onLiveStateChanged = { status, bitrateKbps, droppedFrames, error ->
            srChannel.invokeMethod(
                "onLiveStateChanged",
                mapOf(
                    "status" to status,
                    "bitrateKbps" to bitrateKbps,
                    "droppedFrames" to droppedFrames,
                    "error" to error
                )
            )
        }

        srChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startScreenRecord" -> {
                    if (ScreenRecordService.isCurrentlyRecording) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingScreenRecordResult != null) {
                        result.error("BUSY", "Screen record prompt already open", null)
                        return@setMethodCallHandler
                    }
                    val path = call.argument<String>("outputPath") ?: ""
                    if (path.isEmpty()) {
                        result.error("INVALID_ARGS", "outputPath is required", null)
                        return@setMethodCallHandler
                    }
                    pendingOutputPath = path
                    pendingRtmpUrl = ""
                    pendingEncoderProfile = "recording"
                    pendingCaptureMic = call.argument<Boolean>("captureMic") ?: true
                    pendingInMaglis = call.argument<Boolean>("inMaglis") ?: false
                    pendingExternalMicActive = call.argument<Boolean>("externalMicActive") ?: false
                    pendingScreenRecordResult = result

                    val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    @Suppress("DEPRECATION")
                    startActivityForResult(mpm.createScreenCaptureIntent(), REQ_SCREEN_RECORD)
                }
                "startLiveStream" -> {
                    if (ScreenRecordService.isCurrentlyRecording) {
                        result.error("BUSY", "Sedang merekam atau live streaming", null)
                        return@setMethodCallHandler
                    }
                    if (pendingScreenRecordResult != null) {
                        result.error("BUSY", "Screen capture prompt already open", null)
                        return@setMethodCallHandler
                    }
                    val rtmpUrl = call.argument<String>("rtmpUrl") ?: ""
                    if (rtmpUrl.isEmpty()) {
                        result.error("INVALID_ARGS", "rtmpUrl is required", null)
                        return@setMethodCallHandler
                    }
                    pendingOutputPath = ""
                    pendingRtmpUrl = rtmpUrl
                    pendingEncoderProfile = call.argument<String>("encoderProfile") ?: "light"
                    pendingCaptureMic = call.argument<Boolean>("captureMic") ?: true
                    pendingInMaglis = call.argument<Boolean>("inMaglis") ?: false
                    pendingExternalMicActive = call.argument<Boolean>("externalMicActive") ?: false
                    pendingScreenRecordResult = result

                    val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    @Suppress("DEPRECATION")
                    startActivityForResult(mpm.createScreenCaptureIntent(), REQ_SCREEN_RECORD)
                }
                "stopScreenRecord", "stopLiveStream" -> {
                    if (!ScreenRecordService.isCurrentlyRecording) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    val stopIntent = Intent(this, ScreenRecordService::class.java).apply {
                        action = ScreenRecordService.ACTION_STOP
                    }
                    startService(stopIntent)
                    result.success(true)
                }
                "appendMicPcm" -> {
                    val bytes = call.argument<ByteArray>("pcm")
                    if (bytes != null) {
                        ScreenRecordService.appendExternalMicPcm16(bytes)
                    }
                    result.success(null)
                }
                "setAudioContext" -> {
                    val extActive = call.argument<Boolean>("externalMicActive") ?: false
                    val maglis = call.argument<Boolean>("inMaglis") ?: false
                    ScreenRecordService.updateAudioContext(extActive, maglis)
                    result.success(true)
                }
                "isRecording" -> {
                    result.success(ScreenRecordService.isCurrentlyRecording)
                }
                "saveVideoToGallery" -> {
                    val srcPath = call.argument<String>("filePath") ?: ""
                    val displayName = call.argument<String>("displayName") ?: "ngabar_recording.mp4"
                    Thread {
                        val ok = saveVideoFileToGallery(srcPath, displayName)
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                "getInstalledSocialApps" -> {
                    result.success(
                        mapOf(
                            "youtube" to (findInstalledSocialPackage("youtube") != null),
                            "tiktok" to (findInstalledSocialPackage("tiktok") != null),
                            "facebook" to (findInstalledSocialPackage("facebook") != null)
                        )
                    )
                }
                "shareToSocialPlatform" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val platform = call.argument<String>("platform") ?: ""
                    val caption = call.argument<String>("caption") ?: ""
                    val title = call.argument<String>("title") ?: "ngabar"
                    Thread {
                        val preparedUri = prepareShareableVideoUri(filePath)
                        runOnUiThread {
                            if (preparedUri == null) {
                                result.success(false)
                            } else {
                                val launched = launchSocialVideoShare(
                                    contentUri = preparedUri,
                                    platform = platform,
                                    caption = caption,
                                    title = title
                                )
                                result.success(launched)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        val ttsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, IQRO_TTS_CHANNEL)
        iqroTtsChannel = ttsChannel
        ttsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val utteranceId = call.argument<String>("utteranceId") ?: "iqro_tts"
                    val rate = (call.argument<Double>("rate") ?: 0.8).toFloat()
                    val lang = call.argument<String>("lang") ?: "ar"
                    if (text.isBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    ensureIqroTtsReady(lang) { available ->
                        if (!available) {
                            result.success(false)
                            return@ensureIqroTtsReady
                        }
                        try {
                            val tts = iqroTts ?: run {
                                result.success(false)
                                return@ensureIqroTtsReady
                            }
                            val isIndonesian = lang.startsWith("id")
                            var langRes = if (isIndonesian) {
                                tts.setLanguage(Locale("id", "ID"))
                            } else {
                                var res = tts.setLanguage(Locale("ar", "SA"))
                                if (res == TextToSpeech.LANG_MISSING_DATA ||
                                    res == TextToSpeech.LANG_NOT_SUPPORTED
                                ) {
                                    res = tts.setLanguage(Locale("ar"))
                                }
                                res
                            }
                            // Never speak Arabic text using an Indonesian/system fallback voice.
                            if (langRes == TextToSpeech.LANG_MISSING_DATA ||
                                langRes == TextToSpeech.LANG_NOT_SUPPORTED
                            ) {
                                result.success(false)
                                return@ensureIqroTtsReady
                            }
                            tts.setSpeechRate(rate)
                            tts.setPitch(1.0f)
                            val params = Bundle()
                            val status = tts.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
                            result.success(status == TextToSpeech.SUCCESS)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                }
                "stop" -> {
                    try {
                        iqroTts?.stop()
                    } catch (_: Throwable) {}
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val transTtsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TRANSLATION_TTS_CHANNEL)
        translationTtsChannel = transTtsChannel
        transTtsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val utteranceId = call.argument<String>("utteranceId") ?: "trans_tts"
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(0.5f, 2.0f)
                    val lang = call.argument<String>("lang") ?: "en-US"
                    if (text.isBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    ensureIqroTtsReady(lang) { available ->
                        if (!available) {
                            result.success(false)
                            return@ensureIqroTtsReady
                        }
                        try {
                            val tts = iqroTts ?: run {
                                result.success(false)
                                return@ensureIqroTtsReady
                            }
                            applyBestTtsLocale(tts, lang)
                            tts.setSpeechRate(rate)
                            tts.setPitch(1.0f)
                            val params = Bundle()
                            val status = tts.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
                            result.success(status == TextToSpeech.SUCCESS)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                }
                "stop" -> {
                    try {
                        iqroTts?.stop()
                    } catch (_: Throwable) {}
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Program Hafiz Smart Reminder Channel (Android AlarmManager + NotificationCompat)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HAFIZ_REMINDER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "scheduleReminders" -> {
                    try {
                        @Suppress("UNCHECKED_CAST")
                        val list = (call.argument<List<*>>("reminders") ?: emptyList<Any>())
                            .mapNotNull { it as? Map<String, Any?> }
                        HafizReminderReceiver.scheduleBatch(applicationContext, list)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "cancelAll" -> {
                    try {
                        HafizReminderReceiver.cancelAll(applicationContext)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "testNotification" -> {
                    val title = call.argument<String>("title") ?: "Pengingat Hafalan Mi-Qro"
                    val body = call.argument<String>("body") ?: "Alhamdulillah, pengingat Program Hafiz aktif!"
                    val ok = HafizReminderReceiver.showNotificationNow(
                        applicationContext,
                        8198,
                        title,
                        body,
                    )
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }

        // Home Screen & Lock Screen (Standby) Quran & Prayer Widgets Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, QURAN_WIDGET_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "syncConfig" -> {
                    try {
                        val cityName = call.argument<String>("cityName") ?: "Jakarta"
                        val lat = (call.argument<Number>("lat") ?: -6.2088).toDouble()
                        val lng = (call.argument<Number>("lng") ?: 106.8456).toDouble()
                        val tz = (call.argument<Number>("tz") ?: 7.0).toDouble()
                        val isIndonesian = call.argument<Boolean>("isIndonesian") ?: true
                        QuranWidgetEngine.saveConfig(
                            applicationContext,
                            cityName = cityName,
                            latitude = lat,
                            longitude = lng,
                            timezoneHours = tz,
                            isIndonesian = isIndonesian
                        )
                        QuranWidgetEngine.updateAllWidgets(applicationContext)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "refreshAll" -> {
                    try {
                        QuranWidgetEngine.updateAllWidgets(applicationContext)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "canPinWidgets" -> {
                    result.success(QuranWidgetEngine.canPinWidgets(applicationContext))
                }
                "pinWidget" -> {
                    val type = call.argument<String>("type") ?: "arc"
                    result.success(QuranWidgetEngine.requestPinWidget(applicationContext, type))
                }
                else -> result.notImplemented()
            }
        }

        // Spoken Surah & Ayah Command Recognizer Channel (Native Android SpeechRecognizer)
        val scChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SPEECH_COMMAND_CHANNEL)
        speechCommandChannel = scChannel
        scChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> {
                    result.success(SpeechRecognizer.isRecognitionAvailable(this))
                }
                "startListening" -> {
                    val locale = call.argument<String>("locale") ?: "id-ID"
                    Handler(Looper.getMainLooper()).post {
                        val started = startSpeechCommandListening(locale)
                        result.success(started)
                    }
                }
                "stopListening" -> {
                    Handler(Looper.getMainLooper()).post {
                        stopSpeechCommandListening()
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Google Assistant / Android Voice Intents & Dynamic Shortcuts Bridge
        val vaChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOICE_ASSISTANT_CHANNEL)
        voiceAssistantChannel = vaChannel
        vaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialCommand" -> {
                    val uri = pendingVoiceCommandUri
                    pendingVoiceCommandUri = null
                    result.success(uri)
                }
                "updateLastRead" -> {
                    val surah = call.argument<Int>("surah") ?: 1
                    val ayah = call.argument<Int>("ayah") ?: 1
                    val surahName = call.argument<String>("surahName") ?: "Al-Fatihah"
                    val isIndonesian = call.argument<Boolean>("isIndonesian") ?: true
                    updateDynamicLastReadShortcut(surah, ayah, surahName, isIndonesian)
                    result.success(true)
                }
                "reportShortcutUsed" -> {
                    val shortcutId = call.argument<String>("id")
                    if (!shortcutId.isNullOrBlank() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
                        try {
                            val sm = getSystemService(ShortcutManager::class.java)
                            sm?.reportShortcutUsed(shortcutId)
                        } catch (_: Throwable) {}
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Smartwatch & Bluetooth AVRCP MediaSession Bridge (Aolon GT6 Pro, etc.)
        // Uses lightweight android.media.session.MediaSession with zero Foreground Service.
        val wmChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WEARABLE_MEDIA_CHANNEL)
        wearableMediaChannel = wmChannel
        wmChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setSessionEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    wearableSessionEnabled = enabled
                    if (enabled) {
                        ensureWearableMediaSession()
                    } else {
                        releaseWearableMediaSession()
                    }
                    result.success(true)
                }
                "updateMetadata" -> {
                    val title = call.argument<String>("title") ?: "Mi-Qro Al-Quran"
                    val artist = call.argument<String>("artist") ?: "Mushaf"
                    val album = call.argument<String>("album") ?: "Mi-Qro"
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val positionMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                    val durationMs = (call.argument<Number>("durationMs")?.toLong() ?: 300000L).coerceAtLeast(1000L)
                    if (wearableSessionEnabled) {
                        updateWearableMediaMetadata(
                            title = title,
                            artist = artist,
                            album = album,
                            isPlaying = isPlaying,
                            positionMs = positionMs,
                            durationMs = durationMs
                        )
                    }
                    result.success(true)
                }
                "claimStandbyFocus" -> {
                    if (wearableSessionEnabled) {
                        ensureWearableMediaSession()
                        pulseSilentAudioFocus()
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Mi-Pray Bluetooth Ring Remote (R1 VR Ring, TikTok Ring, HID Shutter, Gamepad)
        // Uses standard Android InputDevice + KeyEvent + MotionEvent (zero extra BT permissions).
        val prChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PRAYER_RING_CHANNEL)
        prayerRingChannel = prChannel
        prChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setCaptureEnabled" -> {
                    prayerRingCaptureEnabled = call.argument<Boolean>("enabled") ?: false
                    prayerRingBlockVolume = call.argument<Boolean>("blockVolume") ?: true
                    prayerRingBlockBack = call.argument<Boolean>("blockBack") ?: true
                    prayerRingCapturePointerSwipe = call.argument<Boolean>("capturePointerSwipe") ?: true
                    if (!prayerRingCaptureEnabled) {
                        lastRingJoystickDir = null
                        btPointerActive = false
                    }
                    result.success(true)
                }
                "listConnectedInputDevices" -> {
                    result.success(collectConnectedRingInputDevices())
                }
                "openBluetoothSettings" -> {
                    try {
                        val intent = Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun extractVoiceAssistantCommandUri(intent: Intent?): String? {
        if (intent == null) return null
        val action = intent.action ?: return null

        // 1. "Hey Google, putar Surah Al-Mulk di Mi-Qro"
        if (action == MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH ||
            action == "android.media.action.MEDIA_PLAY_FROM_SEARCH") {
            val rawQuery = intent.getStringExtra(SearchManager.QUERY)
                ?: intent.getStringExtra(MediaStore.EXTRA_MEDIA_TITLE)
                ?: intent.getStringExtra(MediaStore.EXTRA_MEDIA_ALBUM)
                ?: ""
            val encoded = Uri.encode(rawQuery.trim())
            return if (encoded.isNotEmpty()) {
                "natlu://assistant/play?src=google&q=$encoded"
            } else {
                "natlu://assistant/play?src=google"
            }
        }

        // 2. "Hey Google, cari Ayat Kursi / tafsir sabar di Mi-Qro"
        if (action == "com.google.android.gms.actions.SEARCH_ACTION" ||
            action == Intent.ACTION_SEARCH) {
            val rawQuery = intent.getStringExtra(SearchManager.QUERY)?.trim() ?: ""
            val encoded = Uri.encode(rawQuery)
            return if (encoded.isNotEmpty()) {
                "natlu://assistant/smart?src=google&q=$encoded"
            } else {
                "natlu://assistant/search?src=google"
            }
        }

        // 3. Direct App Actions / Shortcut deep link (natlu://assistant/... or https://.../assistant/...)
        if (action == Intent.ACTION_VIEW) {
            val data = intent.data ?: return null
            val scheme = data.scheme?.lowercase(Locale.ROOT) ?: ""
            val host = data.host?.lowercase(Locale.ROOT) ?: ""
            val path = data.path?.lowercase(Locale.ROOT) ?: ""
            val isVoiceScheme = (scheme == "natlu" || scheme == "miqro" || scheme == "ngabar") &&
                (host == "assistant" || host == "voice" || host == "open" || host == "play" ||
                 host == "recite" || host == "continue" || host == "tafsir" ||
                 host == "pause" || host == "stop" || host == "search")
            val isHttpsAssistant = (scheme == "https" || scheme == "http") &&
                path.contains("/assistant")
            if (isVoiceScheme || isHttpsAssistant) {
                return data.toString()
            }
        }
        return null
    }

    private fun handleVoiceAssistantIntent(intent: Intent?) {
        val commandUri = extractVoiceAssistantCommandUri(intent) ?: return
        val channel = voiceAssistantChannel
        if (channel != null) {
            Handler(Looper.getMainLooper()).post {
                try {
                    channel.invokeMethod("onVoiceCommand", commandUri)
                } catch (_: Throwable) {
                    pendingVoiceCommandUri = commandUri
                }
            }
        } else {
            pendingVoiceCommandUri = commandUri
        }
    }

    private fun updateDynamicLastReadShortcut(
        surah: Int,
        ayah: Int,
        surahName: String,
        isIndonesian: Boolean
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        try {
            val sm = getSystemService(ShortcutManager::class.java) ?: return
            val shortLabel = "$surahName : $ayah"
            val longLabel = if (isIndonesian) {
                "Lanjutkan $surahName ayat $ayah"
            } else {
                "Continue $surahName ayah $ayah"
            }
            val launchIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("natlu://assistant/open?src=shortcut&surah=$surah&ayah=$ayah"),
                this,
                MainActivity::class.java
            )
            val shortcut = ShortcutInfo.Builder(this, "dynamic_last_read")
                .setShortLabel(shortLabel)
                .setLongLabel(longLabel)
                .setIcon(Icon.createWithResource(this, R.drawable.ic_widget_book))
                .setIntent(launchIntent)
                .setRank(0)
                .build()
            sm.dynamicShortcuts = listOf(shortcut)
        } catch (_: Throwable) {
        }
    }

    private fun startSpeechCommandListening(locale: String): Boolean {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            speechCommandChannel?.invokeMethod("onError", mapOf("code" to -1, "message" to "unavailable"))
            return false
        }
        try {
            stopSpeechCommandListening()
            val recognizer = SpeechRecognizer.createSpeechRecognizer(this)
            speechRecognizer = recognizer
            speechRecognizerActive = true

            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    speechCommandChannel?.invokeMethod("onReady", null)
                }

                override fun onBeginningOfSpeech() {}

                override fun onRmsChanged(rmsdB: Float) {
                    val norm = ((rmsdB + 2.0f) / 12.0f).coerceIn(0.0f, 1.0f).toDouble()
                    speechCommandChannel?.invokeMethod("onRms", norm)
                }

                override fun onBufferReceived(buffer: ByteArray?) {}

                override fun onEndOfSpeech() {
                    speechCommandChannel?.invokeMethod("onEndOfSpeech", null)
                }

                override fun onError(error: Int) {
                    speechRecognizerActive = false
                    val msg = when (error) {
                        SpeechRecognizer.ERROR_AUDIO -> "audio"
                        SpeechRecognizer.ERROR_CLIENT -> "client"
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network"
                        SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
                        SpeechRecognizer.ERROR_SERVER -> "server"
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "timeout"
                        else -> "error_$error"
                    }
                    speechCommandChannel?.invokeMethod("onError", mapOf("code" to error, "message" to msg))
                }

                override fun onResults(results: Bundle?) {
                    speechRecognizerActive = false
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.filter { it.isNotBlank() }
                        ?: emptyList()
                    speechCommandChannel?.invokeMethod(
                        "onResult",
                        mapOf(
                            "text" to (matches.firstOrNull() ?: ""),
                            "candidates" to matches
                        )
                    )
                }

                override fun onPartialResults(partialResults: Bundle?) {
                    val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.filter { it.isNotBlank() }
                        ?: emptyList()
                    if (matches.isNotEmpty()) {
                        speechCommandChannel?.invokeMethod(
                            "onPartial",
                            mapOf(
                                "text" to matches.first(),
                                "candidates" to matches
                            )
                        )
                    }
                }

                override fun onEvent(eventType: Int, params: Bundle?) {}
            })

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 6)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1400L)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 1100L)
            }
            recognizer.startListening(intent)
            return true
        } catch (t: Throwable) {
            speechRecognizerActive = false
            speechCommandChannel?.invokeMethod("onError", mapOf("code" to -2, "message" to (t.message ?: "failed")))
            return false
        }
    }

    private fun stopSpeechCommandListening() {
        speechRecognizerActive = false
        try {
            speechRecognizer?.cancel()
            speechRecognizer?.destroy()
        } catch (_: Throwable) {}
        speechRecognizer = null
    }

    private fun destroySpeechCommandRecognizer() {
        Handler(Looper.getMainLooper()).post {
            stopSpeechCommandListening()
        }
    }

    private fun applyBestTtsLocale(tts: TextToSpeech, lang: String): Int {
        val cleaned = lang.trim().replace('_', '-')
        if (cleaned.isNotEmpty()) {
            val tagLocale = Locale.forLanguageTag(cleaned)
            var res = tts.setLanguage(tagLocale)
            if (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED) {
                return res
            }
            val baseLang = cleaned.substringBefore('-')
            if (baseLang.isNotEmpty()) {
                res = tts.setLanguage(Locale(baseLang))
                if (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED) {
                    return res
                }
            }
            // Malay fallback to Indonesian if ms-MY voice data is not installed
            if (baseLang.equals("ms", ignoreCase = true)) {
                res = tts.setLanguage(Locale("id", "ID"))
                if (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED) {
                    return res
                }
            }
        }
        return tts.setLanguage(Locale.getDefault())
    }

    private fun dispatchTtsFinished(utteranceId: String?) {
        val id = utteranceId ?: ""
        runOnUiThread {
            if (id.startsWith("trans_tts_")) {
                translationTtsChannel?.invokeMethod("onTtsFinished", mapOf("utteranceId" to id))
            } else {
                iqroTtsChannel?.invokeMethod("onTtsFinished", mapOf("utteranceId" to id))
            }
        }
    }

    private fun ensureIqroTtsReady(lang: String = "ar", callback: (Boolean) -> Unit) {
        if (iqroTtsReady && iqroTts != null) {
            try {
                iqroTts?.let { applyBestTtsLocale(it, lang) }
            } catch (_: Throwable) {}
            callback(true)
            return
        }
        pendingTtsCallbacks.add(callback)
        if (iqroTtsInitializing) return

        iqroTtsInitializing = true
        try {
            var engine: TextToSpeech? = null
            engine = TextToSpeech(applicationContext) { status ->
                Handler(Looper.getMainLooper()).post {
                    val ttsEngine = engine
                    iqroTtsInitializing = false
                    var ok = false
                    if (status == TextToSpeech.SUCCESS && ttsEngine != null) {
                        try {
                            applyBestTtsLocale(ttsEngine, lang)
                            ttsEngine.setAudioAttributes(
                                android.media.AudioAttributes.Builder()
                                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                                    .build()
                            )
                            ttsEngine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                                override fun onStart(utteranceId: String?) {}
                                override fun onDone(utteranceId: String?) {
                                    dispatchTtsFinished(utteranceId)
                                }

                                @Deprecated("Deprecated in Java")
                                override fun onError(utteranceId: String?) {
                                    dispatchTtsFinished(utteranceId)
                                }

                                override fun onError(utteranceId: String?, errorCode: Int) {
                                    dispatchTtsFinished(utteranceId)
                                }

                                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                                    dispatchTtsFinished(utteranceId)
                                }
                            })
                            iqroTts = ttsEngine
                            iqroTtsReady = true
                            ok = true
                        } catch (_: Throwable) {
                            iqroTts = null
                            iqroTtsReady = false
                            ok = false
                        }
                    } else {
                        iqroTts = null
                        iqroTtsReady = false
                    }

                    val callbacks = pendingTtsCallbacks.toList()
                    pendingTtsCallbacks.clear()
                    for (cb in callbacks) {
                        cb(ok)
                    }
                }
            }
        } catch (_: Throwable) {
            iqroTtsInitializing = false
            iqroTtsReady = false
            val callbacks = pendingTtsCallbacks.toList()
            pendingTtsCallbacks.clear()
            for (cb in callbacks) {
                cb(false)
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_AUDIO_IMPORT) {
            val pending = pendingAudioImportResult
            pendingAudioImportResult = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending?.success(null)
                return
            }
            Thread {
                val decoded = AudioImportHelper.decodeUriTo16kPcmFile(this, uri, cacheDir)
                runOnUiThread {
                    pending?.success(decoded)
                }
            }.start()
            return
        }
        if (requestCode == REQ_SCREEN_RECORD) {
            val pendingResult = pendingScreenRecordResult
            pendingScreenRecordResult = null

            if (resultCode != Activity.RESULT_OK || data == null) {
                pendingResult?.success(false)
                return
            }

            val (recW, recH, dpi) = computeRecordingDimensions(pendingEncoderProfile)
            ScreenRecordService.pendingResultCode = resultCode
            ScreenRecordService.pendingResultData = data

            val serviceIntent = Intent(this, ScreenRecordService::class.java).apply {
                action = ScreenRecordService.ACTION_START
                putExtra(ScreenRecordService.EXTRA_OUTPUT_PATH, pendingOutputPath)
                putExtra(ScreenRecordService.EXTRA_RTMP_URL, pendingRtmpUrl)
                putExtra(ScreenRecordService.EXTRA_ENCODER_PROFILE, pendingEncoderProfile)
                putExtra(ScreenRecordService.EXTRA_WIDTH, recW)
                putExtra(ScreenRecordService.EXTRA_HEIGHT, recH)
                putExtra(ScreenRecordService.EXTRA_DPI, dpi)
                putExtra(ScreenRecordService.EXTRA_CAPTURE_MIC, pendingCaptureMic)
                putExtra(ScreenRecordService.EXTRA_IN_MAGLIS, pendingInMaglis)
                putExtra(ScreenRecordService.EXTRA_EXTERNAL_MIC_ACTIVE, pendingExternalMicActive)
            }
            ContextCompat.startForegroundService(this, serviceIntent)
            pendingResult?.success(true)
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun computeRecordingDimensions(encoderProfile: String): Triple<Int, Int, Int> {
        val rawW: Int
        val rawH: Int
        val dpi: Int

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windowManager.currentWindowMetrics.bounds
            rawW = bounds.width()
            rawH = bounds.height()
            dpi = resources.configuration.densityDpi
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.getRealMetrics(dm)
            rawW = dm.widthPixels
            rawH = dm.heightPixels
            dpi = dm.densityDpi
        }

        val isLight = encoderProfile == "light"
        val maxLimit = if (isLight) 960.0 else 1280.0
        val maxSide = max(rawW, rawH).toDouble()
        val scale = if (maxSide > maxLimit) maxLimit / maxSide else 1.0
        val targetW = max(320, ((rawW * scale) / 16.0).roundToInt() * 16)
        val targetH = max(320, ((rawH * scale) / 16.0).roundToInt() * 16)
        val maxDpi = if (isLight) 320 else 480
        return Triple(targetW, targetH, min(dpi, maxDpi))
    }

    private fun saveVideoFileToGallery(srcPath: String, displayName: String): Boolean {
        if (srcPath.isEmpty()) return false
        val srcFile = File(srcPath)
        if (!srcFile.exists() || !srcFile.isFile) return false

        val safeName = if (displayName.endsWith(".mp4", ignoreCase = true)) {
            displayName
        } else {
            "$displayName.mp4"
        }

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Video.Media.DISPLAY_NAME, safeName)
                    put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                    put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/Ngabar")
                    put(MediaStore.Video.Media.IS_PENDING, 1)
                }
                val resolver = contentResolver
                val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return false

                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(srcFile).use { input ->
                        input.copyTo(out)
                    }
                } ?: return false

                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                true
            } else {
                @Suppress("DEPRECATION")
                val moviesDir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES),
                    "Ngabar"
                )
                if (!moviesDir.exists()) moviesDir.mkdirs()
                val destFile = File(moviesDir, safeName)
                srcFile.copyTo(destFile, overwrite = true)
                true
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun isRemoteVoiceCaptureActive(): Boolean {
        return tvModeOverrideFromFlutter || isTelevisionDevice()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val isVoiceKey = event.keyCode == KeyEvent.KEYCODE_VOICE_ASSIST ||
            event.keyCode == KeyEvent.KEYCODE_ASSIST ||
            event.keyCode == KeyEvent.KEYCODE_SEARCH ||
            event.keyCode == KeyEvent.KEYCODE_MEDIA_RECORD
        if (isRemoteVoiceCaptureActive() &&
            isVoiceKey &&
            (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount > 0) {
                return true
            }
            tvRemoteChannel?.invokeMethod(
                "onRemoteVoiceKey",
                mapOf(
                    "keyCode" to event.keyCode,
                    "action" to (if (event.action == KeyEvent.ACTION_DOWN) "down" else "up"),
                    "repeatCount" to event.repeatCount,
                    "deviceName" to (event.device?.name ?: ""),
                    "isSearch" to (event.keyCode == KeyEvent.KEYCODE_SEARCH),
                    "isRecordKey" to (event.keyCode == KeyEvent.KEYCODE_MEDIA_RECORD)
                )
            )
            return true
        }

        if (prayerRingCaptureEnabled &&
            (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP)
        ) {
            if (handlePrayerRingKeyEvent(event)) {
                return true
            }
        }

        if (wearableSessionEnabled && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val mediaCommand = when (event.keyCode) {
                KeyEvent.KEYCODE_MEDIA_NEXT -> "next"
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "previous"
                KeyEvent.KEYCODE_MEDIA_PLAY -> "play"
                KeyEvent.KEYCODE_MEDIA_PAUSE -> "pause"
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> "playPause"
                KeyEvent.KEYCODE_MEDIA_STOP -> "stop"
                else -> null
            }
            if (mediaCommand != null) {
                dispatchWearableMediaCommand(mediaCommand, "key_event")
                return true
            }
        }

        return super.dispatchKeyEvent(event)
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (prayerRingCaptureEnabled &&
            prayerRingCapturePointerSwipe &&
            handlePrayerRingExternalPointerTouch(ev)
        ) {
            return true
        }
        return super.dispatchTouchEvent(ev)
    }

    override fun onGenericMotionEvent(event: MotionEvent): Boolean {
        if (prayerRingCaptureEnabled) {
            if (handlePrayerRingJoystickMotion(event)) {
                return true
            }
            if (prayerRingCapturePointerSwipe && handlePrayerRingPointerScroll(event)) {
                return true
            }
        }
        return super.onGenericMotionEvent(event)
    }

    private fun isExternalHidDevice(device: InputDevice?): Boolean {
        if (device == null) return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                device.isExternal
            } else {
                !device.isVirtual && device.id > 0
            }
        } catch (_: Throwable) {
            !device.isVirtual
        }
    }

    /**
     * Distinguishes synthetic swipe/tap events emitted by external Bluetooth HID
     * TikTok / E-Book page-turner remotes (D01 / D07 / Y1 / B10 / J2) from the
     * phone's built-in finger touchscreen so normal finger touch is NEVER blocked.
     */
    private fun isExternalBluetoothPointer(event: MotionEvent): Boolean {
        val dev = event.device ?: return false
        if (dev.isVirtual) return false
        val src = event.source
        val isMouse = (src and InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE ||
            (src and InputDevice.SOURCE_MOUSE_RELATIVE) == InputDevice.SOURCE_MOUSE_RELATIVE ||
            (src and InputDevice.SOURCE_TOUCHPAD) == InputDevice.SOURCE_TOUCHPAD ||
            (src and InputDevice.SOURCE_TRACKBALL) == InputDevice.SOURCE_TRACKBALL
        val isToolMouse = event.pointerCount > 0 &&
            event.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE
        val isTouch = (src and InputDevice.SOURCE_TOUCHSCREEN) == InputDevice.SOURCE_TOUCHSCREEN ||
            (src and InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Authoritative Linux BUS_BLUETOOTH/BUS_USB check on Android 10+:
            // built-in touchscreen is ALWAYS isExternal == false.
            return dev.isExternal && (isTouch || isMouse || isToolMouse)
        }
        // Android 9 and below fallback: never intercept built-in I2C touchscreen (vendorId == 0)
        if (isMouse || isToolMouse) return true
        if (isTouch && (dev.vendorId != 0 || dev.productId != 0)) {
            val lower = (dev.name ?: "").lowercase(Locale.ROOT)
            val looksBuiltIn = lower.contains("touchscreen") ||
                lower.contains("goodix") ||
                lower.contains("synaptics") ||
                lower.contains("focaltech") ||
                lower.contains("novatek") ||
                lower.contains("himax") ||
                lower.contains("ilitek") ||
                lower.contains("mtk-tpd")
            return !looksBuiltIn
        }
        return false
    }

    private fun currentDisplayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.rotation ?: Surface.ROTATION_0
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            }
        } catch (_: Throwable) {
            Surface.ROTATION_0
        }
    }

    /**
     * Converts screen-space drag deltas (rotated by Android's TouchInputMapper
     * when the display rotates to Landscape / Reverse Landscape / 180°) back
     * into the device's natural ROTATION_0 physical axes so Bluetooth TikTok
     * HID digitizer buttons (▲ ▼ ◄ ►) always emit identical SWIPE_* signals
     * in Portrait, Landscape (90°), Upside-Down (180°), and Reverse Landscape (270°).
     */
    private fun unrotateTouchDeltaToNatural(
        dx: Float,
        dy: Float,
        displayRotation: Int
    ): Pair<Float, Float> {
        return when (displayRotation) {
            Surface.ROTATION_90 -> Pair(-dy, dx)
            Surface.ROTATION_180 -> Pair(-dx, -dy)
            Surface.ROTATION_270 -> Pair(dy, -dx)
            else -> Pair(dx, dy)
        }
    }

    private fun finishPrayerRingPointerGesture(allowTap: Boolean) {
        val rawDx = btPointerLastX - btPointerStartX
        val rawDy = btPointerLastY - btPointerStartY
        val dist = hypot(rawDx.toDouble(), rawDy.toDouble()).toFloat()
        val swipeThresholdPx = 16f * resources.displayMetrics.density

        if (dist >= swipeThresholdPx) {
            val isTouchDigitizer =
                (btPointerSource and InputDevice.SOURCE_TOUCHSCREEN) == InputDevice.SOURCE_TOUCHSCREEN ||
                (btPointerSource and InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS
            val (dx, dy) = if (isTouchDigitizer) {
                unrotateTouchDeltaToNatural(rawDx, rawDy, currentDisplayRotation())
            } else {
                Pair(rawDx, rawDy)
            }
            val keyId = if (abs(dx) >= abs(dy)) {
                if (dx > 0f) "SWIPE_RIGHT" else "SWIPE_LEFT"
            } else {
                if (dy < 0f) "SWIPE_UP" else "SWIPE_DOWN"
            }
            dispatchPrayerRingSignal(
                keyId = keyId,
                keyCode = 0,
                action = "down",
                deviceName = btPointerDeviceName,
                isExternal = true,
                source = "bt_swipe"
            )
        } else if (allowTap) {
            dispatchPrayerRingSignal(
                keyId = "BT_POINTER_TAP",
                keyCode = 0,
                action = "down",
                deviceName = btPointerDeviceName,
                isExternal = true,
                source = "bt_tap"
            )
        }
    }

    private fun handlePrayerRingExternalPointerTouch(event: MotionEvent): Boolean {
        if (!btPointerActive && !isExternalBluetoothPointer(event)) return false
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!isExternalBluetoothPointer(event)) return false
                btPointerActive = true
                btPointerSource = event.source
                btPointerStartX = event.rawX
                btPointerStartY = event.rawY
                btPointerLastX = event.rawX
                btPointerLastY = event.rawY
                btPointerDeviceName = event.device?.name ?: "Bluetooth TikTok Remote"
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (!btPointerActive) return false
                btPointerLastX = event.rawX
                btPointerLastY = event.rawY
                return true
            }
            MotionEvent.ACTION_UP -> {
                if (!btPointerActive) return false
                btPointerLastX = event.rawX
                btPointerLastY = event.rawY
                btPointerActive = false
                finishPrayerRingPointerGesture(allowTap = true)
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                if (!btPointerActive) return false
                btPointerActive = false
                // In Landscape + immersive mode, SystemUI edge gestures can cancel a
                // remote swipe mid-flight; still dispatch if a clear swipe occurred.
                finishPrayerRingPointerGesture(allowTap = false)
                return true
            }
            else -> return btPointerActive
        }
    }

    private fun handlePrayerRingPointerScroll(event: MotionEvent): Boolean {
        if (event.action != MotionEvent.ACTION_SCROLL) return false
        if (!isExternalBluetoothPointer(event)) return false
        val vscroll = event.getAxisValue(MotionEvent.AXIS_VSCROLL)
        val hscroll = event.getAxisValue(MotionEvent.AXIS_HSCROLL)
        val keyId = when {
            abs(vscroll) >= abs(hscroll) && abs(vscroll) > 0.05f ->
                if (vscroll < 0f) "SWIPE_UP" else "SWIPE_DOWN"
            abs(hscroll) > 0.05f ->
                if (hscroll > 0f) "SWIPE_RIGHT" else "SWIPE_LEFT"
            else -> return false
        }
        dispatchPrayerRingSignal(
            keyId = keyId,
            keyCode = 0,
            action = "down",
            deviceName = event.device?.name ?: "Bluetooth Scroll Remote",
            isExternal = true,
            source = "bt_scroll"
        )
        return true
    }

    private fun handlePrayerRingKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        val isVolumeKey = code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN
        val isBackKey = code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE
        val device = event.device
        val external = isExternalHidDevice(device)

        val isSupportedRingKey = when (code) {
            KeyEvent.KEYCODE_VOLUME_UP,
            KeyEvent.KEYCODE_VOLUME_DOWN,
            KeyEvent.KEYCODE_MEDIA_NEXT,
            KeyEvent.KEYCODE_MEDIA_PREVIOUS,
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_MEDIA_PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE,
            KeyEvent.KEYCODE_MEDIA_STOP,
            KeyEvent.KEYCODE_HEADSETHOOK,
            KeyEvent.KEYCODE_DPAD_UP,
            KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT,
            KeyEvent.KEYCODE_DPAD_RIGHT,
            KeyEvent.KEYCODE_DPAD_CENTER,
            KeyEvent.KEYCODE_ENTER,
            KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_SPACE,
            KeyEvent.KEYCODE_PAGE_UP,
            KeyEvent.KEYCODE_PAGE_DOWN,
            KeyEvent.KEYCODE_CAMERA,
            KeyEvent.KEYCODE_BUTTON_A,
            KeyEvent.KEYCODE_BUTTON_B,
            KeyEvent.KEYCODE_BUTTON_C,
            KeyEvent.KEYCODE_BUTTON_X,
            KeyEvent.KEYCODE_BUTTON_Y,
            KeyEvent.KEYCODE_BUTTON_Z,
            KeyEvent.KEYCODE_BUTTON_L1,
            KeyEvent.KEYCODE_BUTTON_R1,
            KeyEvent.KEYCODE_BUTTON_L2,
            KeyEvent.KEYCODE_BUTTON_R2,
            KeyEvent.KEYCODE_BUTTON_THUMBL,
            KeyEvent.KEYCODE_BUTTON_THUMBR,
            KeyEvent.KEYCODE_BUTTON_START,
            KeyEvent.KEYCODE_BUTTON_SELECT -> true
            KeyEvent.KEYCODE_BACK,
            KeyEvent.KEYCODE_ESCAPE -> external && prayerRingBlockBack
            else -> external
        }

        if (!isSupportedRingKey) return false
        if (isVolumeKey && !prayerRingBlockVolume && !external) return false
        if (isBackKey && (!external || !prayerRingBlockBack)) return false

        // Consume key repeats cleanly without spamming Flutter
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount > 0) {
            return true
        }

        val keyLabel = KeyEvent.keyCodeToString(code)
        dispatchPrayerRingSignal(
            keyId = keyLabel,
            keyCode = code,
            action = if (event.action == KeyEvent.ACTION_DOWN) "down" else "up",
            deviceName = device?.name ?: (if (isVolumeKey) "Volume / Shutter" else "Bluetooth Ring"),
            isExternal = external,
            source = "key_event"
        )
        return true
    }

    private fun handlePrayerRingJoystickMotion(event: MotionEvent): Boolean {
        val isJoystick = (event.source and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK ||
            (event.source and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
            (event.source and InputDevice.SOURCE_DPAD) == InputDevice.SOURCE_DPAD
        if (!isJoystick || event.action != MotionEvent.ACTION_MOVE) return false

        val ax = event.getAxisValue(MotionEvent.AXIS_X)
        val ay = event.getAxisValue(MotionEvent.AXIS_Y)
        val hx = event.getAxisValue(MotionEvent.AXIS_HAT_X)
        val hy = event.getAxisValue(MotionEvent.AXIS_HAT_Y)

        val x = if (abs(hx) > abs(ax)) hx else ax
        val y = if (abs(hy) > abs(ay)) hy else ay
        val mag = max(abs(x), abs(y))

        val threshold = 0.65f
        val releaseThreshold = 0.30f

        if (mag < releaseThreshold) {
            if (lastRingJoystickDir != null) {
                val released = lastRingJoystickDir!!
                lastRingJoystickDir = null
                dispatchPrayerRingSignal(
                    keyId = released,
                    keyCode = 0,
                    action = "up",
                    deviceName = event.device?.name ?: "R1 Ring Joystick",
                    isExternal = true,
                    source = "joystick"
                )
            }
            return true
        }

        if (mag >= threshold) {
            val dir = if (abs(x) >= abs(y)) {
                if (x > 0f) "JOY_RIGHT" else "JOY_LEFT"
            } else {
                if (y > 0f) "JOY_DOWN" else "JOY_UP"
            }
            if (dir != lastRingJoystickDir) {
                lastRingJoystickDir = dir
                dispatchPrayerRingSignal(
                    keyId = dir,
                    keyCode = 0,
                    action = "down",
                    deviceName = event.device?.name ?: "R1 Ring Joystick",
                    isExternal = true,
                    source = "joystick"
                )
            }
            return true
        }
        return false
    }

    private fun dispatchPrayerRingSignal(
        keyId: String,
        keyCode: Int,
        action: String,
        deviceName: String,
        isExternal: Boolean,
        source: String
    ) {
        Handler(Looper.getMainLooper()).post {
            try {
                prayerRingChannel?.invokeMethod(
                    "onRingKey",
                    mapOf(
                        "keyId" to keyId,
                        "keyCode" to keyCode,
                        "action" to action,
                        "deviceName" to deviceName,
                        "isExternal" to isExternal,
                        "source" to source
                    )
                )
            } catch (_: Throwable) {}
        }
    }

    private fun collectConnectedRingInputDevices(): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        try {
            for (id in InputDevice.getDeviceIds()) {
                val dev = InputDevice.getDevice(id) ?: continue
                if (dev.isVirtual) continue
                val external = isExternalHidDevice(dev)
                val sources = dev.sources
                val hasGamepad = (sources and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD
                val hasJoystick = (sources and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
                val hasDpad = (sources and InputDevice.SOURCE_DPAD) == InputDevice.SOURCE_DPAD
                val hasKeyboard = (sources and InputDevice.SOURCE_KEYBOARD) == InputDevice.SOURCE_KEYBOARD &&
                    dev.keyboardType != InputDevice.KEYBOARD_TYPE_NONE
                val hasMouse = (sources and InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE ||
                    (sources and InputDevice.SOURCE_TOUCHPAD) == InputDevice.SOURCE_TOUCHPAD
                val hasExternalTouch = external &&
                    ((sources and InputDevice.SOURCE_TOUCHSCREEN) == InputDevice.SOURCE_TOUCHSCREEN ||
                        (sources and InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS)

                if (!external && !hasGamepad && !hasJoystick) continue
                val name = dev.name ?: "Bluetooth HID"
                // Filter out common built-in phone buttons/fingerprint sensors if marked external on some OEMs
                val lower = name.lowercase(Locale.ROOT)
                if (!hasGamepad && !hasJoystick &&
                    (lower.contains("fingerprint") || lower.contains("uinput") || lower.contains("gpio-keys"))
                ) {
                    continue
                }

                val tags = mutableListOf<String>()
                if (hasJoystick) tags.add("Joystick")
                if (hasGamepad) tags.add("Gamepad")
                if (hasDpad) tags.add("D-Pad")
                if (hasKeyboard) tags.add("HID Key")
                if (hasExternalTouch || hasMouse) tags.add("TikTok Swipe")
                if (tags.isEmpty()) tags.add("HID Remote")

                result.add(
                    mapOf(
                        "id" to id,
                        "name" to name,
                        "isExternal" to external,
                        "sourcesLabel" to tags.joinToString(" • "),
                        "hasJoystick" to hasJoystick,
                        "hasGamepad" to hasGamepad,
                        "hasDpad" to hasDpad,
                        "hasKeyboard" to hasKeyboard,
                        "hasPointerSwipe" to (hasExternalTouch || hasMouse)
                    )
                )
            }
        } catch (_: Throwable) {}
        return result
    }

    override fun onSearchRequested(): Boolean {
        if (isRemoteVoiceCaptureActive()) {
            tvRemoteChannel?.invokeMethod(
                "onRemoteVoiceKey",
                mapOf(
                    "keyCode" to KeyEvent.KEYCODE_SEARCH,
                    "action" to "tap",
                    "repeatCount" to 0,
                    "deviceName" to "tv_search_intent",
                    "isSearch" to true,
                    "isRecordKey" to false
                )
            )
            return true
        }
        return super.onSearchRequested()
    }

    private fun collectAudioInputDiagnostics(): Map<String, Any> {
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val inputs = try {
            am?.getDevices(AudioManager.GET_DEVICES_INPUTS)?.toList() ?: emptyList()
        } catch (_: Throwable) {
            emptyList()
        }

        val mapped = inputs.map { dev ->
            val typeName = audioDeviceTypeToString(dev.type)
            val label = (dev.productName ?: "").toString()
            val lower = label.lowercase(Locale.ROOT)
            val isBle = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                (dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    dev.type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                    dev.type == AudioDeviceInfo.TYPE_BLE_BROADCAST)
            val isUsb = dev.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                dev.type == AudioDeviceInfo.TYPE_USB_ACCESSORY ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    dev.type == AudioDeviceInfo.TYPE_USB_HEADSET)
            val isSco = dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP
            val hasRemoteHint = lower.contains("remote") ||
                lower.contains("atv") ||
                lower.contains("voice") ||
                lower.contains("ble") ||
                lower.contains("xiaomi") ||
                lower.contains("sony") ||
                lower.contains("tcl") ||
                lower.contains("hisense") ||
                lower.contains("shield") ||
                lower.contains("chromecast") ||
                lower.contains("dongle") ||
                lower.contains("airmouse") ||
                lower.contains("rc")
            val persistentId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                dev.address.isNotEmpty()
            ) {
                "${dev.type}:${dev.address}"
            } else {
                "${dev.id}"
            }

            mapOf(
                "id" to dev.id.toString(),
                "persistentId" to persistentId,
                "productName" to label,
                "type" to dev.type,
                "typeName" to typeName,
                "sampleRates" to dev.sampleRates.toList(),
                "isRemoteCandidate" to (isBle || isUsb || isSco || hasRemoteHint)
            )
        }

        return mapOf(
            "isTv" to isTelevisionDevice(),
            "hasMicrophoneFeature" to packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
            "isBluetoothScoAvailableOffCall" to (am?.isBluetoothScoAvailableOffCall ?: false),
            "isBluetoothScoOn" to @Suppress("DEPRECATION") (am?.isBluetoothScoOn ?: false),
            "inputs" to mapped
        )
    }

    private fun audioDeviceTypeToString(type: Int): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                type == AudioDeviceInfo.TYPE_BLE_BROADCAST
            ) {
                return "bluetoothLe"
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            type == AudioDeviceInfo.TYPE_USB_HEADSET
        ) {
            return "usb"
        }
        return when (type) {
            AudioDeviceInfo.TYPE_BUILTIN_MIC -> "builtIn"
            AudioDeviceInfo.TYPE_WIRED_HEADSET -> "wiredHeadset"
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetoothSco"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bluetoothA2dp"
            AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
            AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL, AudioDeviceInfo.TYPE_AUX_LINE -> "lineIn"
            AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC -> "hdmi"
            AudioDeviceInfo.TYPE_REMOTE_SUBMIX -> "remoteSubmix"
            else -> "unknown"
        }
    }

    private fun prepareTvRemoteAudioRoute(preferSco: Boolean): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
            if (preferSco && am.isBluetoothScoAvailableOffCall) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val commDev = am.availableCommunicationDevices.firstOrNull { dev ->
                        dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
                    }
                    if (commDev != null) {
                        am.setCommunicationDevice(commDev)
                        tvScoStartedByBridge = true
                    }
                } else {
                    @Suppress("DEPRECATION")
                    if (!am.isBluetoothScoOn) {
                        am.startBluetoothSco()
                        am.isBluetoothScoOn = true
                        tvScoStartedByBridge = true
                    }
                }
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun releaseTvRemoteAudioRoute() {
        if (!tvScoStartedByBridge) return
        tvScoStartedByBridge = false
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.clearCommunicationDevice()
            } else {
                @Suppress("DEPRECATION")
                if (am.isBluetoothScoOn) {
                    am.stopBluetoothSco()
                    am.isBluetoothScoOn = false
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun isTelevisionDevice(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        val uiType = uiModeManager?.currentModeType
            ?: (resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK)
        if (uiType == Configuration.UI_MODE_TYPE_TELEVISION) return true
        return packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) &&
            !packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }

    private fun isTabletOrLargeDevice(): Boolean {
        return resources.configuration.smallestScreenWidthDp >= 600
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            packageManager.getPackageInfo(packageName, 0)

            // Validate that the app was actually installed by Google Play Store.
            // Sideloaded apps or alternative stores (like MicroG environments)
            // will crash or fail if Play Core APIs are invoked.
            val installer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                packageManager.getInstallSourceInfo(applicationContext.packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                packageManager.getInstallerPackageName(applicationContext.packageName)
            }

            installer == packageName
        } catch (e: Exception) {
            false
        }
    }

    private fun findInstalledSocialPackage(platform: String): String? {
        val candidates = when (platform.lowercase()) {
            "youtube" -> listOf("com.google.android.youtube")
            "tiktok" -> listOf("com.zhiliaoapp.musically", "com.ss.android.ugc.trill")
            "facebook" -> listOf("com.facebook.katana", "com.facebook.lite")
            else -> emptyList()
        }
        for (pkg in candidates) {
            try {
                packageManager.getPackageInfo(pkg, 0)
                return pkg
            } catch (_: Throwable) {
            }
        }
        return null
    }

    private fun prepareShareableVideoUri(srcPath: String): Uri? {
        if (srcPath.isEmpty()) return null
        val srcFile = File(srcPath)
        if (!srcFile.exists() || !srcFile.isFile) return null
        val authority = "$packageName.ngabar.fileprovider"

        // Try direct FileProvider URI first
        try {
            return FileProvider.getUriForFile(this, authority, srcFile)
        } catch (_: Throwable) {
        }

        // Otherwise stage cleanly into cacheDir/shared_videos (covered by <cache-path>)
        return try {
            val shareDir = File(cacheDir, "shared_videos")
            if (!shareDir.exists()) shareDir.mkdirs()
            // Remove older staged files so cache never grows unbounded
            shareDir.listFiles()?.forEach { old ->
                if (old.isFile && old.name != srcFile.name) {
                    old.delete()
                }
            }
            val dest = File(shareDir, srcFile.name)
            if (!dest.exists() || dest.length() != srcFile.length()) {
                srcFile.copyTo(dest, overwrite = true)
            }
            FileProvider.getUriForFile(this, authority, dest)
        } catch (_: Throwable) {
            null
        }
    }

    private fun launchSocialVideoShare(
        contentUri: Uri,
        platform: String,
        caption: String,
        title: String
    ): Boolean {
        val pkg = findInstalledSocialPackage(platform) ?: return false

        if (caption.isNotEmpty()) {
            try {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                cm?.setPrimaryClip(ClipData.newPlainText("ngabar_caption", caption))
            } catch (_: Throwable) {
            }
        }

        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "video/mp4"
            putExtra(Intent.EXTRA_STREAM, contentUri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            if (caption.isNotEmpty()) {
                putExtra(Intent.EXTRA_TEXT, caption)
            }
            clipData = ClipData.newRawUri("ngabar_video", contentUri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            setPackage(pkg)
        }

        return try {
            val resolved = shareIntent.resolveActivity(packageManager) ?: return false
            grantUriPermission(
                resolved.packageName,
                contentUri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            startActivity(shareIntent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    // ── Smartwatch / Bluetooth AVRCP MediaSession (Play Store FGS-safe) ──────

    private fun ensureWearableMediaSession(): MediaSession? {
        if (!wearableSessionEnabled) return null
        wearableMediaSession?.let { existing ->
            if (!existing.isActive) {
                try {
                    existing.isActive = true
                } catch (_: Throwable) {}
            }
            return existing
        }

        return try {
            val session = MediaSession(applicationContext, "MiQroWearableSession")
            @Suppress("DEPRECATION")
            session.setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            session.setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    dispatchWearableMediaCommand("play", "avrcp")
                }

                override fun onPause() {
                    dispatchWearableMediaCommand("pause", "avrcp")
                }

                override fun onSkipToNext() {
                    dispatchWearableMediaCommand("next", "avrcp")
                }

                override fun onSkipToPrevious() {
                    dispatchWearableMediaCommand("previous", "avrcp")
                }

                override fun onStop() {
                    dispatchWearableMediaCommand("stop", "avrcp")
                }

                override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                    val keyEvent: KeyEvent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                    }
                    if (keyEvent != null && keyEvent.action == KeyEvent.ACTION_DOWN) {
                        val cmd = when (keyEvent.keyCode) {
                            KeyEvent.KEYCODE_MEDIA_NEXT -> "next"
                            KeyEvent.KEYCODE_MEDIA_PREVIOUS -> "previous"
                            KeyEvent.KEYCODE_MEDIA_PLAY -> "play"
                            KeyEvent.KEYCODE_MEDIA_PAUSE -> "pause"
                            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                            KeyEvent.KEYCODE_HEADSETHOOK -> "playPause"
                            KeyEvent.KEYCODE_MEDIA_STOP -> "stop"
                            else -> null
                        }
                        if (cmd != null) {
                            dispatchWearableMediaCommand(cmd, "avrcp_btn")
                            return true
                        }
                    }
                    return super.onMediaButtonEvent(mediaButtonIntent)
                }
            }, Handler(Looper.getMainLooper()))

            session.setPlaybackState(buildWearablePlaybackState(isPlaying = false, positionMs = 0L))
            session.isActive = true
            wearableMediaSession = session
            session
        } catch (_: Throwable) {
            null
        }
    }

    private fun buildWearablePlaybackState(isPlaying: Boolean, positionMs: Long): PlaybackState {
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP
        val state = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        val speed = if (isPlaying) 1.0f else 0.0f
        return PlaybackState.Builder()
            .setActions(actions)
            .setState(state, positionMs, speed)
            .build()
    }

    private fun updateWearableMediaMetadata(
        title: String,
        artist: String,
        album: String,
        isPlaying: Boolean,
        positionMs: Long,
        durationMs: Long
    ) {
        val session = ensureWearableMediaSession() ?: return
        wearableLastPlaying = isPlaying
        try {
            val metadata = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, artist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, album)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .build()
            session.setMetadata(metadata)
            session.setPlaybackState(buildWearablePlaybackState(isPlaying, positionMs))
            if (!session.isActive) {
                session.isActive = true
            }
        } catch (_: Throwable) {}
    }

    /**
     * Emits a 90ms zero-amplitude silent PCM pulse on USAGE_MEDIA so Android
     * immediately routes Bluetooth AVRCP smartwatch buttons (Aolon GT6 Pro, etc.)
     * to Mi-Qro even while reading Mushaf silently without audio playing.
     */
    private fun pulseSilentAudioFocus() {
        Thread {
            var track: AudioTrack? = null
            try {
                val sampleRate = 16000
                val sampleCount = 1440 // ~90ms @ 16kHz mono
                val silence = ShortArray(sampleCount)
                val minBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                ).coerceAtLeast(sampleCount * 2)

                track = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    AudioTrack.Builder()
                        .setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                .build()
                        )
                        .setAudioFormat(
                            AudioFormat.Builder()
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                .setSampleRate(sampleRate)
                                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                                .build()
                        )
                        .setBufferSizeInBytes(minBuf)
                        .setTransferMode(AudioTrack.MODE_STATIC)
                        .build()
                } else {
                    @Suppress("DEPRECATION")
                    AudioTrack(
                        AudioManager.STREAM_MUSIC,
                        sampleRate,
                        AudioFormat.CHANNEL_OUT_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        minBuf,
                        AudioTrack.MODE_STATIC
                    )
                }

                track.write(silence, 0, silence.size)
                track.play()
                Thread.sleep(95)
                track.stop()
            } catch (_: Throwable) {
            } finally {
                try {
                    track?.release()
                } catch (_: Throwable) {}
            }
        }.start()
    }

    private fun dispatchWearableMediaCommand(command: String, source: String) {
        if (prayerRingCaptureEnabled) {
            val mappedKey = when (command) {
                "next" -> "KEYCODE_MEDIA_NEXT"
                "previous" -> "KEYCODE_MEDIA_PREVIOUS"
                "play", "pause", "playPause" -> "KEYCODE_MEDIA_PLAY_PAUSE"
                else -> null
            }
            if (mappedKey != null) {
                dispatchPrayerRingSignal(
                    keyId = mappedKey,
                    keyCode = 0,
                    action = "down",
                    deviceName = "Bluetooth Media Ring",
                    isExternal = true,
                    source = source
                )
                return
            }
        }
        Handler(Looper.getMainLooper()).post {
            try {
                wearableMediaChannel?.invokeMethod(
                    "onMediaCommand",
                    mapOf("command" to command, "source" to source)
                )
            } catch (_: Throwable) {}
        }
    }

    private fun releaseWearableMediaSession() {
        try {
            wearableMediaSession?.isActive = false
            wearableMediaSession?.release()
        } catch (_: Throwable) {}
        wearableMediaSession = null
    }
}
