import SwiftUI
import LocalAuthentication
import SiliconModeKit

/// Shared by the lock screen, Settings and setup. Only the vault can issue the proof
/// needed to move from verification to writing a new PIN or recovery phrase.
struct PinEditor: View {
    enum Purpose { case pin, reset, recovery }
    private enum Method { case pin, touch, phrase }

    let flow: SettingsPinFlow
    let purpose: Purpose
    let hasRecovery: Bool
    let touchAvailable: Bool
    var close: (() -> Void)?

    @State private var method: Method = .pin
    @State private var answer = ""
    @State private var confirmation = ""
    @State private var removing = false
    @FocusState private var field: Field?
    private enum Field { case answer, confirmation }

    init(flow: SettingsPinFlow, purpose: Purpose, hasRecovery: Bool, touchAvailable: Bool,
         close: (() -> Void)? = nil) {
        self.flow = flow
        self.purpose = purpose
        self.hasRecovery = hasRecovery
        self.touchAvailable = touchAvailable
        self.close = close
        if purpose == .reset { _method = State(initialValue: hasRecovery ? .phrase : .touch) }
    }

    var body: some View {
        VStack(spacing: 14) {
            if flow.stage == .done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30)).foregroundStyle(Theme.success)
                Text(flow.message ?? "Saved").alloText(15, .semibold)
            } else {
                Text(title).alloText(18, .semibold).multilineTextAlignment(.center)
                if flow.stage == .current {
                    verification
                } else if purpose == .recovery {
                    enrollment
                } else {
                    SettingsPinInput(flow: flow)
                }
                if let error = flow.message, flow.messageIsError {
                    Text(error).alloText(12, .medium).foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let close {
                Button(flow.stage == .done ? "Done" : "Cancel", action: close)
                    .settingsButton(flow.stage == .done ? .primary : .ghost)
                    .disabled(flow.busy)
            }
        }
        .foregroundStyle(Theme.foreground)
        .frame(maxWidth: .infinity)
        .onChange(of: flow.stage) { _, _ in clearFields() }
        .onDisappear { clearFields() }
    }

    private var title: String {
        if flow.stage == .current {
            if purpose == .reset { return "Reset your PIN" }
            if purpose == .recovery { return "Verify to edit PIN recovery" }
            if method != .pin { return "Verify to change your PIN" }
        }
        if purpose == .recovery && flow.stage == .new {
            return removing ? "Remove your recovery phrase?" : PinVault.recoveryQuestion
        }
        return flow.title
    }

    @ViewBuilder private var verification: some View {
        switch method {
        case .pin:
            SettingsPinInput(flow: flow)
        case .phrase:
            Text(PinVault.recoveryQuestion).alloText(14, .medium)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            phraseField("Recovery phrase", text: $answer, id: .answer)
                .onSubmit { verifyPhrase() }
                .onAppear { field = .answer }
            Button("Verify phrase") { verifyPhrase() }
                .settingsButton(.primary).disabled(flow.busy || answer.isEmpty)
        case .touch:
            PinTouchVerification(flow: flow, editingRecovery: purpose == .recovery) {
                if hasRecovery && purpose == .reset { method = .phrase }
                else if purpose != .reset { method = .pin }
            }
        }
        HStack(spacing: 8) {
            if method != .pin && purpose != .reset {
                methodButton("Use PIN", icon: "circle.grid.3x3", to: .pin)
            }
            if method != .touch && touchAvailable {
                methodButton("Use Touch ID", icon: "touchid", to: .touch)
            }
            if method != .phrase && hasRecovery && purpose != .recovery {
                methodButton("Use recovery phrase", icon: "key", to: .phrase)
            }
        }
        .disabled(flow.busy)
    }

    private func methodButton(_ name: String, icon: String, to next: Method) -> some View {
        Button {
            clearFields()
            flow.switchMethod()
            method = next
        } label: {
            Label(name, systemImage: icon)
        }
        .settingsButton(.secondary)
    }

    private func phraseField(_ label: String, text: Binding<String>, id: Field) -> some View {
        Group {
            if SnapshotHarness.isRendering {
                // ImageRenderer cannot draw AppKit's secure text field.
                Text(label).alloText(14).foregroundStyle(Theme.textMuted)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .background(SettingsTint.raised, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(SettingsTint.borderStrong))
            } else {
                SecureField(label, text: text)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .font(Theme.allo(14))
                    .focused($field, equals: id)
                    .disabled(flow.busy)
                    .accessibilityLabel(label)
                    .onChange(of: text.wrappedValue) { _, value in
                        if !value.isEmpty { flow.clearMessage() }
                    }
            }
        }
        .frame(maxWidth: 340)
    }

    @ViewBuilder private var enrollment: some View {
        if removing {
            Text("You’ll need your PIN or Touch ID to make changes.")
                .alloText(13).foregroundStyle(Theme.textSecondary)
            HStack {
                Button("Keep phrase") { removing = false }.settingsButton(.secondary)
                Button("Remove phrase") { flow.saveRecovery(nil) }.settingsButton(.danger)
            }
            .disabled(flow.busy)
        } else {
            Text("Invent a private phrase of 15–256 characters. Capitalization and extra spaces won’t matter. Anyone who knows it can reset your PIN.")
                .alloText(13).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
                .frame(maxWidth: 380).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                phraseField("Your secret phrase", text: $answer, id: .answer)
                    .onSubmit { field = .confirmation }
                phraseField("Repeat your phrase", text: $confirmation, id: .confirmation)
                    .onSubmit { savePhrase() }
            }
            .onAppear { field = .answer }
            HStack(spacing: 8) {
                if hasRecovery {
                    Button("Remove…") { clearFields(); flow.clearMessage(); removing = true }.settingsButton(.ghost)
                }
                Button("Save recovery phrase") { savePhrase() }
                    .settingsButton(.primary).disabled(answer.isEmpty || confirmation.isEmpty)
            }
            .disabled(flow.busy)
        }
    }

    private func clearFields() {
        answer = ""
        confirmation = ""
        removing = false
    }

    private func verifyPhrase() {
        guard !answer.isEmpty, !flow.busy else { return }
        flow.checkRecovery(answer)
        answer = ""
    }

    private func savePhrase() {
        guard !flow.busy else { return }
        guard PinVault.isValidAnswer(answer) else {
            flow.fail("Use 15–256 characters with at least five different characters.")
            field = .answer
            return
        }
        guard PinVault.normalizedAnswer(answer) == PinVault.normalizedAnswer(confirmation) else {
            flow.fail("The phrases don’t match. Please repeat your phrase.")
            field = .confirmation
            return
        }
        flow.saveRecovery(answer)
        clearFields()
    }
}

