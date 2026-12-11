import Foundation

enum SnoozeDuration: CaseIterable {
    case quarterHour, hour, tomorrow

    func deadline(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .quarterHour: return now.addingTimeInterval(15 * 60)
        case .hour: return now.addingTimeInterval(60 * 60)
        case .tomorrow:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow)!
        }
    }
}

struct SnowPreferences: Codable, Equatable {
    var settings = SnowSettings()
    var snoozedUntil: Date?
    var nextPlow: Date?

    private static let storageKey = "Frostline.preferences"

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? PropertyListDecoder().decode(Self.self, from: data)
        else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults) {
        if let data = try? PropertyListEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    var effectiveSettings: SnowSettings {
        var effective = settings
        effective.enabled = settings.enabled && snoozedUntil == nil
        return effective
    }

    var nextEvent: Date? {
        if let snoozedUntil { return snoozedUntil }
        return settings.enabled && settings.plowIntervalMinutes != nil ? nextPlow : nil
    }

    mutating func snooze(_ duration: SnoozeDuration, now: Date) {
        snoozedUntil = duration.deadline(from: now)
    }

    mutating func setInterval(_ minutes: Int?, now: Date) {
        let pending = settings.plowIntervalMinutes == nil ? nil : nextPlow
        settings.plowIntervalMinutes = minutes
        resetPlowDeadline(now: now)
        if let pending, let nextPlow { self.nextPlow = min(pending, nextPlow) }
    }

    mutating func resetPlowDeadline(now: Date) {
        nextPlow = settings.plowIntervalMinutes.map { now.addingTimeInterval(TimeInterval($0) * 60) }
    }

    // Reconcile persisted wall-clock deadlines after launch, system sleep or a clock change.
    // Missed intervals never cause a burst of catch-up plows.
    mutating func advance(to now: Date) -> Bool {
        if let snoozedUntil, snoozedUntil <= now { self.snoozedUntil = nil }
        guard settings.plowIntervalMinutes != nil else {
            nextPlow = nil
            return false
        }
        guard effectiveSettings.enabled else { return false }
        guard let nextPlow else {
            resetPlowDeadline(now: now)
            return false
        }
        let overdue = now.timeIntervalSince(nextPlow)
        guard overdue >= 0 else { return false }
        resetPlowDeadline(now: now)
        return overdue <= 6 * 3_600
    }
}
