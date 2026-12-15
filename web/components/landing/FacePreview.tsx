"use client";

import { useEffect, useRef } from "react";

export const PREVIEWS = [
  { id: "bounce", name: "Bounce", summary: "Logos bounce across curved glass, trailing light like the phosphor on an old CRT." },
  { id: "koi", name: "Koi", summary: "Each agent swims through the pond. A new step sends ripples across the water." },
  { id: "orbit", name: "Orbit", summary: "Each agent follows its own orbit, slipping behind a gas giant and back into view." },
  { id: "night-shift", name: "Night Shift", summary: "Every lit window holds a session. When the work ends, the blind slides down." },
  { id: "embers", name: "Embers", summary: "Each new agent stokes the campfire. Watch it die down as work winds down." },
  { id: "desk", name: "Desk", summary: "Each session gets a terminal on the same monitor. Follow the work line by line." },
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
    let visible = false;
    const sync = () => {
      if (visible && !document.hidden) {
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
    document.addEventListener("visibilitychange", sync);
    return () => {
      observer.disconnect();
      document.removeEventListener("visibilitychange", sync);
      video.pause();
    };
  }, [paused]);

  return (
    <video ref={ref} className={className} width="832" height="520" muted loop playsInline preload="none"
      poster={`/faces/${face}.jpg`} src={`/faces/${face}.mp4`} aria-hidden="true" />
  );
}