/// A new context for every attempt. Never accept the result of the Settings test button
/// or a previous unlock. Wait for the embedded well to be visible before evaluating.
private struct PinTouchVerification: View {
    let flow: SettingsPinFlow
    let editingRecovery: Bool
    let unavailable: () -> Void
    @State private var context = LAContext()
    @State private var generation = 0
    @State private var retry = false
    @State private var attached: Int?

    var body: some View {
        VStack(spacing: 12) {
            UnlockTouchIDWell(context: context, generation: generation) { attached = $0 }
                .id(generation)
                .frame(width: UnlockTouchIDWell.side, height: UnlockTouchIDWell.side)
            if retry {
                Button("Try Touch ID again") {
                    flow.clearMessage()
                    context.invalidate()
                    context = LAContext()
                    retry = false
                    generation += 1
                }.settingsButton(.secondary)
            } else {
                Text("Rest your finger on Touch ID.").alloText(13).foregroundStyle(Theme.textSecondary)
            }
        }
        .task(id: attached) {
            guard let attempt = attached, !SnapshotHarness.isRendering else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, attempt == generation else { return }
            let reason = editingRecovery ? "edit your Silicon Mode recovery phrase" : "change your Silicon Mode PIN"
            flow.vault.checkTouchID(context: context, reason: reason) { proof, error in
                Task { @MainActor in
                    guard attempt == generation, attached == attempt, flow.stage == .current else { return }
                    if let proof {
                        flow.authorized(proof)
                    } else {
                        retry = true
                        switch error {
                        case .biometryLockout, .biometryNotAvailable, .biometryNotEnrolled:
                            unavailable()
                            flow.fail("Touch ID is unavailable. Try another method.")
                        case nil: flow.fail("Couldn’t read your PIN from the Keychain.")
                        default: flow.fail("Touch ID didn’t verify your fingerprint.")
                        }
                    }
                }
            }
        }
        .onDisappear { attached = nil; context.invalidate() }
    }
}
