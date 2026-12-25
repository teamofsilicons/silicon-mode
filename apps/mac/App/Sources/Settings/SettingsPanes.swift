import SwiftUI
import AppKit
import SiliconModeKit

// MARK: - General

struct SettingsGeneralPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let signedIn = SettingsRender.previewSignedIn ?? model.account.isSignedIn
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionLabel(text: "App")
            SettingsCard {
                SettingsRow(icon: "power", title: "Launch at login",
                            detail: Flags.isDevBuild
                                ? "Starts quietly in the menu bar. (Development builds never register as login items.)"
                                : "Starts quietly in the menu bar when you log in.") {
                    Toggle("Launch at login", isOn: $model.settings.launchAtLogin).settingsSwitch()
                }
                SettingsDivider(inset: 54)
                SettingsRow(icon: "command", title: "Keyboard shortcut",
                            detail: "Enter Silicon Mode anytime, even with the lid open.") {
                    HStack(spacing: 12) {
                        SettingsShortcutKeys(size: 11)
                            .opacity(model.settings.hotkeyEnabled ? 1 : 0.4)
                        Toggle("Keyboard shortcut", isOn: $model.settings.hotkeyEnabled).settingsSwitch()
                    }
                }
                SettingsDivider(inset: 54)
                SettingsRow(icon: "speaker.wave.2", title: "Interface sounds",
                            detail: "Soft cues for the countdown, entering, unlocking and new questions.") {
                    HStack(spacing: 12) {
                        if model.settings.uiSoundsEnabled {
                            Menu("Preview") {
                                Button("Countdown") { model.sounds.play(.countdownStart) }
                                Button("Tick") { model.sounds.playTick(remaining: 1) }
                                Button("Enter") { model.sounds.play(.enter) }
                                Button("Dismiss") { model.sounds.play(.dismiss) }
                                Button("Question") { model.sounds.play(.question) }
                                Button("Key press") { model.sounds.play(.keypress) }
                                Button("Incorrect PIN") { model.sounds.play(.wrongPin) }
                                Button("Unlock") { model.sounds.play(.unlock) }
                            }
                            .fixedSize()
                        }
                        Toggle("Interface sounds", isOn: $model.settings.uiSoundsEnabled).settingsSwitch()
                    }
                }
            }

            SettingsSectionLabel(text: "Sync")
            SettingsCard {
                SettingsRow(icon: "iphone.gen3", title: "Sync to your phone and the web",
                            detail: "Sends Silicon Mode status, recent agent activity and questions to your Silicon account, so you can follow along and answer from mode.teamofsilicons.com and the phone app.") {
                    Toggle("Cloud sync", isOn: $model.settings.cloudSyncEnabled).settingsSwitch()
                }
                if !signedIn {
                    SettingsDivider(inset: 54)
                    HStack(spacing: 10) {
                        SettingsNote(icon: "person.crop.circle.badge.exclamationmark", text: "Sync starts once you sign in with your Silicon account.")
                        Spacer()
                        Button("Sign in…") { model.account.signIn() }.settingsButton(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .padding(.leading, 40)
                }
            }

            SettingsSectionLabel(text: "Help")
            SettingsCard {
                SettingsRow(icon: "sparkles.rectangle.stack", title: "Welcome tour",
                            detail: "Revisit triggers, your PIN, recovery, Touch ID, agents and faces.") {
                    Button("Show tour") { OnboardingPresenter.present() }.settingsButton(.secondary)
                }
            }

            HStack(spacing: 8) {
                SettingsAppMark(size: 18)
                Text("Silicon Mode \(version)").alloText(11, .medium).foregroundStyle(Theme.textMuted)
                Text("·").foregroundStyle(Theme.textFaint)
                Text("Team of Silicons").alloText(11).foregroundStyle(Theme.textMuted)
            }
            .padding(.top, 6)
            .padding(.leading, 4)
        }
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        let v = i?["CFBundleShortVersionString"] as? String ?? "0.1"
        let b = i?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

// MARK: - Silicon Mode

struct SettingsModePane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            SettingsSectionLabel(text: "Entering")
            SettingsCard {
                SettingsRow(icon: "wand.and.sparkles", title: "Enter automatically",
                            detail: "You can always enter from the menu bar.") {
                    Toggle("Enter automatically", isOn: $model.settings.autoEnterEnabled).settingsSwitch()
                }
                SettingsDivider(inset: 54)
                SettingsRow(icon: "clock", title: "Start the countdown",
                            detail: triggerDescription) {
                    SettingsSegmented(options: [(.both, "Either"), (.tilt, "Lid tilt"), (.inactivity, "Inactivity")],
                                      selection: $model.settings.entryTriggers)
                        .accessibilityLabel("Automatic entry triggers")
                }
                SettingsDivider(inset: 54)
                SettingsSliderRow(icon: "timer", title: "Countdown",
                                  detail: "Time to say \u{201C}Do not enter\u{201D} before the face appears.",
                                  value: $model.settings.countdownSeconds, range: 0...30, step: 1,
                                  format: { SettingsFormat.duration($0, zero: "Instant") })
                if model.settings.autoEnterEnabled {
                    SettingsDivider(inset: 54)
                    pauseRow
                }
            }

            if model.settings.entryTriggers.tiltEnabled {
                SettingsSectionLabel(text: "Lid tilt")
                SettingsCard {
                    SettingsTriggerPicker()
                    SettingsDivider(inset: 0)
                    SettingsSliderRow(icon: "hand.raised", title: "Wait until you let go",
                                      detail: "Starts after this long without typing, pointer or lid movement. If you keep using your Mac with the lid low, it waits 3 minutes.",
                                      value: $model.settings.tiltIdleSeconds, range: 0...60, step: 5,
                                      format: { SettingsFormat.duration($0, zero: "Don\u{2019}t wait") })
                    SettingsDivider(inset: 54)
                    SettingsRow(icon: "cpu", title: "Require an active agent for lid tilt",
                                detail: "A connected Silicon counts as active, even with no open sessions.") {
                        Toggle("Require agents for lid tilt", isOn: $model.settings.requireAgentsRunning).settingsSwitch()
                    }
                    SettingsDivider(inset: 54)
                    SettingsSliderRow(icon: "arrow.uturn.up", title: "Re-arm after",
                                      detail: "After you leave or decline, keep the lid up this long to use tilt again.",
                                      value: $model.settings.rearmSeconds, range: 0...600, step: 5,
                                      format: { SettingsFormat.duration($0, zero: "Immediately") })
                }
            }

            SettingsSectionLabel(text: "Inside Silicon Mode")
            SettingsCard {
                SettingsSliderRow(icon: "hourglass", title: "Grace period",
                                  detail: "Turn off without a PIN during this time. If you entered by tilting, lifting the lid also ends it.",
                                  value: $model.settings.graceSeconds, range: 0...600, step: 5,
                                  format: { SettingsFormat.duration($0, zero: "Lock at once") })
                SettingsDivider(inset: 54)
                SettingsRow(icon: "cup.and.saucer", title: "Keep your Mac awake",
                            detail: "Prevents idle sleep and display sleep while Silicon Mode is on.") {
                    Toggle("Keep your Mac awake", isOn: $model.settings.caffeinate).settingsSwitch()
                }
            }
        }
    }

    private var triggerDescription: String {
        let angle = SettingsFormat.degrees(model.settings.thresholdAngle)
        switch model.settings.entryTriggers {
        case .both: return "Tilt below \(angle) and let go, or leave your Mac idle for 3 minutes with an active agent. Never during calls, meetings or videos."
        case .tilt: return "Tilt below \(angle) and let go. Never during calls, meetings or videos."
        case .inactivity: return "After 3 minutes idle with an active agent. Typing, moving the pointer, calls, meetings and videos reset the timer."
        }
    }

    private var pauseRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "pause.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28, height: 28)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.autoPausedUntil == nil ? "Pause auto-entry" : "Auto-entry paused")
                    .alloText(13, .medium).foregroundStyle(Theme.foreground)
                Text(model.autoPausedUntil.map { "Until \($0.formatted(date: .omitted, time: .shortened))." } ?? "Stop automatic entry for a while.")
                    .alloText(12).foregroundStyle(Theme.textMuted)
            }
            Spacer()
            if model.autoPausedUntil != nil {
                Button("Resume") { model.pauseAutoEntry(for: nil) }.settingsButton(.secondary)
            } else {
                HStack(spacing: 6) {
                    Button("1 hour") { model.pauseAutoEntry(for: 3600) }.settingsButton(.secondary)
                    Button("4 hours") { model.pauseAutoEntry(for: 4 * 3600) }.settingsButton(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - Debug

struct SettingsDebugPane: View {
    @Environment(AppModel.self) private var model
    @State private var simValue: Double = 60
    @State private var note: String?

    var body: some View {
        let simulating = model.simulatedAngle != nil
        VStack(alignment: .leading, spacing: 16) {
            SettingsCard {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    stateRow("Phase", phaseText)
                    stateRow("Lid angle", (SettingsRender.previewAngle ?? model.angle).map(SettingsFormat.degrees) ?? "—",
                             extra: simulating ? "simulated" : sensorText)
                    stateRow("Lid trigger", model.lidLowInUse ? "In use, waits 3 min" : (model.armed ? "Armed" : "Re-arming"), extra: model.rearmRemaining.map { "\(Int($0)) s" })
                    stateRow("Countdown", model.countdownRemaining.map { String(format: "%.1f s", $0) } ?? "—")
                    stateRow("Grace", model.graceRemaining.map { "\(Int($0)) s" } ?? "—")
                    stateRow("Agents", "\(model.counts.running) active", extra: "\(model.counts.connected) connected · \(model.agentsNeedingAttention) need you · \(model.counts.finished) finished · \(model.counts.total) total")
                    stateRow("PIN", SettingsPinStatus.shared.isSet ? "Set" : "Not set")
                }
                .padding(16)
            }

            SettingsSectionLabel(text: "Simulate the lid")
            SettingsCard {
                SettingsRow(icon: "slider.horizontal.below.rectangle", title: "Override the lid sensor",
                            detail: "Feed Silicon Mode a fake angle instead of the real sensor.") {
                    Toggle("Simulate", isOn: Binding(
                        get: { model.simulatedAngle != nil },
                        set: { model.simulatedAngle = $0 ? simValue : nil })).settingsSwitch()
                }
                if simulating {
                    SettingsSliderRow(title: "Simulated angle", value: Binding(
                        get: { model.simulatedAngle ?? simValue },
                        set: { simValue = $0; model.simulatedAngle = $0 }), range: 0...150, step: 1,
                                      marker: model.settings.thresholdAngle, format: SettingsFormat.degrees)
                        .padding(.leading, 40)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(Theme.Motion.moderate, value: simulating)

            SettingsSectionLabel(text: "Try it")
            SettingsCard {
                HStack(spacing: 8) {
                    Button { model.enterNow() } label: { Label("Enter now", systemImage: "play.fill") }
                        .settingsButton(.primary)
                    Button { testCountdown() } label: { Label("Test countdown", systemImage: "timer") }
                        .settingsButton(.secondary)
                    Button { testPanic() } label: { Label("Test panic", systemImage: "light.beacon.max") }
                        .settingsButton(.secondary)
                    Spacer()
                }
                .padding(14)
                if let note {
                    SettingsDivider(inset: 14)
                    SettingsNote(icon: "info.circle", text: note).padding(14)
                }
                SettingsDivider(inset: 14)
                HStack(spacing: 8) {
                    Button("Show welcome tour") { OnboardingPresenter.present() }.settingsButton(.ghost)
                    Button("Write state dump") { DebugCommands.dump(); reveal() }.settingsButton(.ghost)
                    Button("Open support folder") { reveal() }.settingsButton(.ghost)
                    Spacer()
                }
                .padding(10)
            }
            SettingsNote(text: "While Silicon Mode is in its grace period you can turn it off without the PIN. Tests leave the simulated angle in place until Silicon Mode is idle again.")
                .padding(.leading, 4)
        }
        .onAppear { if let s = model.simulatedAngle { simValue = s } }
    }

    private var phaseText: String {
        switch model.phase {
        case .idle: "Idle"
        case .countdown: "Countdown"
        case .active(let a): a.isPanicking ? "Active · panic" : (a.locked ? "Active · locked" : "Active · grace")
        }
    }

    private var sensorText: String {
        switch model.sensorAvailability {
        case .available: "sensor"
        case .vendorInterfaceOnly: "sensor (vendor only)"
        case .notFound: "no sensor"
        }
    }

    private func stateRow(_ k: String, _ v: String, extra: String? = nil) -> some View {
        GridRow {
            Text(k).alloText(12, .medium).foregroundStyle(Theme.textMuted)
            HStack(spacing: 8) {
                Text(v).alloText(12, .semibold).monospacedDigit().foregroundStyle(Theme.foreground)
                if let extra { Text(extra).alloText(12).monospacedDigit().foregroundStyle(Theme.textMuted) }
            }
        }
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([HookWire.supportDirectory])
    }

    /// Simulates a lid going from open to below the threshold. The engine still applies its rules
    /// (armed, agents running unless disabled), so we report why nothing happened.
    private func testCountdown() {
        let m = model
        let previous = m.simulatedAngle
        let t = m.settings.thresholdAngle
        note = nil
        Task { @MainActor in
            m.simulatedAngle = min(t + 25, 150)
            try? await Task.sleep(for: .milliseconds(500))
            m.simulatedAngle = max(t - 15, 5)
            let wait = m.settings.tiltIdleSeconds
            if wait > 0 { note = "Lid lowered. Leave the keyboard and pointer alone for \(SettingsFormat.duration(wait))." }
            let deadline = Date().addingTimeInterval(wait + 4)
            while Date() < deadline, !m.phase.isCountdown, !m.isActive {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if !m.phase.isCountdown && !m.isActive {
                note = whyNoEntry()
                m.simulatedAngle = previous
                return
            }
            note = nil
            await restoreWhenIdle(previous)
        }
    }

    /// Enters Silicon Mode at a simulated angle, then closes the "lid" quickly.
    private func testPanic() {
        let m = model
        let previous = m.simulatedAngle
        note = nil
        m.sounds.preview(panicSoundID: m.settings.panicSoundID, volume: m.settings.panicVolume)
        guard m.settings.panicEnabled else { note = "Panic is turned off under Panic. You heard the sound preview only."; return }
        guard m.runningAgents > 0 else {
            note = "Start an agent or connect a Silicon to test the alarm. (Sound preview played.)"
            return
        }
        Task { @MainActor in
            m.simulatedAngle = 100
            try? await Task.sleep(for: .milliseconds(700))
            if !m.isActive { m.enterNow() }
            try? await Task.sleep(for: .milliseconds(900))
            let base = m.siliconModeAngle ?? 100
            // Close well past the engine's own trigger (which drops further when the Silicon Mode
            // angle sits above the threshold), so the test fires under the same rule as a real lid.
            let trigger = ModeEngine.panicAngle(baseline: base, settings: m.settings)
            let target = max(trigger - 15, 5)
            for i in 1...20 {
                m.simulatedAngle = base - (base - target) * Double(i) / 20
                try? await Task.sleep(for: .milliseconds(33))
            }
            await restoreWhenIdle(previous)
        }
    }

    private func restoreWhenIdle(_ previous: Double?) async {
        for _ in 0..<1200 {
            try? await Task.sleep(for: .milliseconds(500))
            if !model.isActive && !model.phase.isCountdown { break }
        }
        model.simulatedAngle = previous
    }

    private func whyNoEntry() -> String {
        if !model.settings.autoEnterEnabled { return "Automatic entry is off (Silicon Mode → Enter automatically)." }
        if model.autoPausedUntil != nil { return "Auto-entry is paused. Resume it under Silicon Mode." }
        if !model.settings.entryTriggers.tiltEnabled { return "Turn on lid tilt under Silicon Mode to test this countdown." }
        if !model.armed { return "Keep the lid up until the tilt trigger re-arms." }
        if model.settings.requireAgentsRunning && model.runningAgents == 0 {
            return "Lid tilt requires a running agent or a connected Silicon with your current settings."
        }
        if model.handsFreeActivity != nil { return "Automatic entry waits while a call, meeting or video is on." }
        return "The countdown didn't start. Leave the keyboard and pointer alone after pressing Test, then try again."
    }
}
