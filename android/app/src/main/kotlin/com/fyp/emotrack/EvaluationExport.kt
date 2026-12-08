package com.fyp.emotrack

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors

/** Explicit user-selected SAF document. No broad storage permission required. */
class EvaluationExport(private val activity: Activity, messenger: BinaryMessenger) {
    private val requestCode = 7401
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var content: ByteArray? = null

    init {
        MethodChannel(messenger, "emotrack/evaluation_export").setMethodCallHandler { call, result ->
            if (call.method == "shareWellnessText") {
                try {
                    val text = requireNotNull(call.argument<String>("content"))
                    require(text.isNotBlank() && text.length <= 100 * 1024 &&
                        text.toByteArray(Charsets.UTF_8).size <= 100 * 1024) { "Report too large to share as text." }
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    activity.startActivity(Intent.createChooser(send, "Share wellness summary"))
                    result.success(null)
                } catch (error: Exception) {
                    result.error("EXPORT_FAILED", error.message ?: "Cannot open share sheet.", null)
                }
            } else if (call.method != "saveJson" && call.method != "saveWellnessText") {
                result.notImplemented()
            } else if (pending != null) {
                result.error("EXPORT_BUSY", "An export is already in progress.", null)
            } else {
                try {
                    val filename = requireNotNull(call.argument<String>("filename"))
                    val json = call.method == "saveJson"
                    val filenamePattern = if (json) """emotrack_[0-9]{1,20}\.json""" else """emotrack_wellness_[0-9]{1,20}\.txt"""
                    require(filename.matches(Regex(filenamePattern))) { "Invalid export name." }
                    val text = requireNotNull(call.argument<String>("content"))
                    require(text.length <= 2 * 1024 * 1024) { "Export too large." }
                    val bytes = text.toByteArray(Charsets.UTF_8)
                    require(bytes.size <= 2 * 1024 * 1024) { "Export too large." }
                    if (json) JSONObject(text) else require(text.isNotBlank()) { "Report is empty." }
                    pending = result
                    content = bytes
                    activity.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = if (json) "application/json" else "text/plain"
                        putExtra(Intent.EXTRA_TITLE, filename)
                    }, requestCode)
                } catch (error: Exception) {
                    content = null
                    if (pending != null) finish(false, error.message) else
                        result.error("EXPORT_FAILED", error.message ?: "Cannot export report.", null)
                }
            }
        }
    }

    fun onActivityResult(request: Int, resultCode: Int, data: Intent?): Boolean {
        if (request != requestCode) return false
        val bytes = content
        content = null
        if (pending == null) return true
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            finish(false)
            return true
        }
        if (bytes == null) {
            finish(false, "Export data unavailable. Please retry.")
            return true
        }
        worker.execute {
            try {
                val stream = activity.contentResolver.openOutputStream(uri, "w")
                    ?: throw IllegalStateException("Destination could not be opened.")
                stream.use { it.write(bytes); it.flush() }
                main.post { finish(true) }
            } catch (error: Exception) {
                main.post { finish(false, error.message ?: "Writing failed; delete any incomplete export and retry.") }
            }
        }
        return true
    }

    private fun finish(saved: Boolean, error: String? = null) {
        val result = pending ?: return
        pending = null
        content = null
        if (error == null) result.success(saved) else result.error("EXPORT_FAILED", error, null)
    }

    fun close() {
        finish(false, "Screen closed during export. Please retry.")
        worker.shutdown()
    }
}
