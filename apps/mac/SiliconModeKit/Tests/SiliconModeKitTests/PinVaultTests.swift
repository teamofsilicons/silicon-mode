import Testing
import Foundation
@testable import SiliconModeKit

@Suite struct PinVaultTests {
    @Test func setAndVerify() throws {
        let v = PinVault(store: MemoryPinStore())
        #expect(v.verify("123456") == .notSet)
        try v.set(pin: "482913")
        #expect(v.isSet)
        #expect(v.verify("482913") == .ok)
        #expect(v.verify("000000") == .wrong(attemptsLeft: 4))
        #expect(v.verify("482913") == .ok) // success resets failures
    }

    @Test func readFailureIsNeverSuccess() throws {
        final class FailingStore: PinStore, @unchecked Sendable {
            func load() throws -> PinVault.Record? { throw PinError.storage(-25308) } // errSecInteractionNotAllowed
            func save(_ r: PinVault.Record) throws {}
            func delete() throws {}
        }
        let v = PinVault(store: FailingStore())
        #expect(v.verify("123456") == .unavailable)
    }

    @Test func rejectsBadFormat() {
        let v = PinVault(store: MemoryPinStore())
        #expect(throws: PinError.self) { try v.set(pin: "12345") }
        #expect(throws: PinError.self) { try v.set(pin: "12a456") }
    }

    @Test func throttlesAfterFiveFailures() throws {
        let v = PinVault(store: MemoryPinStore())
        try v.set(pin: "111111")
        let now = Date()
        for _ in 0..<4 { _ = v.verify("222222", now: now) }
        guard case .throttled(let after) = v.verify("222222", now: now) else { Issue.record("expected throttle"); return }
        #expect(after == 30)
        guard case .throttled = v.verify("111111", now: now.addingTimeInterval(10)) else { Issue.record("still throttled"); return }
        #expect(v.verify("111111", now: now.addingTimeInterval(31)) == .ok)
    }
}

@Suite struct PinRecoveryTests {
    let phrase = "Three quiet moons over Kyoto"

    @Test func existingPINNeedsFreshProofAndRecoverySurvivesRotation() throws {
        let store = MemoryPinStore()
        let vault = PinVault(store: store)
        let setup = try vault.set(pin: "482913")
        #expect(!vault.hasRecovery)
        #expect(vault.checkRecovery(phrase).result == .notSet)
        #expect(throws: PinError.authorizationRequired) { try vault.set(pin: "273802") }
        #expect(vault.checkPIN("000000").authorization == nil)
        try vault.setRecovery(phrase, authorizedBy: setup)
        #expect(throws: PinError.authorizationRequired) { try vault.set(pin: "273802", authorizedBy: setup) }
        let data = try JSONEncoder().encode(store.load())
        #expect(!String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains(phrase))
        let proof = try #require(vault.checkRecovery("  three   quiet MOONS over kyoto   ").authorization)
        #expect(!vault.acceptsForUnlock(proof))
        #expect(throws: PinError.authorizationRequired) { try vault.setRecovery(nil, authorizedBy: proof) }
        #expect(vault.verify("482913") == .ok)
        let replacement = try vault.set(pin: "273802", authorizedBy: proof)
        #expect(vault.acceptsForUnlock(replacement))
        #expect(!replacement.isExpired())
        #expect(replacement.isExpired(at: .now + .seconds(121)))
        #expect(throws: PinError.authorizationRequired) { try vault.set(pin: "213957", authorizedBy: proof) }
        #expect(vault.verify("482913") == .wrong(attemptsLeft: 4))
        #expect(vault.verify("273802") == .ok)
        #expect(vault.checkRecovery(phrase).result == .ok)
        let current = try #require(vault.checkPIN("273802").authorization)
        try vault.setRecovery(nil, authorizedBy: current)
        #expect(!vault.hasRecovery)
        #expect(vault.checkRecovery(phrase).authorization == nil)
        #expect(vault.verify("273802") == .ok)
    }

    @Test func removingRecoveryDoesNotReviveOldAuthorizations() throws {
        let vault = PinVault(store: MemoryPinStore())
        let before = try vault.set(pin: "482913")
        try vault.setRecovery(phrase, authorizedBy: before)
        let current = try #require(vault.checkPIN("482913").authorization)
        try vault.setRecovery(nil, authorizedBy: current)
        #expect(!vault.acceptsForUnlock(before))
        #expect(!vault.acceptsForUnlock(current))
        #expect(throws: PinError.authorizationRequired) { try vault.set(pin: "273802", authorizedBy: before) }
        #expect(vault.verify("482913") == .ok)
    }

    @Test func independentPersistentRecoveryThrottle() throws {
        let store = MemoryPinStore()
        let vault = PinVault(store: store)
        let setup = try vault.set(pin: "482913")
        try vault.setRecovery(phrase, authorizedBy: setup)
        let now = Date()
        for left in (1...4).reversed() {
            #expect(vault.checkRecovery("incorrect", now: now).result == .wrong(attemptsLeft: left))
        }
        #expect(vault.checkRecovery("incorrect", now: now).result == .throttled(retryAfter: 30))
        let reopened = PinVault(store: store)
        #expect(reopened.verify("482913", now: now) == .ok)
        #expect(reopened.checkRecovery(phrase, now: now.addingTimeInterval(1)).result == .throttled(retryAfter: 29))
        #expect(reopened.checkRecovery(phrase, now: now.addingTimeInterval(31)).result == .ok)
        #expect(reopened.checkRecovery("incorrect", now: now.addingTimeInterval(32)).result == .wrong(attemptsLeft: 4))
    }

    @Test func legacyRecordsAndMissingItem() throws {
        let store = MemoryPinStore()
        let vault = PinVault(store: store)
        let salt = Data(repeating: 3, count: 16)
        let hash = try PinVault.derive(pin: "724092", salt: salt, iterations: 120_000)
        let json = #"{"salt":"\#(salt.base64EncodedString())","hash":"\#(hash.base64EncodedString())","iterations":120000}"#
        try store.save(JSONDecoder().decode(PinVault.Record.self, from: Data(json.utf8)))
        let proof = try #require(vault.checkPIN("724092").authorization)
        #expect(!vault.hasRecovery)
        #expect(throws: PinError.invalidFormat) { try vault.setRecovery("          1   ", authorizedBy: proof) }
        #expect(throws: PinError.invalidFormat) { try vault.setRecovery(String(repeating: "z", count: 60), authorizedBy: proof) }
        try store.delete()
        #expect(throws: PinError.authorizationRequired) { try vault.set(pin: "189274", authorizedBy: proof) }
        #expect(vault.checkPIN("724092").authorization == nil)
        #expect(!vault.acceptsForUnlock(proof))
    }

    @Test func storageErrorCannotEnrollOrReset() {
        struct FailingStore: PinStore {
            func load() throws -> PinVault.Record? { throw PinError.storage(-25308) }
            func save(_ r: PinVault.Record) throws { Issue.record("unexpected write") }
            func delete() throws {}
        }
        let vault = PinVault(store: FailingStore())
        #expect(vault.mayBeSet)
        #expect(vault.checkRecovery(phrase).result == .unavailable)
        #expect(throws: PinError.self) { try vault.set(pin: "482913") }
    }
}
