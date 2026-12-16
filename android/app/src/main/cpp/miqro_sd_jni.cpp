#include <jni.h>
#include <android/log.h>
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
std::string g_last_error;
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
        return nullptr;
    }

    int threads = static_cast<int>(std::thread::hardware_concurrency());
    if (threads < 2) threads = 4;
    if (threads > 6) threads = 6; // Keep Android thermal & UI responsive

    LOGI("Creating SD ctx: model=%s threads=%d size=%dx%d steps=%d",
         modelPath.c_str(), threads, width, height, steps);

    sd_ctx_opt_t* ctx_opt = sd_ctx_opt_create();
    sd_img_gen_opt_t* img_opt = nullptr;
    sd_ctx_t* ctx = nullptr;
    sd_result_t* result = nullptr;
    jbyteArray outArr = nullptr;

    if (!ctx_opt) {
        g_last_error = "Failed to allocate sd_ctx_opt_t";
        return nullptr;
    }

    sd_status_t st = sd_opt_set_string(ctx_opt, "model_path", modelPath.c_str());
    if (st == SD_STATUS_OK) st = sd_opt_set_int(ctx_opt, "n_threads", threads);
    if (st == SD_STATUS_OK) st = sd_opt_set_bool(ctx_opt, "enable_mmap", true);
    if (st == SD_STATUS_OK) st = sd_opt_set_bool(ctx_opt, "run_once", true);
    if (st == SD_STATUS_OK) st = sd_ctx_create(ctx_opt, &ctx);

    sd_opt_free(ctx_opt);
    ctx_opt = nullptr;

    if (st != SD_STATUS_OK || !ctx) {
        const char* err = sd_get_last_error();
        g_last_error = err ? err : "sd_ctx_create failed";
        LOGE("sd_ctx_create failed: %s", g_last_error.c_str());
        return nullptr;
    }

    img_opt = sd_img_gen_opt_create();
    if (!img_opt) {
        g_last_error = "Failed to allocate sd_img_gen_opt_t";
        sd_ctx_free(ctx);
        return nullptr;
    }

    st = sd_opt_set_string(img_opt, "prompt", prompt.c_str());
    if (st == SD_STATUS_OK && !negPrompt.empty()) {
        st = sd_opt_set_string(img_opt, "negative_prompt", negPrompt.c_str());
    }
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "width", width);
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "height", height);
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "seed", static_cast<int64_t>(seed));
    if (st == SD_STATUS_OK) st = sd_opt_set_int(img_opt, "sample.steps", steps);
    if (st == SD_STATUS_OK) st = sd_opt_set_string(img_opt, "sample.method", "euler_a");
    if (st == SD_STATUS_OK) st = sd_opt_set_float(img_opt, "sample.guidance.txt_cfg", static_cast<double>(cfgScale));

    if (st == SD_STATUS_OK) {
        st = sd_generate_image(ctx, img_opt, &result);
    }

    if (st != SD_STATUS_OK || !result || sd_result_get_image_count(result) == 0) {
        const char* err = sd_get_last_error();
        g_last_error = err ? err : "sd_generate_image failed";
        LOGE("sd_generate_image failed: %s", g_last_error.c_str());
    } else {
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
    if (ctx) sd_ctx_free(ctx);

    return outArr;
#endif
}

} // extern "C"
