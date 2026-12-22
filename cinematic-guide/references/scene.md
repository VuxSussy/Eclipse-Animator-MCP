# Put the scene together

A scene plays saved clips, rig travel, props, camera shots and screen cues on one clock in the Studio viewport. Save it with `save_scene`, check it with `preview_scene`, and change it by saving again with `overwrite: true`. Saved scenes live in `ServerStorage.EclipseAnimatorScenes`, and the user replays them from the plugin widget.

## Format

Times are scene seconds, positions are world studs `[x, y, z]`, angles are degrees. Keys in every track go in time order.

| Part | What it holds |
|---|---|
| `cast` | `{ rig, clip, start?, path? }` per rig. `clip` is an AnimSaves name; `start` offsets it on the scene clock. |
| `path` | `{ t, pos, yaw?, ease?, cut? }` keys for the **HumanoidRootPart** position. `yaw` 0 faces −Z; a key without `yaw` keeps the last one. |
| `props` | `{ part, path }` for a part or model. Prop keys can add `pitch`, `roll` and `arc` (studs of lift on the segment that ends at that key). |
| `camera.keys` | `{ t, eye \| eye_at, look \| look_at, fov?, roll?, handheld?, ease?, cut? }`. `look_at: { target, offset?, lag? }` aims at a part or model as it moves; `eye_at` carries the camera with it. For fights see the camera guide, topic `combat`. |
| `time` | `{ t, rate }` steps. `rate: 0.25` from 2.56 s and `rate: 1` at 2.74 s gives a slow-motion contact. |
| `events` | Screen cues: `Letterbox`, `Grade`, `Flash`, `Impact`, `Shake`, `Line`, with the same parameters as [CutscenePlayer.luau](../../examples/CutscenePlayer.luau). In scenes `Shake` also takes `pitch` and `yaw` degrees, and `Kick` knocks the camera: `{ push?, pitch?, yaw?, roll?, fov?, duration? }`. Both run in film time, so slow motion does not slow them. |

Eases: `linear` (default), `sineInOut`, `cubicIn`, `cubicOut`, `cubicInOut`, `expoIn`, `expoOut`; camera keys also take `spline`, which passes through the key without stopping. The ease on a key shapes the segment that **arrives** at it. `cut: true` holds the previous key until this one, then jumps, so a camera key with `cut` is a new shot. A cut gets its own key at the same time as the end of the last shot.

## Place things so they meet

- **Root, not pivot.** Path positions are HumanoidRootPart positions; standard R6 and R15 roots sit 3 studs above the floor. A rig built with `CreateHumanoidModelFromDescription` has its model pivot elsewhere, so `PivotTo(CFrame.new(x, 3, z))` sinks it 1.5 studs. When you build or move a rig yourself, set the root's CFrame, or pivot by the root's offset.
- **Clips stay in place.** The R6 kit never keys the root. A run-up, a dive or a knockback is a body clip plus a `path` on that rig. Start the travel on the step or push-off frame and stop it on the plant or landing frame. Keep the root still through a hit-stop.
- **Props follow contacts.** A ball rests until the contact marker plus its hit-stop, then travels. Measure the point it must reach — the keeper's hand at `Save`, the defender's chest at `Hit` — by holding the scene there with `preview_scene` `at` and reading the part positions with a Studio script tool if one is available. Otherwise estimate from the rig: an R6 arm reaches about 2 studs from the shoulder, a leg about 2 from the hip.
- **Frame with `look_at`** on moving subjects so the shot stays on them when you retime. Use fixed `look` points for set-ups that should not drift. A Studio viewport is often wider than 16:9, which crops the top and bottom: keep heads and contact points away from the frame's top and bottom edges.
- **Check each contact from its shot.** `preview_scene` with `at` holds the whole frame, camera included, so what you check is what the user will see.

## Worked example: a penalty that gets saved

Seven seconds at 60 fps. Two R6 rigs: `Striker` (root at `[0, 3, -20]`, facing −Z) and `Keeper` (root at `[0, 3, -38]`, yaw 180, facing the striker). Goal mouth 16 studs wide at z = −40. Both clips carry `Kick` at 2.60 s and `Save` at 3.10 s, each held 6 frames.

| Time | Striker | Keeper | Ball | Shot | Cue |
|---|---|---|---|---|---|
| 0–1.5 | Stands, eyes on goal; path holds 2.5 studs back | Bounces on toes | At the spot | Wide behind the striker, slow push | Letterbox, warm grade |
| 1.5–2.2 | Two run-up steps; path moves to the spot | Sways, reads the kicker | — | Close on the face, then low on the feet | — |
| 2.2–2.6 | Plant and back-swing | Braces | — | Low by the ball | — |
| 2.6 `Kick` | Contact, hold to 2.70 | Freezes | Rests until 2.70 | Close on foot and ball | Flash 2 frames, grade to black and white, shake; time rate 0.25 |
| 2.7–3.1 | Follow-through | Path launches 4 studs left and 1.5 up from 2.73 | Flies to the hand, `arc` 0.8 | From behind the net | Grade back at 2.78 |
| 3.1 `Save` | — | Fingertips, hold to 3.20 | Tipped over the bar, `arc` 3 | Close on the hand | Impact; time rate 0.4 |
| 3.25–7 | Arms up, then hands to knees | Lands at 3.53, sits up, points | Rolls away | Low on the landing, then the striker, then over his shoulder to the keeper | — |

