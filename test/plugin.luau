-- Run the actual plugin loop with in-memory instances and Studio service doubles.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Instance, Enum, CFrame = roblox.Instance, roblox.Enum, roblox.CFrame

local function childrenOf(class)
	return function(parent)
		local list = {}
		for _, child in parent:GetChildren() do
			if child:IsA(class) then
				table.insert(list, child)
			end
		end
		return list
	end
end
roblox.implementMethod("KeyframeSequence", "GetKeyframes", childrenOf("Keyframe"))
roblox.implementMethod("Keyframe", "GetMarkers", childrenOf("KeyframeMarker"))
roblox.implementMethod("Keyframe", "GetPoses", childrenOf("Pose"))
roblox.implementMethod("Pose", "GetSubPoses", childrenOf("Pose"))
roblox.implementMethod("Keyframe", "AddMarker", function(keyframe, marker)
	marker.Parent = keyframe
end)

local function make(class, name, parent)
	local item = Instance.new(class)
	item.Name = name
	item.Parent = parent
	return item
end

local workspace = make("Workspace", "Workspace", nil)
local rig = make("Model", "Rig", workspace)
local humanoid = make("Humanoid", "Humanoid", rig)
make("Animator", "Animator", humanoid)
local root = make("Part", "HumanoidRootPart", rig)
local arm = make("Part", "Arm", rig)
local motor = make("Motor6D", "ArmJoint", root)
motor.Part0, motor.Part1 = root, arm
motor.C0, motor.C1 = CFrame.identity, CFrame.identity
local initial = CFrame.fromEulerAnglesXYZ(0, 0, 0.5)
local playing = CFrame.fromEulerAnglesXYZ(0, 0, 1)
motor.Transform = initial
roblox.implementMethod("Animator", "LoadAnimation", function()
	return {
		Length = 1,
		Play = function() end,
		AdjustSpeed = function() end,
		Stop = function() end,
		Destroy = function() end,
	}
end)
roblox.implementMethod("Animator", "StepAnimations", function()
	motor.Transform = playing
end)
local serverStorage = make("ServerStorage", "ServerStorage", nil)

local guid, latest, blocked = 0, nil, false
local http = {
	GenerateGUID = function()
		guid += 1
		return tostring(guid)
	end,
	UrlEncode = function(_, str) return str end,
	JSONDecode = function(_, value) return value end,
	JSONEncode = function(_, value) return value end,
	RequestAsync = function(_, request)
		if string.find(request.Url, "/poll", 1, true) then
			return { StatusCode = 200, Body = coroutine.yield() }
		elseif string.find(request.Url, "/permit", 1, true) then
			return { StatusCode = blocked and 409 or 204 }
		else
			latest = request.Body
			return { StatusCode = 204 }
		end
	end,
}

local denyUndo, failCommit, snapshot = false, false, nil
local undo = {
	TryBeginRecording = function()
		if denyUndo then return nil end
		local folder = rig:FindFirstChild("AnimSaves")
		snapshot = folder and { folder = folder, children = folder:GetChildren() } or {}
		return "undo-test"
	end,
	FinishRecording = function(_, id, action)
		assert(id == "undo-test" and snapshot)
		if action == Enum.FinishRecordingOperation.Commit then
			assert(not failCommit, "commit failed")
		else
			assert(action == Enum.FinishRecordingOperation.Cancel)
			local current = rig:FindFirstChild("AnimSaves")
			if current then
				for _, child in current:GetChildren() do child.Parent = nil end
				if not snapshot.folder then current.Parent = nil end
			end
			for _, child in snapshot.children or {} do child.Parent = snapshot.folder end
		end
		snapshot = nil
	end,
}

local signal = { Connect = function() end }
local script = { WaitForChild = function(self) return self end, R6 = {} }
local tasks = {}
local statusWidget
local studio = { Theme = { GetColor = function() return roblox.Color3.new() end }, ThemeChanged = signal }
local heartbeat
local services = {
	HttpService = http, ChangeHistoryService = undo, ServerStorage = serverStorage,
	KeyframeSequenceProvider = { RegisterKeyframeSequence = function() return "rbxassetid://1" end },
	Selection = { Set = function() end },
	RunService = {
		IsRunning = function() return false end,
		Heartbeat = { Connect = function(_, callback)
			heartbeat = callback
			return { Disconnect = function() heartbeat = nil end }
		end },
	},
}
local plugin = {
	GetSetting = function() end,
	Unloading = signal,
	CreateDockWidgetPluginGuiAsync = function()
		statusWidget = make("DockWidgetPluginGui", "Status", nil)
		return statusWidget
	end,
	CreateToolbar = function() return { CreateButton = function() return { Click = signal } end } end,
}
local r6 = {
	isR6 = function() return true end,
	kit = function(name)
		local sequence = make("KeyframeSequence", name, nil)
		make("Keyframe", "Start", sequence).Time = 0
		return sequence, { ok = name == "Idle", notes = { "clearance fixture" } }
	end,
}
local env = setmetatable({
	workspace = workspace, plugin = plugin, script = script,
	game = { Name = "Fixture", PlaceId = 0, GetService = function(_, name) return services[name] end },
	require = function() return r6 end,
	settings = function() return { Studio = studio } end,
	task = { spawn = function(f) table.insert(tasks, f) end },
	DateTime = { now = function() return { UnixTimestampMillis = 1 } end },
	DockWidgetPluginGuiInfo = { new = function() end },
	Instance = Instance, Enum = Enum, CFrame = CFrame, UDim2 = roblox.UDim2, Vector3 = roblox.Vector3, Font = roblox.Font, Color3 = roblox.Color3, UDim = roblox.UDim, Vector2 = roblox.Vector2,
}, { __index = getfenv() })
local source = fs.readFile("plugin/EclipseAnimatorMCP.server.luau")
luau.load(source, { debugName = "EclipseAnimatorMCP", environment = env })()
local function statusHas(text)
	for _, child in statusWidget:GetDescendants() do
		if child:IsA("TextLabel") and string.find(child.Text, text, 1, true) then
			return true
		end
	end
	return false
