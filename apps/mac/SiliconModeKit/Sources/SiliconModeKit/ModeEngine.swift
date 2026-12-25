import Foundation

/// The Silicon Mode state machine. Pure value type: feed it lid samples and user commands,
/// read back `phase` and the emitted `ModeEvent`s. All times are monotonic seconds.
///
/// Rules (understanding.md):
/// - Lid below threshold, *stable*, agents running, auto-entry armed, and nobody has touched the Mac
///   or moved the lid for `tiltIdleSeconds` → countdown.
/// - Using the Mac with the lid low (lying down) makes that angle a posture, not a tilt: lid entry
///   then waits as long as inactivity does, until the lid comes up or is lowered clearly further.
/// - Input, a call, a meeting or video cancels an automatic countdown.
/// - Three minutes without input, a call, a meeting or video while an agent runs → countdown.
/// - Countdown completes → Silicon Mode; the stable angle at entry is the "Silicon Mode angle".
/// - A declined tilt re-arms after the lid is back up for `rearmSeconds`.
/// - During grace, turn off without a PIN. Lifting the lid also ends a tilt session.
///   After that it locks: only PIN / Touch ID (`.unlocked`) exits. Never auto-exits.
/// - Exiting or declining resets the lid re-arm timer and requires a fresh idle interval.
/// - Panic: while active and agents run, the lid *closing* below the panic angle → panic.
///   Not on opening, not right after wake. The panic angle is `panicRatio * angle`, or 30% below the
///   trigger angle when the Silicon Mode angle is above it (see `panicAngle`). The Silicon Mode angle
///   only follows the lid *down* when it rests somewhere lower; opening the lid further never raises
///   it, so putting the lid back where it was after over-correcting can't alarm.
public struct ModeEngine: Sendable {
    public static let inactivitySeconds: TimeInterval = 180
    public enum Trigger: Equatable, Sendable { case manual, tilt, inactivity }

    public enum Phase: Equatable, Sendable {
        case idle
        case countdown(startedAt: Double, duration: Double, trigger: Trigger)
        case active(Active)

        public var isActive: Bool { if case .active = self { return true }; return false }
        public var isCountdown: Bool { if case .countdown = self { return true }; return false }
        public var active: Active? { if case .active(let a) = self { return a }; return nil }
    }

    public struct Active: Equatable, Sendable {
        public var enteredAt: Double
        /// The Silicon Mode angle used for panic detection (nil if the sensor is unavailable).
        public var baselineAngle: Double?
        public var trigger: Trigger
        public var manual: Bool { trigger == .manual }
        public var locked: Bool
        public var panicSince: Double?
        public var isPanicking: Bool { panicSince != nil }
    }

    public enum Command: Equatable, Sendable {
        /// "Do not enter Silicon Mode" during the countdown.
        case cancelCountdown
        /// Enter immediately (keyboard shortcut / menu bar).
        case enterNow
        /// Turn off during the grace period (no PIN). Ignored when locked.
        case turnOff
        /// PIN or Touch ID succeeded.
        case unlocked
        /// Mac woke from sleep: suppress panic and forget stale velocity.
        case systemDidWake
        case systemWillSleep
        /// Temporarily stop auto-entry until `until` (monotonic seconds), or nil to resume.
        case pauseAutoEntry(until: Double?)
        /// Hold auto-entry off while the lid is moved on purpose (Settings capturing the trigger
        /// angle). After release only tilt waits for the lid to rise past the threshold.
        case holdAutoEntry(Bool)
        /// Re-enter an already locked session (the app was killed or crashed while locked).
        case restoreLocked
    }

    public enum CancelReason: Equatable, Sendable { case userDeclined, lidRaised, inputResumed, handsFreeActivity, agentsStopped, disabled, sleep }
    public enum ExitReason: Equatable, Sendable { case turnedOff, lidRaised, unlocked }
    public enum PanicEnd: Equatable, Sendable { case lidReopened, settled }

