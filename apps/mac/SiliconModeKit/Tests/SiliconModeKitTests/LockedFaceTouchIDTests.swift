import Foundation
import Testing
@testable import SiliconModeKit

@Suite struct LockedFaceTouchIDTests {
    @Test func optingInIsIndependentOfTheUnlockCardAndSurvivesRelaunch() throws {
        let decoder = JSONDecoder()
        #expect(!ModeSettings().keepTouchIDReady)
        for json in [#"{"touchIDFirst":true}"#, #"{"keepTouchIDReady":"yes"}"#] {
            let old = try decoder.decode(ModeSettings.self, from: Data(json.utf8))
            #expect(!old.keepTouchIDReady)
        }
        var settings = ModeSettings()
        settings.keepTouchIDReady = true
        let data = try JSONEncoder().encode(settings)
        let restored = try decoder.decode(ModeSettings.self, from: data).sanitized()
        #expect(restored.keepTouchIDReady)
        #expect(!restored.touchIDFirst)
    }

    @Test func onlyTheFocusedLockedFaceCanListen() {
        let touchID = LockedFaceTouchID(appActive: true)
        var rig = Rig { $0.keepTouchIDReady = true }
        func eligible(card: Bool = false, focused: Bool = true) -> Bool {
            touchID.isEligible(settings: rig.engine.settings, phase: rig.engine.phase,
                               unlockPresented: card, focused: focused)
        }
        #expect(!eligible())
        rig.cmd(.enterNow)
        #expect(!eligible())
        rig.hold(100, for: 61)
        #expect(eligible())
        #expect(!eligible(focused: false))
        #expect(!eligible(card: true))
        rig.engine.settings.keepTouchIDReady = false
        #expect(!eligible())
        rig.engine.settings.keepTouchIDReady = true
        rig.cmd(.unlocked)
        #expect(!eligible())
        rig.cmd(.restoreLocked)
        #expect(eligible())
    }

    @Test func panicCoversTheFingerprint() {
        let touchID = LockedFaceTouchID(appActive: true)
        var rig = Rig { $0.keepTouchIDReady = true; $0.graceSeconds = 0 }
        rig.hold(100, for: 1)
        rig.cmd(.enterNow)
        rig.move(from: 100, to: 30, over: 0.6)
        #expect(rig.engine.phase.active?.isPanicking == true)
        #expect(!touchID.isEligible(settings: rig.engine.settings, phase: rig.engine.phase,
                                    unlockPresented: false, focused: true))
    }

    @Test func wakeRequiresTheDisplayAndAppToBeBackToo() {
        var rig = Rig { $0.keepTouchIDReady = true }
        rig.cmd(.restoreLocked)
        var touchID = LockedFaceTouchID(appActive: true)
        func eligible() -> Bool {
            touchID.isEligible(settings: rig.engine.settings, phase: rig.engine.phase,
                               unlockPresented: false, focused: true)
        }
        #expect(eligible())
        touchID.displayAsleep = true
        #expect(!eligible())
        touchID.systemAsleep = true
        touchID.displayAsleep = false
        #expect(!eligible())
        touchID.appActive = false
        touchID.systemAsleep = false
        #expect(!eligible())
        touchID.appActive = true
        #expect(eligible())
    }

    @Test func cancellationWaitsForOneKeyAcrossWakeFocusAndCardChanges() {
        var rig = Rig { $0.keepTouchIDReady = true }
        rig.cmd(.restoreLocked)
        let settings = rig.engine.settings
        let phase = rig.engine.phase
        var touchID = LockedFaceTouchID(appActive: true)
        func eligible(card: Bool = false, focused: Bool = true) -> Bool {
            touchID.isEligible(settings: settings, phase: phase, unlockPresented: card, focused: focused)
        }
        func pressKey() -> Bool {
            touchID.reactivateOnKey(settings: settings, phase: phase, available: true)
        }

        #expect(eligible())
        #expect(!pressKey())
        touchID.pause()
        #expect(!eligible())
        touchID.appActive = false
        touchID.displayAsleep = true
        touchID.systemAsleep = true
        touchID.systemAsleep = false
        touchID.displayAsleep = false
        touchID.appActive = true
        #expect(!eligible(card: true))
        #expect(!eligible(focused: false))
        #expect(!eligible())

        #expect(pressKey())
        #expect(touchID.attempt == 1)
        #expect(eligible())
        #expect(!pressKey())
        #expect(rig.engine.phase.active?.locked == true)
        touchID.pause()
        #expect(!eligible())
        #expect(pressKey())
        #expect(touchID.attempt == 2)
    }

    @Test func unavailableOrDisabledTouchIDLeavesTheKeyForTheUnlockCard() {
        var rig = Rig { $0.keepTouchIDReady = true }
        rig.cmd(.restoreLocked)
        var touchID = LockedFaceTouchID(appActive: true)
        touchID.pause()
        let unavailable = touchID.reactivateOnKey(settings: rig.engine.settings, phase: rig.engine.phase, available: false)
        #expect(!unavailable)
        rig.engine.settings.keepTouchIDReady = false
        let disabled = touchID.reactivateOnKey(settings: rig.engine.settings, phase: rig.engine.phase, available: true)
        #expect(!disabled)
        #expect(touchID.attempt == 0)
    }
}
