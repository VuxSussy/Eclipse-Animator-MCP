# Play animation and VFX in a Roblox game

For a published clip with MCP cues, play cosmetic effects on the client. Start with [VfxCues.client.luau](../../examples/VfxCues.client.luau).

1. Keep the marker name `VFX` and put the cue label in its value, for example `HandSparks`. Set up a `VfxCue` attachment with the matching label on the rig and put its emitters there. A hand attachment follows the hand. Place landing dust at the ground contact point when it should stay put.
2. Connect `AnimationTrack:GetMarkerReachedSignal("VFX")` before playing the track. The marker value tells the client which cue to play. Preload the effect textures with `ContentProvider:PreloadAsync()` before the first cue.
3. Set emitter attributes using the conventions shared with the Eclipse/Arc player. `EmitCount` is the burst size (default 1), `EmitDelay` is seconds from the cue to the burst (default 0), and `EmitDuration` is how long to also turn on continuous emission after the delay (default 0). Leave the source emitter disabled for a burst. For a lasting aura, manage `Enabled` with the game state.
4. On track stop or character death, cancel pending cues, disconnect listeners, and turn off continuous emitters. Use `Clear()` when particles need to vanish immediately. Let ordinary bursts fade over `Lifetime`. Use `Debris` to remove temporary clones after their delay, duration, and particle lifetime.
5. If others should see the effect, have the server tell the relevant clients to play it. Each client draws the effect locally. For a confirmed hit, use the server’s hit result and position. Verify who sees the cue in a two-client Studio playtest and check a stop or respawn mid-effect.

[Roblox ParticleEmitter](https://create.roblox.com/docs/reference/engine/classes/ParticleEmitter) · [Roblox AnimationTrack:GetMarkerReachedSignal](https://create.roblox.com/docs/reference/engine/classes/AnimationTrack#GetMarkerReachedSignal)
