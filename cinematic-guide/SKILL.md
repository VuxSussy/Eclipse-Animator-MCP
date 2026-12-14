---
name: eclipse-fight-cinematic
description: Make a Roblox cinematic that the user watches live in Roblox Studio — a fight scene, a sports moment (a shot on goal, a save, a dunk), action between characters and props, a dramatic (kịch tính) beat, or a story/dialogue cutscene. Builds one clip per rig, then one scene with rig travel, props, camera shots and screen cues, played in the Studio viewport. Also covers recreating the feel of a reference video, impact frames and hit-stop.
---

# Cinematics in Eclipse Animator

The deliverable is a **scene the user watches in the Studio viewport**: every rig on one clock, rigs that travel, props that fly, camera shots with cuts, screen cues and VFX. The user can replay it from the Eclipse Animator MCP plugin widget without you. Do not render a video unless the user asks for one ([Render a video](references/render.md)).

Start with one 5–8 second moment between two original characters, or a character and a prop. Cutting rhythm matters more than how much the characters move. A quiet look or a wide pause makes the next fast burst feel faster. Give each beat one clear contact the viewer can see: a fist on a guard, a foot on a ball, a hand on a door.

For a story or dialogue cutscene, use [Story and dialogue scenes](references/story.md) or call `cinematic_guide` with topic `story`. Borrow timing and framing from references; invent the characters and moves.

## Make the scene

1. **Break down the reference, if there is one.** Mark the cuts, contact frames and pauses. [Breakdown](references/breakdown.md) · topic `breakdown`
2. **Write a beat sheet in seconds.** One row per beat: each rig's action, where each rig and prop is, the shot and any cue. Pick one shared scene time for every contact. [Beats](references/beats.md) · topic `beats`
3. **Set the stage.** `list_rigs` finds the cast. If the place lacks a rig, prop or set piece the user asked for, build a simple one. Place rigs by their HumanoidRootPart, not the model pivot (see [Scene](references/scene.md)). Leave existing objects such as the SpawnLocation alone; move your set beside them.
4. **Build one clip per rig, in place.** Clips hold the body only; travel goes in the scene. For R6 read `r6_guide`, study a similar move, build with `save_r6_animation` and put the shared contact marker (`Hit`, `Kick`, `Save`) in every clip at the same time. Keep `weight` at `"none"` for scene clips: other weights stretch the timing and move the markers. [Two rigs](references/two-rigs.md) · topic `two-rigs`
5. **Time the VFX** on the saved clips' markers with `list_vfx` and `add_vfx_cues`. See `vfx_guide` topic `timing`.
6. **Write the scene and save it** with `save_scene`: cast (rig + clip + path), props (path), camera keys, time rates for slow motion, screen events. Fix every error and read the warnings — a marker mismatch means the contacts do not meet. [Scene](references/scene.md) · topic `scene`
7. **Check contacts, then show the user.** `preview_scene` with `at` set to each contact time holds the whole scene on that frame: check the limb or prop meets its target from the shot's camera. Then `preview_scene` without `at` to play it at speed, and tell the user to watch the viewport. Ask what to change; edit and `save_scene` with `overwrite: true`.
8. **Hand off.** Tell the user the scene name and that the plugin widget's Scenes row replays it. For polish in Eclipse (hand-tuned camera tracks, impact frame art), give the beat sheet with times. For a game, see camera guide topic `runtime` and [Impact](references/impact.md). A video only on request: [Render](references/render.md).

## Checklist

- [ ] Every contact happens at one scene time on all rigs and props, and the limb or prop visibly meets its target.
- [ ] Hit-stop holds on every rig in the contact; travel resumes after it, not during it.
- [ ] One main accent per contact (flash, grade, shake or VFX), and at most two flashes or impacts in any second.
- [ ] Each shot frames the action it is for; no heads cut off, nothing blocking the subject, the 180° line kept or crossed on purpose.
- [ ] The scene played in the viewport at normal speed with no sliding feet, sinking rigs, popping or stray objects in frame.

Score each item **0** if it fails, **1** if it needs work, or **2** if it reads cleanly. Fix anything below 2 before handing off.
