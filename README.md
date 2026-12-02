<p align="center"><img src="docs/brand/banner.png" width="100%" alt="Eclipse Animator MCP: describe a move, get a Roblox animation"></p>

# Eclipse Animator MCP

Describe a move, get a Roblox animation. This MCP server lets an AI agent create, enhance and import animations in the open Roblox Studio place.

<p align="center">
  <img src="docs/showcase/phoenix-soar.gif" width="49%" alt="A phoenix bone rig flapping once and gliding, animated through the MCP server">
  <img src="docs/showcase/hero-stretch.gif" width="49%" alt="An R6 character stretching, built with the R6 kit">
</p>

```
AI agent ──stdio──> server.js ──HTTP 127.0.0.1:44755──> Studio plugin ──> Workspace.<Rig>.AnimSaves
                       │
                       └── video_pose.py (MediaPipe) for video import
```

This repo does **not** include Eclipse Animator or any of its code. You need your own licensed copy of the plugin.

> [!NOTE]
> This is a helper that makes animating faster and easier. It does not fully replace animating by hand. Use it to block out a prototype quickly, then open the clip in Eclipse Animator and refine the timing, poses and details yourself.

## Showcase

These results come from one AI chat in one Studio session. The agent used this server's tools on two rigs: a phoenix with a 13-bone skinned mesh, and an R6 character standing in a corridor. Each frame is the Studio viewport, posed by `preview_animation` with `at`.

### Phoenix: a bone rig keyed by name

<p align="center"><img src="docs/showcase/phoenix-soar-glide.jpg" width="80%" alt="The phoenix gliding with its wings spread"></p>

`list_rigs` found the phoenix's 13 bones (Root, Body, Neck, Head, Tail1-3, Wing1-3 left and right). Before posing, the agent read the clip that came with the model (`PhoenixFly`) with `get_animation` to learn the bone axes: on the wings, X drives the flap and Z the spread, and the right wing mirrors the left.

| Step | Tool | Result |
|------|------|--------|
| New clip **Phoenix Soar** | `save_animation` | 5 key poses (wings up, downstroke, glide, glide, wings up), 2 s loop. The downstroke eases out fast, the glide holds, and the tail and neck counter the body |
| Thin the imported flap | `optimize_animation` | `PhoenixFly`: 41 keyframes and 574 pose keys became 21 and 68 (88% fewer pose keys), within 2° and 0.025 studs |
| Push the flap further | `enhance_animation` | `PhoenixFly Enhanced`: stronger poses and ease-in-out, ready to compare with the original |

### R6 character: the R6 kit

<p align="center"><img src="docs/showcase/hero-stretch-peak.jpg" width="80%" alt="The R6 character at the top of the stretch"></p>

| Step | Tool | Result |
|------|------|--------|
| Read an existing walk | `study_animation` | 7.2 s, 83 keyframes, 14 `Footstep` and 5 `Cut` markers, 19 studs of travel, leg slides up to 0.33 studs |
| Check the reference kit on this body | `import_r6_kit` | 24 clips audited against the character's part sizes. `Idle` passed and was imported. The other 23 were skipped because a thigh sinks into the torso |
| New clip **Big Stretch** | `save_r6_animation` | 6 key poses written as named angles (lean, nod, raise, spread) on grounded, pelvis-hung legs. Baked to 83 keyframes and 2.87 s with medium weight. The audit was clean on the first save: arms slide 0.20 studs (budget 1.0), legs 0.17 (budget 1.5) |

### Camera: moving shots on an Eclipse camera rig

An Eclipse camera rig is a small Motor6D rig (`CamPart`, `CamTarget`, `FovPart`…), so `list_rigs` sees it and `save_animation` can key its `CamPart`. The agent planned each shot with `camera_guide` (subject, move, framing, FOV), turned the path into `CamPart` keys, and previewed the camera and the subject together at the same time. The left GIF is what the camera sees. The right GIF is a wide view of the same moment, with a yellow box standing in for the camera.

| What the camera sees | Where the camera is |
|:---:|:---:|
| <img src="docs/showcase/phoenix-camera-view.gif" width="100%" alt="Camera view orbiting the phoenix"> | <img src="docs/showcase/phoenix-camera-path.gif" width="100%" alt="Wide view of the camera orbiting the phoenix"> |
| **Orbit:** 4 s, 200° around the phoenix while it plays *Phoenix Soar*. The camera closes from 24 to 18 studs and sinks from 9 studs above to eye level. 17 keys, FOV 45 | |
| <img src="docs/showcase/hero-camera-view.gif" width="100%" alt="Camera pushing in on the R6 character during the stretch"> | <img src="docs/showcase/hero-camera-path.gif" width="100%" alt="Wide view of the camera pushing in on the R6 character"> |
| **Push-in:** 2.9 s, timed to *Big Stretch*. A 60° arc from a high wide shot to a low medium shot, 10.5 to 6 studs. 13 keys, FOV 40 | |

