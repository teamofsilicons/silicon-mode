"use client";

import { useEffect, useRef } from "react";

export const PREVIEWS = [
  { id: "koi", name: "Koi", summary: "Each agent swims through the pond. A new step sends ripples across the water." },
  { id: "embers", name: "Embers", summary: "The campfire burns brighter as more agents get to work." },
  { id: "night-shift", name: "Night Shift", summary: "Each window lights up with a session. The blind comes down when it finishes." },
  { id: "bounce", name: "Bounce", summary: "Agent logos ricochet across curved glass, leaving a fading trail of light." },
  { id: "desk", name: "Desk", summary: "Each session has a terminal on the same monitor. Watch the latest work roll by." },
  { id: "orbit", name: "Orbit", summary: "Each agent follows its own path around a gas giant, slipping out of sight on the far side." },
] as const;

// The Mac renderer records simulated sessions. Only visible previews need a video decoder.
export function FacePreview({ face, className, paused = false }: {
  face: (typeof PREVIEWS)[number]["id"];
  className: string;
  paused?: boolean;
}) {
  const ref = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    const video = ref.current;
    if (!video || paused) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    let visible = false;
    const sync = () => {
      if (visible && !document.hidden && !reduced.matches) {
        // The poster remains visible if the browser blocks autoplay.
        void video.play().catch(() => {});
      } else {
        video.pause();
      }
    };
    const observer = new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      sync();
    });
    observer.observe(video);
    reduced.addEventListener("change", sync);
    document.addEventListener("visibilitychange", sync);
    return () => {
      observer.disconnect();
      reduced.removeEventListener("change", sync);
      document.removeEventListener("visibilitychange", sync);
      video.pause();
    };
  }, [paused]);

  return (
    <video ref={ref} className={className} width="832" height="520" muted loop playsInline preload="none"
      poster={`/faces/${face}.jpg`} src={`/faces/${face}.mp4`} aria-hidden="true" />
  );
}
