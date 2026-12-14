-- In StarterPlayerScripts, put this LocalScript beside the CutscenePlayer ModuleScript.
-- Add two Animation children named GuardClip and PlayerClip to this LocalScript.
-- Set their AnimationId properties to your uploaded clips (about six seconds each).
-- In Workspace, add an Archivable Guard model with a ProximityPrompt named Talk
-- on a part or attachment. Both rigs need an Animator and matching animation assets.
local Players = game:GetService("Players")
local CutscenePlayer = require(script.Parent:WaitForChild("CutscenePlayer"))
local guard = workspace:WaitForChild("Guard")
local guardClip = script:WaitForChild("GuardClip")
local playerClip = script:WaitForChild("PlayerClip")

local prompt = guard:FindFirstChild("Talk", true)
while not (prompt and prompt:IsA("ProximityPrompt")) do
	local added = guard.DescendantAdded:Wait()
	if added.Name == "Talk" and added:IsA("ProximityPrompt") then prompt = added end
end

local playing = false
prompt.Triggered:Connect(function(player)
	if player ~= Players.LocalPlayer or not player.Character or playing then return end
	playing = true
	local result = CutscenePlayer.play({
		cast = {
			{ model = guard, animation = guardClip, clone = true },
			{ model = player.Character, animation = playerClip },
		},
		camera = {
			anchor = guard:GetPivot(),
			keys = {
				{ t = 0, eye = Vector3.new(7, 3, -10), look = Vector3.new(0, 1, 0), fov = 60 },
				{ t = 3, eye = Vector3.new(3, 2, -6), look = Vector3.new(0, 1, 0), fov = 50, ease = "sineInOut" },
				{ t = 4, eye = Vector3.new(1, 2, -3), look = Vector3.new(0, 1.7, 0), fov = 42, cut = true },
			},
		},
		letterbox = true,
		events = {
			{ t = 0.4, type = "Line", speaker = "Guard", text = "You made it before the gate closed." },
			{ t = 4, type = "Line", speaker = "Guard", text = "Wait. Did you hear that?" },
			{ t = 4, type = "Shake", amplitude = 0.2 },
		},
	})
	playing = false
	print("Guard cutscene ended with", result)
end)
