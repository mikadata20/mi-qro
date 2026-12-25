package com.ngabar.app

import android.content.Context
import android.database.Cursor
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteOrder
import kotlin.math.min

/**
 * Decodes any Android-supported audio Uri (MP3, M4A, AAC, WAV, OGG, FLAC)
 * into a 16 kHz mono 16-bit little-endian PCM temp file using MediaExtractor + MediaCodec.
 */
object AudioImportHelper {
    private const val TARGET_SAMPLE_RATE = 16000
    private const val MAX_DURATION_SEC = 600.0

    fun queryDisplayName(context: Context, uri: Uri): String {
        var name = "audio_import.mp3"
        var cursor: Cursor? = null
        try {
            cursor = context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )
            if (cursor != null && cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) {
                    val v = cursor.getString(idx)
                    if (!v.isNullOrBlank()) name = v
                }
            }
        } catch (_: Exception) {
        } finally {
            cursor?.close()
        }
        return name
    }

    fun decodeFilePathTo16kPcmFile(
        filePath: String,
        cacheDir: File
    ): Map<String, Any>? {
        val file = File(filePath)
        if (!file.exists() || !file.isFile) return null
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(file.absolutePath)
            decodeExtractorTo16kPcmFile(
                extractor = extractor,
                displayName = file.name,
                cacheDir = cacheDir,
                outFileName = "qari_pitch_${System.nanoTime()}.pcm"
            )
        } catch (_: Exception) {
            try {
                extractor.release()
            } catch (_: Exception) {}
            null
        }
    }

    fun decodeUriTo16kPcmFile(
        context: Context,
        uri: Uri,
        cacheDir: File
    ): Map<String, Any>? {
        val extractor = MediaExtractor()
        return try {
            val pfd = context.contentResolver.openFileDescriptor(uri, "r") ?: return null
            pfd.use {
                extractor.setDataSource(it.fileDescriptor)
            }
            decodeExtractorTo16kPcmFile(
                extractor = extractor,
                displayName = queryDisplayName(context, uri),
                cacheDir = cacheDir,
                outFileName = "imported_audio_16k.pcm"
            )
        } catch (_: Exception) {
            try {
                extractor.release()
            } catch (_: Exception) {}
            null
        }
    }

    private fun decodeExtractorTo16kPcmFile(
        extractor: MediaExtractor,
        displayName: String,
        cacheDir: File,
        outFileName: String
    ): Map<String, Any>? {
        var codec: MediaCodec? = null
        try {
            var audioTrack = -1
            var trackFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrack = i
                    trackFormat = fmt
                    break
                }
            }
            if (audioTrack < 0 || trackFormat == null) return null

            val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return null
            extractor.selectTrack(audioTrack)

            var srcSampleRate = if (trackFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                44100
            }
            var srcChannels = if (trackFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                1
            }

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(trackFormat, null, null, 0)
            codec.start()

            val outFile = File(cacheDir, outFileName)
            if (outFile.exists()) outFile.delete()

            val maxOutSamples = (TARGET_SAMPLE_RATE * MAX_DURATION_SEC).toLong()
            var totalOutSamples = 0L
            var resamplePos = 0.0
            var prevMono = 0f
            var hasPrevMono = false

            BufferedOutputStream(FileOutputStream(outFile), 32768).use { bos ->
                val info = MediaCodec.BufferInfo()
                var sawInputEOS = false
                var sawOutputEOS = false
                val pcmOutBytes = ByteArray(2)

                while (!sawOutputEOS && totalOutSamples < maxOutSamples) {
                    if (!sawInputEOS) {
                        val inIdx = codec.dequeueInputBuffer(10000L)
                        if (inIdx >= 0) {
                            val inBuf = codec.getInputBuffer(inIdx)
                            if (inBuf != null) {
                                val sampleSize = extractor.readSampleData(inBuf, 0)
                                if (sampleSize < 0) {
                                    codec.queueInputBuffer(
                                        inIdx, 0, 0, 0L,
                                        MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                    )
                                    sawInputEOS = true
                                } else {
                                    codec.queueInputBuffer(
                                        inIdx, 0, sampleSize, extractor.sampleTime, 0
                                    )
                                    extractor.advance()
                                }
                            }
                        }
                    }

                    val outIdx = codec.dequeueOutputBuffer(info, 10000L)
                    if (outIdx >= 0) {
                        val outBuf = codec.getOutputBuffer(outIdx)
                        if (outBuf != null && info.size > 0) {
                            outBuf.position(info.offset)
                            outBuf.limit(info.offset + info.size)
                            val chunk = outBuf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                            val totalShorts = chunk.remaining()
                            val frames = totalShorts / srcChannels.coerceAtLeast(1)
                            val step = srcSampleRate.toDouble() / TARGET_SAMPLE_RATE.toDouble()

                            // Convert interleaved shorts to mono floats for this buffer
                            val mono = FloatArray(frames)
                            for (f in 0 until frames) {
                                var sum = 0f
                                for (c in 0 until srcChannels) {
                                    sum += chunk.get() / 32768f
                                }
                                mono[f] = sum / srcChannels.coerceAtLeast(1)
                            }

                            while (resamplePos < frames && totalOutSamples < maxOutSamples) {
                                val idx = resamplePos.toInt()
                                val frac = (resamplePos - idx).toFloat()
                                val s0 = if (idx == 0 && hasPrevMono) prevMono else mono[idx]
                                val s1 = mono[min(idx + 1, frames - 1)]
                                val sample = if (idx == 0) mono[0] else (s0 + (s1 - s0) * frac)
                                val q = (sample * 32767f).toInt().coerceIn(-32767, 32767)
                                pcmOutBytes[0] = (q and 0xFF).toByte()
                                pcmOutBytes[1] = ((q shr 8) and 0xFF).toByte()
                                bos.write(pcmOutBytes)
                                totalOutSamples++
                                resamplePos += step
                            }
                            resamplePos -= frames
                            if (frames > 0) {
                                prevMono = mono[frames - 1]
                                hasPrevMono = true
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            sawOutputEOS = true
                        }
                    } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val newFmt = codec.outputFormat
                        if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            srcSampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            srcChannels = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                    }
                }
            }

            if (totalOutSamples < 1600) return null
            val durationSec = totalOutSamples.toDouble() / TARGET_SAMPLE_RATE.toDouble()
            return mapOf(
                "fileName" to displayName,
                "pcmPath" to outFile.absolutePath,
                "durationSec" to durationSec
            )
        } catch (_: Exception) {
            return null
        } finally {
            try {
                codec?.stop()
                codec?.release()
            } catch (_: Exception) {}
            try {
                extractor.release()
            } catch (_: Exception) {}
        }
    }
}
