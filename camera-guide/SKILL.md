---
name: eclipse-camera
description: Plan, frame, preview, and hand off camera shots for Roblox animations in Eclipse Animator. Use for camera views, FOV, camera keyframes, cutscenes, and framing a rig animation.
---

# Eclipse Animator camera

Identify the deliverable first: an editor composition, a moving shot in an Eclipse project, or a camera that plays in a Roblox experience. A shot brief can stand on its own. Use the relevant reference for execution.

- [Eclipse workflow](references/eclipse-workflow.md) — camera view, grid, FOV, timeline verification, and export checks. In MCP call `camera_guide` with topic `eclipse-workflow`.
- [Shot design](references/shot-design.md) — composition, motion, cuts, and syncing camera beats with the rig. In MCP use topic `shot-design`.
- [Combat](references/combat.md) — fights: cameras that travel with a rig, cuts on the swing, kicks on contact, slow-motion arcs. In MCP use topic `combat`.
- [Roblox runtime](references/runtime.md) — sync clips and restore player control with [CutscenePlayer.luau](../examples/CutscenePlayer.luau). In MCP use topic `runtime`.

Express timing in seconds and convert to frames using the project's actual FPS and starting frame. For an existing clip, use `get_animation` to find marker times and `preview_animation` with `at` to inspect the rig pose. For a multiplace session, carry the chosen `studio` and `rig_id` through those calls.

For a cutscene the user should watch in Studio, put the shots in a scene: `save_scene` takes camera keys (eye or `eye_at`, look or `look_at`, FOV, roll, handheld, ease, cut) next to the cast and props, and `preview_scene` plays them in the viewport. See `cinematic_guide` topic `scene`. Eclipse's own camera tracks are still edited and previewed in Eclipse. Use a shot brief with time, subject/aim, camera move, framing or FOV, and a check for each beat. Mark editor or runtime steps as verified only after observing them in the intended destination.
