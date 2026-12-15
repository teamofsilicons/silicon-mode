import SwiftUI
import SiliconModeKit

/// A separate viewer with no menu-bar delegate, sensors, agent discovery, hooks or cloud session.
@main
struct SiliconFaceStudio: App {
    init() { FontRegistry.registerBundledFonts() }

    var body: some Scene {
        Window("Silicon Face Studio", id: "studio") {
            StudioView()
                .environment(AppModel.shared)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1280, height: 800)
        .windowStyle(.hiddenTitleBar)
    }
}

private struct StudioView: View {
    private static let jobs = [
        ("claude-code", "Refactor sign-in", "Which session length should I use?", "Test expired sessions"),
        ("codex", "Fix checkout", "Which receipt layout should I use?", "Build checkout"),
        ("antigravity-cli", "Migrate settings", "Keep the old preferences?", "Verify migration"),
        ("pi", "Draft release notes", "Who are the notes for?", "Review release notes"),
        ("cursor", "Polish search", "Where should the search field go?", "Check keyboard focus"),
        ("opencode", "Prepare icons", "Which icon finish do you prefer?", "Render icon previews")
    ]
    private static let choices = [["One hour", "One day"], ["Compact", "Detailed"], ["Yes", "No"],
                                  ["Everyone", "Developers"], ["Sidebar", "Toolbar"], ["Glass", "Matte"]]

    @State private var kind: SceneKind = .koi
    @State private var sessions = (0..<3).map { makeSession($0) }
    @State private var selected = 0
    @State private var requests: [AgentQuestion] = []
    @State private var controls = true
    @State private var showingHint = true
    @State private var sound = false
    @State private var held = false
    @State private var tour = false
    @State private var scriptTime: Int?
    @State private var tourTime = 0
    @State private var ticks = 0
    @State private var names = true
    @State private var details = true
    @State private var scanLines = true
    @State private var persistence = true
    @State private var orbits = true
    @State private var bounceSpeed = 1.0
    @State private var inclination = 66.0
    @State private var clock = true
    @State private var audio = SoundPlayer()

    private static func makeSession(_ index: Int) -> AgentSession {
        let job = jobs[index]
        return AgentSession(provider: job.0, nativeID: String(index), title: job.1,
                            state: .working, startedAt: .now, updatedAt: .now,
                            recentEvents: [AgentEvent(id: UUID().uuidString, at: .now, kind: .tool, text: job.3)])
    }

    private var current: AgentSession? { sessions.indices.contains(selected) ? sessions[selected] : nil }
    private var canAsk: Bool { current?.state == .working || current?.state == .idle }

    private var context: FaceContext {
        var options: [String: FaceOptionValue] = ["titles": .bool(names), "monitorText": .bool(details)]
        switch kind {
        case .bounce:
            options["trails"] = .bool(persistence)
            options["scanlines"] = .bool(scanLines)
            options["speed"] = .number(bounceSpeed)
        case .orbit:
            options["trails"] = .bool(orbits)
            options["tilt"] = .number(inclination)
        default: break
        }
        return FaceContext(sessions: sessions, counts: AgentCounts(sessions), options: kind.descriptor.resolvedOptions(options),
                           showClock: clock, isPreview: false, isPanicking: false, frameInterval: 1/60, paused: held)
    }

