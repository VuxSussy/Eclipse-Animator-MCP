# Shoot a fight that hits

A fight looks flat when the camera is a tripod: one angle per exchange, no change of lens, eye level, the fighters small in the frame. Every contact needs the camera to take part in it. This page gives the scene keys and cues that do that. Use it with `save_scene`.

## What the camera does around one contact

| When | Camera | Keys and cues |
|---|---|---|
| Wind-up | Close and wide (FOV 70–85 at 4–6 studs), low, travelling with the attacker | `eye_at` and `look_at` on the attacker's HumanoidRootPart, `lag` 0.06–0.12, `handheld` 0.6 |
| 0.10–0.14 s before contact | **Cut on the swing** to a new angle, at least 30° away and a different size | a `cut: true` key, then a `spline` key so the shot is already moving |
| Contact frame | The camera takes the blow | `Kick` with `fov` −6 to −14, `push` along the blow, `roll` 2–5, plus `Shake` with `pitch` and `yaw` 1.5–4 |
| Heavy contact | Slow motion for 0.10–0.14 scene seconds, the camera still arcing | `time` rate 0.2 just before contact, back to 1 just after |
| After | Let the body fly out of the frame, then find it: a fast pull back that settles | `expoOut` over 0.25–0.35 s to a low wide, then a slow push |

Light hits get a `Kick` only. Save the slow motion and the `Impact` frame for the one blow that ends the exchange.

## Camera keys for fights

- `eye_at: { target, offset, lag }` puts the camera on a rig: `offset` is world studs from the part. The camera then dashes with the fighter. Without it a dash leaves the frame, or the shot has to be so wide that nothing reads.
- `lag` (seconds) on `eye_at` or `look_at` leaves the operator behind the subject's `path` travel, so a dash pulls away from the lens and the camera catches up. A negative value leads the subject. It has no effect on a rig without a `path`.
- Aim at **HumanoidRootPart**. Head and Torso move with every swing and make the frame jitter.
- `roll` is a Dutch angle in degrees. 6–14 for an attack; put it back to 0 for the aftermath. Like `fov` and `handheld` it carries to later keys, across cuts, until a key changes it.
- `handheld` adds a hand on the camera: 0.3 calm, 0.6 fight, 1 chaos. It never repeats and runs in film time, so slow motion does not slow it.
- `ease: "spline"` passes through the key without stopping. Use it for arcs over three or more keys and for shots that should be moving on their first and last frame. `expoIn` is a crash zoom into a contact; `expoOut` is a snap that settles.

## Cues

```json
{ "t": 1.2, "type": "Kick", "push": [0.4, 0, -0.6], "pitch": 1.5, "roll": 3, "fov": -9, "duration": 0.35 }
{ "t": 1.2, "type": "Shake", "amplitude": 0.25, "pitch": 2.5, "yaw": 2.5, "roll": 3, "duration": 0.35 }
```

`push` is camera space: x right, y up, −z towards the subject. A `Kick` is fully displaced on the contact frame and springs back past rest. `Shake` with only `amplitude` moves the camera a fraction of a stud, which hardly shows on a subject 8 studs away: `pitch` and `yaw` are what the viewer feels.

## Coverage for an exchange

1. Pick the side of the line between the fighters and stay on it. Cross it only on an impact cut.
2. Hits less than 0.45 s apart stay in one shot, with a `Kick` each. Otherwise change angle for each hit.
3. Never use the same size twice in a row: low wide → tight side → over the victim's shoulder → high Dutch → low wide.
4. Tighten: each shot is shorter than the one before until the blow that ends it, then hold the aftermath at least 1 s.

| Angle | Eye, from the midpoint of the fighters | FOV | Roll |
|---|---|---|---|
| Side tight | 6–7 studs to the side, chest height | 50 | 0–4 |
| Low hero | behind the victim, 1 stud off the floor, looking up at the attacker | 75–85 | 8–12 |
| Over the victim | 3 studs behind the shoulder, 2 above | 60 | −6 |
| High Dutch | 7 studs up, 5 to the side | 65 | −14 |
| Aftermath | 10–12 studs back, 1.5 off the floor | 60 | 0 |

## Worked example

`Hero` dashes 14 studs at `Foe` (root at `[0, 3, 0]`), hits at 0.90 s and finishes at 1.60 s. The line runs along z and the camera stays on +x.

```json
"camera": { "keys": [
  { "t": 0, "eye_at": { "target": "Workspace.Hero.HumanoidRootPart", "offset": [3.5, -1.6, 4.5], "lag": 0.1 },
    "look_at": { "target": "Workspace.Hero.HumanoidRootPart", "offset": [0, 0.6, -3], "lag": 0.05 }, "fov": 82, "roll": -7, "handheld": 0.7 },
  { "t": 0.78, "eye_at": { "target": "Workspace.Hero.HumanoidRootPart", "offset": [2.6, -1.8, 3], "lag": 0.1 },
    "look_at": { "target": "Workspace.Hero.HumanoidRootPart", "offset": [0, 0.8, -4], "lag": 0.05 }, "fov": 76, "ease": "spline" },
  { "t": 0.78, "eye": [6.5, 3.4, 1], "look": [0, 3.4, 1.2], "fov": 52, "roll": 3, "cut": true },
  { "t": 1.48, "eye": [5.6, 3.2, 2.2], "look": [0, 3.5, 1], "fov": 48, "ease": "spline" },
  { "t": 1.48, "eye": [2.4, 1.2, -4.6], "look": [0, 4, 2], "fov": 80, "roll": 11, "cut": true },
  { "t": 1.6, "eye": [2.2, 1.2, -4.2], "look": [0, 3.8, 1.5], "fov": 62, "ease": "expoIn" },
  { "t": 1.72, "eye": [4.4, 1.6, -3], "look": [0, 3.6, 0.5], "fov": 60, "ease": "spline" },
  { "t": 2.05, "eye": [10, 1.8, 3], "look": [0, 2.6, -3], "fov": 62, "roll": 0, "handheld": 0.3, "ease": "expoOut" },
  { "t": 3.4, "eye": [8.6, 2, 2.4], "look": [0, 2.6, -3], "fov": 54, "ease": "sineInOut" }
] },
"time": [{ "t": 1.55, "rate": 0.2 }, { "t": 1.68, "rate": 1 }],
"events": [
  { "t": 0.9, "type": "Kick", "push": [0, 0, -0.5], "roll": 2, "fov": -6, "duration": 0.3 },
  { "t": 0.9, "type": "Shake", "amplitude": 0.15, "pitch": 1.5, "yaw": 1.5, "duration": 0.25 },
  { "t": 1.6, "type": "Kick", "push": [0.3, 0.2, 0.8], "pitch": 2, "roll": 5, "fov": -12, "duration": 0.5 },
  { "t": 1.6, "type": "Shake", "amplitude": 0.35, "pitch": 4, "yaw": 4, "roll": 4, "duration": 0.5 },
  { "t": 1.6, "type": "Impact", "duration": 0.1 }
]
```

## Check it

- `preview_scene` `at` each contact: both fighters in the frame, the contact point in the middle 60 %, the weapon not cropped.
- `preview_scene` `at` 0.05 s either side of each cut: a different size and angle, the fighters on the same sides.
- Keep the eye at least 0.3 studs from walls and above the floor. A `Kick` moves it too.
- Play it at speed once with `Impact` and `Flash` removed. If it is not exciting without them, the camera is still a tripod.

`Kick`, `roll`, `eye_at`, `lag`, `handheld` and `spline` play in Studio scenes. [CutscenePlayer.luau](../../examples/CutscenePlayer.luau) does not read them.
