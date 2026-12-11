package dev.quoit.sdk

import kotlin.math.sqrt

/**
 * Pure shake detection from accelerometer samples (m/s^2), so it can be unit tested without
 * Android. A shake is [requiredPeaks] samples above [thresholdG] within [windowMs]; after a shake,
 * further shakes are ignored for [cooldownMs].
 */
class ShakeDetector(
    private val thresholdG: Double = 2.7,
    private val requiredPeaks: Int = 2,
    private val windowMs: Long = 500,
    private val cooldownMs: Long = 1000,
) {
    private val peaks = ArrayDeque<Long>()
    private var lastShakeAt = Long.MIN_VALUE / 2

    /** Returns true when this sample completes a shake. */
    fun onSample(x: Float, y: Float, z: Float, timestampMs: Long): Boolean {
        val g = sqrt((x * x + y * y + z * z).toDouble()) / GRAVITY
        if (g < thresholdG) return false
        if (timestampMs - lastShakeAt < cooldownMs) return false
        peaks.addLast(timestampMs)
        while (peaks.isNotEmpty() && timestampMs - peaks.first() > windowMs) peaks.removeFirst()
        if (peaks.size < requiredPeaks) return false
        peaks.clear()
        lastShakeAt = timestampMs
        return true
    }

    private companion object {
        const val GRAVITY = 9.80665
    }
}