### Try it

- *"Make the phoenix do one slow, heavy flap and then glide. Loop it."*
- *"Thin out the PhoenixFly keyframes but keep how it looks."*
- *"My R6 guy just finished work. Make him stretch and let his arms drop."*
- *"Orbit the camera around the phoenix while it flies, and end at eye level."*
- *"Push the camera in on my character during the stretch."*

## What it can do

| Tool | What it does |
|------|--------------|
| `list_studio_sessions` | Connected Studio windows, place names and session IDs |
| `list_rigs` | Rigs in Workspace, their IDs, animatable parts and saved animations |
| `get_animation` / `save_animation` | Read or write keyframes with names, markers and pose weights |
| `optimize_animation` | Thin dense linear keys per joint and report the keyframe and pose counts |
| `preview_animation` / `save_animation_draft` | Compare a draft with the saved clip in the viewport, then save the draft you choose |
| `enhance_animation` | Stronger poses, ease-in-out, overshoot-and-settle on big moves, seamless loops, speed. Saves as `<name> Enhanced` |
| `import_animation_pack` | Put a Roblox animation pack (Ninja, Robot, Stylish… or any bundle/animation ID/link) on a rig. R15 packs are adapted to R6 and custom rigs automatically |
| `video_to_animation` | Turn a video of a person into an animation on the rig (MediaPipe body tracking) |
| `camera_guide` | Eclipse camera preview, framing and FOV, shot timing, and Roblox runtime handoff |
| `vfx_guide` | Find, time, preview and play effects in a Roblox game |
| `cinematic_guide` | Plan a fight, line up hits on two rigs, and time cuts and effects |
| `list_vfx` | Find effects in the place and see their paths, settings and rig parts |
| `add_vfx_cues` | Attach effects to a rig and time them to a saved clip or draft |

### Camera skills

Use the **Plan an Eclipse camera shot** MCP prompt or call `camera_guide` with `overview`, `eclipse-workflow`, `shot-design`, or `runtime`. Each topic is also available as a `camera-guide://` resource. The [camera skill](camera-guide/SKILL.md) links the editor, shot design and runtime references.

Edit camera tracks in Eclipse Animator. Use MCP rig previews and saved markers to identify the frames you want to compose around.

### VFX

Use the **Add VFX to an animation** prompt or start with `vfx_guide`. Find an effect with `list_vfx`, then give `add_vfx_cues` its path, a rig part or bone, and a time or marker name. It adds `VFX` markers to the clip and lets you undo the edit in Studio. Use a different label when two effects on the same rig need their own attachments or settings.

Use `draft:true` to try the change before saving. `preview_animation` plays particles, beams and trails. Use `at` to hold a pose and see recent particles frozen with it. In your game, keep the cue attachments on the character and play the uploaded clip with the [VFX example](examples/VfxCues.client.luau).

### Fight cinematics

Use the **Make a fight cinematic** prompt or start with `cinematic_guide`. Share a fight idea and a video reference if you have one. The MCP can plan the beats, build one clip for each character, and preview each rig and its effects at the hit. Use the beat sheet to line up both clips and add camera cuts, impact frames, and color in Eclipse.

The [fight cinematic skill](cinematic-guide/SKILL.md) links to the breakdown, beats, impact, and two-rig guides. Each topic is also available as a `cinematic-guide://` resource.

### R6 animation kit

