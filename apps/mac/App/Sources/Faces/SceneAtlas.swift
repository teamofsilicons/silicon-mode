import SwiftUI
import SiliconModeKit

/// One 1536 × 256 strip per visible session. Glyphs and marks are rasterized well above
/// presentation size once per change, never shaped in the display loop.
struct SceneLabel: Equatable {
    let provider: String
    let identity: AgentIdentity?
    let name: String
    let title: String
    let state: String
    let events: [String]

    static func rows(_ sessions: [AgentSession], kind: SceneKind, details: Bool) -> [Self] {
        var copies: [String: Int] = [:]
        let names = sessions.map { $0.identity?.name ?? ProviderCatalog.info(for: $0.provider).name }
        let totals = Dictionary(grouping: names, by: { $0 })
        return zip(sessions, names).map { s, name in
            copies[name, default: 0] += 1
            let ordinal = (totals[name]?.count ?? 0) > 1 ? " · \(copies[name]!)" : ""
            let events = kind == .desk && details ? s.recentEvents.suffix(4).map {
                EventText.clip($0.text.replacingOccurrences(of: "\n", with: " "), max: 42)
            } : []
            let title: String = switch kind {
            case .desk: s.identity?.handle ?? FaceA.title(s, max: 32)
            case .bounce, .nightShift: FaceA.title(s, max: 32)
            default: ""
            }
            return Self(provider: s.provider, identity: s.identity, name: name + ordinal, title: title,
                        state: kind == .desk ? s.state.label : "", events: events)
        }
    }
}

struct SceneAtlas: View {
    let labels: [SceneLabel]
    let overflow: Int

    private func line(_ string: String, _ pt: CGFloat, _ w: CGFloat, _ h: CGFloat,
                      mono: Bool = false, leading: Bool = false) -> some View {
        Text(verbatim: string)
            .font(mono ? .system(size: pt, weight: .medium, design: .monospaced) : Theme.allo(pt, .semibold))
            .lineLimit(1).minimumScaleFactor(0.72)
            .frame(width: w - 10, height: h, alignment: leading ? .leading : .center)
            .padding(.horizontal, 5)
            .foregroundStyle(.white)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { i in
                let item = labels[i]
                HStack(spacing: 0) {
                    FaceAgentMark(provider: item.provider, identity: item.identity, size: 208, siliconScale: 0.88)
                        .frame(width: 256, height: 256)
                    VStack(spacing: 0) {
                        line(item.name, 58, 576, 88)
                        line(item.title, 38, 576, 80)
                        line(item.state.uppercased(), 44, 576, 88, mono: true)
                    }
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { j in
                            line(j < item.events.count ? item.events[j] : "", 36, 704, 64, mono: true, leading: true)
                        }
                    }
                }
            }
            if overflow > 0 { line("+\(overflow) more", 56, 576, 88) }
        }
        .frame(width: 1536, height: CGFloat(max(1, labels.count + (overflow > 0 ? 1 : 0)) * 256), alignment: .top)
        .environment(AppModel.shared)
        .environment(\.colorScheme, .dark)
    }
}
