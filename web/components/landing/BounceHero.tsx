"use client";

import { useEffect, useRef, useState } from "react";
import { ArrowDownToLine, Maximize, Minus, Pause, Play, Plus, Tag, X } from "lucide-react";
import { FILE, VERSION } from "@/lib/mac-release";
import { AGENTS, startScreen } from "./phosphor";
import { useMotionPause } from "./useMotionPause";
import styles from "./BounceHero.module.css";

function Screen({ count, paused, labels }: {count: number; paused: boolean; labels: boolean}) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const controls = useRef({ count, paused, labels });
  useEffect(() => {
    Object.assign(controls.current, { count, paused, labels });
    canvas.current?.dispatchEvent(new Event("previewchange"));
  }, [count, paused, labels]);
  useEffect(() => startScreen(canvas.current!, controls.current), []);
  return (
    <div className={styles.glass}>
      <canvas ref={canvas} className={styles.canvas} role="img"
        aria-label={"Bounce preview with local time and sample agents " +
          AGENTS.slice(0, count).map(a => a.name + (labels ? " (" + a.task + ")" : "")).join(", ")} />
    </div>
  );
}

export function BounceHero() {
  const [count, setCount] = useState(4);
  const [labels, setLabels] = useState(false);
  const [paused, setPaused] = useMotionPause();
  const [expanded, setExpanded] = useState(false);
  const modal = useRef<HTMLDialogElement>(null);

  function open() {
    setExpanded(true);
    modal.current?.showModal();
  }

  function bar(large: boolean) {
    const toggle = paused ? "Play animation" : "Pause animation";
    const tags = labels ? "Hide session titles" : "Show session titles";
    return (
      <div className={styles.controls} role="group" aria-label="Bounce preview controls">
        <div className={styles.caption}>
          <span className={styles.lamp} data-paused={paused} />
          Bounce <span className={styles.muted}>Live preview</span>
        </div>
        <div className={styles.buttons}>
          <button aria-label="Remove agent" title="Remove agent" disabled={count <= 1}
            onClick={() => setCount(n => n - 1)}><Minus size={15} /></button>
          <output aria-live="polite">{count} {count === 1 ? "agent" : "agents"}</output>
          <button aria-label="Add agent" title="Add agent" disabled={count >= AGENTS.length}
            onClick={() => setCount(n => n + 1)}><Plus size={15} /></button>
          <span className={styles.divider} />
          <button aria-label={tags} title={tags} aria-pressed={labels}
            onClick={() => setLabels(b => !b)}><Tag size={15} /></button>
          <button aria-label={toggle} title={toggle} onClick={() => setPaused(b => !b)}>
            {paused ? <Play size={16} fill="currentColor" /> : <Pause size={16} fill="currentColor" />}
          </button>
          {large && <button aria-label="Close fullscreen preview" title="Close (Esc)" onClick={() => modal.current?.close()}>
            <X size={18} />
          </button>}
        </div>
      </div>
    );
  }

  return (
    <section className={styles.hero} aria-labelledby="hero-title">
      <div className={"page " + styles.stage}>
        <div className={styles.copy}>
          <h1 id="hero-title">A screensaver for your AI agents.</h1>
          <p>Step away while your agents work. Silicon Mode keeps your Mac awake, shows live progress, and lets you answer questions from your phone.</p>
          <div className={styles.links}>
            <a href={FILE} download title={"Silicon Mode " + VERSION + " for macOS 26 or later"}>
              <ArrowDownToLine size={16} /> Download for Mac
            </a>
            <button onClick={open} aria-haspopup="dialog"><Maximize size={15} /> Preview fullscreen</button>
          </div>
        </div>
        <Screen count={count} paused={paused || expanded} labels={labels} />
        {bar(false)}
      </div>
      <dialog ref={modal} aria-label="Fullscreen Bounce preview" className={styles.full}
        onClose={() => setExpanded(false)}>
        {expanded && <>
          <Screen count={count} paused={paused} labels={labels} />
          {bar(true)}
        </>}
      </dialog>
    </section>
  );
}