```json
{
  "name": "Penalty",
  "cast": [
    { "rig": "Workspace.SoccerScene.Striker", "clip": "Soccer_Striker",
      "path": [{ "t": 0, "pos": [0, 3, -17.5], "yaw": 0 }, { "t": 1.6, "pos": [0, 3, -17.5] },
               { "t": 2.22, "pos": [0, 3, -20], "ease": "sineInOut" }] },
    { "rig": "Workspace.SoccerScene.Keeper", "clip": "Soccer_Keeper",
      "path": [{ "t": 0, "pos": [0, 3, -38], "yaw": 180 }, { "t": 2.73, "pos": [0, 3, -38] },
               { "t": 3.1, "pos": [4, 4.5, -38], "ease": "cubicOut" }, { "t": 3.53, "pos": [4.6, 3, -38], "ease": "cubicIn" }] }
  ],
  "props": [
    { "part": "Workspace.SoccerScene.Ball",
      "path": [{ "t": 2.7, "pos": [0.5, 0.55, -21.35] }, { "t": 3.1, "pos": [5.1, 6.75, -36.9], "arc": 0.8 },
               { "t": 4.2, "pos": [10.5, 0.55, -46], "arc": 3, "ease": "cubicOut" }] }
  ],
  "camera": { "keys": [
    { "t": 0, "eye": [-4, 6, -8], "look": [1, 2.5, -32], "fov": 55 },
    { "t": 1.5, "eye": [-3, 5, -10], "look": [1, 2.5, -32] },
    { "t": 1.5, "eye": [1.2, 4.4, -23.4], "look_at": { "target": "Workspace.SoccerScene.Striker.Head" }, "cut": true },
    { "t": 1.85, "eye": [4, 0.8, -20.5], "look_at": { "target": "Workspace.SoccerScene.Striker.Torso", "offset": [0, -2, -1] }, "cut": true },
    { "t": 2.2, "eye": [2.2, 0.5, -23.5], "look": [0.3, 1.5, -20.5], "cut": true },
    { "t": 2.6, "eye": [5, 1.5, -22.8], "look": [0.4, 1.1, -20.8], "cut": true },
    { "t": 2.78, "eye": [3, 4, -46], "look": [1.5, 3.5, -28], "cut": true },
    { "t": 3.1, "eye": [2.8, 7.6, -32.5], "look": [5.2, 6.8, -37.2], "cut": true },
    { "t": 3.25, "eye": [-2, 0.8, -31], "look_at": { "target": "Workspace.SoccerScene.Keeper" }, "cut": true },
    { "t": 3.95, "eye": [-1.6, 4, -25], "look_at": { "target": "Workspace.SoccerScene.Striker.Head" }, "cut": true },
    { "t": 5.4, "eye": [-2.8, 5.2, -16], "look": [4.6, 1.5, -38], "cut": true },
    { "t": 7, "eye": [-2.3, 5, -17.5], "look": [4.6, 1.5, -38], "ease": "sineInOut" }
  ] },
  "time": [{ "t": 2.56, "rate": 0.25 }, { "t": 2.74, "rate": 1 }, { "t": 3.0, "rate": 0.4 }, { "t": 3.2, "rate": 1 }],
  "events": [
    { "t": 0, "type": "Letterbox", "height": 0.11 },
    { "t": 0, "type": "Grade", "saturation": 0.15, "contrast": 0.1, "tint": [255, 238, 215], "fade": 0 },
    { "t": 2.6, "type": "Flash", "frames": 2 },
    { "t": 2.6, "type": "Grade", "saturation": -1, "contrast": 0.35, "fade": 0 },
    { "t": 2.6, "type": "Shake", "amplitude": 0.12, "duration": 0.18 },
    { "t": 2.78, "type": "Grade", "saturation": 0.15, "contrast": 0.1, "fade": 0 },
    { "t": 3.1, "type": "Impact", "duration": 0.1 }
  ]
}
```

What to check before showing it: `preview_scene` `at: 2.6` (foot behind the ball, ball still), `at: 3.1` (top hand at the ball, ball at the hand), `at: 3.6` (keeper lying on the grass, not under it), then play it at speed.

## Common problems

| You see | Fix |
|---|---|
| A rig is half under the floor | Its path `pos` is not a root position (root y is floor + 3 on standard rigs), or a body clip drops the torso too far. |
| Contacts miss by a few frames | `save_scene` warns about the marker. Rebuild the clip with `weight: "none"`, or shift that cast member's `start`. |
| Feet slide during a run-up | The path covers more or less ground than the steps. Match the path distance to stride × steps, and stop it on the plant. |
| The subject is out of frame after a retime | Use `look_at` for that shot, or move its keys with the action. |
| A flash or impact is skipped | More than two flashes or impacts in one second. Drop one. |
