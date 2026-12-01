---
name: eclipse-camera
description: Plan, frame, preview, and hand off camera shots for Roblox animations in Eclipse Animator. Use for camera views, FOV, camera keyframes, cutscenes, and framing a rig animation.
---

# Eclipse Animator camera

Identify the deliverable first: an editor composition, a moving shot in an Eclipse project, or a camera that plays in a Roblox experience. A shot brief can stand on its own. Use the relevant reference for execution.

- [Eclipse workflow](references/eclipse-workflow.md) — camera view, grid, FOV, timeline verification, and export checks. In MCP call `camera_guide` with topic `eclipse-workflow`.
- [Shot design](references/shot-design.md) — composition, motion, cuts, and syncing camera beats with the rig. In MCP use topic `shot-design`.
- [Roblox runtime](references/runtime.md) — client camera ownership, synchronization, and restoring player control. In MCP use topic `runtime`.

Express timing in seconds and convert to frames using the project's actual FPS and starting frame. For an existing clip, use `get_animation` to find marker times and `preview_animation` with `at` to inspect the rig pose. For a multiplace session, carry the chosen `studio` and `rig_id` through those calls.

The MCP's animation tools work on rig poses and markers. Eclipse's camera tracks and their preview are edited in Eclipse. Use a shot brief with time, subject/aim, camera move, framing or FOV, and a check for each beat. Mark editor or runtime steps as verified only after observing them in the intended destination.
