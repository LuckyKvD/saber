// Feder: Anbindung von whisper.cpp (MIT) für die Offline-Spracherkennung.
#include <jni.h>
#include <atomic>
#include <string>
#include <vector>
#include <algorithm>
#include <thread>
#include "whisper.h"

static std::atomic<bool> g_cancel{false};

struct ProgressCtx {
    JNIEnv* env;
    jobject listener;
    jmethodID method;
    int last;
};

extern "C" JNIEXPORT void JNICALL
Java_com_adilhanney_saber_WhisperNative_cancel(JNIEnv*, jclass) { g_cancel = true; }

extern "C" JNIEXPORT jstring JNICALL
Java_com_adilhanney_saber_WhisperNative_transcribe(JNIEnv* env, jclass, jstring jmodel, jfloatArray jpcm, jstring jlang, jint threads, jobject listener) {
    g_cancel = false;
    const char* model = env->GetStringUTFChars(jmodel, nullptr);
    const char* lang = env->GetStringUTFChars(jlang, nullptr);
    std::string modelPath(model), language(lang);
    env->ReleaseStringUTFChars(jmodel, model);
    env->ReleaseStringUTFChars(jlang, lang);

    whisper_context_params cp = whisper_context_default_params();
    cp.use_gpu = false;
    whisper_context* ctx = whisper_init_from_file_with_params(modelPath.c_str(), cp);
    if (!ctx) return nullptr;

    jsize n = env->GetArrayLength(jpcm);
    std::vector<float> pcm(n);
    env->GetFloatArrayRegion(jpcm, 0, n, pcm.data());

    whisper_full_params wp = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    wp.print_realtime = false;
    wp.print_progress = false;
    wp.print_timestamps = false;
    wp.print_special = false;
    wp.translate = false;
    wp.language = language.c_str();
    wp.n_threads = std::max(1, std::min((int)threads, (int)std::thread::hardware_concurrency()));
    wp.no_context = true;
    wp.suppress_blank = true;

    jclass lc = env->GetObjectClass(listener);
    ProgressCtx pc{env, listener, env->GetMethodID(lc, "onProgress", "(I)V"), -1};
    wp.progress_callback_user_data = &pc;
    wp.progress_callback = [](whisper_context*, whisper_state*, int progress, void* ud) {
        auto* p = static_cast<ProgressCtx*>(ud);
        if (progress != p->last) {
            p->last = progress;
            p->env->CallVoidMethod(p->listener, p->method, progress);
        }
    };
    wp.abort_callback = [](void*) { return g_cancel.load(); };
    wp.abort_callback_user_data = nullptr;

    int rc = whisper_full(ctx, wp, pcm.data(), (int)pcm.size());
    std::string text;
    if (rc == 0 && !g_cancel) {
        int segs = whisper_full_n_segments(ctx);
        for (int i = 0; i < segs; i++) {
            text += whisper_full_get_segment_text(ctx, i);
        }
    }
    whisper_free(ctx);
    if (g_cancel) return nullptr;
    if (rc != 0) return nullptr;
    return env->NewStringUTF(text.c_str());
}
