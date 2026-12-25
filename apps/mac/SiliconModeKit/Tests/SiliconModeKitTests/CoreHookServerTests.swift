import Testing
import Foundation
import Darwin
@testable import SiliconModeKit

/// Talks to a `HookServer` exactly like `silicon-mode-hook` does: one JSON request line, then
/// (for blocking events) one response line.
final class FakeHelper {
    let fd: Int32

    init?(socketPath: String) {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(socketPath.utf8) + [0]) }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        guard rc == 0 else { close(fd); return nil }
    }

    deinit { close(fd) }

    func send(agent: String = "claude-code", event: String?, payload: JSONObject, ppid: Int32 = 0, env: [String: String] = [:]) {
        let req = HookWire.Request(agent: agent, event: event, payload: CoreJSON.string(payload) ?? "{}", ppid: ppid,
                                   cwd: "/tmp", env: env)
        var line = try! JSONEncoder().encode(req)
        line.append(0x0A)
        _ = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }

    /// Reads one response line (nil on timeout / EOF without a line).
    func response(timeout: TimeInterval = 3) -> HookWire.Response? {
        var tv = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1e6))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
            if data.contains(0x0A) { break }
        }
        guard let nl = data.firstIndex(of: 0x0A) else { return nil }
        return try? JSONDecoder().decode(HookWire.Response.self, from: data[..<nl])
    }

    /// True if the server has not answered yet (nothing readable within `wait`).
    func isPending(wait: TimeInterval = 0.2) -> Bool {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&p, 1, Int32(wait * 1000)) == 0
    }
}

@Suite(.serialized) struct CoreHookServerTests {
    let sid = "11111111-2222-4333-8444-555555555555"

    func makeServer(hold: TimeInterval = 3600) throws -> (HookServer, String) {
        let path = "/tmp/smh-\(UUID().uuidString.prefix(8)).sock"
        let server = HookServer(socketPath: path)
        server.holdDuration = { _ in hold }
        server.claudeRegistryDirectory = CoreFixtures.tempDir("reg")
        try server.start()
        return (server, path)
    }

