import { Coffee, Fingerprint, Lock, Siren } from "lucide-react";
import { FacePreview } from "./FacePreview";
import { InView } from "./InView";
import styles from "./Steps.module.css";

export function Steps() {
  return (
    <div className={styles.grid}>
      <InView as="article" className={styles.card}>
        <div className={styles.art}>
          <TiltArt />
        </div>
        <span className={styles.num}>1</span>
        <h3>Tilt the lid or step away</h3>
        <p>While an agent works, tilt a supported MacBook below 75° or leave your Mac idle for three minutes. Choose either trigger or both in Settings.</p>
      </InView>

      <InView as="article" className={styles.card}>
        <div className={styles.art}>
          <CountdownArt />
        </div>
        <span className={styles.num}>2</span>
        <h3>Five seconds to change your mind</h3>
        <p>Cancel the countdown on screen. If it started while you were away, moving the pointer or pressing a key cancels it too.</p>
      </InView>

      <InView as="article" className={styles.card}>
        <div className={`${styles.art} ${styles.night}`}>
          <FacePreview face="embers" className={styles.mini} />
          <span className={styles.awake}>
            <Coffee size={12} strokeWidth={2} aria-hidden="true" /> Mac stays awake
          </span>
        </div>
        <span className={styles.num}>3</span>
        <h3>Your agents, as a face</h3>
        <p>See who’s working, read recent activity and answer questions as they come in.</p>
      </InView>

      <InView as="article" className={styles.card}>
        <div className={styles.art}>
          <PinArt />
        </div>
        <span className={styles.num}>4</span>
        <h3>PIN or Touch ID</h3>
        <p>After the first minute, use your six-digit PIN or Touch ID to exit. Set up a private recovery phrase in Settings in case you forget your PIN.</p>
      </InView>

      <InView as="article" className={`${styles.card} ${styles.panic}`}>
        <div className={`${styles.art} ${styles.panicArt}`}>
          <Siren size={26} strokeWidth={1.8} aria-hidden="true" />
        </div>
        <div>
          <h3>Close it further and it panics</h3>
          <p>If someone shuts the lid on running agents, the screen flashes and a sound plays — only on the way down, never when you open it again.</p>
        </div>
      </InView>
    </div>
  );
}

function TiltArt() {
  return (
    <svg viewBox="0 0 200 120" className={styles.tilt} aria-hidden="true">
      <path d="M60 96 L104 96 A44 44 0 0 0 71.4 53.5 Z" className={styles.zone} />
      <line x1="60" y1="96" x2="71.4" y2="53.5" className={styles.threshold} />
      <text x="76" y="50" className={styles.thresholdLabel}>75°</text>
      <line x1="40" y1="96" x2="168" y2="96" className={styles.baseLine} />
      <g className={styles.lidGroup}>
        <line x1="60" y1="96" x2="60" y2="22" className={styles.lidLine} />
        <circle cx="60" cy="22" r="4" className={styles.lidTip} />
      </g>
      <circle cx="60" cy="96" r="4.5" className={styles.hinge} />
    </svg>
  );
}

function CountdownArt() {
  return (
    <div className={styles.count}>
      <svg viewBox="0 0 100 100" aria-hidden="true">
        <circle cx="50" cy="50" r="40" className={styles.ringTrack} />
        <circle cx="50" cy="50" r="40" className={styles.ring} pathLength={100} />
      </svg>
      <span className={styles.countNums} aria-hidden="true">
        <span>5</span><span>4</span><span>3</span><span>2</span><span>1</span>
      </span>
      <span className={styles.dont}>Do not enter Silicon Mode</span>
    </div>
  );
}

function PinArt() {
  return (
    <div className={styles.pin}>
      <span className={styles.lock}>
        <Lock size={16} strokeWidth={2} aria-hidden="true" />
      </span>
      <span className={styles.dots} aria-hidden="true">
        {Array.from({ length: 6 }, (_, i) => <i key={i} style={{ animationDelay: `${0.25 + i * 0.22}s` }} />)}
      </span>
      <span className={styles.touch}>
        <Fingerprint size={14} strokeWidth={1.8} aria-hidden="true" /> or Touch ID
      </span>
    </div>
  );
}
