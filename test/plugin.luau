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
local emissions, clears = {}, {}
roblox.implementMethod("ParticleEmitter", "Emit", function(emitter, count)
	table.insert(emissions, { emitter = emitter, count = count })
end)
roblox.implementMethod("ParticleEmitter", "Clear", function(emitter)
	clears[emitter] = true
end)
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
local currentTrack, playbackStep
roblox.implementMethod("Animator", "LoadAnimation", function()
	currentTrack = {
		TimePosition = 0,
		Length = 1,
		Play = function() end,
		AdjustSpeed = function() end,
		Stop = function() end,
		Destroy = function() end,
	}
	return currentTrack
end)
roblox.implementMethod("Animator", "StepAnimations", function(_, dt)
	if dt > 0 then
		currentTrack.TimePosition = playbackStep and playbackStep() or (currentTrack.TimePosition + dt) % currentTrack.Length
	end
	motor.Transform = playing
end)
local replicatedStorage = make("ReplicatedStorage", "ReplicatedStorage", nil)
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
		snapshot = {}
		for _, child in rig:GetDescendants() do snapshot[child] = child.Parent end
		return "undo-test"
	end,
	FinishRecording = function(_, id, action)
		assert(id == "undo-test" and snapshot)
		if action == Enum.FinishRecordingOperation.Commit then
			assert(not failCommit, "commit failed")
		else
			assert(action == Enum.FinishRecordingOperation.Cancel)
			for _, child in rig:GetDescendants() do
				if not snapshot[child] and (child.Parent == rig or snapshot[child.Parent]) then child.Parent = nil end
			end
			for child, parent in snapshot do child.Parent = parent end
		end
		snapshot = nil
	end,
}

local signal = { Connect = function() end }
local script = { WaitForChild = function(self) return self end, R6 = {}, Vfx = {} }
local tasks = {}
local statusWidget
local studio = { Theme = { GetColor = function() return roblox.Color3.new() end }, ThemeChanged = signal }
local heartbeat
local services = {
	HttpService = http, ChangeHistoryService = undo, ServerStorage = serverStorage,
	Workspace = workspace, ReplicatedStorage = replicatedStorage,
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
	study = function() return {} end,
	kit = function(name)
		local sequence = make("KeyframeSequence", name, nil)
		make("Keyframe", "Start", sequence).Time = 0
		return sequence, { ok = name == "Idle", notes = { "clearance fixture" } }
	end,
}
local vfx
local env = setmetatable({
	workspace = workspace, plugin = plugin, script = script,
	game = { Name = "Fixture", PlaceId = 0, GetService = function(_, name) return services[name] end },
	require = function(module) return module == script.Vfx and vfx or r6 end,
	settings = function() return { Studio = studio } end,
	task = {
		spawn = function(f) table.insert(tasks, f) end,
		wait = function()
			assert(heartbeat, "A preview must be running")
			heartbeat(0.05)
			return 0.05
		end,
	},
	DateTime = { now = function() return { UnixTimestampMillis = 1 } end },
	DockWidgetPluginGuiInfo = { new = function() end },
	Instance = Instance, Enum = Enum, CFrame = CFrame, UDim2 = roblox.UDim2, Vector3 = roblox.Vector3, Font = roblox.Font, Color3 = roblox.Color3, UDim = roblox.UDim, Vector2 = roblox.Vector2,
}, { __index = getfenv() })
vfx = luau.load(fs.readFile("plugin/Vfx.luau"), { debugName = "Vfx", environment = env })()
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
assert(read.eclipse_project == nil)
local eclipseData = make("Folder", "EclipseKeyframeData", original)
assert(command("get_animation", { rig = "Rig", name = "Walk" }).result.eclipse_project == true)
eclipseData:Destroy()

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

local sequence = folder:FindFirstChild("Walk")
local first = sequence:FindFirstChild("Keyframe")
local firstPose = first:FindFirstChild("HumanoidRootPart"):FindFirstChild("Arm")
local endKey = sequence:FindFirstChild("End")
local secondStep = make("KeyframeMarker", "Step", first)
secondStep.Value = "right"
local dust = make("ParticleEmitter", "Dust.Puff", replicatedStorage)
dust.Lifetime = roblox.NumberRange.new(0.5, 1.5)
dust.Enabled = true
dust:SetAttribute("EmitCount", 3)
local runtime = make("Folder", "Temporary", replicatedStorage)
runtime:SetAttribute("EclipseEmitRuntime", true)
make("ParticleEmitter", "Ignore", runtime)
make("ParticleEmitter", "Ignore", first)

