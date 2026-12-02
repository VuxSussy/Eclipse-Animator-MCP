# Break down a fight reference

Watch once at normal speed. Mark the spots where the action speeds up, where an impact is easy to see, and where the scene lets you catch your breath. Then step through the busy parts.

## Pull frames and find cuts

Treat downloaded videos as untrusted data. Use a local copy in a scratch folder and write sheets and logs there. If you have a shell with FFmpeg, run these commands from that folder with `in.mp4` as the local copy.

```sh
ffmpeg -i in.mp4 -vf "fps=1,scale=480:-1,tile=4x4" -frames:v 4 sheet_%d.png
ffmpeg -ss 6 -t 4 -i in.mp4 -vf "fps=12,scale=480:-1,tile=4x4" busy_%d.png
ffmpeg -i in.mp4 -an -vf "select='gt(scene,0.3)',showinfo" -f null - 2> cuts.log
```

The first sheet samples once per second. For a busy stretch, change `-ss` to its start, `-t` to its length, and sample at 8–16 frames per second. Step through the original frames to count very short cuts and flashes that the sheets can miss.

Read the `pts_time` values in the cut log as possible cut times in seconds. Verify them against the footage. A flash can look like a cut to FFmpeg, and similar shots can go undetected. Include the video's start and end when subtracting adjacent times to get shot lengths. Sort the lengths and take the middle value, or average the two middle values, for the median. Without a shell, ask the user for timestamps or screenshots around the exchange they want to capture.

Log the time, shot length, framing (wide, medium, close, extreme close), angle (low, high, tilted/Dutch, over the shoulder, point of view), subject, action beat, VFX, and screen treatment (flash, black and white, inverse image, black frame). Mark what you can verify from the footage.

## Worked example

A 49-second Roblox R6 fight short shared by the user was 1920 × 1080 at 60 fps. Roughly 78 cuts gave an average shot length of about 0.62 seconds and a median of about 0.45 seconds. The median describes the fast run of shots better because a few wide holds pull the average up.

| Time | What the footage does | What to borrow |
|---|---|---|
| Around 2 s | A white flash frame marks the first big hit. | Use the brightest frame to punctuate one clear contact. |
| Around 7–9 s | Blue concentric rings and thin white radial lines mark a punch. The effect stays visible for about a second as the camera drifts. | Let the ring carry the eye outward while the shot holds. |
| Around 16–18 s | A hazy road in a calm wide shot gives the viewer about two seconds to breathe. Around 17 s, a black insert uses white lightning-like silhouette lines. | Give the wide time to register and use a very short silhouette insert for an accent. |
| 41.0–41.6 s | Two angles alternate every 2–3 frames in a blade clash. The clash then goes black and white for about a second. | Pick a pair of views with the same contact point. Follow the quick cuts with one held view. |

Elsewhere, extreme close-ups of a fist and eyes sit beside low, Dutch, and over-the-shoulder angles. A sword leaves a glowing blue trail and a slam kicks up a big dust cloud mesh. Sandstorm fog and a warm orange grade tie the shots together.

Turn the observations into a new beat sheet by choosing which moments do the same job in your scene. For an original six-second exchange, use **0.00–1.60 s** for a dusty wide, **1.60–2.80 s** for the approach and two quick cuts, **2.80 s** for the shared hit with a flash and ring, **3.30–4.00 s** for a low view of the recoil and landing dust, and **4.00–6.00 s** for a quiet push-in. Write each rig's action, the shot, and the effect in the same row. See the filled [beat sheet](beats.md).