    var body: some View {
        ZStack {
            kind.descriptor.make(context)
                .id(kind)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.36), value: kind)
                .ignoresSafeArea()
            if !controls {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                    .onTapGesture { controls = true }
            }
            VStack {
                if let first = requests.first {
                    HStack {
                        Spacer()
                        VStack(alignment: .trailing, spacing: 9) {
                            QuestionCard(question: first, sessionTitle: sessions.first { $0.id == first.sessionID }?.title,
                                         error: nil) { ids, _ in
                                scriptTime = nil
                                answer(first, denied: ids.contains("deny"))
                            }
                            .id(first.id)
                            if requests.count > 1 {
                                Button("Next request · \(requests.count) waiting") {
                                    scriptTime = nil
                                    requests.append(requests.removeFirst())
                                }.buttonStyle(.glass)
                            }
                        }
                        .frame(width: 365)
                    }
                }
                Spacer()
                if controls {
                    panel
                } else {
                    Button("Click to show controls", systemImage: "slider.horizontal.3") { controls = true }
                        .buttonStyle(.glass)
                        .opacity(showingHint ? 0.8 : 0)
                        .keyboardShortcut("k", modifiers: [.command])
                        .task {
                            showingHint = true
                            do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
                            withAnimation(.easeOut(duration: 0.45)) { showingHint = false }
                        }
                }
            }
            .padding(18)
        }
        .frame(minWidth: 936, minHeight: 615)
        .background(.black)
        .animation(.easeInOut(duration: 0.22), value: controls)
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                if !held { advance() }
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 11) {
            HStack(spacing: 8) {
                ForEach(SceneKind.allCases, id: \.self) { face in
                    Button {
                        tour = false
                        withAnimation(.easeInOut(duration: 0.28)) { kind = face }
                    } label: {
                        Text(face.descriptor.name)
                            .foregroundStyle(face == kind ? Color.black : .white)
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(face == kind ? Color.white : .white.opacity(0.08), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(face == kind ? .isSelected : [])
                }
                Divider().frame(height: 19)
                Button(scriptTime == nil ? "Play demo" : "Stop demo", systemImage: "film") {
                    if scriptTime == nil { reset(); scriptTime = 0 } else { scriptTime = nil }
                }
                Button(tour ? "Stop tour" : "Tour", systemImage: "repeat") { tour.toggle(); tourTime = 0; held = false }
                icon(held ? "play.fill" : "pause.fill", held ? "Play" : "Freeze") { held.toggle() }
                icon(sound ? "speaker.wave.2" : "speaker.slash", sound ? "Mute sounds" : "Enable sounds") {
                    sound.toggle(); cue(.tick)
                }
                Menu {
                    if kind == .desk { Toggle("Recent activity", isOn: $details) }
                    else { Toggle(kind == .nightShift || kind == .bounce ? "Session titles" : "Agent names", isOn: $names) }
                    if kind != .koi && kind != .embers { Toggle("Show clock", isOn: $clock) }
                    if kind == .bounce {
                        Toggle("Phosphor trails", isOn: $persistence)
                        Toggle("Scan lines", isOn: $scanLines)
                        Picker("Speed", selection: $bounceSpeed) {
                            Text("½×").tag(0.5)
                            Text("1×").tag(1.0)
                            Text("2×").tag(2.0)
                            Text("3×").tag(3.0)
                        }
                    } else if kind == .orbit {
                        Toggle("Orbital paths", isOn: $orbits)
                        Picker("Tilt", selection: $inclination) {
                            Text("Overhead").tag(0.0)
                            Text("Low").tag(42.0)
                            Text("Default").tag(66.0)
                            Text("Edge-on").tag(80.0)
                        }
                    }
                    Divider()
                    Button("Reset simulation") { reset() }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                icon("chevron.down", "Hide controls") { controls = false }
                    .keyboardShortcut("k", modifiers: [.command])
            }
            HStack(spacing: 10) {
                icon("minus", "Remove selected agent") { manual { remove() } }.disabled(current == nil)
                Text(sessions.count == 1 ? "1 agent" : "\(sessions.count) agents").monospacedDigit()
                icon("plus", "Add agent") { manual { add() } }.disabled(sessions.count >= 6)
                Picker("Agent", selection: $selected) {
                    if sessions.isEmpty { Text("No agent").tag(0) }
                    ForEach(sessions.indices, id: \.self) { index in
                        let session = sessions[index]
                        Text(ProviderCatalog.info(for: session.provider).name + " · " + session.state.label).tag(index)
                    }
                }.labelsHidden().frame(width: 177).disabled(current == nil)
                Button("Question") { manual { ask(selected) } }.disabled(!canAsk)
                Button("Approval") { manual { ask(selected, permission: true) } }.disabled(!canAsk)
                Button("Step") { manual { event(selected); cue(.keypress) } }.disabled(current?.state != .working)
                Button(current?.state == .working ? "Pause" : current?.state == .error ? "Retry" : "Resume") {
                    manual { change(selected, current?.state == .working ? .idle : .working) }
                }.disabled(current == nil || current?.state == .needsYou)
                Button("Finish") { manual { change(selected, .finished) } }.disabled(!canAsk)
                Button("Fail") { manual { change(selected, .error) } }.disabled(!canAsk)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .controlSize(.regular)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(.black.opacity(0.41), in: .rect(cornerRadius: 25))
        .glassEffect(.regular, in: .rect(cornerRadius: 25))
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18) }
            .accessibilityLabel(label).help(label)
    }

    private func cue(_ soundID: UISound) { if sound { audio.play(soundID) } }
    private func manual(_ action: () -> Void) { scriptTime = nil; action() }

    private func reset() {
        requests = []
        sessions = (0..<3).map { Self.makeSession($0) }
        selected = 0
        scriptTime = nil
        held = false
        ticks = 0
    }

    private func add() {
        guard let index = Self.jobs.indices.first(where: { i in !sessions.contains { $0.nativeID == String(i) } }) else { return }
        sessions.append(Self.makeSession(index))
        selected = sessions.count-1
        cue(.tick)
    }

    private func remove() {
        guard let current else { return }
        requests.removeAll { $0.sessionID == current.id }
        sessions.remove(at: selected)
        selected = max(0, selected-1)
        cue(.dismiss)
    }

    private func event(_ i: Int, _ message: String? = nil) {
        let seq = ["Read project files", "Check dependencies", "Review changes", "Run tests", "Build preview"]
        let text = message ?? seq[sessions[i].recentEvents.count % seq.count]
        sessions[i].updatedAt = .now
        sessions[i].recentEvents.append(AgentEvent(id: UUID().uuidString, at: .now, kind: .tool, text: text))
        if sessions[i].recentEvents.count > 22 { sessions[i].recentEvents.removeFirst(5) }
    }

    private func change(_ index: Int, _ state: AgentState) {
        sessions[index].state = state
        event(index, state.label)
        cue(state == .finished ? .unlock : state == .error ? .wrongPin : .tick)
    }

    private func ask(_ i: Int, permission: Bool = false) {
        let s = sessions[i]
        guard let j = Int(s.nativeID), s.state != .needsYou else { return }
        let choices = Self.choices[j].enumerated().map { AgentQuestion.Option(id: String($0.offset), label: $0.element) }
        let q = AgentQuestion(id: UUID().uuidString, sessionID: s.id, provider: s.provider,
                              kind: permission ? .permission : .question,
                              title: permission ? "Run the preview tests?" : Self.jobs[j].2,
                              detail: permission ? "swift test --filter PreviewTests" : nil,
                              options: permission ? AgentQuestion.permissionOptions() : choices,
                              allowsFreeText: !permission)
        sessions[i].state = .needsYou
        requests.append(q)
        cue(.question)
    }

    private func answer(_ q: AgentQuestion, denied: Bool = false) {
        requests.removeAll { $0.id == q.id }
        if let index = sessions.firstIndex(where: { $0.id == q.sessionID }) {
            selected = index
            change(index, denied ? .idle : .working)
        }
    }

    private func advance() {
        ticks += 1
        for i in sessions.indices where sessions[i].state == .working && (ticks+i)%4 == 0 { event(i) }
        if tour {
            tourTime += 1
            if tourTime == 10 {
                let lineup = SceneKind.allCases
                let next = ((lineup.firstIndex(of: kind) ?? 0) + 1) % lineup.count
                withAnimation(.easeInOut(duration: 0.45)) { kind = lineup[next] }
                tourTime = 0
            }
        }
        guard let time = scriptTime else { return }
        scriptTime = time+1
        switch time+1 {
        case 3: ask(0)
        case 6: ask(1, permission: true)
        case 9, 12: if let q = requests.first { answer(q) }
        case 14, 17, 20: add()
        case 22: change(2,.error)
        case 25: change(2,.working)
        case 28: change(0,.finished)
        case 31: change(1,.idle)
        case 34: change(1,.working)
        case 36...40: change(time-34,.finished)
        case 45: reset(); scriptTime = 0
        default: break
        }
    }
}
