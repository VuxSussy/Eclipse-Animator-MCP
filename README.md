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

An Eclipse camera rig is a small Motor6D rig (`CamPart`, `CamTarget`, `FovPart`…), so `list_rigs` sees it and `save_animation` can key its `CamPart`. The agent used `guide({ name: "camera" })` to plan the subject, move, framing and FOV for each shot. It turned the path into `CamPart` keys and previewed the camera and the subject together. The left GIF is what the camera sees. The right GIF is a wide view of the same moment, with a yellow box standing in for the camera.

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
| `list_rigs` | Rigs in Workspace, their IDs, type (`R6`, `R15` or `custom`) and saved animations. Custom rigs include their parts. Pass `rig` to see the parts on a standard R6 or R15 rig |
| `get_animation` / `save_animation` | Read or write keyframes with names, markers and pose weights. Reads drop default values and round pose numbers |
| `edit_animation` | Change a saved clip with a short list of edits |
| `optimize_animation` | Thin dense linear keys per joint and report the keyframe and pose counts |
| `preview_animation` / `save_animation_draft` | Compare a draft with the saved clip in the viewport, then save the draft you choose |
| `enhance_animation` | Stronger poses, ease-in-out, overshoot-and-settle on big moves, seamless loops, speed. Saves as `<name> Enhanced` |
| `import_animation_pack` | Put a Roblox animation pack (Ninja, Robot, Stylish… or any bundle/animation ID/link) on a rig. R15 packs are adapted to R6 and custom rigs automatically |
| `video_to_animation` | Turn a video of a person into an animation on the rig (MediaPipe body tracking) |
| `guide` | R6 poses and timing, camera shots, VFX cues, and planning cinematics across rigs and props |
| `save_scene` / `preview_scene` / `stop_scene` | Put rigs, their travel, props, camera shots and screen cues on one clock and play the whole scene in the Studio viewport |
| `list_scenes` / `get_scene` | Find and read saved scenes |
| `list_vfx` | Find effects in the place and see their paths, settings and rig parts |
| `add_vfx_cues` | Attach effects to a rig and time them to a saved clip or draft |

For `get_animation`, pass `parts` as a list of part names, or `from` and `to` in seconds, to narrow the result. The default `detail: "auto"` summarizes results with more than 40 keyframes. Use `detail: "full"` to read all matching keys or `detail: "summary"` for key counts, pose ranges and markers.

Call `guide` with `name` set to `"r6"`, `"camera"`, `"vfx"` or `"cinematic"`. The R6 guide opens the short [quick page](r6-guide/quick.md) by default. The others open `overview`. Pass `topic` to open a specific page and `section` to get just the section under a matching heading. The `r6-guide://`, `camera-guide://`, `vfx-guide://` and `cinematic-guide://` resources still work, including `r6-guide://quick`.

### Lower AI usage

- Rig lists skip standard R6 and R15 part names. Animation reads drop default pose values.
- Saves can play in the Studio viewport in the same call.
- Use `edit_animation` for small changes, or reuse R6 keys with `base`. Send only what changes.
- Open a short guide page with `topic` or ask for one heading with `section`.
- Long clips return a summary by default. Ask for the parts and time range you need when checking poses.

### Camera skills

Use the **Plan an Eclipse camera shot** MCP prompt or call `guide({ name: "camera" })`. Choose `overview`, `eclipse-workflow`, `shot-design` or `runtime` for `topic`. The [camera skill](camera-guide/SKILL.md) links the editor, shot design and runtime references.

Edit camera tracks in Eclipse Animator. Use MCP rig previews and saved markers to identify the frames you want to compose around.

### VFX

Use the **Add VFX to an animation** prompt or start with `guide({ name: "vfx" })`. Find an effect with `list_vfx`, then give `add_vfx_cues` its path, a rig part or bone, and a time or marker name. It adds `VFX` markers to the clip and lets you undo the edit in Studio. Use a different label when two effects on the same rig need their own attachments or settings.

Use `draft: true` to see the particles, beams and trails before saving. To hold a pose and see recent particles frozen with it, call `preview_animation` with `at`. In your game, keep the cue attachments on the character and play the uploaded clip with the [VFX example](examples/VfxCues.client.luau).

### Cinematics you watch in Studio

Use the **Make a fight cinematic** prompt or start with `guide({ name: "cinematic" })`. Share an idea (a fight, a penalty kick, a dialogue) and a video reference if you have one. The MCP plans the beats, builds one clip for each character, then saves a **scene** that moves the rigs and props, cuts between camera shots and fires screen cues (letterbox, grade, flash, impact, shake, slow motion). `save_scene` starts playback in the Studio viewport. Replay with `preview_scene` or the plugin's **Scenes** row. Scenes are stored in `ServerStorage.EclipseAnimatorScenes`. You can polish camera tracks in Eclipse and render a video when you need a file.

The [cinematic skill](cinematic-guide/SKILL.md) links to the breakdown, beats, scene, impact, two-rig and render guides. Each topic is also available as a `cinematic-guide://` resource.

