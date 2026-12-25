import Foundation
import AppKit
import IOKit.pwr_mgt
import ServiceManagement
import Carbon.HIToolbox
import CoreText
import SiliconModeKit

// MARK: - Settings persistence

/// Settings live in ~/Library/Application Support/Silicon Mode/settings.json (human-readable).
final class SettingsStore {
    let url: URL

    init() {
        let dir = HookWire.supportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("settings.json")
    }

    func load() -> ModeSettings {
        guard let data = try? Data(contentsOf: url),
              let s = try? JSONDecoder().decode(ModeSettings.self, from: data) else { return .default }
        return s.sanitized()
    }

    func save(_ s: ModeSettings) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(s) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Caffeination

/// Keeps the Mac (and its display) awake while Silicon Mode is active.
final class Caffeinator {
    private var systemID: IOPMAssertionID = 0
    private var displayID: IOPMAssertionID = 0
    private(set) var isActive = false

    func begin(reason: String) {
        guard !isActive else { return }
        let r = reason as CFString
        let a = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), r, &systemID)
        let b = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), r, &displayID)
        isActive = (a == kIOReturnSuccess) || (b == kIOReturnSuccess)
    }

    func end() {
        if systemID != 0 { IOPMAssertionRelease(systemID); systemID = 0 }
        if displayID != 0 { IOPMAssertionRelease(displayID); displayID = 0 }
        isActive = false
    }

    deinit { end() }
}

// MARK: - Kiosk lock

/// While Silicon Mode is active, stop app switching / force quit / the Dock and menu bar so the
/// overlay can't be bypassed (until the grace period ends it's still turn-off-able via the UI).
@MainActor
final class KioskLock {
    private(set) var engaged = false
    private var previous: NSApplication.PresentationOptions = []
    private var activeObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var appActivationObserver: NSObjectProtocol?
    private var retryTask: Task<Void, Never>?

    static let lockOptions: NSApplication.PresentationOptions = [
        .hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit,
        .disableSessionTermination, .disableHideApplication, .disableAppleMenu,
    ]

    /// Whether the lock options are actually in force right now (needs the app to be active).
    var isEffective: Bool { engaged && NSApp.isActive && NSApp.currentSystemPresentationOptions.contains(.hideMenuBar) }

    func engage() {
        guard !engaged, !Flags.noKiosk else { return }
        engaged = true
        previous = NSApp.presentationOptions
        // An accessory (LSUIElement) app never owns the menu bar, so "hide menu bar" would have
        // nothing to hide and the previous app's menus stay on screen. Become a regular app while
        // locked; the Dock icon this adds is hidden by the same presentation options.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        // Presentation options only take effect while the app is active, and activation is
        // asynchronous (and may be refused once by cooperative activation), so: apply now, apply
        // again every time we become active, and keep asking to be active for a few seconds.
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.kiosk.applyIfEngaged() }
        }
        bringForward()
        applyIfEngaged()
        // Another app taking activation (an agent opening a browser, the Simulator…) would give
        // ⌘-Tab / Force Quit / the menu bar back: take activation straight back, and keep a
        // watchdog running for as long as the lock is engaged.
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                                object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.kiosk.reassert() }
        }
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { AppModel.shared.kiosk.reassert() }
        }
        retryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.engaged else { return }
                if !NSApp.isActive { self.bringForward() }
                self.applyIfEngaged()
            }
        }
    }

    /// Called by the overlay on any click/keypress inside Silicon Mode: a user gesture always
    /// lets us become active, so the lock engages even if the earlier activation was refused.
    func reassert() {
        guard engaged else { return }
        if !NSApp.isActive { bringForward() }
        applyIfEngaged()
    }

    fileprivate func applyIfEngaged() {
        guard engaged, NSApp.isActive else { return }
        if NSApp.presentationOptions != Self.lockOptions { NSApp.presentationOptions = Self.lockOptions }
    }

    private func bringForward() {
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        // Make the built-in display's Silicon Mode window key (it accepts key status).
        if let w = NSApp.windows.filter({ $0.isVisible && $0.canBecomeKey && $0.level.rawValue >= NSWindow.Level.screenSaver.rawValue - 1 }).first {
            w.makeKeyAndOrderFront(nil)
        }
    }

    func release() {
        guard engaged else { return }
        engaged = false
        retryTask?.cancel()
        retryTask = nil
        if let o = activeObserver { NotificationCenter.default.removeObserver(o) }
        activeObserver = nil
        if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
        resignObserver = nil
        if let o = appActivationObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        appActivationObserver = nil
        NSApp.presentationOptions = previous
        // Back to a menu-bar-only app unless a normal window (Settings, Stats, onboarding) is open.
        let titledOpen = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        if !titledOpen { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: - Global hotkeys, Carbon — no Accessibility permission needed

@MainActor
final class HotKeyCenter {
    enum Key: UInt32, Sendable {
        /// ⌃⌥S
        case toggle = 1
        /// esc, only while a countdown shows
        case escape

        fileprivate var combo: (code: Int, modifiers: Int) {
            switch self {
            case .toggle: (kVK_ANSI_S, controlKey | optionKey)
            case .escape: (kVK_Escape, 0)
            }
        }
    }

    var onPress: ((Key) -> Void)?
    private var refs: [Key: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    func register(_ key: Key) {
        installHandler()
        guard refs[key] == nil else { return }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x534D4F44) /* 'SMOD' */, id: key.rawValue)
        let status = RegisterEventHotKey(UInt32(key.combo.code), UInt32(key.combo.modifiers), id,
                                         GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("SiliconMode: hotkey \(key) failed: \(status)") }
        refs[key] = ref
    }

    func unregister(_ key: Key) {
        if let ref = refs.removeValue(forKey: key) { UnregisterEventHotKey(ref) }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  let key = Key(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            Task { @MainActor in AppModel.shared.hotKeys.onPress?(key) }
            return noErr
        }, 1, &spec, nil, &handler)
    }
}

// MARK: - Launch at login

enum LoginItem {
    static func sync(enabled: Bool) {
        let svc = SMAppService.mainApp
        do {
            if enabled, svc.status != .enabled { try svc.register() }
            if !enabled, svc.status == .enabled { try svc.unregister() }
        } catch {
            NSLog("SiliconMode: login item \(enabled ? "register" : "unregister") failed: \(error)")
        }
    }
}

// MARK: - Fonts

enum FontRegistry {
    /// ATSApplicationFontsPath registers Resources/Fonts automatically; this is a belt-and-braces
    /// registration for debug runs launched outside the bundle structure.
    static func registerBundledFonts() {
        guard NSFont(name: "AlloVariable-Regular", size: 12) == nil,
              let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where ["otf", "ttf"].contains(f.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
    }
}
