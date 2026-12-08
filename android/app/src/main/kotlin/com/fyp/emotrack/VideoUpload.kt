package com.fyp.emotrack

import android.app.Activity
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/** Imports a selected document into bounded owned cache; never changes its source. */
class VideoUpload(private val activity: Activity, messenger: BinaryMessenger) {
    private val requestCode = 7402
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    @Volatile private var closed = false

    init {
        MethodChannel(messenger, "emotrack/video_upload").setMethodCallHandler { call, result ->
            if (call.method != "pick") result.notImplemented()
            else if (pending != null) result.error("UPLOAD_BUSY", "Video selection is already in progress.", null)
            else {
                pending = result
                try {
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "video/*"
                    }, requestCode)
                } catch (error: Exception) { finish(error = error.message ?: "Cannot open video picker.") }
            }
        }
    }

    fun onActivityResult(request: Int, code: Int, data: Intent?): Boolean {
        if (request != requestCode) return false
        if (pending == null) return true
        val uri = data?.data
        if (code != Activity.RESULT_OK || uri == null) { finish(); return true }
        worker.execute {
            val copy = File(activity.cacheDir, "emotrack_upload_${UUID.randomUUID()}.mp4")
            try {
                val deadline = System.nanoTime() + 60_000_000_000L
                val source = activity.contentResolver.openInputStream(uri)
                    ?: throw IllegalArgumentException("Video could not be opened.")
                source.use { input ->
                    copy.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var total = 0L
                        while (true) {
                            check(!closed && System.nanoTime() < deadline) { "Video import cancelled or timed out." }
                            val count = input.read(buffer)
                            if (count < 0) break
                            total += count
                            require(total <= 80L * 1024 * 1024) { "Choose a video smaller than 80 MiB." }
                            output.write(buffer, 0, count)
                        }
                        require(total > 0) { "Video is empty." }
                    }
                }
                val metadata = MediaMetadataRetriever()
                val duration = try {
                    metadata.setDataSource(copy.path)
                    metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
                } finally { metadata.release() }
                require(duration in 1000..35000) { "Choose a video between 1 and 35 seconds. Longer videos are not trimmed." }
                check(!closed) { "Video import cancelled." }
                main.post {
                    if (pending == null || closed) copy.delete()
                    else finish(mapOf("path" to copy.path, "durationMs" to duration))
                }
            } catch (error: Exception) {
                copy.delete()
                main.post { finish(error = error.message ?: "Video cannot be imported.") }
            }
        }
        return true
    }

    private fun finish(value: Any? = null, error: String? = null) {
        val result = pending ?: return
        pending = null
        if (error == null) result.success(value) else result.error("VIDEO_UPLOAD", error, null)
    }

    fun close() {
        closed = true
        finish(error = "Screen closed during video selection.")
        worker.shutdown()
    }
}
