import Foundation
import CommonCrypto
import Security
import LocalAuthentication

/// Stores the 6-digit unlock PIN as a salted PBKDF2-SHA256 hash in the login Keychain,
/// with attempt throttling. The PIN itself is never stored.
public final class PinVault: @unchecked Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public var salt: Data
        public var hash: Data
        public var iterations: UInt32
        // Optional so pre-recovery Keychain items decode unchanged. A single Keychain update
        // commits either change without deleting the old PIN or orphaning the backup.
        fileprivate var recovery: Recovery?
        // A removal must invalidate proofs issued before the phrase was added, too.
        fileprivate var recoveryRevision: UUID?
    }

    fileprivate struct Recovery: Codable, Equatable, Sendable {
        let salt: Data
        let hash: Data
        let iterations: UInt32
        var failures = 0
        var lockedUntil: Date?
    }

    /// Short-lived proof for a specific version of the Keychain item. A credential change
    /// rotates the PIN salt or recovery revision, invalidating all open editors.
    public struct Authorization: Sendable {
        fileprivate let pinSalt: Data
        fileprivate let recoveryRevision: UUID?
        fileprivate let expires: ContinuousClock.Instant
        fileprivate let resetOnly: Bool

        fileprivate init(_ record: Record, resetOnly: Bool = false) {
            pinSalt = record.salt
            recoveryRevision = record.recoveryRevision
            expires = .now + .seconds(120)
            self.resetOnly = resetOnly
        }

        func isExpired(at now: ContinuousClock.Instant = .now) -> Bool { now >= expires }

        fileprivate func matches(_ record: Record) -> Bool {
            !isExpired() && pinSalt == record.salt && recoveryRevision == record.recoveryRevision
        }
    }

    public typealias Check = (result: VerifyResult, authorization: Authorization?)

    public enum VerifyResult: Equatable, Sendable {
        case ok
        case wrong(attemptsLeft: Int)
        case throttled(retryAfter: TimeInterval)
        case notSet
        /// The stored PIN couldn't be read (keychain locked, access denied…). Never a success.
        case unavailable
    }

    public let service: String
    public let account: String
    private let lock = NSLock()
    private var failures = 0
    private var lockedUntil: Date?
    /// Overridable storage (tests use memory).
    private let store: PinStore

    public static let pinLength = 6
    public var maxAttemptsBeforeThrottle = 5

    public init(service: String = "com.teamofsilicons.mode.pin", account: String = "unlock", store: PinStore? = nil) {
        self.service = service
        self.account = account
        self.store = store ?? KeychainPinStore(service: service, account: account)
    }

    public var isSet: Bool { lock.withLock { (try? store.load()) != nil } }
    public var hasRecovery: Bool { lock.withLock { (try? store.load()?.recovery) != nil } }

    /// True when a PIN is stored *or* the store can't be read right now (fail closed).
    public var mayBeSet: Bool {
        lock.withLock { do { return try store.load() != nil } catch { return true } }
    }

    public static func isValidFormat(_ pin: String) -> Bool {
        pin.count == pinLength && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func salt() throws -> Data {
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard ok == errSecSuccess else { throw PinError.random }
        return salt
    }

    /// With no proof, only initial creation is possible. Missing or unreadable data during
    /// a change is an error, even when the editor originally saw a configured PIN.
    @discardableResult
    public func set(pin: String, authorizedBy proof: Authorization? = nil) throws -> Authorization {
        guard Self.isValidFormat(pin) else { throw PinError.invalidFormat }
        let salt = try Self.salt()
        let iterations: UInt32 = 600_000
        let hash = try Self.derive(pin: pin, salt: salt, iterations: iterations)
        return try lock.withLock {
            let current = try store.load()
            switch (current, proof) {
            case (nil, nil): break
            case let (record?, proof?) where proof.matches(record): break
            default: throw PinError.authorizationRequired
            }
            let updated = Record(salt: salt, hash: hash, iterations: iterations, recovery: current?.recovery)
            if current == nil { try store.create(updated) } else { try store.save(updated) }
            failures = 0
            lockedUntil = nil
            return Authorization(updated)
        }
    }

    public func verify(_ pin: String, now: Date = Date()) -> VerifyResult {
        checkPIN(pin, now: now).result
    }

    /// Recheck after the success animation without running a second KDF on the UI thread.
    public func acceptsForUnlock(_ proof: Authorization) -> Bool {
        lock.withLock {
            guard !proof.resetOnly, let record = try? store.load() else { return false }
            return proof.matches(record)
        }
    }

    public func checkPIN(_ pin: String, now: Date = Date()) -> Check {
        lock.lock(); defer { lock.unlock() }
        if let until = lockedUntil, now < until { return (.throttled(retryAfter: until.timeIntervalSince(now)), nil) }
        let stored: Record?
        do { stored = try store.load() } catch { return (.unavailable, nil) }
        guard let rec = stored else { return (.notSet, nil) }
        guard Self.isValidFormat(pin), let h = try? Self.derive(pin: pin, salt: rec.salt, iterations: rec.iterations),
              Self.constantTimeEqual(h, rec.hash) else {
            failures += 1
            let result = failure(count: failures, now: now)
            lockedUntil = result.until
            return (result.status, nil)
        }
        failures = 0
        lockedUntil = nil
        return (.ok, Authorization(rec))
    }

    private func failure(count: Int, now: Date) -> (status: VerifyResult, until: Date?) {
        let left = maxAttemptsBeforeThrottle - count
        if left > 0 { return (.wrong(attemptsLeft: left), nil) }
        let delay = min(600, 30 * pow(2, Double(-left)))
        return (.throttled(retryAfter: delay), now.addingTimeInterval(delay))
    }

    /// The caller attaches a fresh context to the embedded fingerprint well. Only the
    /// biometrics-only policy can issue this authorization, never a UI "test" result.
    public func checkTouchID(context: LAContext, reason: String,
                             completion: @escaping @Sendable (Authorization?, LAError.Code?) -> Void) {
        guard let record = lock.withLock({ try? store.load() }) else { completion(nil, nil); return }
        context.localizedFallbackTitle = ""
        context.touchIDAuthenticationAllowableReuseDuration = 0
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, error in
            guard ok else { completion(nil, (error as? LAError)?.code); return }
            completion(Authorization(record), nil)
        }
    }

    public static let recoveryQuestion = "If your life had a secret door, what words would open it?"

    /// Consistent across locales and keyboard layouts. Punctuation and accents remain significant.
    public static func normalizedAnswer(_ answer: String) -> String {
        answer.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .lowercased().precomposedStringWithCanonicalMapping
    }

    public static func isValidAnswer(_ answer: String) -> Bool {
        let value = normalizedAnswer(answer)
        return (15...256).contains(value.count) && Set(value).count >= 5
    }

    public func setRecovery(_ answer: String?, authorizedBy proof: Authorization) throws {
        var recovery: Recovery?
        if let answer {
            guard Self.isValidAnswer(answer) else { throw PinError.invalidFormat }
            let salt = try Self.salt()
            let iterations: UInt32 = 600_000
            let hash = try Self.derive(pin: Self.normalizedAnswer(answer), salt: salt, iterations: iterations)
            recovery = Recovery(salt: salt, hash: hash, iterations: iterations)
        }
        try lock.withLock {
            guard var current = try store.load(), !proof.resetOnly, proof.matches(current) else {
                throw PinError.authorizationRequired
            }
            current.recovery = recovery
            current.recoveryRevision = UUID()
            try store.save(current)
        }
    }

    /// Recovery has a separate throttle. Persist it with the hash so closing the card or
    /// relaunching doesn't replenish attempts, and guessing can't lock out the PIN.
    public func checkRecovery(_ answer: String, now: Date = Date()) -> Check {
        lock.lock(); defer { lock.unlock() }
        do {
            guard var current = try store.load(), var recovery = current.recovery else { return (.notSet, nil) }
            if let until = recovery.lockedUntil, now < until {
                return (.throttled(retryAfter: until.timeIntervalSince(now)), nil)
            }
            let candidate = try Self.derive(pin: Self.normalizedAnswer(answer), salt: recovery.salt,
                                            iterations: recovery.iterations)
            guard Self.constantTimeEqual(candidate, recovery.hash) else {
                recovery.failures += 1
                let result = failure(count: recovery.failures, now: now)
                recovery.lockedUntil = result.until
                current.recovery = recovery
                try store.save(current)
                return (result.status, nil)
            }
            if recovery.failures > 0 {
                recovery.failures = 0
                recovery.lockedUntil = nil
                current.recovery = recovery
                try store.save(current)
            }
            return (.ok, Authorization(current, resetOnly: true))
        } catch { return (.unavailable, nil) }
    }

    static func derive(pin: String, salt: Data, iterations: UInt32) throws -> Data {
        var out = Data(count: 32)
        let pw = Array(pin.utf8)
        let status = out.withUnsafeMutableBytes { outPtr in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     pw.map { Int8(bitPattern: $0) }, pw.count,
                                     saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                                     outPtr.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        guard status == kCCSuccess else { throw PinError.derive }
        return out
    }

    static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[a.startIndex + i] ^ b[b.startIndex + i] }
        return diff == 0
    }
}

