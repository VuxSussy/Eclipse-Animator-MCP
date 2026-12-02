---
name: eclipse-vfx
description: Use for adding, timing, previewing, or playing Roblox visual effects with Eclipse Animator or its MCP tools. Covers particle bursts, trails, impacts, dashes, and spell effects.
---

# Eclipse Animator VFX

Pick what the user needs.

- **An editable Eclipse project with VFX keys.** Use Eclipse’s built-in Effects tools and timeline. [Eclipse workflow](references/eclipse-workflow.md)
- **An effect timed to a saved clip through MCP.** Use the workflow below to mark the beat and preview it in Studio. [Timing](references/timing.md)
- **Effects in a running Roblox game.** Set up a client to play effects from the published animation’s markers, or test the Eclipse cutscene package with its player. [Runtime](references/runtime.md)

In MCP, use `vfx_guide` or read `vfx-guide://<topic>`. Topics are `overview`, `eclipse-workflow`, `timing`, and `runtime`.

## Time a cue in Studio

1. Use `list_rigs` to find the rig and clip. Carry the same Studio window and rig through the workflow.
2. Use `get_animation` to read the clip’s markers and times. Use `study_animation` on R6 to find beats such as contact and recovery.
3. Run `list_vfx` to find effects in the place. Give `add_vfx_cues` the effect path, target part or bone, and a marker or time in seconds. Set `draft: true`.
4. Run `preview_animation` to see cues fire in the viewport. Use `at` in seconds to freeze a moment and check the pose and placement. Play through the beat to judge the effect’s timing.
5. Once the timing reads, save the draft with `save_animation_draft`. For an Eclipse project, open the clip in Eclipse and polish its native VFX tracks there. MCP cues are `VFX` markers. Use the matching effect and time when placing Eclipse keys.
