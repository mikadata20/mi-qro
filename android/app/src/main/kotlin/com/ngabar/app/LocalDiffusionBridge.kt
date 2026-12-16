package com.ngabar.app

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/**
 * JNI bridge to native C++ `stable-diffusion.cpp` (`libmiqro_sd.so`) for 100% offline
 * on-device image generation from downloaded `.gguf` models on 64-bit ARM64 Android devices.
 */
object LocalDiffusionBridge {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var libLoaded = false

    init {
        try {
            System.loadLibrary("miqro_sd")
            libLoaded = true
        } catch (_: Throwable) {
            libLoaded = false
        }
    }

    @JvmStatic
    private external fun nativeIsSupported(): Boolean

    @JvmStatic
    private external fun nativeGetLastError(): String

    @JvmStatic
    private external fun nativeGetProgress(): String

    @JvmStatic
    private external fun nativeCancel()

    @JvmStatic
    private external fun nativeGenerateRgb(
        modelPath: String,
        prompt: String,
        negativePrompt: String,
        width: Int,
        height: Int,
        steps: Int,
        cfgScale: Float,
        seed: Long
    ): ByteArray?

    fun isSupported(): Boolean {
        if (!libLoaded) return false
        return try {
            nativeIsSupported()
        } catch (_: Throwable) {
            false
        }
    }

    fun getProgress(): String {
        if (!libLoaded) return "idle|0|0"
        return try {
            nativeGetProgress()
        } catch (_: Throwable) {
            "idle|0|0"
        }
    }

    fun cancel() {
        if (!libLoaded) return
        try {
            nativeCancel()
        } catch (_: Throwable) {
        }
    }

    fun generateAsync(
        modelPath: String,
        prompt: String,
        negativePrompt: String,
        width: Int,
        height: Int,
        steps: Int,
        cfgScale: Float,
        seed: Long,
        result: MethodChannel.Result
    ) {
        if (!isSupported()) {
            result.error("UNSUPPORTED", "Native stable-diffusion.cpp requires ARM64 Android.", null)
            return
        }
        val f = File(modelPath)
        if (!f.exists() || f.length() < 1024 * 1024) {
            result.error("NO_MODEL", "GGUF model file not found: $modelPath", null)
            return
        }

        executor.execute {
            try {
                val rgb = nativeGenerateRgb(
                    modelPath,
                    prompt,
                    negativePrompt,
                    width,
                    height,
                    steps,
                    cfgScale,
                    seed
                )
                if (rgb == null || rgb.size < width * height * 3) {
                    val err = try {
                        nativeGetLastError()
                    } catch (_: Throwable) {
                        "Generation failed"
                    }
                    mainHandler.post {
                        result.error(
                            if (err == "CANCELLED") "CANCELLED" else "GEN_FAILED",
                            err.ifEmpty { "Native SD generation failed" },
                            null
                        )
                    }
                    return@execute
                }

                // Pack RGB bytes -> ARGB_8888 Bitmap -> PNG ByteArray
                val pixelCount = width * height
                val pixels = IntArray(pixelCount)
                var src = 0
                for (i in 0 until pixelCount) {
                    val r = rgb[src++].toInt() and 0xFF
                    val g = rgb[src++].toInt() and 0xFF
                    val b = rgb[src++].toInt() and 0xFF
                    pixels[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
                }
                val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                bmp.setPixels(pixels, 0, width, 0, 0, width, height)
                val baos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.PNG, 95, baos)
                bmp.recycle()
                val pngBytes = baos.toByteArray()

                mainHandler.post {
                    result.success(pngBytes)
                }
            } catch (t: Throwable) {
                mainHandler.post {
                    result.error("GEN_ERROR", t.message ?: t.toString(), null)
                }
            }
        }
    }
}
