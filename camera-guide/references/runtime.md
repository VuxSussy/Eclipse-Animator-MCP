# Play an Eclipse shot in a Roblox experience

Test what the Eclipse export contains with one short move and a FOV change before wiring a full cutscene. If camera data needs a separate player, keep a list of time, pose or aim target, FOV, and cut/ease data in seconds. Drive the camera and character against a shared elapsed timeline. Put discrete cuts on explicit times. A marker can trigger a beat, while the timeline carries interpolation and skipped-frame behavior.

1. Run camera playback in the client. Obtain `workspace.CurrentCamera`, capture its `CameraType`, `CameraSubject`, `CFrame`, `Focus`, and `FieldOfView`, then use `Enum.CameraType.Scriptable` for the shot.
2. Update `CFrame`, FOV, and `Focus` on render steps while the shot owns the camera. Use an explicit aim through `CFrame.lookAt` for a tracked target, or interpolate authored camera poses for a fixed path. Snap to the new camera at a cut.
3. Use one cleanup path on finish, skip, cancel, and respawn. Unbind the render callback and restore control to the game's camera system. If the player respawned, resolve their current camera subject instead of assigning the stale Humanoid. If another system replaced the camera during playback, hand control back through that system.
4. Test in Play mode with the actual input and aspect ratio. Verify the first frame, marker synchronization, the last frame, and what happens when skipping partway through.

[Roblox camera scripting guide](https://create.roblox.com/docs/workspace/camera) · [Roblox Camera API](https://create.roblox.com/docs/reference/engine/classes/Camera)