    public enum ModeEvent: Equatable, Sendable {
        case countdownStarted(duration: Double)
        case countdownCancelled(CancelReason)
        case entered(manual: Bool, baseline: Double?)
        case locked
        case exited(ExitReason)
        case panicStarted
        case panicEnded(PanicEnd)
        case baselineChanged(Double)
        case armedChanged(Bool)
    }

    // MARK: Tunables (not user-facing)
    /// Input this recent counts as somebody using the Mac right now.
    public var inputNowSeconds = 1.0
    /// Use this long after the lid went low is a posture. Earlier, it's the end of tilting the lid.
    public var lowUseSeconds = 10.0
    /// Lowering a lid in use this much further is a new tilt.
    public var retiltDegrees = 10.0
    public var stabilityWindow = 0.7
    public var stabilityTolerance = 2.0
    /// Hysteresis above the threshold before we treat the lid as "back up".
    public var raiseHysteresis = 3.0
    /// Panic requires the lid to be moving down at least this fast (deg/s).
    public var panicMinClosingSpeed = 4.0
    /// After panic, the lid settling this long at a reasonable angle re-baselines.
    public var panicSettleSeconds = 3.0
    /// Minimum angle that counts as a deliberate new position (not closing).
    public var panicSettleMinAngle = 15.0
    /// Baseline follows the lid down when it rests at a lower angle this long.
    public var rebaselineSeconds = 3.0
    /// When the Silicon Mode angle is above the trigger angle, panic waits until the lid is this
    /// fraction below the trigger angle (75° → 52.5°).
    public static let panicHighDrop = 0.30

    /// The angle below which a closing lid panics, for a given Silicon Mode angle.
    public static func panicAngle(baseline: Double, settings: ModeSettings) -> Double {
        baseline > settings.thresholdAngle
            ? settings.thresholdAngle * (1 - panicHighDrop)
            : baseline * settings.panicRatio
    }
    public var wakeSuppressSeconds = 4.0

    // MARK: State
    public private(set) var phase: Phase = .idle
    /// Lid entry armed (false after an exit/cancel until the lid is back up long enough).
    public private(set) var armed = true
    public private(set) var sampler = AngleSampler()
    public var settings: ModeSettings

    private var aboveSince: Double?
    /// The lid has been below the trigger angle since then (nil while it's up).
    private var lowSince: Double?
    private var lidMovedAt: Double = -.infinity
    private var handsFreeAt: Double = -.infinity
    /// The low angle somebody uses the Mac at.
    private var inUseAngle: Double?
    private var idleEligibleAfter: Double = -.infinity
    private var wasHandsFree = false
    private var sleeping = false
    private var wakeSuppressUntil: Double = -.infinity
    private var pausedUntil: Double?
    /// `.holdAutoEntry(true)` is in effect.
    private var held = false
    /// Released from a hold, waiting for the lid to come back up.
    private var heldUntilRaised = false
    private var lastNow: Double = 0

    public init(settings: ModeSettings = .default) {
        self.settings = settings
    }

    // MARK: Derived

    public var currentAngle: Double? { sampler.latest }

    /// The lid is below the trigger angle, so lid entry depends on what the user does.
    public var lidIsLow: Bool { lowSince != nil }
    /// Somebody uses the Mac with the lid low: lid entry waits as long as inactivity does.
    public var lidLowInUse: Bool { inUseAngle != nil }

    public func countdownRemaining(now: Double) -> Double? {
        if case .countdown(let s, let d, _) = phase { return max(0, d - (now - s)) }
        return nil
    }

    /// Seconds left in the no-PIN grace period (nil when not active or already locked).
    public func graceRemaining(now: Double) -> Double? {
        guard let a = phase.active, !a.locked else { return nil }
        return max(0, settings.graceSeconds - (now - a.enteredAt))
    }

    public func isAutoEntryPaused(now: Double) -> Bool {
        if let p = pausedUntil { return now < p }
        return false
    }

    /// Seconds until auto-entry re-arms (nil if armed or lid is down).
    public func rearmRemaining(now: Double) -> Double? {
        guard !armed, let s = aboveSince else { return nil }
        return max(0, settings.rearmSeconds - (now - s))
    }