    func waitFor(_ cond: () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if cond() { return true }
            usleep(10_000)
        }
        return cond()
    }

    func permissionPayload(tool: String = "Bash", input: JSONObject = ["command": "rm -rf build", "description": "Clean the build"],
                           suggestions: [Any] = []) -> JSONObject {
        ["session_id": sid, "transcript_path": "/tmp/t.jsonl", "cwd": "/Users/dev/code/shop", "permission_mode": "default",
         "hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": input, "permission_suggestions": suggestions]
    }

    func decision(_ r: HookWire.Response?) -> JSONObject? {
        guard let out = r?.stdout, let o = CoreJSON.object(out) else { return nil }
        #expect(o.obj("hookSpecificOutput")?.str("hookEventName") == "PermissionRequest")
        return o.obj("hookSpecificOutput")?.obj("decision")
    }

    @Test func observationEventsAnswerImmediately() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let changed = LockedFlag()
        server.onChange = { changed.set() }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "UserPromptSubmit", payload: ["session_id": sid, "hook_event_name": "UserPromptSubmit", "prompt": "hi",
                                                     "cwd": "/Users/dev/code/shop", "transcript_path": "/tmp/t.jsonl"], ppid: 4242)
        let r = try #require(h.response())
        #expect(r.stdout == nil && r.exitCode == 0)
        let st = try #require(server.state(agent: "claude-code", sessionID: sid))
        #expect(st.state == .working)
        #expect(st.cwd == "/Users/dev/code/shop")
        #expect(st.transcriptPath == "/tmp/t.jsonl")
        #expect(st.pid == 4242)
        #expect(changed.value)

        let h2 = try #require(FakeHelper(socketPath: path))
        h2.send(event: "Stop", payload: ["session_id": sid, "hook_event_name": "Stop"])
        _ = h2.response()
        #expect(server.state(agent: "claude-code", sessionID: sid)?.state == .finished)
        #expect(server.sessions(agent: "claude-code").count == 1)
        #expect(server.sessions(agent: "codex").isEmpty)

        let late = try #require(FakeHelper(socketPath: path))
        late.send(event: "SubagentStop", payload: ["session_id": sid, "agent_id": "worker"])
        _ = late.response()
        #expect(server.state(agent: "claude-code", sessionID: sid)?.state == .finished)

        let h3 = try #require(FakeHelper(socketPath: path))
        h3.send(event: "SessionEnd", payload: ["session_id": sid, "hook_event_name": "SessionEnd", "reason": "other"])
        _ = h3.response()
        #expect(server.state(agent: "claude-code", sessionID: sid) == nil)
    }

    @Test func codexChildStopDoesNotStopTheSharedSession() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let parent = try #require(FakeHelper(socketPath: path))
        parent.send(agent: "codex", event: "UserPromptSubmit", payload: ["session_id": sid])
        _ = parent.response()
        let child = try #require(FakeHelper(socketPath: path))
        child.send(agent: "codex", event: "Stop", payload: ["session_id": sid, "thread_id": "worker"])
        _ = child.response()
        #expect(server.state(agent: "codex", sessionID: sid)?.state == .working)
        #expect(server.state(agent: "codex", sessionID: "worker")?.state == .finished)
    }

    @Test func permissionIsHeldUntilResolved() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let suggestion: JSONObject = ["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "rm -rf build"]],
                                      "behavior": "allow", "destination": "localSettings"]
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload(suggestions: [suggestion]))
        #expect(waitFor { !(server.state(agent: "claude-code", sessionID: sid)?.pending.isEmpty ?? true) })
        #expect(h.isPending())

        let st = try #require(server.state(agent: "claude-code", sessionID: sid))
        #expect(st.state == .needsYou)
        let q = try #require(st.pending.first)
        #expect(q.kind == .permission)
        #expect(q.title == "Run: Clean the build")
        #expect(q.detail == "rm -rf build")
        #expect(q.options.map(\.id) == ["allow", "allow_always", "deny"])
        #expect(q.answerable)
        #expect(q.sessionID == "claude-code:\(sid)")
        #expect(server.heldQuestionIDs == [q.id])

        #expect(server.resolve(questionID: q.id, answer: AgentAnswer(questionID: q.id, optionIDs: ["allow_always"], source: .menuBar)))
        let d = try #require(decision(h.response()))
        #expect(d.str("behavior") == "allow")
        let perms = try #require(d.arr("updatedPermissions") as? [JSONObject])
        #expect(perms.first?.str("type") == "addRules")
        // Resolved: gone, and a second answer is refused.
        #expect(server.state(agent: "claude-code", sessionID: sid)?.pending.isEmpty == true)
        #expect(server.state(agent: "claude-code", sessionID: sid)?.state == .working)
        #expect(!server.resolve(questionID: q.id, answer: AgentAnswer(questionID: q.id, optionIDs: ["deny"], source: .menuBar)))
    }

    @Test func denyCarriesTheMessage() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload())
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        let q = try #require(server.state(agent: "claude-code", sessionID: sid)?.pending.first)
        #expect(!q.options.contains { $0.id == "allow_always" }) // no suggestions → no "always"
        #expect(server.resolve(questionID: q.id, answer: AgentAnswer(questionID: q.id, optionIDs: ["deny"], text: "use make clean", source: .phone)))
        let d = try #require(decision(h.response()))
        #expect(d.str("behavior") == "deny")
        #expect(d.str("message") == "Denied from Silicon Mode. use make clean")
    }

    @Test func askUserQuestionCollectsAllAnswers() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let input: JSONObject = ["questions": [
            ["question": "Which plan should be highlighted?", "header": "Highlight", "multiSelect": false,
             "options": [["label": "Pro", "description": "Most popular"], ["label": "Team"]]],
            ["question": "Which regions?", "header": "Regions", "multiSelect": true,
             "options": [["label": "EU"], ["label": "US"], ["label": "APAC"]]],
        ]]
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload(tool: "AskUserQuestion", input: input))
        #expect(waitFor { server.heldQuestionIDs.count == 2 })
        let qs = try #require(server.state(agent: "claude-code", sessionID: sid)?.pending)
        #expect(qs.map(\.title) == ["Highlight", "Regions"])
        #expect(qs[0].options.map(\.label) == ["Pro", "Team"])
        #expect(qs[1].multiSelect)
        #expect(qs.allSatisfy { $0.kind == .question && $0.allowsFreeText })

        #expect(server.resolve(questionID: qs[0].id, answer: AgentAnswer(questionID: qs[0].id, optionIDs: ["o1"], source: .overlay)))
        #expect(h.isPending())                          // still waiting for the second answer
        #expect(server.state(agent: "claude-code", sessionID: sid)?.pending.map(\.id) == [qs[1].id])
        #expect(server.resolve(questionID: qs[1].id, answer: AgentAnswer(questionID: qs[1].id, optionIDs: ["o0", "o2"], source: .overlay)))

        let d = try #require(decision(h.response()))
        #expect(d.str("behavior") == "allow")
        let updated = try #require(d.obj("updatedInput"))
        #expect((updated.arr("questions") ?? []).count == 2)
        let answers = try #require(updated.obj("answers"))
        #expect(answers.str("Which plan should be highlighted?") == "Team")
        #expect(answers.str("Which regions?") == "EU, APAC")
    }

    @Test func holdExpiresToPassThrough() throws {
        let (server, path) = try makeServer(hold: 0.3)
        defer { server.stop() }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload())
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        // The 1 s timer releases it once the hold policy has elapsed.
        let r = try #require(h.response(timeout: 3))
        #expect(r.stdout == nil && r.exitCode == 0)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    @Test func zeroHoldPassesThroughButShowsTheQuestion() throws {
        let (server, path) = try makeServer(hold: 0)
        defer { server.stop() }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(agent: "codex", event: "PermissionRequest", payload: permissionPayload(tool: "apply_patch",
                                                                                     input: ["command": "*** Begin Patch\n*** Update File: /Users/dev/code/shop/a.swift\n"]))
        let r = try #require(h.response())
        #expect(r.stdout == nil)
        let st = try #require(server.state(agent: "codex", sessionID: sid))
        #expect(st.state == .needsYou)
        let q = try #require(st.pending.first)
        #expect(!q.answerable)
        #expect(q.title == "Edit a.swift")
        #expect(q.options.map(\.id) == ["allow", "deny"]) // Codex has no "always"
        // Moving on clears it.
        let h2 = try #require(FakeHelper(socketPath: path))
        h2.send(agent: "codex", event: "Stop", payload: ["session_id": sid, "hook_event_name": "Stop"])
        _ = h2.response()
        #expect(server.state(agent: "codex", sessionID: sid)?.pending.isEmpty == true)
        #expect(server.state(agent: "codex", sessionID: sid)?.state == .finished)
    }

    @Test func helperDisconnectDropsTheQuestion() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        var h: FakeHelper? = FakeHelper(socketPath: path)
        #expect(h != nil)
        h?.send(event: "PermissionRequest", payload: permissionPayload())
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        h = nil // closes the socket, as when Claude kills the hook at its timeout
        #expect(waitFor { server.heldQuestionIDs.isEmpty })
        _ = h
    }

    @Test func sessionMovingOnReleasesHeldPrompts() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        // 1) The user typed a new prompt in the terminal.
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload())
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        let h2 = try #require(FakeHelper(socketPath: path))
        h2.send(event: "UserPromptSubmit", payload: ["session_id": sid, "hook_event_name": "UserPromptSubmit", "prompt": "never mind"])
        #expect(h.response()?.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)

        // 2) The transcript shows the tool ran (answered in the terminal).
        let h3 = try #require(FakeHelper(socketPath: path))
        h3.send(event: "PermissionRequest", payload: permissionPayload(input: ["command": "make"]))
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        // An earlier Bash call finishing, or a parallel one with other input, is not this prompt.
        server.reconcile(agent: "claude-code", sessionID: sid,
                         progress: .init(boundary: nil, resolvedTools: [("Bash", CoreJSON.canonical(["command": "make"]), Date().addingTimeInterval(-0.5)),
                                                                        ("Bash", CoreJSON.canonical(["command": "ls"]), Date().addingTimeInterval(1))],
                                         lastRecordAt: Date().addingTimeInterval(2), openTools: [("Bash", CoreJSON.canonical(["command": "make"]))]))
        #expect(h3.isPending())
        server.reconcile(agent: "claude-code", sessionID: sid,
                         progress: .init(boundary: nil, resolvedTools: [("Bash", CoreJSON.canonical(["command": "make"]), Date().addingTimeInterval(1))]))
        #expect(h3.response()?.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)

        // 3) The transcript caught up and no Bash call is open any more (inputs differed in shape).
        let h4 = try #require(FakeHelper(socketPath: path))
        h4.send(event: "PermissionRequest", payload: permissionPayload(input: ["command": "make test"]))
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        server.reconcile(agent: "claude-code", sessionID: sid,
                         progress: .init(boundary: nil, resolvedTools: [], lastRecordAt: Date().addingTimeInterval(0.5), openTools: []))
        #expect(h4.isPending()) // transcript not caught up yet
        server.reconcile(agent: "claude-code", sessionID: sid,
                         progress: .init(boundary: nil, resolvedTools: [], lastRecordAt: Date().addingTimeInterval(3), openTools: []))
        #expect(h4.response()?.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    @Test func registryFlipReleasesClaudePrompts() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        // The "agent" is this (live) test process: a dead pid would be released as orphaned.
        let me = getpid()
        let reg = server.claudeRegistryDirectory + "/\(me).json"
        try Data(#"{"pid":\#(me),"status":"waiting","waitingFor":"permission prompt"}"#.utf8).write(to: URL(fileURLWithPath: reg))
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload(), ppid: me)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        usleep(1_300_000) // a tick sees "waiting"
        #expect(h.isPending())
        try Data(#"{"pid":\#(me),"status":"busy"}"#.utf8).write(to: URL(fileURLWithPath: reg))
        let r = try #require(h.response(timeout: 3)) // next tick: answered in the terminal → released
        #expect(r.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    /// The app's policy (AppModel): an interactive Claude prompt is always held for hours, everything
    /// else only as long as Silicon Mode / the menu-bar setting says (0 here).
    static let appPolicy: @Sendable (String) -> TimeInterval = { $0 == "claude-code" ? 6 * 3600 : 0 }
    static let terminal = ["CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CODE_SESSION_ATTENDED": "1"]

    @Test func holdPolicyTellsDialogSessionsFromHeadlessOnes() {
        func policy(_ env: [String: String], agent: String = "claude-code", payload: JSONObject = [:]) -> HookServer.HoldPolicy {
            HookServer.holdPolicy(agent: agent, env: env, payload: payload)
        }
        let headless = HookServer.claudeHeadlessPolicy
        #expect(policy(Self.terminal) == .init(key: "claude-code"))
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "CLAUDE_CODE_SESSION_ATTENDED": "1"]).key == "claude-code")
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "claude-vscode"]).key == "claude-code") // older Claude: no ATTENDED
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "sdk-cli", "CLAUDE_CODE_SESSION_ATTENDED": "0"]).key == headless) // claude -p
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "sdk-ts"]).key == headless)                 // Agent SDK host
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CODE_SESSION_ATTENDED": "0"]).key == headless) // bg session, teammate
        #expect(policy([:]).key == headless) // unknown: never risk the long hold
        #expect(policy(Self.terminal, payload: ["agent_id": "a5f2c"]) == .init(key: headless, awaitsDialog: true))
        #expect(policy(["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"], payload: ["agent_id": "a5f2c"]) == .init(key: headless))
        #expect(policy([:], agent: "codex") == .init(key: "codex"))
        #expect(HookServer.providerID(forHoldPolicy: headless) == "claude-code")
        #expect(HookServer.providerID(forHoldPolicy: "codex") == "codex")
    }

    @Test func headlessClaudeRunsAreNotHeldByTheTerminalFloor() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        server.holdDuration = Self.appPolicy
        // `claude -p`: the hook is the only decider, so it must pass through at once …
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload(),
               env: ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli", "CLAUDE_CODE_SESSION_ATTENDED": "0"])
        let r = try #require(h.response(timeout: 1))
        #expect(r.stdout == nil && r.exitCode == 0)
        #expect(server.heldQuestionIDs.isEmpty)
        // … and Claude denies it right away, so nothing is left waiting.
        let st = try #require(server.state(agent: "claude-code", sessionID: sid))
        #expect(st.pending.isEmpty)
        #expect(st.state == .working)

        // The same prompt from a terminal session is held: Claude's dialog runs alongside.
        let h2 = try #require(FakeHelper(socketPath: path))
        h2.send(event: "PermissionRequest", payload: permissionPayload(), env: Self.terminal)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        #expect(h2.isPending(wait: 1.2))
        #expect(server.state(agent: "claude-code", sessionID: sid)?.pending.first?.answerable == true)
    }

    @Test func policyChangesReleaseAlreadyHeldPrompts() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let hold = Locked<TimeInterval>(3600)
        server.holdDuration = { _ in hold.current }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(agent: "codex", event: "PermissionRequest", payload: permissionPayload())
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        #expect(h.isPending(wait: 1.2))
        hold.withLock { $0 = 0 } // Silicon Mode ended, or the provider was turned off
        let r = try #require(h.response(timeout: 3))
        #expect(r.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    @Test func subagentPromptsGetTheLongHoldOnlyOnceClaudesDialogIsSeen() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        server.holdDuration = Self.appPolicy
        server.dialogGrace = 1
        let me = getpid()
        let reg = server.claudeRegistryDirectory + "/\(me).json"
        var payload = permissionPayload()
        payload["agent_id"] = "a5f2c"
        payload["agent_type"] = "general-purpose"

        // A background subagent: no dialog opens, so after the grace it passes through (Claude denies).
        try Data(#"{"pid":\#(me),"status":"busy"}"#.utf8).write(to: URL(fileURLWithPath: reg))
        let h = try #require(FakeHelper(socketPath: path))
        let sent = Date()
        h.send(event: "PermissionRequest", payload: payload, ppid: me, env: Self.terminal)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        let r = try #require(h.response(timeout: 4))
        #expect(r.stdout == nil)
        #expect(Date().timeIntervalSince(sent) >= 0.9)
        #expect(server.heldQuestionIDs.isEmpty)

        // A foreground subagent: Claude shows its dialog, so it is held like any terminal prompt …
        try Data(#"{"pid":\#(me),"status":"waiting","waitingFor":"permission prompt"}"#.utf8).write(to: URL(fileURLWithPath: reg))
        let h2 = try #require(FakeHelper(socketPath: path))
        h2.send(event: "PermissionRequest", payload: payload, ppid: me, env: Self.terminal)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        usleep(2_600_000) // well past the grace
        #expect(h2.isPending())
        #expect(server.state(agent: "claude-code", sessionID: sid)?.pending.first?.answerable == true)
        // … until it is answered in the terminal.
        try Data(#"{"pid":\#(me),"status":"busy"}"#.utf8).write(to: URL(fileURLWithPath: reg))
        #expect(h2.response(timeout: 3)?.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    @Test func subagentPromptsIgnoreSiblingProgressInTheMainTranscript() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        var payload = permissionPayload(input: ["command": "make"])
        payload["agent_id"] = "a5f2c"
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: payload)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        let sibling = try #require(FakeHelper(socketPath: path))
        sibling.send(event: "SubagentStop", payload: ["session_id": sid, "agent_id": "other"])
        _ = sibling.response()
        // A sibling subagent finished and the main thread ran its own `make`: the main transcript
        // moved on with only the other Task still open. None of that is this subagent's call …
        server.reconcile(agent: "claude-code", sessionID: sid,
                         progress: .init(boundary: nil,
                                         resolvedTools: [("Bash", CoreJSON.canonical(["command": "make"]), Date().addingTimeInterval(1))],
                                         lastRecordAt: Date().addingTimeInterval(3), openTools: [("Task", "{}")]))
        #expect(h.isPending())
        #expect(server.heldQuestionIDs.count == 1)
        // … but a main-thread turn boundary (interrupt, new prompt) still ends it.
        server.reconcile(agent: "claude-code", sessionID: sid, progress: .init(boundary: Date().addingTimeInterval(2)))
        #expect(h.response()?.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
    }

    @Test func heldPromptsOfADeadAgentAreReleased() throws {
        let (server, path) = try makeServer()
        defer { server.stop() }
        let agent = Process()
        agent.executableURL = URL(fileURLWithPath: "/bin/sleep")
        agent.arguments = ["60"]
        try agent.run()
        defer { if agent.isRunning { agent.terminate() } }
        let h = try #require(FakeHelper(socketPath: path))
        h.send(event: "PermissionRequest", payload: permissionPayload(), ppid: agent.processIdentifier, env: Self.terminal)
        #expect(waitFor { !server.heldQuestionIDs.isEmpty })
        #expect(h.isPending(wait: 1.2)) // alive: still held
        // Killed outright: no SessionEnd, and its (orphaned) helper never disconnects.
        kill(agent.processIdentifier, SIGKILL)
        agent.waitUntilExit()
        let r = try #require(h.response(timeout: 3))
        #expect(r.stdout == nil)
        #expect(server.heldQuestionIDs.isEmpty)
        let st = try #require(server.state(agent: "claude-code", sessionID: sid))
        #expect(st.pending.isEmpty)
        #expect(st.state == .idle)
    }

    @Test func processStateSeesExitAndPidReuse() throws {
        guard case .running(let start?) = HookServer.processState(getpid()) else {
            Issue.record("own process not found")
            return
        }
        #expect(HookServer.isRunning(getpid(), startedAt: start))
        #expect(HookServer.isRunning(getpid(), startedAt: nil))
        #expect(!HookServer.isRunning(getpid(), startedAt: start - 1_000_000)) // another process had this pid
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try p.run()
        p.waitUntilExit()
        #expect(HookServer.processState(p.processIdentifier) == .gone)
        #expect(!HookServer.isRunning(p.processIdentifier, startedAt: nil))
    }

    @Test func secondServerOnSameSocketIsRefusedAndStaleSocketsAreReplaced() throws {
        let (server, path) = try makeServer()
        let other = HookServer(socketPath: path)
        #expect(throws: HookServer.ServerError.alreadyRunning) { try other.start() }
        server.stop()
        // A leftover socket file from a crash is replaced.
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        close(fd)
        #expect(FileManager.default.fileExists(atPath: path))
        let again = HookServer(socketPath: path)
        try again.start()
        #expect(again.isRunning)
        var st = stat()
        #expect(lstat(path, &st) == 0 && (st.st_mode & 0o777) == 0o600)
        again.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var v = false
    func set() { lock.lock(); v = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return v }
}