end
assert(statusHas("Waiting for MCP") and statusHas("MCP activity will appear here."))
local runner = coroutine.create(tasks[#tasks])
assert(coroutine.resume(runner))

local function command(tool, args)
	local ok, message = coroutine.resume(runner, { id = tool, tool = tool, deadline = 2, args = args })
	assert(ok, message)
	assert(latest and latest.id == tool)
	return latest
end

local spec = {
	rig = "Rig", name = "Walk",
	keyframes = {
		{ time = 0, poses = { Arm = { weight = 0.5 } } },
		{ time = 1, name = "End", poses = {}, markers = { { name = "Step", value = "left" } } },
	},
}
blocked = true
assert(not command("save_animation", spec).ok and not rig:FindFirstChild("AnimSaves"))
assert(statusHas("MCP connected") and statusHas("Error: Studio command cancelled"))
blocked = false
assert(command("save_animation", spec).ok)
local folder = rig:FindFirstChild("AnimSaves")
local original = folder:FindFirstChild("Walk")
assert(original and #folder:GetChildren() == 1)
local read = command("get_animation", { rig = "Rig", name = "Walk" }).result
assert(read.keyframes[1].poses.Arm.weight == 0.5)
assert(read.keyframes[2].time == 1 and read.keyframes[2].name == "End")
assert(read.keyframes[2].markers[1].name == "Step" and read.keyframes[2].markers[1].value == "left")

assert(not command("save_animation", spec).ok and original.Parent == folder)
spec.overwrite = true
denyUndo = true
assert(not command("save_animation", spec).ok and original.Parent == folder)
denyUndo, failCommit = false, true
assert(not command("save_animation", spec).ok and original.Parent == folder and #folder:GetChildren() == 1)
failCommit = false

spec.draft = true
local draft = command("save_animation", spec).result
assert(draft.draft_id and original.Parent == folder)
assert(command("preview_animation", { rig = "Rig", draft_id = draft.draft_id, at = 0 }).result.at == 0)
assert((motor.Transform.RightVector - playing.RightVector).Magnitude < 1e-4)
assert(command("preview_animation", { rig = "Rig", name = "Walk", at = 0.5 }).result.at == 0.5)
heartbeat(7)
assert((motor.Transform.RightVector - initial.RightVector).Magnitude < 1e-4 and not heartbeat)
local saveDraft = { rig = draft.rig_id, draft_id = draft.draft_id }
assert(not command("save_animation_draft", saveDraft).ok)
saveDraft.overwrite = true
assert(command("save_animation_draft", saveDraft).ok and original.Parent == nil and #folder:GetChildren() == 1)
assert(not command("save_animation_draft", saveDraft).ok)

local duplicate = make("Model", "Rig", workspace)
make("Humanoid", "Humanoid", duplicate)
assert(not command("get_animation", { rig = "Workspace.Rig", name = "Walk" }).ok)
assert(command("get_animation", { rig = draft.rig_id, name = "Walk" }).ok)

local kit = command("import_r6_kit", { rig = draft.rig_id, names = { "Idle", "Run" } }).result
assert(kit[1].saved and kit[2].skipped == "Run" and not folder:FindFirstChild("Run"))
local flagged = command("import_r6_kit", { rig = draft.rig_id, names = { "Run" }, draft = true }).result[1]
assert(flagged.draft_id and not flagged.audit.ok)
assert(not command("save_animation_draft", { rig = draft.rig_id, draft_id = flagged.draft_id }).ok)
assert(command("import_r6_kit", { rig = draft.rig_id, names = { "Run" }, allow_audit_warnings = true }).result[1].saved)
print("ok   Studio handlers preserve metadata, protect existing clips, preview drafts, and enforce the R6 audit")
