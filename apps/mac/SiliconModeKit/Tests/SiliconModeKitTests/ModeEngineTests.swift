import Testing
@testable import SiliconModeKit

/// Drives the engine at 30 Hz with a scripted lid angle.
struct Rig {
    var engine: ModeEngine
    var t: Double = 100
    var events: [ModeEngine.ModeEvent] = []
    var agents = 2
    /// When the last key press or pointer move happened (nil: no idle reading).
    var lastInput: Double?
    var handsFree: HandsFreeActivity?

    init(_ configure: (inout ModeSettings) -> Void = { _ in }) {
        var s = ModeSettings()
        s.tiltIdleSeconds = 0 // The lid alone. `TiltIdleTests` covers waiting for the user to let go.
        configure(&s)
        engine = ModeEngine(settings: s)
    }

    mutating func hold(_ angle: Double, for seconds: Double) {
        let steps = Int(seconds * 30)
        for _ in 0..<max(1, steps) {
            t += 1.0 / 30
            events += engine.update(now: t, angle: angle, agentsRunning: agents,
                                    idleSeconds: lastInput.map { t - $0 }, handsFreeActivity: handsFree)
        }
    }

    /// Move linearly from→to over `seconds`.
    mutating func move(from: Double, to: Double, over seconds: Double) {
        let steps = max(1, Int(seconds * 30))
        for i in 1...steps {
            t += 1.0 / 30
            let a = from + (to - from) * Double(i) / Double(steps)
            events += engine.update(now: t, angle: a.rounded(), agentsRunning: agents,
                                    idleSeconds: lastInput.map { t - $0 }, handsFreeActivity: handsFree)
        }
    }

    /// Type (or move the pointer) every half second for `seconds`.
    mutating func use(_ angle: Double, for seconds: Double) {
        for _ in 0..<Int(seconds * 2) { lastInput = t; hold(angle, for: 0.5) }
        lastInput = t
    }

    mutating func cmd(_ c: ModeEngine.Command) {
        events += engine.handle(c, now: t, agentsRunning: agents)
    }

    mutating func drain() -> [ModeEngine.ModeEvent] { defer { events = [] }; return events }
}

@Suite struct ModeEngineTests {
    @Test func entersAfterStableCountdown() {
        var r = Rig()
        r.hold(110, for: 2)
        #expect(r.engine.phase == .idle)
        r.move(from: 110, to: 60, over: 1)
        r.hold(60, for: 1.0)
        #expect(r.engine.phase.isCountdown)
        r.hold(60, for: 5.0)
        #expect(r.engine.phase.isActive)
        #expect(r.drain().contains(.entered(manual: false, baseline: 60)))
        #expect(r.engine.phase.active?.baselineAngle == 60)
    }

    @Test func doesNotCountWhileMoving() {
        var r = Rig()
        r.hold(110, for: 1)
        r.move(from: 110, to: 30, over: 4) // slowly sweeping, never stable
        #expect(!r.engine.phase.isCountdown || r.engine.countdownRemaining(now: r.t)! > 4)
    }

