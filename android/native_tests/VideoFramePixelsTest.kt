package com.fyp.emotrack

import java.nio.ByteBuffer

/** Host-JVM checks; no APK, Android runtime or model inference required. */
fun main() {
    var checks = 0
    fun verify(value: Boolean) { check(value); checks++ }
    fun invalid(action: () -> Unit) {
        var rejected = false
        try { action() } catch (_: IllegalArgumentException) { rejected = true }
        verify(rejected)
    }
    verify(VideoFramePixels.slotMs(0, -1, 1000) == 0L)
    verify(VideoFramePixels.slotMs(33_333, 0, 1000) == null) // Not a new observation.
    verify(VideoFramePixels.slotMs(123_000, 0, 1000) == 100L)
    verify(VideoFramePixels.slotMs(500_000, 100, 1000) == 500L) // Leave gaps unfilled.
    verify(VideoFramePixels.slotMs(100_000, 500, 1000) == null)
    verify(VideoFramePixels.slotMs(1_000_000, 900, 1000) == null)
    verify(VideoFramePixels.slotMs(-1, -1, 1000) == null)
    verify(VideoFramePixels.scaledSize(1920, 1080) == (640 to 360))
    verify(VideoFramePixels.scaledSize(1080, 1920) == (360 to 640))
    verify(VideoFramePixels.scaledSize(20, 10) == (20 to 10))
    invalid { VideoFramePixels.scaledSize(0, 10) }
    invalid { VideoFramePixels.scaledSize(9000, 10) }
    fun plane(vararg values: Int, row: Int = 2, stride: Int = 1) =
        VideoFramePixels.Plane(ByteBuffer.wrap(values.map { it.toByte() }.toByteArray()), row, stride)
    val uv = plane(128)
    val grayscale = VideoFramePixels.convert(0, 0, 2, 2, plane(16, 235, 16, 235), uv, uv, false, false)
    verify(grayscale.argb.contentEquals(intArrayOf(0xff000000.toInt(), -1, 0xff000000.toInt(), -1)))
    val full = VideoFramePixels.convert(0, 0, 2, 2, plane(0, 255, 0, 255), uv, uv, true, true)
    verify(full.argb.contentEquals(grayscale.argb))
    val buffer = IntArray(4)
    val reused = VideoFramePixels.convert(0, 0, 2, 2, plane(0, 255, 0, 255), uv, uv, true, true, buffer)
    verify(reused.argb === buffer && reused.argb.contentEquals(full.argb))
    val wrongSize = IntArray(3)
    val resized = VideoFramePixels.convert(0, 0, 2, 2, plane(0, 255, 0, 255), uv, uv, true, true, wrongSize)
    verify(resized.argb !== wrongSize && resized.argb.contentEquals(full.argb))
    // Padded rows and a nonzero crop origin must not shift the sampled face.
    val cropped = VideoFramePixels.convert(2, 2, 2, 2,
        plane(*IntArray(24) { if (it == 14 || it == 15 || it == 20 || it == 21) 235 else 16 }, row = 6),
        plane(0, 0, 0, 0, 128, 0, row = 3), plane(0, 0, 0, 0, 128, 0, row = 3), false, false)
    verify(cropped.argb.all { it == -1 })
    // U/V plane pixelStride=2 is common for interleaved decoder output.
    val red = VideoFramePixels.convert(0, 0, 2, 2, plane(81, 81, 81, 81),
        plane(90, 0, stride = 2), plane(240, 0, stride = 2), false, false).argb[0]
    verify((red ushr 16 and 255) >= 250 && (red ushr 8 and 255) <= 3 && (red and 255) <= 3)
    invalid { VideoFramePixels.convert(0, 0, 2, 2, plane(16), uv, uv, false, false) }
    println("Video sampling/YUV helper: $checks checks passed.")
}
