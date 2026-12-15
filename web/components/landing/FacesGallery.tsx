"use client";
import { useRef, useState } from "react";
import { ArrowLeft, ArrowRight, Maximize2, Pause, Play, X } from "lucide-react";
import { FacePreview, PREVIEWS } from "./FacePreview";
import { useMotionPause } from "./useMotionPause";
import styles from "./FacesGallery.module.css";

export function FacesGallery() {
  const viewer = useRef<HTMLDialogElement>(null);
  const [selected, select] = useState<number | null>(null);
  const [paused, setPaused] = useState(false);
  const [holdGrid, setHoldGrid] = useMotionPause();
  const current = selected == null ? null : PREVIEWS[selected];
  function move(by: number) {
    select(i => ((i ?? 0) + PREVIEWS.length + by) % PREVIEWS.length);
    setPaused(false);
  }
  return (
    <div className={styles.gallery}>
      <button type="button" className={styles.motion} onClick={() => setHoldGrid(!holdGrid)}>
        {holdGrid ? <Play size={14} /> : <Pause size={14} />}
        {holdGrid ? "Play previews" : "Pause previews"}
      </button>
      <ul className={styles.grid}>
        {PREVIEWS.map((face, index) => (
          <li key={face.id}>
            <button type="button" className={styles.screen} aria-label={"Preview " + face.name}
              aria-haspopup="dialog" onClick={() => {
                select(index);
                setPaused(false);
                viewer.current?.showModal();
              }}>
              <FacePreview face={face.id} className={styles.canvas} paused={!!current || holdGrid} />
              <span><Maximize2 size={15} /></span>
            </button>
            <h3>{face.name}{face.id === "bounce" && <span>Default</span>}</h3>
            <p>{face.summary}</p>
          </li>
        ))}
      </ul>
      <dialog ref={viewer} className={styles.viewer} aria-label="Face previews"
        onClose={() => select(null)}
        onClick={e => { if (e.target === e.currentTarget) viewer.current?.close(); }}
        onKeyDown={e => {
          if (e.key === "ArrowLeft") move(-1);
          if (e.key === "ArrowRight") move(1);
        }}>
        {current && <div className={styles.inner}>
          <div className={styles.toolbar}>
            <span aria-live="polite">{current.name}</span>
            <button aria-label="Previous face" onClick={() => move(-1)}><ArrowLeft /></button>
            <button aria-label={paused ? "Play face" : "Pause face"} onClick={() => setPaused(b => !b)}>
              {paused ? <Play /> : <Pause />}
            </button>
            <button aria-label="Next face" onClick={() => move(1)}><ArrowRight /></button>
            <button aria-label="Close face preview" onClick={() => viewer.current?.close()}><X /></button>
          </div>
          <FacePreview key={current.id} face={current.id} className={styles.preview} paused={paused} />
          <p>{current.summary}</p>
        </div>}
      </dialog>
    </div>
  );
}
