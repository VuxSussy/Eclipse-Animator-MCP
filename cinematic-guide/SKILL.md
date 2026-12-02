---
name: eclipse-fight-cinematic
description: Make a Roblox fight scene, fight cinematic, cutscene battle, action short, or dramatic (kịch tính) animation. Use for anime-style fights, recreating the feel of a reference fight video, impact frames, and hit-stop.
---

# Fight cinematics in Eclipse Animator

Start with one 5–8 second exchange between two original characters. Cutting rhythm matters more than how much the characters move. A quiet look or a wide pause makes the next fast burst feel faster. Give each beat one clear impact the viewer can see.

Do the planning, clip work, and Studio previews for the user. Describe what you made and give them a short Eclipse checklist in their language. Borrow timing and framing from references and invent the characters and moves.

## Make the scene

1. **Break down the reference, if there is one.** Mark the cuts, contact frames, and pauses. Pick the techniques that suit the new scene. [Breakdown](references/breakdown.md) · `cinematic_guide` topic `breakdown`
2. **Write a beat sheet in seconds.** Give each beat an action for both characters, a shot, and any effects. Pick a shared time for each contact. Convert seconds to frames using the project's FPS and starting frame. [Beats](references/beats.md) · topic `beats`
3. **Build one clip per rig.** Use `list_rigs` to find both characters. For R6, read `r6_guide`, study a similar move with `study_animation`, and build with `save_r6_animation`. Use `import_r6_kit` for combat reference clips. For other rigs use `save_animation`. Put a marker at the same contact time in each clip. [Two rigs](references/two-rigs.md) · topic `two-rigs`
4. **Time the VFX.** Save the body clips first. Use `list_vfx` to find effects and `add_vfx_cues` to put them on the saved clips' contact markers. Try cue edits in a draft. See [VFX timing](../vfx-guide/references/timing.md) or `vfx_guide` topic `timing`.
5. **Check contact in Studio.** Call `preview_animation` once per rig with the same `at` in seconds. Check where the strike and reaction meet, then play each clip at speed. Save the chosen drafts with `save_animation_draft`.
6. **Finish the shots in Eclipse.** The user lines up both clips in Eclipse and adds the camera, cuts, impact frames, and color grade by hand. Give them the beat sheet with the times to use. Follow [Camera workflow](../camera-guide/references/eclipse-workflow.md), [Shot design](../camera-guide/references/shot-design.md), and [Impact](references/impact.md). In MCP use `camera_guide` and `cinematic_guide` topic `impact`.
7. **Check the output.** For a video, watch the recording at normal speed. For a Roblox cutscene, test a short Eclipse Module Exporter package in its player. If the game plays the clips itself, use a shared timeline for both rigs and the camera. Follow the [camera runtime](../camera-guide/references/runtime.md) and [VFX runtime](../vfx-guide/references/runtime.md) guides.

MCP builds and previews one rig per clip and can time effects to its markers. Check the two clips together, along with the camera and screen treatments, in Eclipse.

## Checklist

- [ ] Both rigs have the same contact time and the strike meets the target.
- [ ] The defender reacts on contact and both poses hold through any hit-stop.
- [ ] One main effect draws the eye to the hit and fades in time for the next beat.
- [ ] Cuts keep the action readable and the scene has room to breathe.
- [ ] The Eclipse preview and the intended recording or game playback have been checked.
