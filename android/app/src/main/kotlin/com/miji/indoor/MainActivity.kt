package com.miji.indoor

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * 觅迹原生能力桥：语音播报（TextToSpeech）与语音输入（SpeechRecognizer）。
 * 不引入第三方插件，Dart 侧对应 lib/services/voice_service.dart。
 */
class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingText: String? = null
    private var recognizer: SpeechRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text").orEmpty()
                    result.success(speak(text))
                }
                "stopSpeak" -> {
                    tts?.stop()
                    result.success(true)
                }
                "startListening" -> result.success(startListening())
                "stopListening" -> {
                    recognizer?.stopListening()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        initTts()
    }

    private fun initTts() {
        tts = TextToSpeech(this) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                val outcome = tts?.setLanguage(Locale.SIMPLIFIED_CHINESE)
                if (outcome == TextToSpeech.LANG_MISSING_DATA ||
                    outcome == TextToSpeech.LANG_NOT_SUPPORTED
                ) {
                    // 系统没装中文语音包时退回默认语言，避免完全不出声
                    tts?.setLanguage(Locale.getDefault())
                }
                // 引擎初始化前调用过 speak 的，在这里补播
                pendingText?.let { text ->
                    pendingText = null
                    tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "miji-wayfinding")
                }
            }
        }
    }

    private fun speak(text: String): Boolean {
        if (text.isBlank()) return false
        if (!ttsReady) {
            // 引擎还在初始化：先记下来，初始化完成后自动播报
            pendingText = text
            if (tts == null) initTts()
            return true
        }
        tts?.stop()
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "miji-wayfinding")
        return true
    }

    private fun startListening(): Boolean {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) return false
        mainHandler.post {
            if (recognizer == null) {
                recognizer = SpeechRecognizer.createSpeechRecognizer(this)
                recognizer?.setRecognitionListener(listener)
            }
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            recognizer?.cancel()
            recognizer?.startListening(intent)
        }
        return true
    }

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}

        override fun onError(error: Int) {
            channel?.invokeMethod(
                "onSpeechError",
                mapOf("code" to error, "message" to errorText(error))
            )
        }

        override fun onResults(results: Bundle?) {
            val text = results
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
                .orEmpty()
            if (text.isNotEmpty()) {
                channel?.invokeMethod(
                    "onSpeechResult",
                    mapOf("text" to text, "isFinal" to true)
                )
            }
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val text = partialResults
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
                .orEmpty()
            if (text.isNotEmpty()) {
                channel?.invokeMethod(
                    "onSpeechResult",
                    mapOf("text" to text, "isFinal" to false)
                )
            }
        }

        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    private fun errorText(error: Int): String = when (error) {
        SpeechRecognizer.ERROR_AUDIO -> "录音出错，请重试"
        SpeechRecognizer.ERROR_CLIENT -> "语音识别被中断"
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "没有麦克风权限"
        SpeechRecognizer.ERROR_NETWORK -> "语音识别需要联网，请检查网络"
        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "语音识别网络超时"
        SpeechRecognizer.ERROR_NO_MATCH -> "没听清，请再说一次"
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "语音识别正忙，请稍后再试"
        SpeechRecognizer.ERROR_SERVER -> "语音识别服务异常"
        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "没有检测到说话声"
        else -> "语音识别失败（$error）"
    }

    override fun onDestroy() {
        recognizer?.destroy()
        recognizer = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "miji/voice"
    }
}
