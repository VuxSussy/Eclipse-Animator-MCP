# Play an Eclipse shot in a Roblox experience

Start with [CutscenePlayer.luau](../../examples/CutscenePlayer.luau). It runs cast clips and the camera on one clock. Play an Eclipse camera rig clip and follow its `CamPart`, or give the player timed camera keys. Use events for `Letterbox`, `Line`, `Shake`, `Flash`, `Impact`, and `Grade`.

The player handles skip and Reduce Motion. One cleanup path restores play on finish, skip, or respawn, with a **0.55 s** blend back. See [Cutscene.client.luau](../../examples/Cutscene.client.luau) for a ProximityPrompt setup.

For a test shot, put `CutscenePlayer` next to your LocalScript in StarterPlayerScripts. Add an Animation named `GuardClip` under the LocalScript and set its ID to your uploaded clip. Use a rig named `Guard` in Workspace with an Animator under its Humanoid or AnimationController.

```lua
local CutscenePlayer = require(script.Parent:WaitForChild("CutscenePlayer"))
local guard = workspace:WaitForChild("Guard")

CutscenePlayer.play({
    cast = {
        { model = guard, animation = script:WaitForChild("GuardClip") },
    },
    camera = {
        anchor = guard:GetPivot(),
        keys = {
            { t = 0, eye = Vector3.new(8, 4, -10), look = Vector3.new(0, 2, 0), fov = 45 },
        },
    },
})
```

The first cast clip sets the length. The single camera key holds for the whole clip.

## Camera rules

1. Play the cutscene from a LocalScript. Use `workspace.CurrentCamera` on that client.
2. Save the camera's type, subject, pose, focus, and FOV before switching to `Enum.CameraType.Scriptable`. Restore them when the shot ends. If the player respawned, use their current Humanoid as the camera subject.
3. Test in Play mode at the target aspect ratio. Check the first frame, cue timing, and the camera handoff on a normal end, a skip, and a death followed by respawn.

[Roblox camera scripting guide](https://create.roblox.com/docs/workspace/camera) · [Roblox Camera API](https://create.roblox.com/docs/reference/engine/classes/Camera)