    // MARK: Inputs

    /// Feed one sensor sample (angle nil when the sensor is unavailable) and the number of
    /// active agents (working, waiting on the user or connected).
    @discardableResult
    public mutating func update(now: Double, angle: Double?, agentsRunning: Int,
                                idleSeconds: TimeInterval? = nil, handsFreeActivity: HandsFreeActivity? = nil) -> [ModeEvent] {
        lastNow = now
        var events: [ModeEvent] = []
        if let angle {
            sampler.add(t: now, angle: angle)
        } else if let last = sampler.samples.last, now - last.t > 1.0 {
            // Sensor went away: stale samples must not start or prolong a panic.
            sampler.reset()
        }
        let threshold = settings.thresholdAngle
        let a = angle

        trackLowUse(now: now, angle: angle, idleSeconds: idleSeconds, handsFree: handsFreeActivity != nil)

        // Re-arm tracking: lid continuously above threshold (+hysteresis).
        if let a {
            if a >= threshold + raiseHysteresis * 0.5 {
                if aboveSince == nil { aboveSince = now }
            } else if a < threshold {
                aboveSince = nil
            }
            if !armed, let s = aboveSince, now - s >= settings.rearmSeconds, !phase.isActive {
                armed = true
                events.append(.armedChanged(true))
            }
            if heldUntilRaised, a >= threshold + raiseHysteresis { heldUntilRaised = false }
        }

        let automatic = settings.autoEnterEnabled && !sleeping && now >= wakeSuppressUntil
            && !isAutoEntryPaused(now: now) && !held
        // Quartz can report hours of idle time when a call ends. Start a fresh interval then,
        // independently of the lid, agent count and any user-requested pause.
        if wasHandsFree && handsFreeActivity == nil { idleEligibleAfter = now + Self.inactivitySeconds }
        wasHandsFree = handsFreeActivity != nil
        let inactive = !wasHandsFree && now >= idleEligibleAfter
            && (idleSeconds.map { $0.isFinite && $0 >= Self.inactivitySeconds } ?? false)
        let untouched = handsFreeActivity == nil && tiltUntouched(now: now, idleSeconds: idleSeconds)
        let triggers = settings.entryTriggers

        switch phase {
        case .idle:
            guard automatic else { break }
            let trigger: Trigger
            if triggers.tiltEnabled, armed, !heldUntilRaised, let a, a < threshold, untouched,
               !settings.requireAgentsRunning || agentsRunning > 0,
               sampler.isStable(now: now, window: stabilityWindow, tolerance: stabilityTolerance) {
                trigger = .tilt
            } else if triggers.inactivityEnabled, agentsRunning > 0, inactive {
                trigger = .inactivity
            } else { break }
            if settings.countdownSeconds <= 0 {
                events += enter(now: now, trigger: trigger)
            } else {
                phase = .countdown(startedAt: now, duration: settings.countdownSeconds, trigger: trigger)
                events.append(.countdownStarted(duration: settings.countdownSeconds))
            }

        case .countdown(let startedAt, let duration, let trigger):
            let reason: CancelReason?
            if !automatic || (trigger == .tilt ? !triggers.tiltEnabled : !triggers.inactivityEnabled) {
                reason = .disabled
            } else if trigger == .tilt, let a, a >= threshold + raiseHysteresis * 0.5 {
                reason = .lidRaised
            } else if (trigger == .inactivity || settings.requireAgentsRunning) && agentsRunning == 0 {
                reason = .agentsStopped
            } else if handsFreeActivity != nil {
                reason = .handsFreeActivity
            } else if trigger == .tilt ? !untouched : !inactive {
                reason = .inputResumed
            } else {
                reason = nil
            }
            if let reason {
                phase = .idle
                events.append(.countdownCancelled(reason))
            } else if now - startedAt >= duration {
                events += enter(now: now, trigger: trigger)
            }

        case .active(var act):
            // Lock after the grace period.
            if !act.locked && now - act.enteredAt >= settings.graceSeconds {
                act.locked = true
                phase = .active(act)
                events.append(.locked)
            }
            // Lid back up during grace → leave (lid-entered sessions only).
            if !act.locked, act.trigger == .tilt, let a, a >= threshold + raiseHysteresis,
               sampler.isStable(now: now, window: 0.5, tolerance: 3) {
                events += exit(.lidRaised)
                return events
            }
            events += updatePanic(now: now, act: &act, agentsRunning: agentsRunning)
            if case .active = phase { phase = .active(act) }
        }
        return events
    }

