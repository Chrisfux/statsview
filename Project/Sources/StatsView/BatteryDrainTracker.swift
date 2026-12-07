import Foundation

struct BatteryDrainState {
    let percent: Int?
    let averageDuration: TimeInterval?
    let lastDuration: TimeInterval?
    let sampleCount: Int
    let sessionDuration: TimeInterval?
    let sessionStartPercent: Int?
    let sessionConsumedPercent: Int?
    let sessionStartDate: Date?
    let dailyDischargedPercent: Int
}

/// Measures how long a single battery percentage point is held while running on
/// battery. The first drop after unplugging (or after launch while unplugged) is
/// intentionally ignored, because it can include an arbitrarily long charging
/// period and would distort the average.
final class BatteryDrainTracker {
    private enum SessionKeys {
        static let active = "batterySessionActive"
        static let seconds = "batterySessionActiveSeconds"
        static let startPercent = "batterySessionStartPercent"
        static let startDate = "batterySessionStartDate"
        static let dailyDay = "batteryDailyDay"
        static let dailyConsumed = "batteryDailyConsumed"
        static let dailyLastPercent = "batteryDailyLastPercent"
    }

    private let maxSamples = 100
    private let defaults: UserDefaults

    private var percent: Int?
    private var lastExternalConnected: Bool?
    private var referencePercent: Int?
    private var referenceDate: Date?
    private var measurementArmed = false
    private var durations: [TimeInterval] = []
    private var lastDuration: TimeInterval?
    private var pauseDate: Date?
    private var resumePending = false
    private var resumeWithoutPause = false
    private var lastUpdateDate: Date?

    // Active time since unplugging. Sleep and power-off time are excluded.
    private var sessionActiveSeconds: TimeInterval = 0
    private var sessionStartDate: Date?
    private var sessionStartPercent: Int?
    private var lastPersistDate: Date?

    // Discharged percentage points since local midnight. Charging is ignored.
    private var dailyDay: String?
    private var dailyConsumed: Double = 0
    private var dailyLastPercent: Int?
    private var lastDailyPersistDate: Date?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.bool(forKey: SessionKeys.active),
           let storedStart = (defaults.object(forKey: SessionKeys.startPercent) as? NSNumber)?.intValue {
            sessionStartPercent = storedStart
            sessionActiveSeconds = max(0, defaults.double(forKey: SessionKeys.seconds))
            sessionStartDate = defaults.object(forKey: SessionKeys.startDate) as? Date
        }

