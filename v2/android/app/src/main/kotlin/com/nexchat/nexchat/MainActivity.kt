package com.nexchat.nexchat

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import android.media.MediaMetadataRetriever
import android.media.MediaExtractor
import android.media.MediaFormat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer

class MainActivity : FlutterActivity() {
    private lateinit var networkEvents: NetworkEvents
    private var speechResult: MethodChannel.Result? = null
    private val speechRequest = 4917

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != speechRequest) return
        val pending = speechResult ?: return
        speechResult = null
        if (resultCode == Activity.RESULT_OK) {
            val words = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                ?.map { it.trim() }?.filter { it.isNotEmpty() }?.distinct()?.take(3) ?: emptyList()
            pending.success(words)
        } else if (resultCode == Activity.RESULT_CANCELED) {
            pending.success(emptyList<String>())
        } else {
            pending.error("RECOGNITION_FAILED", "Speech recognition failed", null)
        }
    }

    override fun onDestroy() {
        speechResult?.error("ACTIVITY_CLOSED", "Speech recognition interrupted", null)
        speechResult = null
        if (::networkEvents.isInitialized) networkEvents.onCancel(null)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nexchat/traffic").setMethodCallHandler { call, result ->
            if (call.method == "snapshot") {
                val uid = android.os.Process.myUid()
                result.success(listOf(android.net.TrafficStats.getUidRxBytes(uid), android.net.TrafficStats.getUidTxBytes(uid)))
            } else result.notImplemented()
        }
        networkEvents = NetworkEvents(applicationContext)
        io.flutter.plugin.common.EventChannel(flutterEngine.dartExecutor.binaryMessenger, "nexchat/network").setStreamHandler(networkEvents)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nexchat/speech").setMethodCallHandler { call, result ->
            if (call.method != "recognize") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (speechResult != null) {
                result.error("BUSY", "Recognition already active", null)
                return@setMethodCallHandler
            }
            val language = call.argument<String>("language") ?: "ru-RU"
            if (language !in setOf("ru-RU", "en-US", "uz-UZ", "kk-KZ", "tr-TR", "de-DE", "fr-FR", "es-ES")) {
                result.error("LANGUAGE", "Unsupported language", null)
                return@setMethodCallHandler
            }
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                putExtra(RecognizerIntent.EXTRA_PROMPT, "NEXCHAT · Говорите")
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
            }
            speechResult = result
            try {
                @Suppress("DEPRECATION")
                startActivityForResult(intent, speechRequest)
            } catch (_: ActivityNotFoundException) {
                speechResult = null
                result.error("UNAVAILABLE", "No system speech recognizer", null)
            } catch (_: SecurityException) {
                speechResult = null
                result.error("PERMISSION", "Speech recognition not permitted", null)
            } catch (_: Exception) {
                speechResult = null
                result.error("RECOGNITION_FAILED", "Cannot start speech recognition", null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nexchat/capture").setMethodCallHandler { call, result ->
            if (call.method != "metadata") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            if (path == null) {
                result.error("INVALID", "Missing path", null)
                return@setMethodCallHandler
            }
            Thread {
                val retriever = MediaMetadataRetriever()
                val extractor = MediaExtractor()
                try {
                    val file = File(path).canonicalFile
                    require(file.isFile && file.length() in 1L..8388608L)
                    val roots = listOf(cacheDir, filesDir, externalCacheDir).filterNotNull()
                    require(roots.any { file.path.startsWith(it.canonicalPath + File.separator) })
                    retriever.setDataSource(file.path)
                    extractor.setDataSource(file.path)
                    val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                    val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                    val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                    val buffer = ByteBuffer.allocate(8388608)
                    var videoBytes = 0L
                    var frames = 0L
                    var first = -1L
                    var last = -1L
                    for (i in 0 until extractor.trackCount) {
                        if (extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true) {
                            extractor.selectTrack(i)
                            while (extractor.sampleTrackIndex >= 0) {
                                buffer.clear()
                                val sample = extractor.readSampleData(buffer, 0)
                                if (sample < 0) break
                                videoBytes += sample.toLong()
                                val ts = extractor.sampleTime
                                if (first < 0L) first = ts
                                last = maxOf(last, ts)
                                frames++
                                if (!extractor.advance()) break
                            }
                            break
                        }
                    }
                    val fps = if (frames > 1 && last > first) (frames - 1) * 1000000.0 / (last - first) else 0.0
                    val bitrate = if (duration > 0) videoBytes * 8000.0 / duration else 0.0
                    runOnUiThread { result.success(mapOf("width" to width, "height" to height, "fps" to fps, "bitrate" to bitrate, "durationMs" to duration)) }
                } catch (_: Exception) {
                    runOnUiThread { result.error("METADATA", "Video metadata unavailable", null) }
                } finally {
                    try { extractor.release() } catch (_: Exception) {}
                    try { retriever.release() } catch (_: Exception) {}
                }
            }.start()
        }
    }
}
