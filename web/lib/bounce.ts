// Coordinates in CSS pixels. The simulation has its own fixed clock, independent of the
// browser's refresh rate. Retain past centers so the afterimage follows the actual path.
export type Point = { x: number; y: number };
export type Puck = Point & { vx: number; vy: number; history: Point[] };
export const STEP = 1 / 120;
const MEMORY = 0.63;
const births = [
  [0.1, 0.33, -0.71, 0.704], [0.284, 0.81, -0.29, -0.957],
  [0.716, 0.19, 0.36, 0.933], [0.90, 0.67, 0.68, -0.733],
  [0.5, 0.08, -0.91, 0.415], [0.5, 0.92, 0.87, -0.49],
];

export class BounceTable {
  pucks: Puck[] = [];
  private accumulator = 0;

  readonly w: number;
  readonly h: number;
  readonly r: number;

  constructor(width: number, height: number, radius: number) {
    this.w = width;
    this.h = height;
    this.r = radius;
  }

  setCount(count: number) {
    const { w, h, r, pucks } = this;
    if (count < pucks.length) pucks.length = count;
    while (pucks.length < count) {
      const i = pucks.length;
      const [left, top, dx, dy] = births[i];
      const speed = r * (0.84 + (i % 3) * 0.09);
      const x = r + (w - 2 * r) * left, y = r + (h - 2 * r) * top;
      const p: Puck = { x, y, vx: dx * speed, vy: dy * speed, history: [] };
      // A new agent enters an empty part of the screen. Never move the existing ones.
      const clear = (x: number, y: number) => pucks.every(a => Math.hypot(a.x - x, a.y - y) > r * 2.1);
      if (!clear(x, y)) {
        for (let j = 1; j < 80; j++) {
          const u = r + (w - 2 * r) * ((left + j * 0.618) % 1);
          const v = r + (h - 2 * r) * ((top + j * 0.414) % 1);
          if (clear(u, v)) { p.x = u; p.y = v; break; }
        }
      }
      for (let t = MEMORY; t > 0; t -= STEP) {
        const x = p.x - p.vx * t, y = p.y - p.vy * t;
        if (x >= r && x <= w - r && y >= r && y <= h - r) p.history.push({ x, y });
      }
      pucks.push(p);
    }
  }

  advance(seconds: number) {
    this.accumulator += Math.min(seconds, 0.1);
    while (this.accumulator >= STEP) {
      this.accumulator -= STEP;
      this.move();
    }
  }

  private move() {
    const { pucks, w, h, r } = this;
    for (const a of pucks) {
      a.history.push({ x: a.x, y: a.y });
      if (a.history.length > MEMORY / STEP) a.history.shift();
      a.x += a.vx * STEP;
      a.y += a.vy * STEP;
    }
    for (let i = 0; i < pucks.length; i++) {
      const a = pucks[i];
      for (let j = i + 1; j < pucks.length; j++) {
        const b = pucks[j], dx = b.x - a.x, dy = b.y - a.y;
        const d = Math.hypot(dx, dy);
        if (d >= 2 * r) continue;
        const nx = d ? dx / d : 1, ny = d ? dy / d : 0;
        const push = (2 * r - d) * 0.5;
        a.x -= nx * push; a.y -= ny * push;
        b.x += nx * push; b.y += ny * push;
        // Equal-mass elastic collision. Exchange only the closing velocity along the normal.
        const speed = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny;
        if (speed <= 0) continue;
        a.vx -= nx * speed; a.vy -= ny * speed;
        b.vx += nx * speed; b.vy += ny * speed;
      }
      if (a.x < r || a.x > w - r) {
        a.x = a.x < r ? 2 * r - a.x : 2 * (w - r) - a.x;
        a.vx = -a.vx;
      }
      if (a.y < r || a.y > h - r) {
        a.y = a.y < r ? 2 * r - a.y : 2 * (h - r) - a.y;
        a.vy = -a.vy;
      }
    }
  }
}
