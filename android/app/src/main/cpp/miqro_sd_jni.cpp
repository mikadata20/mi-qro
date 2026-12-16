#include <jni.h>
#include <android/log.h>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#if MIQRO_HAS_SD_CPP
#include "stable-diffusion.h"
#endif

#define LOG_TAG "MiQroSD"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {
std::mutex g_sd_mutex;
std::mutex g_prog_mutex;
std::string g_last_error;

// Live progress state polled by Kotlin/Flutter (thread-safe, zero JNI attach risk)
std::string g_prog_stage = "idle";
int64_t g_prog_completed = 0;
int64_t g_prog_total = 0;

#if MIQRO_HAS_SD_CPP
// Cached SD context so subsequent generations skip reloading the 650MB+ GGUF model
sd_ctx_t* g_cached_ctx = nullptr;
std::string g_cached_model_path;
std::atomic<sd_ctx_t*> g_active_ctx{nullptr};
std::atomic<bool> g_log_registered{false};

void miqro_sd_log_cb(enum sd_log_level_t level, const char* text, void* /*data*/) {
    if (!text) return;
    if (level == SD_LOG_ERROR) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", text);
    } else if (level == SD_LOG_WARN) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "%s", text);
    } else if (level == SD_LOG_INFO) {
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "%s", text);
    }
}

void miqro_sd_progress_cb(const sd_generation_progress_t* progress, void* /*data*/) {
    if (!progress) return;
    std::lock_guard<std::mutex> lock(g_prog_mutex);
    g_prog_stage = progress->stage ? progress->stage : "working";
    g_prog_completed = progress->completed;
    g_prog_total = progress->total;
}
#endif

void setProgress(const char* stage, int64_t completed, int64_t total) {
    std::lock_guard<std::mutex> lock(g_prog_mutex);
    g_prog_stage = stage ? stage : "idle";
    g_prog_completed = completed;
    g_prog_total = total;
}
} // namespace

