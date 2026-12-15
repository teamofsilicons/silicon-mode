import { BounceTable, STEP } from "@/lib/bounce";

// The same marks used by the Mac app. The crops select the glyph within each vendor's icon.
export const AGENTS = [
  { name: "Claude Code", task: "Refactor sign-in", src: "claude-code", inset: 0, color: ["#ffb647", "#ff472c"] },
  { name: "Codex", task: "Fix checkout", src: "openai", inset: 0.16, color: ["#57e8ff", "#466cff"] },
  { name: "Antigravity", task: "Migrate settings", src: "antigravity", inset: 0.125, color: ["#ffc461", "#83c9ff"] },
  { name: "Silicon", task: "Connected", src: "tos", inset: 0.163, color: ["#ee96ff", "#7644ff"] },
  { name: "Cursor", task: "Polish search", src: "cursor", inset: 0.135, color: ["#b7ff96", "#3dd895"] },
  { name: "opencode", task: "Build icons", src: "opencode", inset: 0.18, color: ["#fff183", "#ffa83c"] },
];

function surface(w: number, h: number) {
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  return c.getContext("2d")!;
}

const PITCH = 8;
const PAD = 18;
const N = 31;
type Cell = [number, number, number, number];
type Sprite = ReturnType<typeof phosphor>;

// Bake the halo once at the sprite's own resolution. The animation loop only composites
// small textures. Safari without Canvas filter support uses a downsampled glow.
function phosphor(cols: number, rows: number, sample: (x: number, y: number) => Cell) {
  const width = (cols + 2 * PAD) * PITCH, height = (rows + 2 * PAD) * PITCH;
  const dots = surface(width, height), cores = surface(width, height);
  const clock = cols !== rows;
  for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) {
    const [r,g,b,a] = sample(x, y);
    if (a < 0.04) continue;
    const u = (x + PAD + 0.5) * PITCH, v = (y + PAD + 0.5) * PITCH;
    const power = (0.965 + 0.035 * Math.sin(153 * y + 37 * x)) * a;
    dots.fillStyle = "rgba(" + [r,g,b,power].join(",") + ")";
    dots.beginPath();
    dots.arc(u, v, PITCH * 0.394, 0, 2 * Math.PI);
    dots.fill();
    cores.fillStyle = (clock ? "rgba(76,255,183," : "rgba(255,255,255,") + (power * 0.48) + ")";
    cores.beginPath();
    cores.arc(u, v, PITCH * 0.291, 0, 2 * Math.PI);
    cores.fill();
  }
  const lit = surface(width,height);
  lit.globalCompositeOperation = "lighter";
  for (const [radius, alpha] of [[68,1],[29,0.68],[10,0.46],[3,0.28]]) {
    lit.globalAlpha = alpha;
    if ("filter" in lit && typeof lit.filter === "string") {
      lit.filter = "blur(" + radius + "px)";
      lit.drawImage(dots.canvas,0,0);
      lit.filter = "none";
    } else {
      const small = surface(Math.round(width / radius), Math.round(height / radius));
      small.imageSmoothingQuality = "high";
      small.drawImage(dots.canvas,0,0,small.canvas.width,small.canvas.height);
      lit.drawImage(small.canvas,0,0,width,height);
    }
  }
  lit.globalAlpha = 0.81;
  lit.drawImage(dots.canvas,0,0);
  lit.globalAlpha = 0.75;
  lit.drawImage(cores.canvas,0,0);
  return { light: lit.canvas, trace: dots.canvas, cols, rows };
}

const rgb = (hex: string) => [1,3,5].map(i => parseInt(hex.slice(i,i+2),16));

async function makeAgent(agent: typeof AGENTS[number]) {
  const img = new Image();
  img.src = agent.src === "antigravity" ? "/antigravity.svg" : "/marks/" + agent.src + ".svg";
  const [a,b] = agent.color.map(rgb);
  const mask = surface(N, N);
  try {
    await img.decode();
    const inset = agent.inset * img.naturalWidth;
    const size = img.naturalWidth - 2 * inset;
    mask.imageSmoothingQuality = "high";
    mask.drawImage(img, inset, inset, size, size, 0, 0, N, N);
  } catch {
    mask.font = "bold 27px sans-serif";
    mask.fillStyle = "white";
    mask.fillText(agent.name[0], 5, 26);
  }
  const data = mask.getImageData(0,0,N,N).data;
  // The OpenAI favicon inverts itself in dark mode.
  const white = data[0] > 128;
  return phosphor(N,N,(x,y) => {
    const off = (y * N + x) * 4;
    const alpha = data[off + 3] / 255;
    const luminance = data[off] / 255;
    if (agent.src === "antigravity") {
      return [data[off] + 14, data[off+1] + 12, data[off+2] + 20, alpha];
    }
    let coverage = alpha;
    if (agent.src === "openai") coverage *= white ? 1 - luminance : luminance;
    if (agent.src === "cursor" || agent.src === "opencode") coverage *= Math.max(0,(luminance - 0.11) * 1.2);
    const t = (0.3 * x + 0.7 * y) / N;
    if (agent.src === "tos" || agent.src === "opencode") coverage *= 0.78;
    const color = a.map((v,i) => Math.round(v * (1-t) + b[i] * t));
    return [color[0], color[1], color[2], coverage];
  });
}

