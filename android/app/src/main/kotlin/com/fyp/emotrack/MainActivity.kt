package com.fyp.emotrack

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var evaluationExport: EvaluationExport? = null
    private var videoUpload: VideoUpload? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        VideoCheckinMedia.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        evaluationExport = EvaluationExport(this, flutterEngine.dartExecutor.binaryMessenger)
        videoUpload = VideoUpload(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (videoUpload?.onActivityResult(requestCode, resultCode, data) != true &&
            evaluationExport?.onActivityResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        evaluationExport?.close()
        evaluationExport = null
        videoUpload?.close()
        videoUpload = null
        super.onDestroy()
    }
}
