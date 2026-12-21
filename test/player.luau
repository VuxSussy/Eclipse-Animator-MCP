-- Hold a scene with the real ScenePlayer and read the camera it sets.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Instance, Enum, CFrame, Vector3 = roblox.Instance, roblox.Enum, roblox.CFrame, roblox.Vector3
local Scene = require("../plugin/Scene")

local function make(class, name, parent)
	local item = Instance.new(class)
	item.Name = name
	item.Parent = parent
	return item
end
local workspace = make("Workspace", "Workspace", nil)
local camera = make("Camera", "Camera", workspace)
local rig = make("Model", "Hero", workspace)
local root = make("Part", "HumanoidRootPart", rig)
root.CFrame = CFrame.new(0, 3, 0)
local coreGui = make("Folder", "CoreGui", nil)
local clip = make("KeyframeSequence", "Dash", nil)

roblox.implementMethod("Model", "GetPivot", function() return root.CFrame end)
roblox.implementMethod("Model", "PivotTo", function(_, frame) root.CFrame = frame end)
roblox.implementMethod("KeyframeSequence", "GetKeyframes", function() return {} end)
roblox.implementMethod("Animator", "LoadAnimation", function()
	return { Length = 1, Play = function() end, Stop = function() end, Destroy = function() end }
end)
roblox.implementMethod("Animator", "StepAnimations", function() end)
local connection = { Disconnect = function() end }
roblox.implementProperty("Instance", "Destroying", function() return { Connect = function() return connection end } end, function() end)
roblox.implementProperty("Workspace", "CurrentCamera", function() return camera end, function() end)

local services = {
	RunService = { IsRunning = function() return false end, Heartbeat = { Connect = function() return connection end } },
	KeyframeSequenceProvider = { RegisterKeyframeSequence = function() return "rbxassetid://1" end },
	CoreGui = coreGui,
}
local env = setmetatable({
	workspace = workspace, script = { Parent = { Scene = "Scene" } }, require = function() return Scene end,
	game = { GetService = function(_, name) return services[name] end },
	Instance = Instance, Enum = Enum, CFrame = CFrame, Vector3 = Vector3, Color3 = roblox.Color3, UDim2 = roblox.UDim2, Vector2 = roblox.Vector2,
}, { __index = getfenv() })
local ScenePlayer = luau.load(fs.readFile("plugin/ScenePlayer.luau"), { debugName = "ScenePlayer", environment = env })()
local deps = {
	findRig = function() return rig end, getSequence = function() return clip end,
	rigJoints = function() return root, {} end, isRig = function() return true end,
	getAnimator = function() return make("Animator", "Animator", rig), false end, note = error,
	Vfx = { markers = function() return {} end },
}

local target = "Workspace.Hero.HumanoidRootPart"
local function hold(at, key, extra)
	local scene = {
		name = "Dash", length = 3,
		cast = { { rig = "Hero", clip = "Dash", path = { { t = 0, pos = { 0, 3, 0 }, yaw = 0 }, { t = 1, pos = { 0, 3, -20 } } } } },
		camera = { keys = { key } },
	}
	for name, value in extra or {} do scene[name] = value end
	local controller = ScenePlayer.start(scene, { at = at }, deps)
	local frame, fov = camera.CFrame, camera.FieldOfView
	controller.stop()
	return frame, fov
end
local function near(a, b, message)
	assert((a - b).Magnitude < 1e-3, message .. ": " .. tostring(a) .. " / " .. tostring(b))
end

local follow = { t = 0, eye_at = { target = target, offset = { 5, 0, 0 } }, look_at = { target = target }, fov = 50 }
local frame, fov = hold(0.5, follow)
near(frame.Position, Vector3.new(5, 3, -10), "eye_at travels with the rig")
near(frame.LookVector, Vector3.new(-1, 0, 0), "look_at aims at the rig")
assert(math.abs(fov - 50) < 1e-3)
near(root.CFrame.Position, Vector3.new(0, 3, 0), "the rig goes back when the hold ends")

follow.eye_at.lag = 0.1
near(hold(0.5, follow).Position, Vector3.new(5, 3, -8), "lag leaves the camera behind the dash")
near(hold(2, follow).Position, Vector3.new(5, 3, -20), "lag catches up when the dash ends")
follow.eye_at.lag = nil

follow.roll = 90
near(hold(0.5, follow).RightVector, Vector3.new(0, 1, 0), "roll tilts the horizon")
follow.roll = nil

local kicked, kickedFov = hold(0.5, follow, { events = { { t = 0.5, type = "Kick", push = { 0, 0, -1 }, fov = -10 } } })
near(kicked.Position, Vector3.new(4, 3, -10), "a kick pushes the camera at the subject")
assert(math.abs(kickedFov - 40) < 1e-3, "a kick punches the lens in")

follow.handheld = 1
assert((hold(0.5, follow).LookVector - Vector3.new(-1, 0, 0)).Magnitude > 1e-4, "handheld moves the frame")
print("scene player tests passed")