    @Test func requiresAgents() {
        var r = Rig()
        r.agents = 0
        r.hold(60, for: 10)
        #expect(r.engine.phase == .idle)
        r.agents = 1
        r.hold(60, for: 1)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func countdownCancelledWhenLidRaised() {
        var r = Rig()
        r.hold(60, for: 2)
        #expect(r.engine.phase.isCountdown)
        r.move(from: 60, to: 100, over: 0.5)
        #expect(r.engine.phase == .idle)
        #expect(r.drain().contains(.countdownCancelled(.lidRaised)))
        #expect(r.engine.armed) // lid raise isn't a "no thanks"
    }

    @Test func declineDisarmsUntilLidUpForRearmPeriod() {
        var r = Rig()
        r.hold(60, for: 2)
        r.cmd(.cancelCountdown)
        #expect(r.engine.phase == .idle)
        #expect(!r.engine.armed)
        r.hold(60, for: 30)
        #expect(r.engine.phase == .idle) // stays out while lying down
        r.hold(100, for: 30)          // up for only 30s
        r.hold(60, for: 3)
        #expect(r.engine.phase == .idle)
        r.hold(100, for: 61)          // up > 1 min → re-armed
        #expect(r.engine.armed)
        r.hold(60, for: 2)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func graceTurnOffWithoutPinThenLocks() {
        var r = Rig()
        r.hold(60, for: 7)
        #expect(r.engine.phase.isActive)
        r.cmd(.turnOff)
        #expect(r.engine.phase == .idle)
        #expect(!r.engine.armed)

        // Re-arm and enter again, then wait past grace → locked; turnOff ignored.
        r.hold(100, for: 61)
        r.hold(60, for: 7)
        #expect(r.engine.phase.isActive)
        r.hold(60, for: 61)
        #expect(r.engine.phase.active?.locked == true)
        r.cmd(.turnOff)
        #expect(r.engine.phase.isActive)
        r.cmd(.unlocked)
        #expect(r.engine.phase == .idle)
    }

    @Test func lidRaisedDuringGraceExits_butNotAfterLock() {
        var r = Rig()
        r.hold(60, for: 7)
        r.move(from: 60, to: 100, over: 0.5)
        r.hold(100, for: 1)
        #expect(r.engine.phase == .idle)

        r.hold(100, for: 61)
        r.move(from: 100, to: 60, over: 0.5)
        r.hold(60, for: 7)
        r.hold(60, for: 61) // locked
        r.move(from: 60, to: 100, over: 0.5)
        r.hold(100, for: 5)
        #expect(r.engine.phase.isActive) // never auto-exits once locked
    }

    @Test func panicOnClosingNotOpening() {
        var r = Rig { $0.graceSeconds = 0 } // locked immediately so raising the lid doesn't exit
        r.hold(60, for: 7)
        _ = r.drain()
        // Opening wider: no panic.
        r.move(from: 60, to: 90, over: 0.5)
        r.hold(90, for: 1)
        #expect(r.engine.phase.active?.isPanicking == false)
        // Closing quickly from 90 → 20: panic (trigger = 0.9 * baseline).
        r.move(from: 90, to: 20, over: 0.8)
        #expect(r.engine.phase.active?.isPanicking == true)
        #expect(r.drain().contains(.panicStarted))
        // Re-open → panic ends.
        r.move(from: 20, to: 80, over: 0.5)
        r.hold(80, for: 0.3)
        #expect(r.engine.phase.active?.isPanicking == false)
    }

    @Test func noPanicWithoutAgents() {
        var r = Rig()
        r.hold(60, for: 7)
        r.agents = 0
        r.move(from: 60, to: 10, over: 0.5)
        #expect(r.engine.phase.active?.isPanicking == false)
    }

    @Test func noPanicAfterWakeWhenOpening() {
        var r = Rig()
        r.hold(60, for: 7)
        r.cmd(.systemDidWake)
        r.move(from: 5, to: 50, over: 1)
        r.hold(50, for: 4)
        #expect(r.engine.phase.active?.isPanicking == false)
        #expect(r.engine.phase.active?.baselineAngle == 50)
    }

    @Test func panicSettlesAtNewAngle() {
        var r = Rig()
        r.hold(70, for: 7)
        r.move(from: 70, to: 40, over: 0.5)
        #expect(r.engine.phase.active?.isPanicking == true)
        r.hold(40, for: 3.5)
        #expect(r.engine.phase.active?.isPanicking == false)
        #expect(r.engine.phase.active?.baselineAngle == 40)
    }

    @Test func overCorrectingUpThenBackDoesNotPanic() {
        var r = Rig { $0.graceSeconds = 0 }
        r.hold(60, for: 7)                       // Silicon Mode angle 60, panic below 54
        r.move(from: 60, to: 72, over: 0.5)       // over-correct (still under the 75 trigger)
        r.hold(72, for: 10)                      // rests there: must NOT raise the baseline
        #expect(r.engine.phase.active?.baselineAngle == 60)
        r.move(from: 72, to: 60, over: 0.8)       // put it back where it was, briskly
        r.hold(60, for: 1)
        #expect(r.engine.phase.active?.isPanicking == false)
        // Opening past the trigger and coming back is fine too.
        r.move(from: 60, to: 95, over: 0.5)
        r.hold(95, for: 10)
        r.move(from: 95, to: 60, over: 1)
        r.hold(60, for: 1)
        #expect(r.engine.phase.active?.isPanicking == false)
        // Really closing still panics.
        r.move(from: 60, to: 20, over: 0.6)
        #expect(r.engine.phase.active?.isPanicking == true)
    }

    @Test func entryAboveTriggerPanicsThirtyPercentBelowTrigger() {
        var r = Rig()
        r.hold(110, for: 2)
        r.cmd(.enterNow)                         // e.g. the hotkey with the lid wide open
        r.hold(110, for: 2)
        #expect(r.engine.phase.active?.baselineAngle == 110)
        #expect(abs(ModeEngine.panicAngle(baseline: 110, settings: r.engine.settings) - 52.5) < 1e-9)
        r.move(from: 110, to: 60, over: 1)        // well below 0.9 * 110, but above 52.5
        r.hold(60, for: 1)
        #expect(r.engine.phase.active?.isPanicking == false)
        r.move(from: 60, to: 40, over: 0.5)
        #expect(r.engine.phase.active?.isPanicking == true)
    }

    @Test func baselineFollowsTheLidDownWhenItRests() {
        var r = Rig { $0.graceSeconds = 0 }
        r.hold(60, for: 7)
        r.move(from: 60, to: 40, over: 10)        // slow (2 deg/s): a deliberate lowering, no panic
        r.hold(40, for: 4)
        #expect(r.engine.phase.active?.isPanicking == false)
        #expect(r.engine.phase.active?.baselineAngle == 40)
        r.move(from: 40, to: 70, over: 0.5)
        r.hold(70, for: 10)
        #expect(r.engine.phase.active?.baselineAngle == 40)
        r.move(from: 70, to: 37, over: 0.8)        // above 0.9 * 40 = 36
        r.hold(37, for: 0.5)
        #expect(r.engine.phase.active?.isPanicking == false)
        r.move(from: 37, to: 25, over: 0.5)
        #expect(r.engine.phase.active?.isPanicking == true)
    }

    @Test func manualEntryWithLidOpenDoesNotAutoExit() {
        var r = Rig()
        r.hold(110, for: 2)
        r.cmd(.enterNow)
        #expect(r.engine.phase.active?.manual == true)
        r.hold(110, for: 5)
        #expect(r.engine.phase.isActive)
        r.cmd(.turnOff)
        #expect(r.engine.phase == .idle)
    }

    @Test func pauseStopsAutoEntry() {
        var r = Rig()
        r.cmd(.pauseAutoEntry(until: r.t + 100))
        r.hold(60, for: 10)
        #expect(r.engine.phase == .idle)
        r.cmd(.pauseAutoEntry(until: nil))
        r.hold(60, for: 1)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func holdKeepsAutoEntryOffUntilTheLidComesBackUp() {
        var r = Rig()
        r.hold(110, for: 1)
        r.cmd(.holdAutoEntry(true))
        r.move(from: 110, to: 70, over: 1)
        r.hold(70, for: 6)
        #expect(r.engine.phase == .idle)
        // The capture set the trigger to where the lid rests; letting go must not start it there.
        r.engine.settings.thresholdAngle = 71
        r.cmd(.holdAutoEntry(false))
        r.hold(70, for: 6)
        #expect(r.engine.phase == .idle)
        r.move(from: 70, to: 100, over: 0.5)
        r.hold(100, for: 0.5)
        r.move(from: 100, to: 60, over: 0.5)
        r.hold(60, for: 1)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func holdCancelsACountdownAndReleasesAtOnceWhenTheLidIsUp() {
        var r = Rig()
        r.hold(60, for: 1)
        #expect(r.engine.phase.isCountdown)
        r.cmd(.holdAutoEntry(true))
        #expect(r.engine.phase == .idle)
        #expect(r.drain().contains(.countdownCancelled(.disabled)))
        r.move(from: 60, to: 110, over: 0.5)
        r.cmd(.holdAutoEntry(false))
        r.move(from: 110, to: 60, over: 0.5)
        r.hold(60, for: 1)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func sleepEndsPanic() {
        var r = Rig { $0.graceSeconds = 0 }
        r.hold(60, for: 7)
        r.move(from: 60, to: 20, over: 0.5)
        #expect(r.engine.phase.active?.isPanicking == true)
        r.cmd(.systemWillSleep)
        #expect(r.engine.phase.active?.isPanicking == false)
        #expect(r.engine.phase.active?.locked == true)
    }

    @Test func restoreLockedEntersLocked() {
        var r = Rig()
        r.hold(100, for: 1)
        r.cmd(.restoreLocked)
        #expect(r.engine.phase.active?.locked == true)
        r.cmd(.turnOff)
        #expect(r.engine.phase.isActive)
        r.cmd(.unlocked)
        #expect(r.engine.phase == .idle)
    }

    @Test func staleSamplesDropWhenSensorDisappears() {
        var r = Rig { $0.graceSeconds = 0 }
        r.hold(60, for: 7)
        // Sensor vanishes mid-close: no panic from stale samples afterwards.
        for _ in 0..<60 { r.t += 1.0 / 30; _ = r.engine.update(now: r.t, angle: nil, agentsRunning: r.agents) }
        #expect(r.engine.sampler.samples.isEmpty)
        #expect(r.engine.phase.active?.isPanicking == false)
    }

    @Test func bounceIsTheDefaultWhenNoFaceWasChosen() throws {
        #expect(ModeSettings().faceID == "bounce")
        let unconfigured = try JSONDecoder().decode(ModeSettings.self, from: Data("{}".utf8))
        #expect(unconfigured.faceID == "bounce")
    }

    @Test func settingsDecodeTolerantly() throws {
        let json = #"{"thresholdAngle": 60, "unknownKey": 5, "faceID": "orbit"}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(ModeSettings.self, from: json)
        #expect(s.thresholdAngle == 60)
        #expect(s.faceID == "orbit")
        #expect(s.faceFrameRate == 60)
        #expect(s.countdownSeconds == 5)
    }

    @Test func retainedFaceAndEnergyPreference() throws {
        var settings = ModeSettings()
        settings.faceID = "chomp"
        settings.faceFrameRate = 30
        settings.faceOptions["orbit"] = ["tilt": .number(37), "trails": .bool(false)]
        let data = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(ModeSettings.self, from: data).sanitized()
        #expect(restored.faceFrameRate == 30)
        #expect(restored.faceID == "chomp")
        #expect(restored.faceOptions == settings.faceOptions)
    }
}

import Foundation

@Suite struct InactivityTests {
    @Test(arguments: [HandsFreeActivity.whatsAppCall, .callOrMeeting, .video, .camera, .screenInUse])
    func activityCancelsEvenOnTheLastTickAndStartsAFreshIdleInterval(_ activity: HandsFreeActivity) {
        var e = ModeEngine()
        e.update(now: 180, angle: nil, agentsRunning: 1, idleSeconds: 180)
        #expect(e.update(now: 185, angle: nil, agentsRunning: 1, idleSeconds: 185,
                         handsFreeActivity: activity) == [.countdownCancelled(.handsFreeActivity)])
        #expect(e.phase == .idle && e.armed)
        e.update(now: 900, angle: nil, agentsRunning: 0, handsFreeActivity: activity)
        e.update(now: 910, angle: nil, agentsRunning: 1, idleSeconds: 910)
        e.update(now: 1089.99, angle: nil, agentsRunning: 1, idleSeconds: 1089.99)
        #expect(e.phase == .idle)
        #expect(e.update(now: 1090, angle: nil, agentsRunning: 1, idleSeconds: 1090) == [.countdownStarted(duration: 5)])
    }

    @Test func handsFreeBlocksInstantEntryButLeavesManualAndLockAlone() {
        var e = ModeEngine()
        e.settings.countdownSeconds = 0
        e.settings.tiltIdleSeconds = 0
        for tick in 0...60 {
            e.update(now: Double(tick) / 30, angle: 110, agentsRunning: 1, idleSeconds: 900, handsFreeActivity: .whatsAppCall)
        }
        #expect(e.phase == .idle)
        for tick in 61...120 {
            e.update(now: Double(tick) / 30, angle: 55, agentsRunning: 1, idleSeconds: 900, handsFreeActivity: .video)
        }
        #expect(e.phase == .idle)
        e.handle(.enterNow, now: 6)
        #expect(e.phase.active?.trigger == .manual)
        #expect(e.update(now: 66, angle: nil, agentsRunning: 1, handsFreeActivity: .callOrMeeting) == [.locked])
        #expect(e.phase.active?.locked == true)
    }

    @Test func startsAtThreeMinutesAndStaysOpenThroughGrace() {
        var e = ModeEngine()
        #expect(e.update(now: 179, angle: 110, agentsRunning: 1, idleSeconds: 179.99).isEmpty)
        #expect(e.update(now: 180, angle: 110, agentsRunning: 1, idleSeconds: 180) == [.countdownStarted(duration: 5)])
        e.update(now: 185, angle: 110, agentsRunning: 1, idleSeconds: 185)
        #expect(e.phase.active?.trigger == .inactivity)
        for i in 1...60 { e.update(now: 185 + Double(i), angle: 110, agentsRunning: 0, idleSeconds: 0) }
        #expect(e.phase.active?.locked == true)
        #expect(e.handle(.turnOff, now: 246).isEmpty)
    }

    @Test func cancellationBeforeEntryEvenOnTheLastTick() {
        var settings = ModeSettings()
        settings.requireAgentsRunning = false
        var e = ModeEngine(settings: settings)
        e.update(now: 10, angle: nil, agentsRunning: 0, idleSeconds: 400)
        #expect(e.phase == .idle)
        e.update(now: 11, angle: nil, agentsRunning: 1, idleSeconds: 401)
        #expect(e.update(now: 16, angle: nil, agentsRunning: 1, idleSeconds: 0.1) == [.countdownCancelled(.inputResumed)])
        e.update(now: 196, angle: nil, agentsRunning: 1, idleSeconds: 180)
        #expect(e.update(now: 201, angle: nil, agentsRunning: 0, idleSeconds: 185) == [.countdownCancelled(.agentsStopped)])
        e.update(now: 202, angle: nil, agentsRunning: 1, idleSeconds: 186)
        e.settings.entryTriggers = .tilt
        #expect(e.update(now: 207, angle: nil, agentsRunning: 1, idleSeconds: 191) == [.countdownCancelled(.disabled)])
    }

    @Test func noSensorAndNoImmediateRetriggerAfterDecliningOrExiting() {
        var e = ModeEngine()
        e.update(now: 200, angle: nil, agentsRunning: 1, idleSeconds: 200)
        e.handle(.cancelCountdown, now: 201)
        e.update(now: 380, angle: nil, agentsRunning: 1, idleSeconds: 380)
        #expect(e.phase == .idle)
        e.update(now: 381, angle: nil, agentsRunning: 1, idleSeconds: 381)
        e.handle(.enterNow, now: 382)
        #expect(e.phase.active?.trigger == .inactivity)
        e.handle(.turnOff, now: 383)
        e.update(now: 400, angle: nil, agentsRunning: 1, idleSeconds: 400)
        #expect(e.phase == .idle)
        e.settings.countdownSeconds = 0
        e.update(now: 563, angle: nil, agentsRunning: 1, idleSeconds: 563)
        #expect(e.phase.active?.trigger == .inactivity)
    }

    @Test func optOutPauseHoldAndSleep() throws {
        var e = ModeEngine(settings: try JSONDecoder().decode(ModeSettings.self, from: Data(#"{"autoEnterEnabled":false}"#.utf8)))
        #expect(e.settings.entryTriggers == .both)
        e.update(now: 0, angle: 110, agentsRunning: 1, idleSeconds: 200)
        #expect(e.phase == .idle)
        e.settings.autoEnterEnabled = true
        e.handle(.pauseAutoEntry(until: 5), now: 0)
        e.update(now: 2, angle: 110, agentsRunning: 1, idleSeconds: 202)
        #expect(e.phase == .idle)
        e.handle(.holdAutoEntry(true), now: 3)
        e.update(now: 10, angle: 110, agentsRunning: 1, idleSeconds: 210)
        #expect(e.phase == .idle)
        e.handle(.holdAutoEntry(false), now: 11)
        e.update(now: 12, angle: 110, agentsRunning: 1, idleSeconds: 212)
        #expect(e.handle(.systemWillSleep, now: 13) == [.countdownCancelled(.sleep)])
        e.update(now: 15, angle: 110, agentsRunning: 1, idleSeconds: 215)
        #expect(e.phase == .idle)
        e.handle(.systemDidWake, now: 200)
        e.update(now: 220, angle: 110, agentsRunning: 1, idleSeconds: 420)
        #expect(e.phase == .idle)
        e.update(now: 380, angle: 110, agentsRunning: 1, idleSeconds: 580)
        #expect(e.phase.isCountdown)
    }

    @Test func losingTheLidSensorDuringCalibrationDoesNotDisableInactivity() {
        var engine = ModeEngine()
        engine.update(now: 0, angle: 90, agentsRunning: 1, idleSeconds: 0)
        engine.handle(.holdAutoEntry(true), now: 1)
        engine.update(now: 10, angle: nil, agentsRunning: 1, idleSeconds: 10)
        engine.handle(.holdAutoEntry(false), now: 11)
        engine.update(now: 180, angle: nil, agentsRunning: 1, idleSeconds: 180)
        engine.update(now: 185, angle: nil, agentsRunning: 1, idleSeconds: 185)
        #expect(engine.phase.active?.trigger == .inactivity)
    }

    @Test func triggersAreIndependent() throws {
        var r = Rig { $0.entryTriggers = .inactivity }
        r.hold(55, for: 10)
        #expect(r.engine.phase == .idle)
        r.engine.settings.entryTriggers = .tilt
        #expect(try JSONDecoder().decode(ModeSettings.self, from: JSONEncoder().encode(r.engine.settings)).entryTriggers == .tilt)
        r.engine.update(now: r.t + 1, angle: 110, agentsRunning: 2, idleSeconds: 300)
        #expect(r.engine.phase == .idle)
        r.t += 1
        r.hold(55, for: 2)
        #expect(r.engine.phase.isCountdown)
        r.hold(55, for: 5)
        #expect(r.engine.phase.active?.trigger == .tilt)
    }
}

/// Lid entry with the default ten-second wait: a tilt starts it, using the Mac lying down doesn't.
@Suite struct TiltIdleTests {
    /// The lid was up and in use, and has just come down to `angle`.
    private func lowered(to angle: Double = 65) -> Rig {
        var r = Rig { $0.tiltIdleSeconds = 10 }
        r.use(110, for: 5)
        r.move(from: 110, to: angle, over: 1)
        return r
    }

    @Test func startsTenSecondsAfterLettingGo() {
        var r = lowered()
        r.hold(65, for: 9.5)
        #expect(r.engine.phase == .idle)
        r.hold(65, for: 1.5)
        #expect(r.engine.phase.isCountdown)
        r.hold(65, for: 5)
        #expect(r.engine.phase.active?.trigger == .tilt)
    }

    @Test func movingTheLidCountsAsUseHoweverLongTheKeyboardWasIdle() {
        var r = Rig { $0.tiltIdleSeconds = 10 }
        r.lastInput = r.t
        r.hold(110, for: 60) // reading, hands off
        r.move(from: 110, to: 65, over: 1)
        r.hold(65, for: 8)
        #expect(r.engine.phase == .idle)
        r.move(from: 65, to: 58, over: 0.5)
        r.hold(58, for: 9)
        #expect(r.engine.phase == .idle)
        r.hold(58, for: 2)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func workingLyingDownThenReadingDoesNotStart() {
        var r = lowered()
        r.use(65, for: 30)
        #expect(r.engine.lidLowInUse)
        r.hold(65, for: 170) // reading an agent's reply
        #expect(r.drain().isEmpty)
        r.hold(65, for: 11)  // three minutes: gone
        #expect(r.engine.phase.isCountdown)
    }

    @Test func aTouchCancelsTheCountdownAndItStaysAway() {
        var r = lowered()
        r.hold(65, for: 12)
        #expect(r.engine.phase.isCountdown)
        r.use(65, for: 0.5)
        #expect(r.drain().contains(.countdownCancelled(.inputResumed)))
        r.hold(65, for: 120)
        #expect(r.drain().isEmpty)
        #expect(r.engine.armed) // not a decline: no minute with the lid up needed
    }

    @Test func raisingOrLoweringFurtherIsANewTilt() {
        var r = lowered()
        r.use(65, for: 20)
        r.move(from: 65, to: 60, over: 0.5) // a small adjustment isn't
        r.hold(60, for: 30)
        #expect(r.engine.phase == .idle)
        r.move(from: 60, to: 50, over: 0.5)
        r.hold(50, for: 11)
        #expect(r.engine.phase.isCountdown)

        r = lowered()
        r.use(65, for: 20)
        r.move(from: 65, to: 90, over: 0.5)
        #expect(!r.engine.lidLowInUse)
        r.move(from: 90, to: 65, over: 0.5)
        r.hold(65, for: 11)
        #expect(r.engine.phase.isCountdown)
    }

    @Test func watchingAVideoLyingDownDoesNotStart() {
        var r = lowered()
        r.handsFree = .video
        r.hold(65, for: 600)
        r.handsFree = nil
        r.hold(65, for: 170) // the idle reading is hours old, the video isn't
        #expect(r.drain().isEmpty)
    }

    @Test func aCallCancelsATiltCountdown() {
        var r = lowered()
        r.hold(65, for: 12)
        r.handsFree = .callOrMeeting
        r.hold(65, for: 0.1)
        #expect(r.drain().contains(.countdownCancelled(.handsFreeActivity)))
    }

    @Test func anAgentStartedLyingDownDoesNotStartIt() {
        var r = lowered()
        r.agents = 0
        r.use(65, for: 20)
        r.hold(65, for: 2)
        r.agents = 1 // the prompt just sent
        r.hold(65, for: 60)
        #expect(r.engine.phase == .idle)
    }

    @Test func withoutAnIdleReadingItWaits() {
        var r = Rig { $0.tiltIdleSeconds = 10 }
        r.hold(65, for: 60)
        #expect(r.engine.phase == .idle)
    }

    @Test func settingSurvivesUpgradesAndIsClamped() throws {
        let old = try JSONDecoder().decode(ModeSettings.self, from: Data(#"{"thresholdAngle":70}"#.utf8))
        #expect(old.tiltIdleSeconds == 10)
        var s = old
        s.tiltIdleSeconds = 25
        #expect(try JSONDecoder().decode(ModeSettings.self, from: JSONEncoder().encode(s)).tiltIdleSeconds == 25)
        s.tiltIdleSeconds = 900
        #expect(s.sanitized().tiltIdleSeconds == 60)
    }
}