    @discardableResult
    public mutating func handle(_ command: Command, now: Double, agentsRunning: Int = 0) -> [ModeEvent] {
        lastNow = now
        switch command {
        case .cancelCountdown:
            guard phase.isCountdown else { return [] }
            phase = .idle
            var ev: [ModeEvent] = [.countdownCancelled(.userDeclined)]
            ev += disarm()
            return ev
        case .enterNow:
            switch phase {
            case .active: return []
            case .idle: return enter(now: now, trigger: .manual)
            case .countdown(_, _, let trigger): return enter(now: now, trigger: trigger)
            }
        case .turnOff:
            guard let a = phase.active, !a.locked else { return [] }
            return exit(.turnedOff)
        case .unlocked:
            guard phase.isActive else { return [] }
            return exit(.unlocked)
        case .systemDidWake:
            sleeping = false
            idleEligibleAfter = now + Self.inactivitySeconds
            wakeSuppressUntil = now + wakeSuppressSeconds
            sampler.reset()
            var ev: [ModeEvent] = []
            if var act = phase.active, act.panicSince != nil {
                act.panicSince = nil
                phase = .active(act)
                ev.append(.panicEnded(.settled))
            }
            return ev
        case .systemWillSleep:
            sleeping = true
            if phase.isCountdown {
                phase = .idle
                return [.countdownCancelled(.sleep)]
            }
            // End any panic now: otherwise the alarm resumes when the Mac is opened later.
            if var act = phase.active, act.panicSince != nil {
                act.panicSince = nil
                phase = .active(act)
                return [.panicEnded(.settled)]
            }
            return []
        case .restoreLocked:
            if case .active(var act) = phase {
                guard !act.locked else { return [] }
                act.locked = true
                phase = .active(act)
                return [.locked]
            }
            var ev = enter(now: now, trigger: .manual)
            if case .active(var act) = phase, !act.locked {
                act.locked = true
                phase = .active(act)
                ev.append(.locked)
            }
            return ev
        case .pauseAutoEntry(let until):
            pausedUntil = until
            if until != nil, phase.isCountdown {
                phase = .idle
                return [.countdownCancelled(.disabled)]
            }
            return []
        case .holdAutoEntry(let on):
            held = on
            if on {
                heldUntilRaised = false
                if phase.isCountdown {
                    phase = .idle
                    return [.countdownCancelled(.disabled)]
                }
                return []
            }
            // Tilt waits for the lid to rise. Inactivity is independent of the sensor.
            let up = sampler.latest.map { $0 >= settings.thresholdAngle + raiseHysteresis } ?? false
            heldUntilRaised = !up
            return []
        }
    }

    // MARK: Internals

    /// Tell a tilt (lower the lid, let go) from a posture (keep using the Mac with the lid low).
    private mutating func trackLowUse(now: Double, angle: Double?, idleSeconds: TimeInterval?, handsFree: Bool) {
        if handsFree { handsFreeAt = now }
        guard let angle else { return }
        if !sampler.isStable(now: now, window: stabilityWindow, tolerance: stabilityTolerance) { lidMovedAt = now }
        if angle >= settings.thresholdAngle + raiseHysteresis * 0.5 {
            lowSince = nil
            inUseAngle = nil
        } else if angle < settings.thresholdAngle, lowSince == nil {
            lowSince = now
        }
        guard let since = lowSince else { return }
        if let used = inUseAngle, angle <= used - retiltDegrees {
            lowSince = now
            inUseAngle = nil
        } else if handsFree || (idleSeconds.map { $0 < inputNowSeconds } ?? false),
                  now - since >= max(lowUseSeconds, settings.tiltIdleSeconds) {
            inUseAngle = angle
        }
    }

