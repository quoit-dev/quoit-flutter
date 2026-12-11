import Foundation

/// Mirror of the Android ShakeDetector (same constants and rules), fed with values in g.
/// A shake is `requiredPeaks` samples above `thresholdG` within `windowMs`, then a cooldown.
final class ShakeDetector {
  private let thresholdG: Double
  private let requiredPeaks: Int
  private let windowMs: Int64
  private let cooldownMs: Int64
  private var peaks: [Int64] = []
  private var lastShakeAt: Int64 = Int64.min / 2

  init(thresholdG: Double = 2.7, requiredPeaks: Int = 2, windowMs: Int64 = 500, cooldownMs: Int64 = 1000) {
    self.thresholdG = thresholdG
    self.requiredPeaks = requiredPeaks
    self.windowMs = windowMs
    self.cooldownMs = cooldownMs
  }

  func onSample(x: Double, y: Double, z: Double, timestampMs: Int64) -> Bool {
    let g = (x * x + y * y + z * z).squareRoot()
    if g < thresholdG { return false }
    if timestampMs - lastShakeAt < cooldownMs { return false }
    peaks.append(timestampMs)
    peaks.removeAll { timestampMs - $0 > windowMs }
    if peaks.count < requiredPeaks { return false }
    peaks.removeAll()
    lastShakeAt = timestampMs
    return true
  }
}