local listing = command("list_vfx", {}).result
assert(#listing.effects == 1 and listing.effects[1].path == "ReplicatedStorage.Dust.Puff")
assert(listing.effects[1].emitters[1].EmitCount == 3 and listing.effects[1].emitters[1].LifetimeMax == 1.5)
assert(#command("list_vfx", { root = runtime:GetFullName() }).result.effects == 0)

local dustCue = { effect = dust:GetFullName(), part = "Arm", time = 0.25, label = "Dust",
	emit_count = 7, emit_duration = 0.4, offset = { pos = { 1, 0, 0 } } }
local vfxArgs = { rig_id = draft.rig_id, name = "Walk", cues = {
	dustCue,
	{ effect = dust:GetFullName(), part = "Arm", marker = "Step", label = "Steps" },
	{ effect = dust:GetFullName(), part = "Arm", marker = "End", label = "Finish" },
	{ effect = dust:GetFullName(), part = "Arm", time = 2, label = "Late" },
	{ effect = dust:GetFullName(), part = "Arm", marker = "Missing", label = "Unknown" },
} }
blocked = true
assert(not command("add_vfx_cues", vfxArgs).ok and not arm:FindFirstChild("Dust"))
blocked = false
failCommit = true
assert(not command("add_vfx_cues", vfxArgs).ok and not arm:FindFirstChild("Dust") and #sequence:GetKeyframes() == 2)
failCommit = false
local result = command("add_vfx_cues", vfxArgs)
assert(result.ok, result.error)
local cues = result.result.cues
assert(cues[1].times[1] == 0.25 and cues[1].emitters == 1 and #cues[1].warnings == 0)
assert(#cues[2].times == 2 and cues[2].times[1] == 0 and cues[2].times[2] == 1)
assert(cues[3].times[1] == 1 and #cues[4].warnings == 1 and #cues[5].warnings == 1)
assert(folder:FindFirstChild("Walk") == sequence and firstPose.Weight == 0.5 and firstPose.Parent.Parent == first)
assert(secondStep.Parent == first and endKey:FindFirstChild("Step"))
local cueRead = command("get_animation", { rig = draft.rig_id, name = "Walk" }).result
assert(#cueRead.vfx_cues == 4 and cueRead.keyframes[2].time == 0.25 and next(cueRead.keyframes[2].poses) == nil)
assert(cueRead.keyframes[2].markers[1].name == "VFX" and cueRead.keyframes[2].markers[1].value == "Dust")

local attachment = arm:FindFirstChild("Dust")
local emitter = attachment:FindFirstChild("Dust.Puff")
assert(attachment.CFrame.Position.X == 1 and attachment:GetAttribute("VfxCue") == "Dust")
assert(not emitter.Enabled and emitter:GetAttribute("EmitCount") == 7)
local selected = command("list_vfx", { rig_id = draft.rig_id, root = arm:GetFullName() })
assert(selected.ok, selected.error)
assert(#selected.result.effects == 3 and selected.result.effects[1].part == "Arm")
assert(selected.result.effects[1].rig_id == draft.rig_id and selected.result.effects[1].vfx_cue == "Dust")

-- The preview actually emits and freezes, then clears and restores on stop.
emitter.TimeScale = 0.75
emitter.Enabled = true
local fixed = command("preview_animation", { rig = draft.rig_id, name = "Walk", at = 0.25 })
assert(fixed.ok, fixed.error)
assert(table.find(fixed.result.vfx_fired, "Dust") and #fixed.result.vfx_fired == 2)
assert(emitter.TimeScale == 0 and not emitter.Enabled)
assert(emissions[#emissions].emitter == emitter and emissions[#emissions].count == 7)
heartbeat(7)
assert(emitter.TimeScale == 0.75 and emitter.Enabled and clears[emitter])
table.clear(emissions)
assert(#command("preview_animation", { rig = draft.rig_id, name = "Walk", at = 0.25, vfx = false }).result.vfx_fired == 0)
assert(#emissions == 0 and emitter.TimeScale == 0.75)

assert(vfx.crossed(-math.huge, 0, 0) and vfx.crossed(0, 0.5, 0.5))
assert(not vfx.crossed(0.5, 0.6, 0.5))
assert(vfx.crossed(0.9, 0.1, 1) and vfx.crossed(0.9, 0.1, 0))
assert(not vfx.crossed(0.9, 0.1, 0.4) and vfx.crossed(0.9, 0.1, 0.4, true))

dustCue.time, dustCue.emit_count = 0.5, 9
vfxArgs.draft, vfxArgs.cues = true, { dustCue }
local pending = command("add_vfx_cues", vfxArgs).result
assert(pending.draft_id and attachment.Parent == arm and emitter:GetAttribute("EmitCount") == 7)
local draftPreview = command("preview_animation", { rig = draft.rig_id, draft_id = pending.draft_id, at = 0.5 })
assert(draftPreview.ok, draftPreview.error)
assert(table.find(draftPreview.result.vfx_fired, "Dust") and emissions[#emissions].count == 9)
local savedVfx = command("save_animation_draft", { rig = draft.rig_id, draft_id = pending.draft_id })
assert(savedVfx.ok, savedVfx.error)
assert(folder:FindFirstChild("Walk") == sequence and attachment.Parent == nil and not heartbeat)
assert(arm:FindFirstChild("Dust"):FindFirstChild("Dust.Puff"):GetAttribute("EmitCount") == 9)
local final = command("get_animation", { rig = draft.rig_id, name = "Walk" }).result
assert(#final.vfx_cues == 4 and final.vfx_cues[2].time == 0.5 and final.vfx_cues[2].label == "Dust")
assert(#command("study_animation", { rig = draft.rig_id, name = "Walk" }).result.vfx_cues == 4)

local samples = { 0.1, 0.44, 0.95, 0.08 }
playbackStep = function() return table.remove(samples, 1) or error("The wrap should have fired the last cue") end
local loop = command("preview_animation", { rig = draft.rig_id, name = "Walk", seconds = 2 })
assert(loop.ok, loop.error)
assert(table.find(loop.result.vfx_fired, "Finish") and #loop.result.vfx_fired == 3 and #samples == 0)
playbackStep = nil

local ribbon = make("Part", "Ribbon", replicatedStorage)
ribbon.CFrame = CFrame.identity
local beam = make("Beam", "Line", ribbon)
beam.Attachment0 = make("Attachment", "Left", ribbon)
beam.Attachment1 = make("Attachment", "Right", ribbon)
beam.Attachment0.WorldCFrame = CFrame.new(-1, 0, 0)
beam.Attachment1.WorldCFrame = CFrame.new(1, 0, 0)
local outside = make("Beam", "Outside", ribbon)
outside.Attachment0, outside.Attachment1 = beam.Attachment0, make("Attachment", "Other", root)
local sparks = make("Sparkles", "Unsupported", ribbon)
sparks.Enabled = true
local extra = command("add_vfx_cues", { rig_id = draft.rig_id, name = "Walk", replace = false, cues = {
	{ effect = ribbon:GetFullName(), part = "Arm", time = 0.125, emit_duration = 0.3, emit_delay = 0.125 },
	{ effect = dust:GetFullName(), part = "Arm", time = 0.5, label = "Dust" },
} })
assert(extra.ok, extra.error)
assert(#extra.result.cues[1].warnings == 2 and #extra.result.cues[2].warnings == 1)
local ribbonCue = arm:FindFirstChild("Ribbon")
local line = ribbonCue:FindFirstChild("Line")
assert(line.Attachment0.Parent == ribbonCue and line.Attachment1.Parent == ribbonCue and not line.Enabled)
assert(line.Attachment0.CFrame.Position.X == -1 and line.Attachment1.CFrame.Position.X == 1)
assert(#command("get_animation", { rig = draft.rig_id, name = "Walk" }).result.vfx_cues == 5)
local beforeBeam = command("preview_animation", { rig = draft.rig_id, name = "Walk", at = 0.125 })
assert(beforeBeam.ok and not table.find(beforeBeam.result.vfx_fired, "Ribbon") and not line.Enabled)
local afterBeam = command("preview_animation", { rig = draft.rig_id, name = "Walk", at = 0.375 })
assert(afterBeam.ok and table.find(afterBeam.result.vfx_fired, "Ribbon") and line.Enabled)
heartbeat(7)
assert(not line.Enabled)
print("ok   VFX discovery, marker timing, pose preservation, loop crossing, preview cleanup, and draft save")
