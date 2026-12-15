import { useEffect, useState } from "react";

// Respect the system preference on load and when it changes. Explicit Play still works.
export function useMotionPause() {
  const [paused, setPaused] = useState(true);
  useEffect(() => {
    const media = matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => setPaused(media.matches);
    sync();
    media.addEventListener("change", sync);
    return () => media.removeEventListener("change", sync);
  }, []);
  return [paused, setPaused] as const;
}
