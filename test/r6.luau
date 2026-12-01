-- Runs the plugin's R6 modules offline in Lune: lune run test/r6.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local dir = "plugin/R6/"
local loaded = {}
local parent = setmetatable({}, { __index = function(_, name) return { __module = name } end })
local function load(name)
	if loaded[name] then
		return loaded[name]
	end
	local env = setmetatable({
		script = { Name = name, Parent = parent },
		require = function(t) return load(t.__module) end,
		CFrame = roblox.CFrame, Vector3 = roblox.Vector3, Instance = roblox.Instance, Enum = roblox.Enum,
		Color3 = roblox.Color3, Vector2 = roblox.Vector2, NumberSequence = roblox.NumberSequence, typeof = typeof,
	}, { __index = getfenv and getfenv() or _G })
	loaded[name] = luau.load(fs.readFile(dir .. name .. ".luau"), { debugName = name, environment = env })()
	return loaded[name]
end

local Bridge = load("R6Bridge")
local failed = 0
local function test(name, fn)
	local ok, err = pcall(fn)
	print((ok and "ok   " or "FAIL ") .. name .. (ok and "" or ": " .. tostring(err)))
	if not ok then failed += 1 end
end
local function json(v) return serde.encode("json", v) end

test("build a clip from named angles, audited and JSON-safe", function()
	local ks, audit = Bridge.build({
		name = "Wave",
		keys = {
			{ frame = 0, pose = { RightArm = { raise = 0 } } },
			{ frame = 20, pose = { RightArm = { raise = 160, spread = 20, pos = { up = 0.2 } }, Head = { turn = 10 } }, ease = { settle = 0.1 } },
			{ frame = 40, pose = { RightArm = { raise = 140, spread = 30 } } },
			{ frame = 60, pose = { RightArm = { raise = 0 }, Head = { turn = 0 } } },
		},
		markers = { { frame = 20, name = "Wave" } },
	})
	assert(ks.ClassName == "KeyframeSequence" and #ks:GetChildren() > 2, "keyframes")
	assert(type(audit.ok) == "boolean" and type(audit.notes) == "table", "audit shape")
	assert(audit.seconds > 1, "medium weight stretches a one-shot: " .. audit.seconds)
	json(audit)
end)

test("weight none keeps the keyed timing", function()
	local _, audit = Bridge.build({ name = "T", weight = "none", keys = { { frame = 0, pose = { Head = { nod = 0 } } }, { frame = 30, pose = { Head = { nod = 20 } } } } })
	assert(audit.seconds == 0.5, tostring(audit.seconds))
end)

test("a non-R6 part is refused", function()
	local ok, err = pcall(Bridge.build, { name = "X", keys = { { frame = 0, pose = { UpperTorso = { lean = 5 } } } } })
	assert(not ok and string.find(tostring(err), "Not an R6 part"), tostring(err))
end)

test("every kit clip builds and passes the motion audit", function()
	local R6Clip = load("R6Clip")
	for _, name in Bridge.kitNames() do
		local ks, audit = Bridge.kit(name)
		assert(ks.Name == name and type(audit.notes) == "table", name)
		local c = Bridge.KIT[name][name]()
		local motion = R6Clip.audit(c:bake(), c.meta)
		assert(motion.ok, name .. ": " .. table.concat(motion.notes, "; "))
	end
end)

test("reference kit checks use the full audit and flag uncleared clips", function()
	local _, idle = Bridge.kit("Idle")
	assert(idle.ok, table.concat(idle.notes, "; "))
	local _, run = Bridge.kit("Run")
	if not run.ok then
		assert(string.find(table.concat(run.notes, "; "), "penetrates Torso", 1, true))
	end
	local _, blocked = Bridge.kit("Idle", { Torso = roblox.Vector3.new(2, 8, 1) })
	assert(not blocked.ok and string.find(table.concat(blocked.notes, "; "), "penetrates Torso", 1, true))
end)

test("study measures a clip and fits its keys", function()
	local ks = Bridge.kit("Jab")
	local r = Bridge.study(ks, { fit = 4 })
	assert(#r.text > 50 and #r.keys >= 3, "study output")
	json(r)
end)

test("smooth rebuilds a clip on the curve, keeps length and markers", function()
	local ks = Bridge.kit("Cross")
	local before = Bridge.study(ks, {})
	local out, audit = Bridge.smooth(ks, { name = "Cross Smooth" })
	assert(out.Name == "Cross Smooth", out.Name)
	assert(math.abs(audit.seconds - before.length) < 0.02, audit.seconds .. " vs " .. before.length)
	assert(#audit.markers == #before.markers, "markers kept")
end)

test("optimizer thins straight runs and preserves direction changes, markers and easing", function()
	local sequence = roblox.Instance.new("KeyframeSequence")
	for i = 0, 10 do
		local frame = roblox.Instance.new("Keyframe")
		frame.Time = i * 0.1
		frame.Parent = sequence
		local root = roblox.Instance.new("Pose")
		root.Name, root.Weight, root.Parent = "Root", 0, frame
		local pose = roblox.Instance.new("Pose")
		pose.Name, pose.Weight, pose.Parent = "Arm", 1, root
		pose.CFrame = roblox.CFrame.new(math.min(i, 5) * 0.1, 0, 0)
		if i == 8 then pose.EasingStyle = roblox.Enum.PoseEasingStyle.Constant end
		if i == 3 then
			local marker = roblox.Instance.new("KeyframeMarker")
			marker.Name, marker.Value, marker.Parent = "Hit", "left", frame
		end
	end
	local reduced = sequence:Clone()
	local report = load("KeyframeReduction").run(reduced, { rotation_error = 2, position_error = 0.01 })
	assert(report.keyframes_before == 11 and report.keyframes_after == 7, json(report))
	assert(#sequence:GetChildren() == 11)
	local Sequence = load("Sequence")
	local original, optimized = Sequence.read(sequence), Sequence.read(reduced)
	assert(optimized.markers[1].value == "left" and optimized.markers[1].t == original.markers[1].t)
	assert(optimized.length == original.length)
	for i = 0, 100 do
		local a = Sequence.evaluate(original.tracks.Arm, i / 100)
		local b = Sequence.evaluate(optimized.tracks.Arm, i / 100)
		assert((a.Position - b.Position).Magnitude <= 0.01)
	end
end)

if failed > 0 then
	error(failed .. " R6 test(s) failed")
end
