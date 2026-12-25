import Foundation
import IOKit.pwr_mgt
import Testing
@testable import SiliconModeKit

@Suite struct HandsFreeActivityTests {
    private func assertion(_ name: String, app: String = "Browser",
                           type: String = kIOPMAssertionTypePreventUserIdleDisplaySleep,
                           level: Int = kIOPMAssertionLevelOn) -> [String: Any] {
        [kIOPMAssertionNameKey: name, kIOPMAssertionTypeKey: type,
         kIOPMAssertionLevelKey: NSNumber(value: level), "Process Name": app]
    }

    @Test func mutedWhatsAppCallTakesPrecedenceOverItsVideo() {
        let video = assertion("com.apple.coremedia.iq.ca.client-1", app: "WhatsApp")
        let call = assertion("net.whatsapp.idletimer", app: "WhatsApp")
        for entries in [[video, call], [call, video], [call]] {
            #expect(HandsFreeActivity.displayActivity([1: entries], excluding: 2) == .whatsAppCall)
        }
        #expect(HandsFreeActivity.displayActivity([1: [video]], excluding: 2) == .video)
    }

    @Test func systemCallsAndMeetingsWithoutAudio() {
        for app in ["Phone", "FaceTime"] {
            let call = assertion("Ongoing A/V conference", app: app)
            #expect(HandsFreeActivity.displayActivity([1: [call]], excluding: 2) == .callOrMeeting)
        }
        for meeting in [assertion("In a meeting"), assertion("WebRTC"),
                        assertion("Electron", app: "Microsoft Teams")] {
            #expect(HandsFreeActivity.displayActivity([1: [meeting]], excluding: 2) == .callOrMeeting)
        }
        for reason in ["screen capture", "Blink Wake Lock"] {
            let screen = assertion(reason, type: kIOPMAssertionTypeNoDisplaySleep)
            #expect(HandsFreeActivity.displayActivity([1: [screen]], excluding: 2) == .screenInUse)
        }
    }

    @Test func silentVideoWithEitherDisplayAssertionType() {
        for video in [assertion("Video Wake Lock", type: kIOPMAssertionTypeNoDisplaySleep),
                      assertion("Media playback"), assertion("Playing", app: "VLC")] {
            #expect(HandsFreeActivity.displayActivity([1: [video]], excluding: 2) == .video)
        }
    }

    @Test func backgroundActivityAndOwnOrReleasedAssertionsDoNotBlockIdle() {
        let background = [
            assertion("net.whatsapp.idletimer", level: kIOPMAssertionLevelOff),
            assertion("com.apple.powermanagement.delayDisplayOff", type: "InternalPreventDisplaySleep"),
            assertion("Video encoding", type: kIOPMAssertionTypePreventUserIdleSystemSleep),
            assertion("Audio Wake Lock", type: kIOPMAssertionTypeNoIdleSleep),
            assertion("Capturing", app: "Claude"), assertion("caffeinate command-line tool"),
            assertion("Silicon Mode is active"), assertion("Electron"), [:]
        ]
        #expect(HandsFreeActivity.displayActivity([1: background, 2: [assertion("Video Wake Lock")]], excluding: 2) == nil)
    }

    @Test func audioFallbackRequiresAClientUsingBothDirectionsOrACallClient() {
        #expect(HandsFreeActivity.audioActivity(bundleID: "net.whatsapp.WhatsApp", input: true, output: false) == .whatsAppCall)
        #expect(HandsFreeActivity.audioActivity(bundleID: "com.apple.avconferenced", input: false, output: true) == .callOrMeeting)
        #expect(HandsFreeActivity.audioActivity(bundleID: "us.zoom.xos", input: true, output: false) == .callOrMeeting)
        #expect(HandsFreeActivity.audioActivity(bundleID: "com.google.Chrome.helper", input: true, output: true) == .callOrMeeting)
        #expect(HandsFreeActivity.audioActivity(bundleID: "com.apple.CoreSpeech", input: true, output: true) == nil)
        #expect(HandsFreeActivity.audioActivity(bundleID: "com.apple.replayd", input: true, output: true) == nil)
        #expect(HandsFreeActivity.audioActivity(bundleID: "Recorder", input: true, output: false) == nil)
        #expect(HandsFreeActivity.audioActivity(bundleID: "com.apple.Music", input: false, output: true) == nil)
        #expect(HandsFreeActivity.audioActivity(bundleID: "net.whatsapp.WhatsApp", input: false, output: true) == nil)
    }
}
