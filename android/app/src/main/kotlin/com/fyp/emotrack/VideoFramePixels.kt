package com.fyp.emotrack

import java.nio.ByteBuffer
import kotlin.math.roundToInt

/** Pure helpers: preserve sampling bins and read padded/interleaved YUV planes. */
internal object VideoFramePixels {
    data class Plane(val bytes: ByteBuffer, val rowStride: Int, val pixelStride: Int)
    data class Pixels(val width: Int, val height: Int, val argb: IntArray)

    fun slotMs(presentationUs: Long, previousSlot: Long, durationMs: Long): Long? {
        if (presentationUs < 0) return null
        val slot = presentationUs / 100_000 * 100
        return slot.takeIf { it > previousSlot && it < durationMs && presentationUs < durationMs * 1000 }
    }

    fun scaledSize(width: Int, height: Int): Pair<Int, Int> {
        require(width in 1..8192 && height in 1..8192) { "Unsupported video dimensions." }
        val scale = minOf(1.0, 640.0 / maxOf(width, height))
        return maxOf(1, (width * scale).toInt()) to maxOf(1, (height * scale).toInt())
    }

    fun convert(
        left: Int, top: Int, width: Int, height: Int,
        y: Plane, u: Plane, v: Plane, fullRange: Boolean, bt709: Boolean, reuse: IntArray? = null,
    ): Pixels {
        require(left >= 0 && top >= 0)
        val (outWidth, outHeight) = scaledSize(width, height)
        for (plane in listOf(y, u, v)) require(plane.rowStride > 0 && plane.pixelStride > 0)
        fun sample(plane: Plane, x: Int, row: Int): Int {
            val index = plane.bytes.position().toLong() + row.toLong() * plane.rowStride + x.toLong() * plane.pixelStride
            require(index >= 0 && index < plane.bytes.limit()) { "Invalid video plane layout." }
            return plane.bytes.get(index.toInt()).toInt() and 255
        }
        val pixels = reuse?.takeIf { it.size == outWidth * outHeight } ?: IntArray(outWidth * outHeight)
        for (row in 0 until outHeight) {
            val sourceY = top + row * height / outHeight
            for (column in 0 until outWidth) {
                val sourceX = left + column * width / outWidth
                val luma = sample(y, sourceX, sourceY)
                val cb = sample(u, sourceX / 2, sourceY / 2) - 128.0
                val cr = sample(v, sourceX / 2, sourceY / 2) - 128.0
                val level = if (fullRange) luma.toDouble() else (luma - 16) * 255.0 / 219
                val chromaScale = if (fullRange) 1.0 else 255.0 / 224
                val r = level + (if (bt709) 1.5748 else 1.402) * cr * chromaScale
                val g = level - (if (bt709) .187324 else .344136) * cb * chromaScale -
                    (if (bt709) .468124 else .714136) * cr * chromaScale
                val b = level + (if (bt709) 1.8556 else 1.772) * cb * chromaScale
                pixels[row * outWidth + column] = (255 shl 24) or
                    (r.roundToInt().coerceIn(0, 255) shl 16) or
                    (g.roundToInt().coerceIn(0, 255) shl 8) or b.roundToInt().coerceIn(0, 255)
            }
        }
        return Pixels(outWidth, outHeight, pixels)
    }
}
