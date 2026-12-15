import { provider } from "@/lib/providers";

const marks: Record<string, [file: string, backdrop: string]> = {
  claude_code: ["claude-code", "#fff8f3"],
  codex: ["openai", "#fff"],
  opencode: ["opencode", "#131010"],
  cursor: ["cursor", "#edecec"],
  silicon: ["tos", "var(--silicon-gradient)"],
  grok: ["grok", "#fff"],
  hermes: ["hermes-agent", "#fff"],
  openclaw: ["openclaw", "#fff"],
  pi: ["pi", "#fff"],
};

export function ProviderMark({ id, size = 28, dim = false }: { id: string; size?: number; dim?: boolean }) {
  const p = provider(id);
  const google = p.id.startsWith("antigravity");
  const mark = marks[p.id];
  const src = google ? "/antigravity.svg" : mark && "/marks/" + mark[0] + ".svg";
  const edge = p.id === "claude_code" ? size * 0.74 : size;
  return (
    <span aria-hidden="true" style={{
      display: "inline-grid", placeItems: "center", flex: "none", overflow: "hidden",
      width: size, height: size, borderRadius: size * 0.29, cornerShape: "squircle",
      background: google ? "#fff" : mark?.[1] ?? p.color, opacity: dim ? 0.58 : 1,
      color: "#fff", fontSize: size * (p.mono.length > 1 ? 0.36 : 0.46),
      fontWeight: 600, letterSpacing: "-0.02em", lineHeight: 1, outlineOffset: -1,
      outline: "1px solid rgb(120 120 120 / .13)",
    } as React.CSSProperties}>
      {src ? <img src={src} alt="" width={edge} height={edge} /> : p.mono}
    </span>
  );
}