public enum PinError: Error, Equatable { case invalidFormat, authorizationRequired, random, derive, storage(OSStatus) }

public protocol PinStore: Sendable {
    func load() throws -> PinVault.Record?
    func create(_ r: PinVault.Record) throws
    func save(_ r: PinVault.Record) throws
    func delete() throws
}

public extension PinStore {
    func create(_ r: PinVault.Record) throws {
        guard try load() == nil else { throw PinError.authorizationRequired }
        try save(r)
    }
}

public final class MemoryPinStore: PinStore, @unchecked Sendable {
    private var rec: PinVault.Record?
    public init() {}
    public func load() throws -> PinVault.Record? { rec }
    public func save(_ r: PinVault.Record) throws { rec = r }
    public func delete() throws { rec = nil }
}

public struct KeychainPinStore: PinStore {
    let service: String
    let account: String

    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func load() throws -> PinVault.Record? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &out)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess, let data = out as? Data else { throw PinError.storage(s) }
        return try JSONDecoder().decode(PinVault.Record.self, from: data)
    }

    public func create(_ r: PinVault.Record) throws {
        var add = base
        add[kSecValueData as String] = try JSONEncoder().encode(r)
        add[kSecAttrLabel as String] = "Silicon Mode unlock PIN (hashed)"
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw PinError.storage(status) }
    }

    public func save(_ r: PinVault.Record) throws {
        let data = try JSONEncoder().encode(r)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecSuccess else { throw PinError.storage(status) }
    }

    public func delete() throws {
        let s = SecItemDelete(base as CFDictionary)
        guard s == errSecSuccess || s == errSecItemNotFound else { throw PinError.storage(s) }
    }
}
