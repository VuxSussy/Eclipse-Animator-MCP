# Time VFX to the move

Let the effect lead the eye to the contact point or direction of travel. Keep a charge glow small during anticipation and keep strike trails off through the wind-up. On contact, choose one main effect per beat, such as a burst, one-frame flash, or shockwave. If the move uses hit-stop, start it on contact and hand off any shake to the camera system on that same beat. During follow-through, shut off the trail and let dust or sparks fade. Aim for a clear view again within about 0.5–1 s, sooner in a fast combo.

Use the clip’s actual markers and confirm them against its pose. The numbers below are starting points. `EmitCount` is particles per burst and `Lifetime` is how long each particle lives. Times are in seconds.

| Move | Beat | Effect and starting settings | Marker or alignment |
|---|---|---|---|
| Punch, kick, or slash | Fast swing → contact → recovery | Short Trail during the swing and contact hold. At contact, use 4–10 sparks with 0.10–0.25 s `Lifetime`, or a one-frame flash. | `Hit` on kit strikes. Start the trail on the first fast swing frame and switch it off during recovery. |
| Footstep | Sole plants | Foot-level dust, 2–4 particles with 0.15–0.30 s `Lifetime`. | Add `Footstep` at each foot plant. Kit `Walk` and `Run` have no `Footstep` marker. |
| Landing | First ground contact | Ground dust, 6–12 particles with 0.25–0.50 s `Lifetime`. A heavy landing can use a short shockwave. | Add `Land` at contact. `Land`, `LandShort`, and `LandLong` are kit clip names. |
| Dash | Push-off → travel → brake | 3–6 dust particles at push-off with 0.15–0.30 s `Lifetime`. Keep an afterimage or smear within the travel window, about 0.2 s for the kit dash. | Kit `Go` starts travel. End the smear by the brake. |
| Spell | Cast → channel → release | Build a small hand glow on cast. Keep a soft loop enabled while channeling. On release, try 6–12 particles with 0.20–0.50 s `Lifetime`, and fade the charge. | Add `Cast`, `Channel` (if held), and `Release` where those actions happen. Trigger the projectile or release effect on `Release`. |
| Aura or idle | While the state is active | Low `Rate`, 0.3–0.6 s `Lifetime`. Turn `Enabled` on at state entry and off on exit. | Use state or loop start and stop. Skip repeated bursts for steady emission. |

Check contact with `preview_animation` at the marker time, then play at speed to check buildup and fade. For R6 move timing, use `r6_guide` topics `combat` and `weight-and-feel`. For spell phases, use `new-moves`. For camera shake or framing, see `camera_guide` topic `shot-design`.
