# Silicon Mode faces

The six scenes use Metal on macOS. The renderer builds the scenery from code and keeps intermediate surfaces in GPU memory. It ships without background images, video loops or model downloads. The app draws [provider vectors](../apps/mac/App/Resources/Logos/SOURCES.md), text and any personal avatars into a separate texture.

## What moves

| Face | Geometry and lighting | Response to an agent |
| --- | --- | --- |
| Koi | Water, stones, lily pads and maple leaves. A bending spine drives each fish and its fins. | A step sends out a ripple. Paused fish slow down. A leaf covers both fish and label. |
| Embers | A pixel landscape with layered mountains, a reflected sky, a tent, a pine forest and a live fire. | Working agents brighten the fire. A camper leaves a rolled sleeping bag on completion. |
| Night Shift | Rain falls past six workstations above the train line. Each monitor has a different animation, from a code editor to a rotating wireframe. | A title below each window identifies the session. A step brightens the display. Pausing changes the display and finishing lowers the blind. |
| Bounce | The whole video signal passes through a curved CRT with scan lines, an aperture grille, color fringing and a glass reflection. | Pucks bounce off each other and the screen edges. Faster movement leaves longer trails. The status light changes without affecting momentum. |
| Desk | A perspective camera casts rays against signed distance fields. The wood grain, ceramic glaze, keyboard, mouse, cloth pad and notebook are generated in Metal. | Each session gets a live terminal. Reflections cross the wallpaper and windows on the same monitor glass. |
| Orbit | A gas giant with rotating bands sits against a star field. The satellites have rocky, icy, volcanic or cloud-covered surfaces. | Each satellite follows its own elliptical path. The planet occludes the far side of the path, satellite and label together. |

## Rendering and controls

- Active sub-agents share their parent’s slot and log tab. Bounce tethers small pucks to the parent with damped springs. Desk and Night Shift split its screen. Koi adds small fish, Embers adds fireflies and Orbit adds moons. Each face draws up to four companions per session. The log tab shows the full count.
- [SceneRenderer.swift](../apps/mac/App/Sources/Faces/SceneRenderer.swift) caches the last two static surfaces on the GPU. Each view has its own state. Bounce alternates two video buffers of up to 2880 × 1800 pixels. The previous signal decays with elapsed time, separately for each color channel. The glass pass runs at the display resolution, so the mask and reflections stay sharp and never feed back into the signal.
- [SceneMotion.swift](../apps/mac/App/Sources/Faces/SceneMotion.swift) resolves the earliest wall or disc contact, applies an elastic impulse and advances through the rest of the frame. Orbit solves Kepler's equation and projects each ellipse at its own angle. A thin triangle strip uses those same parameters to draw the path.
- The pond uses a 3200 × 2000 surface, the skyline 3456 × 2160, the desk 3840 × 1920 and the dust field 2048 × 1280. Embers samples a 1024 × 512 pixel grid. The generated surfaces have fixed resolutions, including on a 6K display.
- [SceneWorld.swift](../apps/mac/App/Sources/Faces/SceneWorld.swift) tracks sessions by ID. A label has a single anchor on its subject. Overlaps and occlusion are intentional. The face shows up to six subjects plus a count of further sessions.
- Questions remain in the app's answer panel. Disable **Show recent activity** on Desk to replace log lines with an activity trace. Titles remain visible in the terminals.
- In **Silicon Face Studio**, turn on **Play demo** and **Tour** together to review all six scenes. The **More** menu controls Bounce speed, phosphor trails and scan lines, or Orbit tilt and paths. Press **⌘K** to hide the controls and click to restore them. The speaker enables the app's sound effects. Approvals and replies affect only the simulation.

## Reproduction

Run `xcodegen generate` inside `apps/mac`. Build the **SiliconMode** scheme for the app or **SiliconFaceStudio** for the independent viewer. The Mac app's headless harness accepts the following arguments.

```sh
--snapshot scene-motion
--snapshot scene-bounce-team /tmp/team.png 1280 800
--snapshot scene-orbit-busy /tmp/orbit.png 3008 1692 --time 4.5
--snapshot scene-benchmark 6016 3384 360
--snapshot scene-frames 2880 1800 420 koi 60
```

The motion checks cover wall contact, conservation of momentum and energy, separation during resizes, frame interval independence and orbital path alignment. The PNG path uses 2× scale and renders half a second of prior video to capture Bounce afterglow. The benchmark measures GPU command duration after four warm-up frames and times simulated session updates separately. These measurements exclude first-use setup and the window compositor. The last command emits raw BGRA frames on standard output for a video encoder.
