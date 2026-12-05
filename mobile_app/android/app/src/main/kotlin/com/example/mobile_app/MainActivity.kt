package com.example.mobile_app

import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Hosts the Flutter UI and a tiny text-to-speech bridge for workout voice
 * feedback. Uses the phone's built-in TextToSpeech engine, so no extra
 * packages are needed. Channel: "ai_fitness/tts".
 */
class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ai_fitness/tts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> {
                        ensureTts()
                        result.success(null)
                    }
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val interrupt = call.argument<Boolean>("interrupt") ?: false
                        result.success(speak(text, interrupt))
                    }
                    "stop" -> {
                        tts?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun ensureTts() {
        if (tts != null) return
        tts = TextToSpeech(applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                tts?.let { engine ->
                    val lang = engine.setLanguage(Locale.getDefault())
                    if (lang == TextToSpeech.LANG_MISSING_DATA ||
                        lang == TextToSpeech.LANG_NOT_SUPPORTED
                    ) {
                        engine.setLanguage(Locale.US)
                    }
                    engine.setSpeechRate(1.05f)
                }
            }
        }
    }

    /** Returns false when the engine isn't ready yet (the cue is skipped). */
    private fun speak(text: String, interrupt: Boolean): Boolean {
        ensureTts()
        val engine = tts
        if (!ttsReady || engine == null || text.isBlank()) return false
        val mode = if (interrupt) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
        engine.speak(text, mode, null, "cue-${System.nanoTime()}")
        return true
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