// Dot-addressed segments with a bevel at each joint, like the Bounce clock on the Mac.
const numerals = ["abcdef","bc","abged","abgcd","fgbc","afgcd","afgecd","abc","abcdefg","abfgcd"];
function makeClock(time: string) {
  const mask = surface(91,31);
  mask.strokeStyle = "white";
  mask.lineWidth = 2.3;
  mask.lineJoin = "round";
  mask.lineCap = "round";
  for (let i = 0; i < 4; i++) {
    const x = [2,24,50,72][i];
    const segments = numerals[Number(time[i])];
    const lines: [string,number,number,number,number][] = [
      ["a",2,1.5,15,1.5], ["b",17,3.5,17,14], ["c",17,17,17,27.5],
      ["d",2,29.5,15,29.5], ["e",0,17,0,27.5], ["f",0,3.5,0,14], ["g",2,15.5,15,15.5],
    ];
    for (const [key,x1,y1,x2,y2] of lines) {
      if (!segments.includes(key)) continue;
      mask.beginPath();
      mask.moveTo(x+x1,y1);
      mask.lineTo(x+x2,y2);
      mask.stroke();
    }
  }
  mask.fillRect(44,8,3,3);
  mask.fillRect(44,20,3,3);
  const pixels = mask.getImageData(0,0,91,31).data;
  return phosphor(91,31,(x,y) => [33,228,168,pixels[(y * 91 + x) * 4 + 3] / 255]);
}

type Controls = { count: number; paused: boolean; labels: boolean };
let artwork: Promise<Sprite[]> | undefined;

export function startScreen(canvas: HTMLCanvasElement, controls: Controls) {
  const g = canvas.getContext("2d");
  if (!g) return () => {};
  let last = 0, frame = 0, visible = false, disposed = false;
  let table: BounceTable, w = 0, h = 0, margin = 0, dpr = 1;
  let labelFont = "";
  let time = "", clock: Sprite, sprites: Sprite[] = [];
  function stamp(g: CanvasRenderingContext2D, sprite: Sprite, x: number, y: number, pitch: number, trace = false) {
    const sw = (sprite.cols + 2 * PAD) * pitch, sh = (sprite.rows + 2 * PAD) * pitch;
    g.drawImage(trace ? sprite.trace : sprite.light, x-sw/2, y-sh/2, sw, sh);
  }
  function render(now: number) {
    frame = 0;
    if (disposed || !visible || document.hidden || !table || !g) return;
    const elapsed = last ? (now - last) / 1000 : 0;
    last = now;
    table.setCount(controls.count);
    if (!controls.paused) table.advance(elapsed);
    g.clearRect(0,0,w,h);
    g.globalCompositeOperation = "lighter";
    const d = new Date();
    const next = String(d.getHours()).padStart(2,"0") + String(d.getMinutes()).padStart(2,"0");
    if (time !== next) { time = next; clock = makeClock(time); }
    const pitch = Math.min(w / (w < 600 ? 225 : 300), h / 77, 7);
    g.globalAlpha = 0.58;
    stamp(g, clock, w / 2, h / 2, pitch);
    const scale = table.r * 1.80 / N;
    for (let i = 0; i < sprites.length && i < table.pucks.length; i++) {
      const a = table.pucks[i], sprite = sprites[i];
      // A short persistence trail with separate, progressively dimmer exposures.
      for (let j = 9; j >= 1; j--) {
        const p = a.history[a.history.length - Math.round(j * 0.068 / STEP)];
        if (!p) continue;
        g.globalAlpha = 0.205 * Math.exp(-0.315 * j);
        stamp(g, sprite, p.x + margin, p.y + margin, scale, true);
      }
      g.globalAlpha = 1;
      stamp(g, sprite, a.x + margin, a.y + margin, scale);
    }
    g.globalAlpha = 1;
    g.globalCompositeOperation = "source-over";
    if (controls.labels) {
      g.textAlign = "center";
      g.font = labelFont;
      g.fillStyle = "#fff";
      g.shadowColor = "#000";
      g.shadowBlur = 4;
      for (let i = 0; i < table.pucks.length; i++) {
        const a = table.pucks[i];
        const task = AGENTS[i].task;
        const pad = g.measureText(task).width / 2 + 5;
        g.fillText(task, Math.max(pad, Math.min(w - pad, a.x + margin)), a.y + margin + table.r + 14);
      }
      g.shadowBlur = 0;
    }
    if (!controls.paused) frame = requestAnimationFrame(render);
  }
  function invalidate() {
    cancelAnimationFrame(frame);
    last = 0;
    frame = requestAnimationFrame(render);
  }
  function fit() {
    if (!g) return;
    const width = canvas.clientWidth, height = canvas.clientHeight;
    if (width < 50 || height < 50) return;
    const ratio = Math.min(2, window.devicePixelRatio || 1);
    if (w === width && h === height && dpr === ratio) return;
    w = width; h = height; dpr = ratio;
    labelFont = "500 " + (w < 640 ? "10" : "12") + "px " + getComputedStyle(canvas).fontFamily;
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    g.scale(dpr,dpr);
    margin = Math.min(60, Math.max(21, w * 0.035, h * 0.05 + 14), h / 6);
    const r = Math.min(w * (w < 650 ? 0.073 : 0.052), h * 0.157, 100);
    table = new BounceTable(w - margin * 2, h - margin * 2, r);
    invalidate();
  }
  const size = new ResizeObserver(fit);
  const view = new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    invalidate();
  });
  size.observe(canvas);
  view.observe(canvas);
  document.addEventListener("visibilitychange", invalidate);
  canvas.addEventListener("previewchange", invalidate);
  const ready = artwork ??= Promise.all(AGENTS.map(makeAgent));
  void ready.then(loaded => {
    if (disposed) return;
    sprites = loaded;
    fit();
    invalidate();
  });
  return () => {
    disposed = true;
    cancelAnimationFrame(frame);
    size.disconnect();
    view.disconnect();
    document.removeEventListener("visibilitychange", invalidate);
    canvas.removeEventListener("previewchange", invalidate);
  };
}