        dailyDay = defaults.string(forKey: SessionKeys.dailyDay)
        dailyConsumed = max(0, defaults.double(forKey: SessionKeys.dailyConsumed))
        dailyLastPercent = (defaults.object(forKey: SessionKeys.dailyLastPercent) as? NSNumber)?.intValue
    }

    /// Pauses the measurement clock. The currently held percentage keeps its
    /// already accumulated time; sleep time is excluded on `resume`.
    func pause(at now: Date) {
        guard pauseDate == nil else { return }

        accumulateActiveTime(upTo: now)
        pauseDate = now
        lastUpdateDate = now
        saveSession()
        lastPersistDate = now
        saveDaily()
        lastDailyPersistDate = now
    }

    /// Continues the paused measurement window. Time spent asleep is not
    /// counted, so a level that did not change during sleep keeps its previous
    /// holding time.
    func resume(at now: Date) {
        let hadPause = pauseDate != nil
        if let pauseDate {
            if let referenceDate {
                self.referenceDate = referenceDate.addingTimeInterval(
                    now.timeIntervalSince(pauseDate)
                )
            }
            self.pauseDate = nil
        }
        resumePending = true
        // If the sleep pause was not observed, the interval cannot be corrected
        // reliably and is discarded on the next sample instead.
        resumeWithoutPause = !hadPause
        lastUpdateDate = now
    }

    /// Stores the current state immediately, e.g. before shutdown or logout.
    func persist(at now: Date) {
        accumulateActiveTime(upTo: now)
        lastUpdateDate = now
        saveSession()
        lastPersistDate = now
        saveDaily()
        lastDailyPersistDate = now
    }

    func update(
        percent newPercent: Int?,
        externalConnected: Bool,
        now: Date
    ) -> BatteryDrainState {
        guard let newPercent else {
            return state()
        }

        accumulateActiveTime(upTo: now)
        percent = newPercent
        lastUpdateDate = now
        updateDailyDischarge(
            percent: newPercent,
            externalConnected: externalConnected,
            now: now
        )

        let didResume = resumePending
        resumePending = false

        if externalConnected {
            // While charging the level can rise. A fresh baseline is taken on
            // unplug, so the first drop afterwards is not measured.
            lastExternalConnected = true
            measurementArmed = false
            referencePercent = newPercent
            referenceDate = now
            clearSession()
            resumeWithoutPause = false
            saveDaily()
            lastDailyPersistDate = now
            return state()
        }

        if lastExternalConnected != false {
            let isFirstSample = lastExternalConnected == nil
            lastExternalConnected = false
            measurementArmed = false
            referencePercent = newPercent
            referenceDate = now
            resumeWithoutPause = false

            if isFirstSample {
                if let storedStart = sessionStartPercent, newPercent <= storedStart {
                    // Continue a session persisted before a shutdown/restart.
                    if sessionStartDate == nil {
                        sessionStartDate = now
                    }
                    saveSession()
                    lastPersistDate = now
                } else {
                    // The unplug time is unknown (first launch while already on
                    // battery, or the battery was charged while the app was not
                    // running). Keep the value hidden until the next unplug is
                    // actually observed.
                    clearSession()
                }
            } else {
                // Just unplugged while StatsView was running.
                startSession(percent: newPercent, at: now)
            }

            saveDaily()
            lastDailyPersistDate = now
            return state()
        }

        guard let referencePercent, let referenceDate else {
            self.referencePercent = newPercent
            self.referenceDate = now
            measurementArmed = false
            saveSessionIfNeeded(now: now)
            return state()
        }

        if didResume {
            let mustRebaseline = resumeWithoutPause || referencePercent != newPercent
            resumeWithoutPause = false
            if mustRebaseline {
                // The level changed while asleep, or the sleep duration is
                // unknown. That interval cannot be attributed to awake time.
                // Skip it and measure the next percentage point normally.
                self.referencePercent = newPercent
                self.referenceDate = now
                measurementArmed = true
                saveSessionIfNeeded(now: now)
                return state()
            }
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

        saveSessionIfNeeded(now: now)
        return state()
    }

    private func accumulateActiveTime(upTo now: Date) {
        guard sessionStartPercent != nil, pauseDate == nil, let lastUpdateDate else {
            return
        }

        let delta = now.timeIntervalSince(lastUpdateDate)
        guard delta.isFinite, delta > 0 else { return }
        sessionActiveSeconds += delta
    }

    private func startSession(percent: Int, at now: Date) {
        sessionStartPercent = percent
        sessionStartDate = now
        sessionActiveSeconds = 0
        lastPersistDate = now
        saveSession()
    }

    private func clearSession() {
        guard sessionStartPercent != nil else { return }

        sessionStartPercent = nil
        sessionStartDate = nil
        sessionActiveSeconds = 0
        lastPersistDate = nil

        defaults.removeObject(forKey: SessionKeys.active)
        defaults.removeObject(forKey: SessionKeys.seconds)
        defaults.removeObject(forKey: SessionKeys.startPercent)
        defaults.removeObject(forKey: SessionKeys.startDate)
    }

    private func saveSessionIfNeeded(now: Date) {
        guard sessionStartPercent != nil else { return }
        if let lastPersistDate, now.timeIntervalSince(lastPersistDate) < 20 {
            return
        }
        saveSession()
        lastPersistDate = now
    }

    private func saveSession() {
        guard let start = sessionStartPercent else { return }

        defaults.set(true, forKey: SessionKeys.active)
        defaults.set(sessionActiveSeconds, forKey: SessionKeys.seconds)
        defaults.set(start, forKey: SessionKeys.startPercent)

        if let sessionStartDate {
            defaults.set(sessionStartDate, forKey: SessionKeys.startDate)
        } else {
            defaults.removeObject(forKey: SessionKeys.startDate)
        }
    }

    private func updateDailyDischarge(
        percent: Int,
        externalConnected: Bool,
        now: Date
    ) {
        let today = Self.dayKey(for: now)

        if dailyDay != today {
            dailyDay = today
            dailyConsumed = 0
            dailyLastPercent = nil
            saveDaily()
            lastDailyPersistDate = now
        }

        if let last = dailyLastPercent, !externalConnected, percent < last {
            dailyConsumed += Double(last - percent)
        }

        dailyLastPercent = percent
        saveDailyIfNeeded(now: now)
    }

    private func saveDailyIfNeeded(now: Date) {
        if let lastDailyPersistDate, now.timeIntervalSince(lastDailyPersistDate) < 20 {
            return
        }
        saveDaily()
        lastDailyPersistDate = now
    }

    private func saveDaily() {
        guard let dailyDay else { return }

        defaults.set(dailyDay, forKey: SessionKeys.dailyDay)
        defaults.set(dailyConsumed, forKey: SessionKeys.dailyConsumed)

        if let dailyLastPercent {
            defaults.set(dailyLastPercent, forKey: SessionKeys.dailyLastPercent)
        } else {
            defaults.removeObject(forKey: SessionKeys.dailyLastPercent)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func dayKey(for date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private func state() -> BatteryDrainState {
        let average = durations.isEmpty
            ? nil
            : durations.reduce(0, +) / Double(durations.count)

        let sessionConsumed = sessionStartPercent.flatMap { start in
            percent.map { max(0, start - $0) }
        }

        return BatteryDrainState(
            percent: percent,
            averageDuration: average,
            lastDuration: lastDuration,
            sampleCount: durations.count,
            sessionDuration: sessionStartPercent == nil ? nil : sessionActiveSeconds,
            sessionStartPercent: sessionStartPercent,
            sessionConsumedPercent: sessionConsumed,
            sessionStartDate: sessionStartDate,
            dailyDischargedPercent: Int(dailyConsumed.rounded())
        )
    }
}
