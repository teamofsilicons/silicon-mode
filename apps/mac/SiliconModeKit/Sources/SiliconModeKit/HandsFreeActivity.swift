import CoreAudio
import CoreMediaIO
import Foundation
import IOKit.pwr_mgt

/// Reasons to defer inactivity entry even when Quartz reports no keyboard or pointer input.
/// Only the category leaves the probe. No audio, window titles or media metadata are read.
public enum HandsFreeActivity: String, Sendable {
    case whatsAppCall, callOrMeeting, video, camera, screenInUse

    /// Display assertions also cover muted calls and silent video.
    @concurrent public static func current() async -> Self? {
        let display = displayActivity()
        if display == .whatsAppCall || display == .callOrMeeting { return display }

        // Check the same client's input and output, never the system-wide microphone and
        // speakers. Background speech services and an unrelated music player can run together.
        for process in (try? AudioHardwareSystem.shared.processes) ?? [] {
            guard (try? process.isRunning) == true, let pid = try? process.pid, pid != getpid() else { continue }
            if let activity = audioActivity(bundleID: try? process.bundleID,
                                            input: (try? process.isRunningInput) == true,
                                            output: (try? process.isRunningOutput) == true) {
                return activity
            }
        }
        return display ?? (cameraInUse() ? .camera : nil)
    }

    static func audioActivity(bundleID: String?, input: Bool, output: Bool) -> Self? {
        // Some conferencing apps split capture and playback into different processes.
        let id = bundleID?.lowercased() ?? ""
        if id == "com.apple.avconferenced", output { return .callOrMeeting }
        guard input else { return nil }
        switch id {
        case "com.apple.corespeech", "com.apple.replayd", "com.apple.audio.coreaudiod", "com.apple.siri":
            return nil
        case "net.whatsapp.whatsapp": return .whatsAppCall
        case "com.apple.avconferenced", "com.apple.facetime", "com.apple.phone", "us.zoom.xos",
             "com.microsoft.teams", "com.microsoft.teams2", "com.cisco.webexmeetingsapp":
            return .callOrMeeting
        default: return output ? .callOrMeeting : nil
        }
    }

    private static func displayActivity() -> Self? {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let owners = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
        return displayActivity(owners, excluding: getpid())
    }

    static func displayActivity(_ owners: [NSNumber: [[String: Any]]], excluding pid: pid_t) -> Self? {
        var activity: Self?
        for (owner, assertions) in owners where owner.int32Value != pid {
            for assertion in assertions {
                guard let type = assertion[kIOPMAssertionTypeKey] as? String,
                      type == kIOPMAssertionTypePreventUserIdleDisplaySleep || type == kIOPMAssertionTypeNoDisplaySleep,
                      (assertion[kIOPMAssertionLevelKey] as? NSNumber)?.intValue == kIOPMAssertionLevelOn,
                      let name = (assertion[kIOPMAssertionNameKey] as? String)?.lowercased() else { continue }

                // A call can hold a second assertion for its video. Prefer the call regardless
                // of dictionary order. Ignore generic keep-awake requests such as caffeinate.
                if name == "net.whatsapp.idletimer" { return .whatsAppCall }
                let app = assertion["Process Name"] as? String
                if name.contains("conference") || name.contains("meeting") || name.contains("webrtc")
                    || name.contains("ongoing call") || name.contains("video call")
                    || ["FaceTime", "Phone", "zoom.us", "Microsoft Teams", "Webex"].contains(app) {
                    activity = .callOrMeeting
                } else if activity != .callOrMeeting, name.contains("video") || name.contains("media playback")
                    || name.hasPrefix("com.apple.coremedia.") || name.contains("avplayer")
                    || ["QuickTime Player", "TV", "VLC", "mpv", "IINA"].contains(app) {
                    activity = .video
                } else if activity == nil, name == "screen capture" || name == "blink wake lock" {
                    // Browsers can keep the screen on throughout a muted meeting.
                    activity = .screenInUse
                }
            }
        }
        return activity
    }

    /// Shared cameras can be streaming even when AVFoundation reports no exclusive user.
    /// Read only Core Media I/O's running flag and transport, never start a capture session.
    static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: 0)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIODeviceID](repeating: 0, count: Int(size) / MemoryLayout<CMIODeviceID>.stride)
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &size, &devices) == noErr else { return false }

        func read(_ device: CMIODeviceID, _ selector: Int) -> UInt32? {
            address.mSelector = CMIOObjectPropertySelector(selector)
            var value: UInt32 = 0
            var bytes: UInt32 = 0
            guard CMIOObjectGetPropertyData(device, &address, 0, nil, 4, &bytes, &value) == noErr else { return nil }
            return value
        }
        return devices.contains { device in
            guard read(device, kCMIODevicePropertyDeviceIsRunningSomewhere) == 1,
                  let transport = read(device, kCMIODevicePropertyTransportType) else { return false }
            return transport != kAudioDeviceTransportTypeVirtual && transport != kAudioDeviceTransportTypeUnknown
        }
    }
}
