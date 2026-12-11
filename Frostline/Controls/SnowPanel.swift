import SwiftUI

struct SnowPanel: View {
    @ObservedObject var controls: SnowControls
    @State private var showingSettings = false

    private var locale: Locale { controls.language.locale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if showingSettings {
                    Button { showingSettings = false } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .accessibilityLabel(controls.text("Back to weather"))
                    .buttonStyle(.plain)
                    Text(controls.text("Settings")).font(.title3.weight(.semibold))
                } else {
                    Image(systemName: "snowflake").foregroundStyle(.tint)
                    Text(verbatim: "Frostline").font(.title3.weight(.semibold))
                    Spacer()
                    Button { showingSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(controls.text("Settings"))
                    .help(controls.text("Settings"))
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            Divider()
            if showingSettings {
                settings
            } else {
                weather
            }
        }
        .frame(width: 346)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.locale, locale)
    }

    private var weather: some View {
        VStack(alignment: .leading, spacing: 16) {
            switchRow("Snowfall", isOn: Binding(get: { controls.preferences.settings.enabled }, set: controls.setEnabled))

            HStack(spacing: 10) {
                Button { controls.perform(.plow) } label: {
                    Label(controls.text("Send the plow"), systemImage: "truck.box")
                        .frame(maxWidth: .infinity)
                }
                Button { controls.perform(.blizzard) } label: {
                    Label(controls.text("Start blizzard"), systemImage: "cloud.snow")
                        .frame(maxWidth: .infinity)
                }
            }
            .controlSize(.large)
            .disabled(!controls.preferences.settings.enabled)

            VStack(spacing: 8) {
                reading("Snowflakes", value: controls.particles.formatted(.number.locale(locale)))
                reading("Snow depth", value: String(format: controls.text("%d pt"), locale: locale, controls.depth))
                if let until = controls.preferences.snoozedUntil {
                    reading("Snow resumes", value: timeLabel(until))
                } else if let next = controls.preferences.nextEvent {
                    reading("Next plow", value: timeLabel(next))
                }
            }
            .font(.callout)
            .monospacedDigit()
            Divider()
            HStack(spacing: 10) {
                if controls.preferences.snoozedUntil != nil {
                    Button(controls.text("Resume snowfall"), action: controls.resume)
                } else {
                    Menu(controls.text("Snooze")) {
                        ForEach(SnoozeDuration.allCases, id: \.self) { duration in
                            Button(controls.text(duration.titleKey)) { controls.snooze(duration) }
                        }
                    }
                    .fixedSize()
                    .disabled(!controls.preferences.settings.enabled)
                }
                Button(controls.text("Clear snow")) { controls.perform(.clear) }
                Spacer()
                Button(controls.text("Quit"), action: controls.quit)
            }
            .controlSize(.small)
        }
        .padding(18)
    }

    private func reading(_ key: String, value: String) -> some View {
        HStack {
            Text(controls.text(key)).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .accessibilityElement(children: .combine)
    }

    private func timeLabel(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated,
                                        time: .shortened, locale: locale))
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker(controls.text("Language"), selection: Binding(get: { controls.language }, set: controls.setLanguage)) {
                    Text(controls.text("Follow System")).tag(AppLanguage.system)
                    Text(verbatim: "简体中文").tag(AppLanguage.simplifiedChinese)
                    Text(verbatim: "English").tag(AppLanguage.english)
                }
                Divider()
                sectionTitle("Weather")
                percentageSlider("Snow amount", \.snowfall)
                percentageSlider("Fall speed", \.fallSpeed, in: SnowSettings.fallSpeedRange, wholePercent: true)
                percentageSlider("Accumulation", \.accumulation, wholePercent: true)
                    .help(controls.text("At 10%, an exposed ledge gains about one menu bar height per hour of regular snowfall."))
                percentageSlider("Wind", \.wind)
                Picker(controls.text("Plow interval"), selection: Binding(
                    get: { controls.preferences.settings.plowIntervalMinutes }, set: controls.setInterval
                )) {
                    ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { minutes in
                        Text(String(format: controls.text("%d min"), locale: locale, minutes)).tag(Optional(minutes))
                    }
                    Text(controls.text("Manual only")).tag(Int?.none)
                }
                Divider()
                sectionTitle("When idle")
                toggle("Heavier snow when idle", \.idleBoost)
                toggle("Snow only when idle", \.idleOnly)
                Picker(controls.text("Idle after"), selection: controls.binding(\.idleThresholdMinutes)) {
                    ForEach([1, 2, 5, 10], id: \.self) { minutes in
                        Text(String(format: controls.text("%d min"), locale: locale, minutes)).tag(minutes)
                    }
                }
                .disabled(!controls.preferences.settings.idleBoost && !controls.preferences.settings.idleOnly)
                Divider()
                sectionTitle("Effects")
                toggle("Background snow", \.backgroundSnow)
                toggle("Foreground snow", \.foregroundSnow)
                if controls.preferences.settings.foregroundSnow {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(controls.text("Relative to regular snowfall"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        percentageSlider("Foreground snow amount", \.foregroundSnowfallRatio, wholePercent: true)
                        percentageSlider("Foreground accumulation", \.foregroundAccumulationRatio, wholePercent: true)
                    }
                    .padding(.leading, 12)
                }
                toggle("Snow on lower windows", \.snowOnLowerWindows)
                toggle("Frosted corners", \.cornerFrost)
                toggle("Brush snow with the pointer", \.cursorSweep)
                toggle("Shake snow off windows", \.shakeSnow)
                Divider()
                Picker(controls.text("Quality"), selection: controls.binding(\.quality)) {
                    Text(controls.text("Display refresh rate")).tag(SnowQuality.high)
                    Text(controls.text("Balanced · 60 fps")).tag(SnowQuality.balanced)
                    Text(controls.text("Battery · 30 fps")).tag(SnowQuality.battery)
                }
                switchRow("Open at login", isOn: Binding(
                    get: { controls.preferences.settings.launchAtLogin }, set: controls.setLaunchAtLogin
                ))
                if controls.loginNeedsApproval {
                    Button(controls.text("Approve in Login Items…"), action: controls.openLoginSettings)
                }
                if let error = controls.loginError {
                    Text(verbatim: error).font(.callout).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(18)
        }
        .frame(height: min(474, (NSScreen.main?.visibleFrame.height ?? 800) - 108))
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(controls.text(key)).font(.headline)
    }

    private func toggle(_ key: String, _ path: WritableKeyPath<SnowSettings, Bool>) -> some View {
        switchRow(key, isOn: controls.binding(path))
    }

    private func switchRow(_ key: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack {
                Text(controls.text(key))
                Spacer()
            }
        }
        .toggleStyle(.switch)
    }

    private func percentageSlider(_ key: String, _ path: WritableKeyPath<SnowSettings, Float>,
                                  in range: ClosedRange<Float> = 0...1, wholePercent: Bool = false) -> some View {
        let preference = controls.binding(path)
        let binding = wholePercent ? Binding(
            get: { preference.wrappedValue },
            set: { preference.wrappedValue = ($0 * 100).rounded() / 100 }
        ) : preference
        let value = Double(binding.wrappedValue).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        return HStack {
            Text(controls.text(key)).frame(width: 90, alignment: .leading)
            Slider(value: binding, in: range)
                .accessibilityLabel(controls.text(key))
                .accessibilityValue(value)
            Text(value).monospacedDigit().frame(width: 42, alignment: .trailing)
        }
    }
}