    /// Nobody has touched the Mac, moved its lid or used it hands-free for as long as lid entry asks.
    private func tiltUntouched(now: Double, idleSeconds: TimeInterval?) -> Bool {
        guard settings.tiltIdleSeconds > 0 else { return true }
        // Without an idle reading somebody may be typing: don't start.
        guard let idle = idleSeconds, idle.isFinite, let lowSince else { return false }
        let wait = inUseAngle == nil ? settings.tiltIdleSeconds : max(settings.tiltIdleSeconds, Self.inactivitySeconds)
        return min(idle, now - max(lowSince, lidMovedAt, handsFreeAt)) >= wait
    }

    private mutating func enter(now: Double, trigger: Trigger) -> [ModeEvent] {
        let baseline = sampler.median(now: now, window: 0.5)
        let act = Active(enteredAt: now, baselineAngle: baseline, trigger: trigger,
                         locked: settings.graceSeconds <= 0, panicSince: nil)
        phase = .active(act)
        var ev: [ModeEvent] = [.entered(manual: act.manual, baseline: baseline)]
        if act.locked { ev.append(.locked) }
        return ev
    }

    private mutating func exit(_ reason: ExitReason) -> [ModeEvent] {
        var ev: [ModeEvent] = []
        if let act = phase.active, act.panicSince != nil { ev.append(.panicEnded(.lidReopened)) }
        phase = .idle
        ev.append(.exited(reason))
        ev += disarm()
        return ev
    }

    private mutating func disarm() -> [ModeEvent] {
        // Inactivity is independent of the sensor, including on desktop Macs.
        idleEligibleAfter = lastNow + Self.inactivitySeconds
        // The lid has to come back up (and stay) before auto-entry can fire again.
        aboveSince = nil
        if let a = sampler.latest, a >= settings.thresholdAngle + raiseHysteresis * 0.5 { aboveSince = lastNow }
        guard armed else { return [] }
        armed = false
        return [.armedChanged(false)]
    }

    private mutating func updatePanic(now: Double, act: inout Active, agentsRunning: Int) -> [ModeEvent] {
        guard let a = sampler.latest else { return [] }
        var ev: [ModeEvent] = []
        guard var baseline = act.baselineAngle else {
            act.baselineAngle = sampler.median(now: now)
            return []
        }
        let settled = sampler.stableDuration(now: now, tolerance: 2.5)

        if act.panicSince == nil {
            // Follow deliberate re-positioning *down* (a slow, settled lowering). Never up: after
            // opening the lid further, returning it to where it was must not alarm.
            if settled >= rebaselineSeconds, baseline - a > 2.5, a >= panicSettleMinAngle {
                baseline = a
                act.baselineAngle = a
                ev.append(.baselineChanged(a))
            }
            let trigger = Self.panicAngle(baseline: baseline, settings: settings)
            let closing = sampler.velocity(now: now) <= -panicMinClosingSpeed
            if settings.panicEnabled, agentsRunning > 0, now >= wakeSuppressUntil,
               a < trigger, closing {
                act.panicSince = now
                ev.append(.panicStarted)
            }
        } else {
            let trigger = Self.panicAngle(baseline: baseline, settings: settings)
            if a >= trigger + 1 {
                act.panicSince = nil
                ev.append(.panicEnded(.lidReopened))
            } else if settled >= panicSettleSeconds, a >= panicSettleMinAngle {
                act.panicSince = nil
                act.baselineAngle = a
                ev.append(.panicEnded(.settled))
                ev.append(.baselineChanged(a))
            } else if !settings.panicEnabled || agentsRunning == 0 {
                act.panicSince = nil
                ev.append(.panicEnded(.settled))
            }
        }
        return ev
    }
}
