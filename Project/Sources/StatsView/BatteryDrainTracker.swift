import Foundation

struct BatteryDrainState {
    let percent: Int?
    let averageDuration: TimeInterval?
    let lastDuration: TimeInterval?
    let sampleCount: Int
}

/// Measures how long a single battery percentage point is held while running on
/// battery. The first drop after unplugging (or after launch while unplugged) is
/// intentionally ignored, because it can include an arbitrarily long charging
/// period and would distort the average.
final class BatteryDrainTracker {
    private let maxSamples = 100

    private var percent: Int?
    private var lastExternalConnected: Bool?
    private var referencePercent: Int?
    private var referenceDate: Date?
    private var measurementArmed = false
    private var durations: [TimeInterval] = []
    private var lastDuration: TimeInterval?
    private var pauseDate: Date?
    private var resumePending = false

    /// Pauses the measurement clock. The currently held percentage keeps its
    /// already accumulated time; sleep time is excluded on `resume`.
    func pause(at now: Date) {
        if pauseDate == nil {
            pauseDate = now
        }
    }

    /// Continues the paused measurement window. Time spent asleep is not
    /// counted, so a level that did not change during sleep keeps its previous
    /// holding time.
    func resume(at now: Date) {
        if let pauseDate {
            if let referenceDate {
                self.referenceDate = referenceDate.addingTimeInterval(
                    now.timeIntervalSince(pauseDate)
                )
            }
            self.pauseDate = nil
        }
        resumePending = true
    }

    func update(
        percent newPercent: Int?,
        externalConnected: Bool,
        now: Date
    ) -> BatteryDrainState {
        guard let newPercent else {
            return state()
        }

        percent = newPercent
        let didResume = resumePending
        resumePending = false

        if externalConnected {
            // While charging the level can rise. A fresh baseline is taken on
            // unplug, so the first drop afterwards is not measured.
            lastExternalConnected = true
            measurementArmed = false
            referencePercent = newPercent
            referenceDate = now
            return state()
        }

        if lastExternalConnected != false {
            // Just unplugged, or first sample while running on battery.
            lastExternalConnected = false
            measurementArmed = false
            referencePercent = newPercent
            referenceDate = now
            return state()
        }

        guard let referencePercent, let referenceDate else {
            self.referencePercent = newPercent
            self.referenceDate = now
            measurementArmed = false
            return state()
        }

        if didResume, referencePercent != newPercent {
            // The level changed while the Mac was asleep, so that interval
            // cannot be attributed to awake time. Skip it and measure the next
            // percentage point normally.
            self.referencePercent = newPercent
            self.referenceDate = now
            measurementArmed = true
            return state()
        }

        let delta = referencePercent - newPercent
        if delta > 0 {
            let elapsed = now.timeIntervalSince(referenceDate)
            self.referencePercent = newPercent
            self.referenceDate = now

            if measurementArmed, elapsed.isFinite, elapsed > 0 {
                let perPercent = elapsed / Double(delta)
                durations.append(perPercent)
                if durations.count > maxSamples {
                    durations.removeFirst(durations.count - maxSamples)
                }
                lastDuration = perPercent
            } else {
                // First drop after unplugging: only start measuring from here.
                measurementArmed = true
            }
        } else if delta < 0 {
            // Level rose unexpectedly while on battery; restart measuring.
            self.referencePercent = newPercent
            self.referenceDate = now
            measurementArmed = false
        }

        return state()
    }

    private func state() -> BatteryDrainState {
        let average = durations.isEmpty
            ? nil
            : durations.reduce(0, +) / Double(durations.count)
        return BatteryDrainState(
            percent: percent,
            averageDuration: average,
            lastDuration: lastDuration,
            sampleCount: durations.count
        )
    }
}