extern "C" {

JNIEXPORT jboolean JNICALL
Java_com_ngabar_app_LocalDiffusionBridge_nativeIsSupported(JNIEnv* /*env*/, jclass /*clazz*/) {
#if MIQRO_HAS_SD_CPP
    return JNI_TRUE;
#else
    return JNI_FALSE;
#endif
}

JNIEXPORT jstring JNICALL
Java_com_ngabar_app_LocalDiffusionBridge_nativeGetLastError(JNIEnv* env, jclass /*clazz*/) {
    std::lock_guard<std::mutex> lock(g_sd_mutex);
    return env->NewStringUTF(g_last_error.c_str());
}

/**
 * Returns live progress as "stage|completed|total" (non-blocking, safe to poll while generating).
 */
JNIEXPORT jstring JNICALL
Java_com_ngabar_app_LocalDiffusionBridge_nativeGetProgress(JNIEnv* env, jclass /*clazz*/) {
    std::string out;
    {
        std::lock_guard<std::mutex> lock(g_prog_mutex);
        out = g_prog_stage + "|" + std::to_string(g_prog_completed) + "|" + std::to_string(g_prog_total);
    }
    return env->NewStringUTF(out.c_str());
}

/**
 * Requests cooperative cancellation of any active generation (thread-safe).
 */
JNIEXPORT void JNICALL
Java_com_ngabar_app_LocalDiffusionBridge_nativeCancel(JNIEnv* /*env*/, jclass /*clazz*/) {
#if MIQRO_HAS_SD_CPP
    sd_ctx_t* ctx = g_active_ctx.load();
    if (ctx) {
        LOGI("Cancelling active native SD generation");
        sd_cancel_generation(ctx, SD_CANCEL_ALL);
    }
#endif
}

/**
 * Generates an RGB image using stable-diffusion.cpp directly on-device (100% offline).
 * Returns raw packed RGB bytes (length = width * height * 3) or null on failure.
 */
JNIEXPORT jbyteArray JNICALL
Java_com_ngabar_app_LocalDiffusionBridge_nativeGenerateRgb(
    JNIEnv* env,
    jclass /*clazz*/,
    jstring jModelPath,
    jstring jPrompt,
    jstring jNegativePrompt,
    jint width,
    jint height,
    jint steps,
    jfloat cfgScale,
    jlong seed
) {
#if !MIQRO_HAS_SD_CPP
    std::lock_guard<std::mutex> lock(g_sd_mutex);
    g_last_error = "Native stable-diffusion.cpp requires 64-bit ARM64 (arm64-v8a) device.";
    return nullptr;
#else
    std::lock_guard<std::mutex> lock(g_sd_mutex);
    g_last_error.clear();
    setProgress("loading", 0, 0);

    if (!g_log_registered.exchange(true)) {
        sd_set_log_callback(miqro_sd_log_cb, nullptr, false);
    }

    const char* cModelPath = env->GetStringUTFChars(jModelPath, nullptr);
    const char* cPrompt = env->GetStringUTFChars(jPrompt, nullptr);
    const char* cNeg = env->GetStringUTFChars(jNegativePrompt, nullptr);

    std::string modelPath(cModelPath ? cModelPath : "");
    std::string prompt(cPrompt ? cPrompt : "");
    std::string negPrompt(cNeg ? cNeg : "");

    env->ReleaseStringUTFChars(jModelPath, cModelPath);
    env->ReleaseStringUTFChars(jPrompt, cPrompt);
    env->ReleaseStringUTFChars(jNegativePrompt, cNeg);

    if (modelPath.empty()) {
        g_last_error = "Model path is empty";
        setProgress("idle", 0, 0);
        return nullptr;
    }

    // 4 threads is optimal on Android big.LITTLE ARM64 CPUs (avoids slow E-core barrier stalls)
    int threads = static_cast<int>(std::thread::hardware_concurrency());
    if (threads < 2) threads = 4;
    if (threads > 4) threads = 4;

    // Reuse cached context if same model path, otherwise recreate
    if (!g_cached_ctx || g_cached_model_path != modelPath) {
        if (g_cached_ctx) {
            sd_ctx_free(g_cached_ctx);
            g_cached_ctx = nullptr;
            g_cached_model_path.clear();
        }

        LOGI("Creating cached SD ctx: model=%s threads=%d size=%dx%d steps=%d",
             modelPath.c_str(), threads, width, height, steps);

        sd_ctx_opt_t* ctx_opt = sd_ctx_opt_create();
        if (!ctx_opt) {
            g_last_error = "Failed to allocate sd_ctx_opt_t";
            setProgress("idle", 0, 0);
            return nullptr;
        }

        sd_status_t st = sd_opt_set_string(ctx_opt, "model_path", modelPath.c_str());
        if (st == SD_STATUS_OK) st = sd_opt_set_int(ctx_opt, "n_threads", threads);
        if (st == SD_STATUS_OK) st = sd_opt_set_bool(ctx_opt, "enable_mmap", true);
        if (st == SD_STATUS_OK) st = sd_opt_set_bool(ctx_opt, "diffusion_flash_attn", true);
        if (st == SD_STATUS_OK) st = sd_ctx_create(ctx_opt, &g_cached_ctx);

        sd_opt_free(ctx_opt);

        if (st != SD_STATUS_OK || !g_cached_ctx) {
            const char* err = sd_get_last_error();
            g_last_error = err ? err : "sd_ctx_create failed";
            LOGE("sd_ctx_create failed: %s", g_last_error.c_str());
            g_cached_ctx = nullptr;
            setProgress("idle", 0, 0);
            return nullptr;
        }
        g_cached_model_path = modelPath;
    } else {
        LOGI("Reusing cached SD ctx: size=%dx%d steps=%d", width, height, steps);
    }

    sd_ctx_t* ctx = g_cached_ctx;
    sd_cancel_generation(ctx, SD_CANCEL_RESET);
    sd_ctx_set_progress_callback(ctx, miqro_sd_progress_cb, nullptr, nullptr);
    g_active_ctx.store(ctx);

    sd_img_gen_opt_t* img_opt = sd_img_gen_opt_create();
    sd_result_t* result = nullptr;
    jbyteArray outArr = nullptr;

    if (!img_opt) {
        g_last_error = "Failed to allocate sd_img_gen_opt_t";
        g_active_ctx.store(nullptr);
        setProgress("idle", 0, 0);
        return nullptr;
    }

    sd_status_t st = sd_opt_set_string(img_opt, "prompt", prompt.c_str());
    if (st == SD_STATUS_OK && !negPrompt.empty()) {
        st = sd_opt_set_string(img_opt, "negative_prompt", negPrompt.c_str());
    }
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "width", width);
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "height", height);
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "seed", static_cast<int64_t>(seed));
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "sample.steps", steps);
    if (st == SD_STATUS_OK) st = sd_opt_set_string(img_opt, "sample.method", "euler_a");
    if (st == SD_STATUS_OK) st = sd_opt_set_float(img_opt, "sample.guidance.txt_cfg", static_cast<double>(cfgScale));
    if (st == SD_STATUS_OK) st = sd_opt_set_bool(img_opt, "vae_tiling.enabled", true);

    if (st == SD_STATUS_OK) {
        st = sd_generate_image(ctx, img_opt, &result);
    }

    g_active_ctx.store(nullptr);
    sd_ctx_set_progress_callback(ctx, nullptr, nullptr, nullptr);

    if (st == SD_STATUS_CANCELLED) {
        g_last_error = "CANCELLED";
        LOGI("Native SD generation cancelled by user");
    } else if (st != SD_STATUS_OK || !result || sd_result_get_image_count(result) == 0) {
        const char* err = sd_get_last_error();
        g_last_error = err ? err : "sd_generate_image failed";
        LOGE("sd_generate_image failed (status=%d): %s", static_cast<int>(st), g_last_error.c_str());
    } else {
        setProgress("encoding", 1, 1);
        const sd_tensor_t* img = sd_result_get_image(result, 0);
        if (img && sd_tensor_type(img) == SD_TENSOR_U8) {
            const void* data = sd_tensor_data(img);
            const size_t byteSize = sd_tensor_byte_size(img);
            const size_t expected = static_cast<size_t>(width) * static_cast<size_t>(height) * 3;
            if (data && byteSize >= expected) {
                outArr = env->NewByteArray(static_cast<jsize>(expected));
                if (outArr) {
                    env->SetByteArrayRegion(
                        outArr, 0, static_cast<jsize>(expected),
                        reinterpret_cast<const jbyte*>(data));
                }
                LOGI("Generated native offline image successfully (%zu bytes)", expected);
            } else {
                g_last_error = "Unexpected output tensor byte size";
            }
        } else {
            g_last_error = "Invalid output image tensor";
        }
    }

    if (result) sd_result_free(result);
    if (img_opt) sd_opt_free(img_opt);
    setProgress("idle", 0, 0);

    return outArr;
#endif
}

} // extern "C"