#### Story scenes and in-game playback

Call `guide({ name: "cinematic", topic: "story" })` to plan dialogue, acting, and camera cuts. For in-game playback, [CutscenePlayer.luau](examples/CutscenePlayer.luau) keeps the cast, camera, and cues on one clock. [Cutscene.client.luau](examples/Cutscene.client.luau) shows how to start a guard cutscene from a ProximityPrompt.

Cutscene directing and runtime ideas adapted from the fwjelaa (FWJ STUDIOS) cutscene method.

### R6 animation kit

For six-part rigs with type `R6` in `list_rigs`, the server bundles [Ultimate R6 Animation Design](https://github.com/VuxSussy/ultimate-r6-animation-design). Poses use named angles and short limb slides. The kit fills in the poses between keys and uses weighted timing for slow wind-ups, fast strikes and slow recoveries. Every clip is audited before it is saved.

| Tool | What it does |
|------|--------------|
| `guide({ name: "r6" })` | Quick R6 workflow. Choose a topic for posing, timing and weight, combat, or R15 to R6 conversion |
| `save_r6_animation` | Build an R6 animation from key poses, audit it (pops, hit timing, body commitment, slide budgets, crossed legs, floor contact, thighs in the torso) and save it |
| `study_animation` | Measure a saved animation to imitate it, and get its key poses back for `save_r6_animation` |
| `smooth_r6_animation` | Rebuild a stiff or floaty R6 animation on the kit's curve and weight, saved as `<name> Smooth` |
| `import_r6_kit` | 24 R6 reference clips. Reports the full audit and imports passing clips by default. |

After saving with `save_r6_animation` in the same chat, pass `base: "<clip name>"` and send only the keys that change. Use `overwrite: true` to save over that clip and `remove_frames` to drop whole keys. At an existing frame, the new key replaces only the parts it lists. Set a part to `null` to remove it from that key. The server keeps the keys in memory for the chat. Send all the keys again after a server restart.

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

`save_animation`, `save_r6_animation`, `edit_animation`, `enhance_animation`, `smooth_r6_animation`, `optimize_animation`, `add_vfx_cues` and `save_scene` preview in the Studio viewport right after saving. Pass `preview: false` to skip playback. If playback fails, `preview_error` tells you what went wrong and the save stays in place.

1. To compare before saving, pass `draft: true` on one of the clip tools above. It plays the draft by default. Each rig holds one draft until you save it, build a replacement, or close Studio.
2. Call `preview_animation` with the original clip's `name` to compare, or with `draft_id` to replay the draft. Use `at` in seconds to hold a pose.
3. Call `save_animation_draft` with the `draft_id` and optionally a different `name`. Pass `preview: true` to play it again after saving. Use `overwrite: true` when replacing an existing clip in `AnimSaves`. A same-named clip stored elsewhere is shadowed by the new clip.

Pack imports report saved, skipped, and failed items. Studio checks whether the MCP call is still active before each save. Ctrl+Z in Studio can revert a completed save.

### Make a small edit

Use `edit_animation` to change a saved clip without sending all its keys. Pass an `ops` list with the changes you want. Use `set` to set a pose, `add` to add an offset, `scale` to scale poses, `remove` to drop a key or part, `retime` to change timing, `ease` to change easing, `copy` to copy a pose, and `marker` to add or remove a marker.

Edits save in place by default. Undo in Studio to revert them. Pass `new_name` to save a copy, or `draft: true` to compare first. Eclipse Animator projects require a different `new_name` so the project stays intact.

## Reduce dense keyframes

Use `optimize_animation` on a saved Roblox KeyframeSequence. The default copy is named `<name> Optimized`. Pass `draft: true` to compare it with the original before saving. The tool samples the original movement between keys and retains keys where a simplified curve would deviate by more than the requested tolerance (default 2° and 0.025 studs in local joint space). Marker frames, named frames, endpoints, and eased transitions are protected.

Use `optimize: {}` with `save_animation` to thin sampled input. Video import applies the same defaults automatically. Use `optimize: false` on video import to keep every sample. For an open Eclipse project with private camera or timeline data, export a standard Roblox KeyframeSequence and apply the tool to the exported rig clip.

## Poses

A pose is `{ pos: [x,y,z], rot: [x,y,z] /* degrees, XYZ */, easing, direction }`, keyed by part name. In `save_animation`, you can set `easing` and `direction` once for the clip, on a keyframe, or on a pose. Each pose uses the closest setting, starting with the pose itself, then the keyframe, then the clip.

```json
{
  "rig": "Workspace.R6", "name": "Wave", "loop": true, "easing": "Cubic",
  "keyframes": [
    { "time": 0,   "poses": { "Right Arm": { "rot": [0, 0, 0] } } },
    { "time": 0.5, "name": "Peak", "direction": "Out", "markers": [{ "name": "Wave" }], "poses": { "Right Arm": { "rot": [0, 0, 120] } } }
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