For six-part R6 rigs (`list_rigs` marks them `r6: true`) the server bundles [Ultimate R6 Animation Design](https://github.com/VuxSussy/ultimate-r6-animation-design): poses as named angles plus short limb slides (no IK), in-betweens on a smooth curve through the keys, and weighted timing (slow wind-up, fast strike, slow recovery) so moves hit with force instead of gliding. Every clip is audited before it is saved.

| Tool | What it does |
|------|--------------|
| `r6_guide` | The R6 design guide (posing, timing and weight, combat, R15 → R6...), also served as `r6-guide://` resources |
| `save_r6_animation` | Build an R6 animation from key poses, audit it (pops, hit timing, body commitment, slide budgets, crossed legs, floor contact, thighs in the torso) and save it |
| `study_animation` | Measure a saved animation to imitate it, and get its key poses back for `save_r6_animation` |
| `smooth_r6_animation` | Rebuild a stiff or floaty R6 animation on the kit's curve and weight, saved as `<name> Smooth` |
| `import_r6_kit` | 24 R6 reference clips. Reports the full audit and imports passing clips by default. |

The full R6 audit includes thigh and torso clearance using the target rig's part sizes. On default R6 geometry, `Idle` currently passes and the other reference clips are flagged. To inspect a flagged clip, request one `names` entry with `draft: true`. Use `allow_audit_warnings: true` to save flagged clips for manual cleanup. To inspect an audit finding, pass its frame divided by 60 as `at` when previewing.

The kit's Luau modules live in `plugin/R6` (they run inside the Studio plugin) and its guide in `r6-guide`. `npm run sync-r6` updates both from GitHub.

Ready-made prompts (Claude's `/` or **+** menu): **Make an animation**, **Enhance an animation**, **Animation from a video**, **Use an animation pack**.

In Studio, **Plugins → AI Status** shows the MCP connection, place, Studio session ID and a scrollable list of recent commands and errors.

## Setup

Double-click `install.command` (macOS) or `install.bat` (Windows). This runs `npm install` and `node setup.js`, which:

1. installs the Studio plugin (`EclipseAnimatorMCP.rbxmx` in your Studio plugins folder),
2. adds the server to Claude Desktop (backs up `claude_desktop_config.json` first) and to Claude Code if it's installed,
3. prepares video import if `uv` and `ffmpeg` are installed (`brew install uv ffmpeg` / `winget install astral-sh.uv Gyan.FFmpeg`).

Then restart Studio and Claude, and click **Allow** when the plugin asks about HTTP requests.

`ECLIPSE_MCP_PORT` changes the port (also set the plugin setting `EclipseMCPPort`). Several Claude windows can run the server at once: the first one owns the port and the others relay through it.

When updating, rerun the installer to rebuild the Studio plugin alongside the server, then restart both apps. With several Studio windows open, pass the `studio` ID from `list_studio_sessions`. Match the ID prefix and place shown in **AI Status**. Use the `rig_id` from `list_rigs` when rigs share a name.

## Preview and save

1. Set `draft: true` on `save_animation`, `save_r6_animation`, `enhance_animation` or `smooth_r6_animation`. Each rig holds one draft until you save it, build a replacement, or close Studio.
2. Call `preview_animation` with the returned `draft_id`, then call it with the saved clip's `name` to compare. Use `at` in seconds to hold a pose.
3. Call `save_animation_draft` with the `draft_id` and optionally a different `name`. Existing animation names require `overwrite: true`. Overwrite replaces matches in `AnimSaves`. A same-named clip stored elsewhere is shadowed by the new clip.

Pack imports report saved, skipped, and failed items. Studio checks whether the MCP call is still active before each save. Ctrl+Z in Studio can revert a completed save.

## Reduce dense keyframes

Use `optimize_animation` on a saved Roblox KeyframeSequence. The default copy is named `<name> Optimized`. Pass `draft: true` to compare it with the original before saving. The tool samples the original movement between keys and retains keys where a simplified curve would deviate by more than the requested tolerance (default 2° and 0.025 studs in local joint space). Marker frames, named frames, endpoints, and eased transitions are protected.

Use `optimize: {}` with `save_animation` to thin sampled input. Video import applies the same defaults automatically. Use `optimize: false` on video import to keep every sample. For an open Eclipse project with private camera or timeline data, export a standard Roblox KeyframeSequence and apply the tool to the exported rig clip.

## Poses

A pose is `{ pos: [x,y,z], rot: [x,y,z] /* degrees, XYZ */, easing, direction }`, keyed by part name:

```json
{
  "rig": "Workspace.R6", "name": "Wave", "loop": true,
  "keyframes": [
    { "time": 0,   "poses": { "Right Arm": { "rot": [0, 0, 0] } } },
    { "time": 0.5, "name": "Peak", "markers": [{ "name": "Wave" }], "poses": { "Right Arm": { "rot": [0, 0, 120], "easing": "Cubic", "direction": "Out" } } }
  ]
}
```

## How retargeting works

Video frames and animation packs are both turned into 3D body points (shoulders, elbows, wrists, hips, knees, ankles, ears, nose…). The plugin then solves each joint of the target rig, parents first, so each limb points where the body points say, and saves the result as a `KeyframeSequence`. Measured on Roblox's Robot pack (R15 → R6): average limb error ≤ 0.3°, worst 4°, including arms-overhead climbs.

## Limits

- Motor6D, AnimationConstraint and Bone rigs: R6, R15 (including Roblox's new joints), custom rigs and skinned creatures (wings, tails, spines). Video and pack import only fit humanoid bodies.
- Video and cross-rig pack imports are rotation only: no root motion, and limbs don't twist around their own axis.
- Video import is a solid first draft; polish it in Eclipse Animator. It works best with one person, whole body visible, steady camera.
- Enhanced poses are capped at ±175° per axis, since Roblox interpolates larger rotations the short way round.

## Test

```bash
npm test
```

Runs the enhancer tests and real MCP clients against simulated Studio windows, including relay, session isolation and cancelled writes.

```bash
npm run test:r6
```

Runs the R6 modules and Studio handlers offline in [Lune](https://github.com/lune-org/lune) (`rokit install` gets it). The simulated Studio services exercise metadata, save conflicts, rollback, draft preview and rig selection.
