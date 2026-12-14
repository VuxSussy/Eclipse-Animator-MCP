# Build the impact

In a scene, the `Flash`, `Impact`, `Grade` and `Shake` events and the `time` rates give hit-stop, flash frames, a black-and-white insert, shake and slow motion that play in the Studio viewport; the Eclipse techniques below are for polish inside Eclipse. Start with the contact marker and the two poses. Pick one main accent so the audience can see what hit. Use the same contact time for the pose, effect, and cut, then step through the next few frames to check how it clears.

| Technique | How to build it |
|---|---|
| Hit-stop | Hold the contact pose on **both rigs** for 3–8 frames at the project's FPS. Keep the poses fixed through the hold with matching keys and check the span for drift. Resume motion on the same frame for both. Use the R6 kit's hit timing as a starting point. See [R6 combat](../../r6-guide/references/combat.md) and [Weight and feel](../../r6-guide/references/weight-and-feel.md). |
| White or colored flash | Put a **1–2 frame** flash at contact. In Eclipse, use **EFFECTS → Impact Frames** for a white insert or **EFFECTS → Screen Cover** for a solid color. Set a sharp start and end. |
| Black and white or inverse insert | In Studio, add a `ColorCorrectionEffect` under Lighting or the camera. Add `Saturation`, `Contrast`, and `TintColor` as tracks with **ITEM → Add Properties...**. Use saturation −1 for black and white, and key the original values back when the shot returns to color. For an inverse-looking image, use **EFFECTS → Impact Frames** with an original silhouette insert, such as white outlines on black. The built-in **Inverse** is an image preset. |
| Screen cover | **EFFECTS → Screen Cover** has a solid cover (labeled **Normal**) and the patterned **Angular Wind** and **Diagonal Wind** covers. Use a short cover for a flash, a black cut, or a streak across the screen. |
| Camera shake | Add **EFFECTS → Camera Shake** to the active camera at the hit. Start with a short, small pulse and check that the contact point stays readable. |
| Speed lines or rush | Point lines along a dash or arrange them outward from a hit. Try the **Horizontal rush**, **Vertical rush**, or **Suspense** presets from Eclipse's effect catalog. Keep the lines away from the contact silhouette. |
| Ring or shockwave | Place a ring at the hit point. Grow it outward and fade it as it expands. Eclipse has a **Ring** template, a **Shock pulse** preset, and mesh asset folders named **Impacts** and **Spiraling Impacts**. For the exact clicks to insert catalog items, templates, or meshes, check in your installed version. |
| Smear and afterimage | Try **EFFECTS → Smear Frame** for a stretched trace on the fastest swing frames and **EFFECTS → Afterimage** for fading traces of the rig on a dash. End both by the time the pose needs to read clearly. |
| Dust or debris | Put a dust burst or short mesh cloud at the landing point. In Studio use `list_vfx` and `add_vfx_cues` for a rig-attached burst. Use an Eclipse effect at a fixed point if the dust should stay on the ground as the rig moves away. |
| Letterbox | Use **EFFECTS → Letterbox** on the shot camera. Check that the bars leave enough room for the feet, weapon, and contact point. |

Scrub the effect at the contact frame and play the exchange at normal speed. For game playback, start with a short **FILE → Module Exporter → EXPORT CUTSCENE** test. The exporter has a letterbox playback component. Check what the package actually plays in the destination, including camera, cuts, grading, screen effects, and timing. See the [Eclipse VFX workflow](../../vfx-guide/references/eclipse-workflow.md) for the handoff.

## Impact frames in a live game

Use the `Impact` event in [CutscenePlayer.luau](../../examples/CutscenePlayer.luau). Give it about **0.1 s** total. Start with a dark world and white-filled characters, then flip to a light world and dark-filled characters.

- Parent the `ColorCorrectionEffect` to `Workspace.CurrentCamera`. It also works under `Lighting`. Check whether the grade changes the sky in your place. If the sky stays bright during the dark step, frame it behind a dark backdrop. [Roblox ColorCorrectionEffect](https://create.roblox.com/docs/reference/engine/classes/ColorCorrectionEffect)
- Use `Highlight` for each character fill. Use **8 or fewer** per impact. Roblox renders at most **255** at once on a client. [Roblox Highlight](https://create.roblox.com/docs/reference/engine/classes/Highlight)
- Limit flashes and impact frames to **2 per second** combined. Skip shake, flash, and impact when `GuiService.ReducedMotionEnabled` is on. [Roblox accessibility guidelines](https://create.roblox.com/docs/production/publishing/accessibility)
