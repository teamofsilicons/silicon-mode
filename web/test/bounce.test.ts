import { test } from "node:test";
import assert from "node:assert/strict";
import { BounceTable } from "../lib/bounce.ts";

test("six bouncing agents conserve energy and stay inside the tube", () => {
  for (const [w,h,r] of [[340,252,25], [1140,300,56], [1632,938,79]]) {
    const table = new BounceTable(w,h,r);
    table.setCount(6);
    const energy = () => table.pucks.reduce((e,p) => e + p.vx ** 2 + p.vy ** 2, 0);
    const start = energy();
    for (let i = 0; i < 3600; i++) {
      table.advance(1 / 30);
      for (const p of table.pucks) {
        assert.ok(p.x >= r && p.x <= w - r && p.y >= r && p.y <= h - r);
        assert.ok(p.history.length <= 76);
      }
    }
    assert.ok(Math.abs(start - energy()) < 1e-7);
  }
});

test("motion is independent of display refresh rate and adding agents preserves position", () => {
  const simulate = (fps: number) => {
    const table = new BounceTable(930, 320, 44);
    table.setCount(4);
    for (let i = 0; i < 45 * fps; i++) table.advance(1 / fps);
    const before = structuredClone(table.pucks);
    table.setCount(6);
    table.setCount(4);
    assert.deepEqual(table.pucks, before);
    return before;
  };
  assert.deepEqual(simulate(120), simulate(30));
});
