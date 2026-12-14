## Flow

1. `study_animation` on a similar clip first. `fit: 4` returns save-ready keys within 4°. `frames` samples poses, `root_legs: true` grounds pelvis keys, `tip: [part,x,y,z]` measures a part-local weapon point.
2. Three-line brief: intent/weight, load/hit/recovery frames, striking limb.
3. Key guard → opposite load → release → hit → hold → follow-through/recover. Torso first.
4. `save_r6_animation` bakes, audits, saves and auto-previews. Inspect front/side. Fix notes with `base: "<clip name>"`, `overwrite: true` and only changed keys. `remove_frames: [...]` drops keys. Same frame: replace listed parts only. `null` deletes the part.

`import_r6_kit` imports combat/locomotion. `smooth_r6_animation` fixes gliding or stops at each key. No MCP `mocap`, `compare`, `house`, `pack`, `check`.

## Space and angles

+X right, +Y up, -Z forward. Floor y=-3 from HumanoidRootPart. Degrees in parent space, no IK.

- `Torso` lean +forward, twist +left, tilt +right.
- `Head` nod +down, turn +left, tilt rolls sideways.
- `LeftArm`/`RightArm` raise +forward/up, spread +out, swing +across the front, twist rolls the limb. ~90° spread: lift via spread.
- `LeftLeg`/`RightLeg` raise +forward, spread +out, twist turns the toes. Strike stance: front raise 18–30°, rear -40 to -50°, spread 0–5°.

## Slides and legs

`pos: {forward,up,right}` in studs. Torso drop/lunge from root, others slide from socket along motion. Caps: arms 1.0, legs 1.5, head 0.15. Keep head on neck.
Legs: `space: "root"` uses pelvis, `hips` (0–1, default 0.35) shares torso turn/lean. `ground: true` slides soles to floor every frame. Split feet front/back under hips. Uncross legs, clear thighs from torso.

## Keys and timing

- Integer frames at 60 fps. Omitted parts unkeyed. Angles interpolate numerically. Raw rotations/fades <180°.
- Ease leaves the key. `sineInOut` load/creep, `snap` 3–5f release, `quadIn` into a sword cut, `heavyIn`/`heavyOut`/`heavy` for inertia, `auto`. `{"settle":0.1}` on arrival, `{"recover":0.1}` home. Part `ease` overrides key ease.
- `curve: "auto"` smooths through keys. `tension` 0 glides, 0.45 default, 1 stops. `weight` `light`/`medium`/`heavy` stretches load/recovery. Default `none` with markers, else `medium`. Loops keep timing. `lead` in frames: Torso +1, free arm -1, Head -2.
- `markers` entries `{frame,name,value?}` mark events (`Hit`, `Cancel`, `Snap`). `meta`: `limb` striking part, `strike` [load end, contact] pop window, `hit` contact frame, `cancel` chain frame, `tip` [x,y,z] in striking arm space, `stride` actual passing steps (leg check from front), `airborne` off-floor move, `impact` landing.

## Audit → fix

- `pop` spread changes over more frames outside strike/Snap. `gap` shorten slides.
- `contact` Hit within 2f of visible tip, normally 20–50% through. `hold` keep contact readable 4–6+f. `commit` turn/lunge the torso and extend the shoulder.
- `legs` key pelvis spacing. Dig/hover: ground support. Thigh clipping: drop less, angle leg forward/out.

## Save example

Lead jab from the kit's Guard. Angles a part entry leaves out are 0.

```json
{"rig":"Workspace.Rig","name":"Jab","keys":[
 {"frame":0,"ease":"snap","pose":{"Torso":{"twist":-25,"lean":10,"pos":{"up":-0.35}},"Head":{"nod":-2,"turn":12},"LeftArm":{"raise":138,"swing":32,"pos":{"forward":0.2}},"RightArm":{"raise":150,"swing":62,"pos":{"forward":0.15,"right":-0.1}},"LeftLeg":{"raise":14,"spread":4,"twist":-10,"space":"root","ground":true},"RightLeg":{"raise":-16,"spread":6,"twist":-25,"space":"root","ground":true}}},
 {"frame":7,"ease":"snap","pose":{"Torso":{"twist":-9,"lean":4,"pos":{"up":-0.5,"forward":-0.3}},"LeftArm":{"raise":120,"swing":40,"pos":{"forward":-0.15}}}},
 {"frame":10,"ease":{"settle":0.12},"pose":{"Torso":{"twist":-50,"lean":22,"pos":{"up":-0.42,"forward":0.55}},"Head":{"nod":-2,"turn":26},"LeftArm":{"raise":134,"swing":-32,"pos":{"forward":0.75}},"RightArm":{"raise":158,"swing":70,"pos":{"forward":0.1}},"LeftLeg":{"raise":24,"spread":4,"space":"root","ground":true},"RightLeg":{"raise":-28,"spread":6,"space":"root","ground":true,"pos":{"forward":-0.25}}}},
 {"frame":18,"ease":"snap","pose":{"LeftArm":{"raise":134,"swing":-32,"pos":{"forward":0.82}}}},
 {"frame":30,"pose":{"Torso":{"twist":-25,"lean":10,"pos":{"up":-0.35}},"Head":{"nod":-2,"turn":12},"LeftArm":{"raise":138,"swing":32,"pos":{"forward":0.2}},"RightArm":{"raise":150,"swing":62,"pos":{"forward":0.15,"right":-0.1}},"LeftLeg":{"raise":14,"spread":4,"twist":-10,"space":"root","ground":true},"RightLeg":{"raise":-16,"spread":6,"twist":-25,"space":"root","ground":true}}}
],"markers":[{"frame":10,"name":"Hit"},{"frame":18,"name":"Cancel"}],
"meta":{"limb":"LeftArm","strike":[7,10],"hit":10},"lead":{"Torso":1,"Head":-2}}
```

## Open more when

`guide({name:"r6",topic:"…",section:"<heading text>"})`

| Topic | Need |
|---|---|
| overview | Workflow |
| reference-first | Sources and fallback |
| posing | Angles or slides |
| weight-and-feel | Timing or weak motion |
| combat | Attacks/weapon arcs |
| heavy-weapons | Heavy sword load/grip |
| staff-casting | Mage casting reference |
| body-clearance | Thigh clipping |
| troubleshooting | Failures/weapon joints |
| authoring-example | Full jab poses |
| new-moves | Unfamiliar moves |
| r15-to-r6 | R15 conversion |
