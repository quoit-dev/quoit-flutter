package dev.quoit.sdk

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ShakeDetectorTest {
    private val g = 9.80665f

    @Test
    fun gravityAloneIsNotAShake() {
        val d = ShakeDetector()
        for (t in 0L until 2000L step 20) assertFalse(d.onSample(0f, 0f, g, t))
    }

    @Test
    fun twoStrongPeaksWithinTheWindowAreAShake() {
        val d = ShakeDetector(thresholdG = 2.7)
        assertFalse(d.onSample(3f * g, 0f, 0f, 0))
        assertTrue(d.onSample(-3f * g, 0f, 0f, 200))
    }

    @Test
    fun peaksTooFarApartAreNotAShake() {
        val d = ShakeDetector(windowMs = 500)
        assertFalse(d.onSample(3f * g, 0f, 0f, 0))
        assertFalse(d.onSample(3f * g, 0f, 0f, 900))
    }

    @Test
    fun cooldownSuppressesRepeatedShakes() {
        val d = ShakeDetector(cooldownMs = 1000)
        var shakes = 0
        for (t in 0L until 1500L step 100) if (d.onSample(3f * g, 0f, 0f, t)) shakes++
        assertEquals(2, shakes, "one shake at ~100 ms, the next only after the 1 s cooldown")
    }

    @Test
    fun thresholdIsConfigurable() {
        val d = ShakeDetector(thresholdG = 4.0)
        assertFalse(d.onSample(3f * g, 0f, 0f, 0))
        assertFalse(d.onSample(3f * g, 0f, 0f, 100))
    }

    @Test
    fun requiredPeaksIsConfigurable() {
        val d = ShakeDetector(requiredPeaks = 3)
        assertFalse(d.onSample(3.5f * g, 0f, 0f, 0))
        assertFalse(d.onSample(-3.5f * g, 0f, 0f, 150))
        assertTrue(d.onSample(3.5f * g, 0f, 0f, 300))
    }
}
