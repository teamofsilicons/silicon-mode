/// One request per lock, shared across displays. Once interrupted, the request
/// stays paused until the user presses a key, even across sleep and focus changes.
public struct LockedFaceTouchID: Sendable {
    public var appActive: Bool
    public var systemAsleep = false
    public var displayAsleep = false
    public private(set) var isPaused = false
    /// A key can arrive before the frame that removes the old fingerprint.
    public private(set) var attempt = 0

    public init(appActive: Bool) { self.appActive = appActive }

    public func isEligible(settings: ModeSettings, phase: ModeEngine.Phase,
                           unlockPresented: Bool, focused: Bool) -> Bool {
        guard !isPaused, settings.keepTouchIDReady, appActive, !systemAsleep, !displayAsleep,
              focused, !unlockPresented, let active = phase.active else { return false }
        return active.locked && !active.isPanicking
    }

    public mutating func pause() { isPaused = true }

    /// The first key after cancellation requests Touch ID on the face. If the
    /// sensor is unavailable, let that same key open the regular unlock card.
    public mutating func reactivateOnKey(settings: ModeSettings, phase: ModeEngine.Phase,
                                         available: @autoclosure () -> Bool) -> Bool {
        guard isPaused, settings.keepTouchIDReady, let active = phase.active,
              active.locked, !active.isPanicking, available() else { return false }
        isPaused = false
        attempt += 1
        return true
    }
}
