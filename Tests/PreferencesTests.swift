import XCTest
@testable import FrostlineCore

final class PreferencesTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testSnowSettingsUpgradeAndRoundTripExistingPreferences() throws {
        let name = "FrostlineTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let legacySettings: [String: Any] = [
            "enabled": true, "snowfall": Float(0.18), "accumulation": Float(0.05), "wind": Float(0.30),
            "plowIntervalMinutes": 90, "idleBoost": true, "idleOnly": false, "idleThresholdMinutes": 5,
            "backgroundSnow": false, "cornerFrost": true, "cursorSweep": true, "shakeSnow": false,
            "quality": "balanced", "launchAtLogin": false
        ]
        let nextPlow = now.addingTimeInterval(5400)
        let legacy: [String: Any] = ["settings": legacySettings, "snoozedUntil": now, "nextPlow": nextPlow]
        let data = try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)
        defaults.set(data, forKey: "Frostline.preferences")

        let original = SnowPreferences.load(from: defaults)
        XCTAssertEqual(original.settings.plowIntervalMinutes, 90)
        XCTAssertEqual(original.settings.fallSpeed, 1)
        XCTAssertFalse(original.settings.foregroundSnow)
        XCTAssertEqual(original.settings.foregroundSnowfallRatio, 0.5)
        XCTAssertEqual(original.settings.foregroundAccumulationRatio, 0.5)
        XCTAssertFalse(original.settings.snowOnLowerWindows)
        XCTAssertEqual(original.settings.accumulation, 0.05)
        XCTAssertFalse(original.settings.backgroundSnow)
        XCTAssertEqual(original.snoozedUntil, now)
        XCTAssertEqual(original.nextPlow, nextPlow)

        var updated = original
        updated.settings.fallSpeed = 0.75
        updated.settings.foregroundSnow = true
        updated.settings.foregroundSnowfallRatio = 0.2
        updated.settings.foregroundAccumulationRatio = 0.8
        updated.save(to: defaults)
        let foregroundOnly = SnowPreferences.load(from: defaults)
        XCTAssertEqual(foregroundOnly.settings.fallSpeed, 0.75)
        XCTAssertTrue(foregroundOnly.settings.foregroundSnow)
        XCTAssertEqual(foregroundOnly.settings.foregroundSnowfallRatio, 0.2)
        XCTAssertEqual(foregroundOnly.settings.foregroundAccumulationRatio, 0.8)
        XCTAssertFalse(foregroundOnly.settings.snowOnLowerWindows)
        XCTAssertFalse(foregroundOnly.settings.backgroundSnow)
        updated.settings.snowOnLowerWindows = true
        updated.save(to: defaults)
        var restored = SnowPreferences.load(from: defaults)
        XCTAssertTrue(restored.settings.snowOnLowerWindows)
        XCTAssertTrue(restored.settings.foregroundSnow)
        restored.settings.foregroundSnow = false
        restored.settings.snowOnLowerWindows = false
        restored.save(to: defaults)
        restored = SnowPreferences.load(from: defaults)
        XCTAssertEqual(restored.settings.foregroundSnowfallRatio, 0.2)
        XCTAssertEqual(restored.settings.foregroundAccumulationRatio, 0.8)
        restored.settings.foregroundSnowfallRatio = 0.5
        restored.settings.foregroundAccumulationRatio = 0.5
        restored.settings.fallSpeed = 1
        restored.save(to: defaults)
        XCTAssertEqual(SnowPreferences.load(from: defaults), original)
    }

    func testLanguageSelectionPersistsIndependentlyOfWeatherPreferences() throws {
        let name = "FrostlineTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var weather = SnowPreferences()
        weather.settings.wind = 0.74
        weather.snooze(.hour, now: now)
        weather.save(to: defaults)

        XCTAssertEqual(AppLanguage.load(from: defaults), .system)
        for language in [AppLanguage.simplifiedChinese, .english, .system] {
            language.save(to: defaults)
            XCTAssertEqual(AppLanguage.load(from: defaults), language)
            XCTAssertEqual(SnowPreferences.load(from: defaults), weather)
        }
    }

    func testDefaultsAndSchedule() {
        var prefs = SnowPreferences()
        XCTAssertTrue(prefs.effectiveSettings.enabled)
        XCTAssertEqual(prefs.settings.snowfall, 0.42)
        XCTAssertEqual(prefs.settings.foregroundSnowfallRatio, 0.5)
        XCTAssertEqual(prefs.settings.foregroundAccumulationRatio, 0.5)
        XCTAssertEqual(prefs.settings.idleThresholdMinutes, 2)
        XCTAssertFalse(prefs.advance(to: now))
        XCTAssertEqual(prefs.nextEvent, now.addingTimeInterval(3_600))
        prefs.setInterval(15, now: now)
        XCTAssertEqual(prefs.nextEvent, now.addingTimeInterval(900))
        prefs.setInterval(120, now: now)
        XCTAssertEqual(prefs.nextEvent, now.addingTimeInterval(900))
        XCTAssertTrue(prefs.advance(to: now.addingTimeInterval(900)))
        XCTAssertFalse(prefs.advance(to: now.addingTimeInterval(900)))
        XCTAssertEqual(prefs.nextEvent, now.addingTimeInterval(8_100))
    }

    func testDecodedFallSpeedAndForegroundRatiosStayWithinSliderRanges() throws {
        let encoded = try PropertyListEncoder().encode(SnowSettings())
        var stored = try XCTUnwrap(PropertyListSerialization.propertyList(from: encoded, format: nil) as? [String: Any])
        for (speed, expected): (Float, Float) in [(-1, 0.25), (3, 2), (.nan, 1), (.infinity, 1)] {
            stored["customFallSpeed"] = speed
            let data = try PropertyListSerialization.data(fromPropertyList: stored, format: .binary, options: 0)
            let decoded = try PropertyListDecoder().decode(SnowSettings.self, from: data)
            XCTAssertEqual(decoded.fallSpeed, expected)
        }
        for (amount, accumulation, expectedAmount, expectedAccumulation): (Float, Float, Float, Float) in [
            (-1, 1.5, 0, 1), (.nan, .infinity, 0.5, 0.5)
        ] {
            stored["customForegroundSnowfallRatio"] = amount
            stored["customForegroundAccumulationRatio"] = accumulation
            let data = try PropertyListSerialization.data(fromPropertyList: stored, format: .binary, options: 0)
            let decoded = try PropertyListDecoder().decode(SnowSettings.self, from: data)
            XCTAssertEqual(decoded.foregroundSnowfallRatio, expectedAmount)
            XCTAssertEqual(decoded.foregroundAccumulationRatio, expectedAccumulation)
        }
    }

    func testManualPlowingSurvivesRestartAndTimedPlowingRestartsFromSelection() throws {
        var prefs = SnowPreferences()
        prefs.setInterval(15, now: now)
        let originalDeadline = now.addingTimeInterval(900)
        prefs.setInterval(nil, now: originalDeadline)
        XCTAssertFalse(prefs.advance(to: originalDeadline))
        XCTAssertNil(prefs.nextPlow)
        XCTAssertNil(prefs.nextEvent)

        let name = "FrostlineTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        prefs.save(to: defaults)
        var restored = SnowPreferences.load(from: defaults)
        XCTAssertNil(restored.settings.plowIntervalMinutes)
        let later = now.addingTimeInterval(86_400)
        restored.resetPlowDeadline(now: later) // Manual dispatch.
        XCTAssertFalse(restored.advance(to: later))
        XCTAssertNil(restored.nextEvent)

        restored.snooze(.quarterHour, now: later)
        let wake = later.addingTimeInterval(900)
        XCTAssertEqual(restored.nextEvent, wake)
        XCTAssertFalse(restored.advance(to: wake))
        XCTAssertTrue(restored.effectiveSettings.enabled)
        XCTAssertNil(restored.nextEvent)

        restored.setInterval(30, now: wake)
        let due = wake.addingTimeInterval(1_800)
        XCTAssertEqual(restored.nextEvent, due)
        XCTAssertFalse(restored.advance(to: due.addingTimeInterval(-1)))
        XCTAssertTrue(restored.advance(to: due))
    }

    func testSnoozePersistsAndFiresOneOverduePlowAfterRestart() throws {
        let name = "FrostlineTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var prefs = SnowPreferences()
        prefs.settings.wind = 0.73
        prefs.nextPlow = now.addingTimeInterval(100)
        prefs.snooze(.quarterHour, now: now)
        prefs.save(to: defaults)
        var restored = SnowPreferences.load(from: defaults)
        XCTAssertEqual(restored, prefs)
        XCTAssertFalse(restored.effectiveSettings.enabled)
        XCTAssertEqual(restored.nextEvent, now.addingTimeInterval(900))
        XCTAssertFalse(restored.advance(to: now.addingTimeInterval(899)))
        XCTAssertTrue(restored.advance(to: now.addingTimeInterval(900)))
        XCTAssertTrue(restored.effectiveSettings.enabled)
        XCTAssertFalse(restored.advance(to: now.addingTimeInterval(901)))
    }

    func testLongSleepAndDisabledWeather() {
        var prefs = SnowPreferences()
        prefs.nextPlow = now.addingTimeInterval(-7 * 3_600)
        XCTAssertFalse(prefs.advance(to: now))
        XCTAssertEqual(prefs.nextPlow, now.addingTimeInterval(3_600))
        prefs.settings.enabled = false
        XCTAssertNil(prefs.nextEvent)
        XCTAssertFalse(prefs.advance(to: now.addingTimeInterval(3_601)))
    }

    func testTomorrowIsEightLocalEvenAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let night = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23)))
        let end = SnoozeDuration.tomorrow.deadline(from: night, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: end), 8)
        XCTAssertEqual(calendar.component(.hour, from: end), 8)
        XCTAssertEqual(end.timeIntervalSince(night), 8 * 3_600)
    }
}
