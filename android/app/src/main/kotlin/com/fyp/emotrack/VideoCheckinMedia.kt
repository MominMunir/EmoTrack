package com.fyp.emotrack

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Build
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import java.util.concurrent.Executors

/** Local-only, bounded Android video decoding. No FFmpeg library/service needed. */
object VideoCheckinMedia {
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "emotrack/video_checkin").setMethodCallHandler { call, result ->
            if (call.method !in listOf("prepare", "begin", "extractAudio", "extractFrames", "cleanup")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            worker.execute {
                try {
                    val value: Any? = when (call.method) {
                        "prepare" -> prepare(context, requireNotNull(call.argument<String>("path")))
                        "begin" -> begin(context, requireNotNull(call.argument<String>("path")))
                        "extractAudio", "extractFrames" -> {
                            val input = checkedInput(context, requireNotNull(call.argument<String>("path")))
                            val directory = checkedDirectory(context, requireNotNull(call.argument<String>("directory")))
                            val duration = requireNotNull(call.argument<Int>("durationMs")).toLong()
                            require(duration in 1000..35000)
                            if (call.method == "extractAudio") extractAudio(input, directory)
                            else extractFrames(input, directory, duration)
                        }
                        else -> {
                            cleanup(context, requireNotNull(call.argument<String>("directory")))
                            null
                        }
                    }
                    main.post { result.success(value) }
                } catch (error: Exception) {
                    main.post { result.error("VIDEO_MEDIA", error.message ?: "Video processing failed", null) }
                }
            }
        }
    }

    private fun checkedInput(context: Context, path: String): File {
        val input = File(path).canonicalFile
        val cache = context.cacheDir.canonicalFile
        require(input.path.startsWith(cache.path + File.separator) && input.isFile) {
            "Only an app-cache video can be processed."
        }
        require(input.length() in 1..(80L * 1024 * 1024)) { "Video is empty or too large." }
        return input
    }

    private fun checkedDirectory(context: Context, path: String): File {
        val directory = File(path).canonicalFile
        require(directory.parentFile == context.cacheDir.canonicalFile &&
            directory.name.startsWith("emotrack_video_")) { "Invalid video processing directory." }
        return directory
    }

    private fun begin(context: Context, path: String): Map<String, Any> {
        val input = checkedInput(context, path)
        val retriever = MediaMetadataRetriever()
        val duration = try {
            retriever.setDataSource(input.path)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0
        } finally {
            retriever.release()
        }
        require(duration in 1000..35000) { "Choose a video between 1 and 35 seconds." }
        val directory = File(context.cacheDir.canonicalFile, "emotrack_video_${UUID.randomUUID()}")
        check(directory.mkdir()) { "Cannot create video processing directory." }
        return mapOf("directory" to directory.path, "durationMs" to duration)
    }

    private fun extractAudio(input: File, directory: File): Map<String, Any?> {
        val wav = File(directory, "audio.wav")
        val started = System.nanoTime()
        var warning: String? = null
        try {
            decodeAudio(input, wav)
        } catch (_: Exception) {
            wav.delete()
            warning = "Video audio could not be decoded. Voice and text are unavailable."
        }
        return mapOf(
            "audioPath" to if (warning == null) wav.path else null,
            "audioWarning" to warning,
            "audioExtraction" to (System.nanoTime() - started) / 1_000_000,
        )
    }

    private fun extractFrames(input: File, directory: File, duration: Long): Map<String, Any?> {
        val started = System.nanoTime()
        val deadline = started + 180_000_000_000L
        var method = "sequential_codec_v1"
        var fallback = false
        val frames = try {
            decodeFrames(input, directory, duration, started + 60_000_000_000L)
        } catch (_: Exception) {
            fallback = true
            method = if (Build.VERSION.SDK_INT >= 27) "scaled_retriever_v1" else "retriever_v1"
            // Clear partial sequential frames so the fallback has one bounded file set.
            directory.listFiles { file -> file.name.startsWith("frame_") }?.forEach { it.delete() }
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(input.path)
                retrieveFrames(retriever, directory, duration, deadline)
            } finally {
                retriever.release()
            }
        }
        val requested = ((duration + 99) / 100).toInt()
        return mapOf("directory" to directory.path, "durationMs" to duration, "frames" to frames,
            "mediaDiagnostics" to mapOf(
                "frameMethod" to method, "compatibilityFallback" to fallback,
                "requestedSamples" to requested, "returnedSamples" to frames.size,
                "missingSamples" to requested - frames.size,
                "timestampPolicy" to if (fallback) "requested_nearby_frame" else "presentation_time_in_100ms_bin",
                "timingsMs" to mapOf("frameExtraction" to (System.nanoTime() - started) / 1_000_000)))
    }

    // Kept for callers using the original single-result platform contract.
    private fun prepare(context: Context, path: String): Map<String, Any?> {
        val input = checkedInput(context, path)
        val session = begin(context, path)
        val directory = checkedDirectory(context, session.getValue("directory") as String)
        try {
            val audio = extractAudio(input, directory)
            val frames = extractFrames(input, directory, session.getValue("durationMs") as Long)
            val diagnostics = frames["mediaDiagnostics"] as Map<*, *>
            val timings = diagnostics["timingsMs"] as Map<*, *>
            return frames + ("audioPath" to audio["audioPath"]) + ("audioWarning" to audio["audioWarning"]) +
                ("mediaDiagnostics" to (diagnostics + ("timingsMs" to (timings + ("audioExtraction" to audio["audioExtraction"])))))
        } catch (error: Exception) {
            cleanup(context, directory.path)
            throw error
        }
    }

    private fun retrieveFrames(
        retriever: MediaMetadataRetriever, directory: File, duration: Long, deadline: Long,
    ): List<Map<String, Any>> {
        val frames = mutableListOf<Map<String, Any>>()
        for (timeMs in 0 until duration step 100) {
            if (System.nanoTime() >= deadline) break
            val bitmap = try {
                if (Build.VERSION.SDK_INT >= 27) {
                    retriever.getScaledFrameAtTime(timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST, 640, 640)
                } else {
                    retriever.getFrameAtTime(timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST)
                }
            } catch (_: Exception) { null } ?: continue
            try {
                val scale = minOf(1.0, 640.0 / maxOf(bitmap.width, bitmap.height))
                val scaled = Bitmap.createScaledBitmap(bitmap,
                    maxOf(1, (bitmap.width * scale).toInt()),
                    maxOf(1, (bitmap.height * scale).toInt()), true)
                try {
                    val file = File(directory, "frame_$timeMs.jpg")
                    file.outputStream().use { check(scaled.compress(Bitmap.CompressFormat.JPEG, 84, it)) }
                    frames.add(mapOf("path" to file.path, "timeMs" to timeMs))
                } finally {
                    if (scaled !== bitmap) scaled.recycle()
                }
            } finally { bitmap.recycle() }
        }
        return frames
    }

    /** Decode the track once. Never duplicate a frame to fill a missing bin. */
    private fun decodeFrames(input: File, directory: File, duration: Long, deadline: Long): List<Map<String, Any>> {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var started = false
        var frameBitmap: Bitmap? = null
        var framePixels: IntArray? = null
        try {
            extractor.setDataSource(input.path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
            } ?: throw IllegalArgumentException("No video track.")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            VideoFramePixels.scaledSize(format.getInteger(MediaFormat.KEY_WIDTH), format.getInteger(MediaFormat.KEY_HEIGHT))
            require(!format.containsKey(MediaFormat.KEY_COLOR_STANDARD) ||
                format.getInteger(MediaFormat.KEY_COLOR_STANDARD) != MediaFormat.COLOR_STANDARD_BT2020) {
                "Wide-color video requires compatibility decoding."
            }
            require(!format.containsKey(MediaFormat.KEY_COLOR_TRANSFER) ||
                format.getInteger(MediaFormat.KEY_COLOR_TRANSFER) !in listOf(MediaFormat.COLOR_TRANSFER_ST2084, MediaFormat.COLOR_TRANSFER_HLG)) {
                "HDR requires compatibility decoding."
            }
            val rotation = if (format.containsKey("rotation-degrees")) format.getInteger("rotation-degrees") else 0
            require(rotation in listOf(0, 90, 180, 270))
            // Byte-buffer output is not rotated by the codec; rotate our bitmap.
            format.setInteger("rotation-degrees", 0)
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            val codec = MediaCodec.createDecoderByType(requireNotNull(format.getString(MediaFormat.KEY_MIME)))
            decoder = codec
            codec.configure(format, null, null, 0)
            codec.start()
            started = true
            var inputDone = false
            var outputDone = false
            var previousSlot = -1L
            val frames = mutableListOf<Map<String, Any>>()
            val info = MediaCodec.BufferInfo()
            while (!outputDone) {
                check(System.nanoTime() < deadline) { "Sequential video decoder timed out." }
                if (!inputDone) {
                    val index = codec.dequeueInputBuffer(10000)
                    if (index >= 0) {
                        val buffer = requireNotNull(codec.getInputBuffer(index))
                        buffer.clear()
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = codec.dequeueOutputBuffer(info, 10000)
                if (index >= 0) {
                    try {
                        val slot = VideoFramePixels.slotMs(info.presentationTimeUs, previousSlot, duration)
                        if (info.size > 0 && slot != null && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                            val image = requireNotNull(codec.getOutputImage(index)) { "Codec image unavailable." }
                            val bitmap = try {
                                require(image.format == ImageFormat.YUV_420_888 && image.planes.size == 3)
                                val output = codec.outputFormat
                                val standard = if (output.containsKey(MediaFormat.KEY_COLOR_STANDARD)) output.getInteger(MediaFormat.KEY_COLOR_STANDARD) else 0
                                val transfer = if (output.containsKey(MediaFormat.KEY_COLOR_TRANSFER)) output.getInteger(MediaFormat.KEY_COLOR_TRANSFER) else 0
                                require(standard != MediaFormat.COLOR_STANDARD_BT2020 &&
                                    transfer !in listOf(MediaFormat.COLOR_TRANSFER_ST2084, MediaFormat.COLOR_TRANSFER_HLG)) {
                                    "HDR requires compatibility decoding."
                                }
                                val full = output.containsKey(MediaFormat.KEY_COLOR_RANGE) &&
                                    output.getInteger(MediaFormat.KEY_COLOR_RANGE) == MediaFormat.COLOR_RANGE_FULL
                                val crop = image.cropRect
                                fun plane(i: Int) = image.planes[i].let { VideoFramePixels.Plane(it.buffer, it.rowStride, it.pixelStride) }
                                val pixels = VideoFramePixels.convert(crop.left, crop.top, crop.width(), crop.height(),
                                    plane(0), plane(1), plane(2), full, standard == MediaFormat.COLOR_STANDARD_BT709, framePixels)
                                framePixels = pixels.argb
                                val existing = frameBitmap
                                val reusable = if (existing?.width == pixels.width && existing.height == pixels.height) {
                                    existing
                                } else {
                                    existing?.recycle()
                                    Bitmap.createBitmap(pixels.width, pixels.height, Bitmap.Config.ARGB_8888)
                                }
                                frameBitmap = reusable
                                reusable.setPixels(pixels.argb, 0, pixels.width, 0, 0, pixels.width, pixels.height)
                                reusable
                            } finally { image.close() }
                            val oriented = if (rotation == 0) bitmap else Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height,
                                Matrix().apply { postRotate(rotation.toFloat()) }, true)
                            try {
                                val file = File(directory, "frame_$slot.jpg")
                                file.outputStream().use { check(oriented.compress(Bitmap.CompressFormat.JPEG, 84, it)) }
                                frames.add(mapOf("path" to file.path, "timeMs" to slot,
                                    "sourceTimeMs" to info.presentationTimeUs / 1000))
                                previousSlot = slot
                            } finally { if (oriented !== bitmap) oriented.recycle() }
                        }
                        outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0 || info.presentationTimeUs >= duration * 1000
                    } finally { codec.releaseOutputBuffer(index, false) }
                }
            }
            check(frames.isNotEmpty()) { "No readable video frames." }
            return frames
        } finally {
            frameBitmap?.recycle()
            try { if (started) decoder?.stop() } finally {
                try { decoder?.release() } finally { extractor.release() }
            }
        }
    }

    private fun decodeAudio(input: File, output: File) {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var started = false
        try {
            extractor.setDataSource(input.path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("No microphone audio track in video.")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val mime = requireNotNull(format.getString(MediaFormat.KEY_MIME))
            val codec = MediaCodec.createDecoderByType(mime)
            decoder = codec
            format.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            codec.configure(format, null, null, 0)
            codec.start()
            started = true
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var inputDone = false
            var outputDone = false
            val info = MediaCodec.BufferInfo()
            val deadline = System.nanoTime() + 60_000_000_000L
            RandomAccessFile(output, "rw").use { wav ->
                wav.setLength(0)
                wav.write(ByteArray(44))
                while (!outputDone) {
                    check(System.nanoTime() < deadline) { "Audio decoder timed out." }
                    if (!inputDone) {
                        val index = codec.dequeueInputBuffer(10000)
                        if (index >= 0) {
                            val buffer = requireNotNull(codec.getInputBuffer(index))
                            buffer.clear()
                            val size = extractor.readSampleData(buffer, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                    val index = codec.dequeueOutputBuffer(info, 10000)
                    if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val decoded = codec.outputFormat
                        require(!decoded.containsKey(MediaFormat.KEY_PCM_ENCODING) ||
                            decoded.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_16BIT) {
                            "Unsupported decoded audio format."
                        }
                        val newRate = decoded.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        val newChannels = decoded.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        check(wav.length() == 44L || (newRate == sampleRate && newChannels == channels))
                        sampleRate = newRate
                        channels = newChannels
                    } else if (index >= 0) {
                        try {
                            if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                                val buffer = requireNotNull(codec.getOutputBuffer(index))
                                buffer.position(info.offset)
                                buffer.limit(info.offset + info.size)
                                val bytes = ByteArray(info.size)
                                buffer.get(bytes)
                                wav.write(bytes)
                                check(wav.length() <= 20L * 1024 * 1024) { "Decoded audio is too large." }
                            }
                            outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                        } finally {
                            codec.releaseOutputBuffer(index, false)
                        }
                    }
                }
                val dataSize = (wav.length() - 44).toInt()
                require(dataSize > 0 && sampleRate > 0 && channels in 1..2 && dataSize % (channels * 2) == 0)
                val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
                header.put("RIFF".toByteArray(Charsets.US_ASCII)).putInt(dataSize + 36)
                header.put("WAVEfmt ".toByteArray(Charsets.US_ASCII)).putInt(16)
                header.putShort(1.toShort()).putShort(channels.toShort()).putInt(sampleRate)
                header.putInt(sampleRate * channels * 2).putShort((channels * 2).toShort()).putShort(16.toShort())
                header.put("data".toByteArray(Charsets.US_ASCII)).putInt(dataSize)
                wav.seek(0)
                wav.write(header.array())
            }
        } finally {
            try { if (started) decoder?.stop() } finally {
                try { decoder?.release() } finally { extractor.release() }
            }
        }
    }

    private fun cleanup(context: Context, path: String) {
        val directory = File(path).canonicalFile
        val cache = context.cacheDir.canonicalFile
        require(directory.parentFile == cache && directory.name.matches(Regex("emotrack_video_[a-fA-F0-9-]{36}"))) {
            "Unexpected temporary directory."
        }
        if (directory.exists()) check(directory.deleteRecursively()) { "Temporary video cleanup failed." }
    }
}
