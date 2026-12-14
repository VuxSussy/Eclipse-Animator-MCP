local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

local CutscenePlayer = luau.load(fs.readFile("examples/CutscenePlayer.luau"), {
	debugName = "CutscenePlayer",
	environment = setmetatable({
		game = { GetService = function() error("Services must be fetched inside play()") end },
	}, { __index = getfenv() }),
})()
local helpers = CutscenePlayer._test

for _, name in { "linear", "sineInOut", "cubicIn", "cubicOut", "cubicInOut" } do
	assert(helpers.ease(name, 0) == 0, name .. " should start at zero")
	assert(helpers.ease(name, 1) == 1, name .. " should end at one")
end
assert(helpers.ease("cubicIn", 0.5) == 0.125)

local keys = {
	{ t = 1, eye = Vector3.new(0, 2, 0), look = Vector3.new(0, 0, 0), fov = 60 },
	{ t = 3, eye = Vector3.new(4, 2, 0), look = Vector3.new(0, 0, 4), fov = 40, ease = "linear" },
	{ t = 4, eye = Vector3.new(9, 2, 0), look = Vector3.new(0, 0, 9), fov = 30, cut = true },
}

local function assertCamera(t, expectedEye, expectedLook, expectedFov)
	local eye, look, fov = helpers.sampleCamera(keys, t)
	assert(eye == expectedEye and look == expectedLook and fov == expectedFov,
		"Unexpected camera sample at " .. tostring(t))
end

assertCamera(0, keys[1].eye, keys[1].look, 60)
assertCamera(2, Vector3.new(2, 2, 0), Vector3.new(0, 0, 2), 50)
assertCamera(3.99, keys[2].eye, keys[2].look, 40)
assertCamera(4, keys[3].eye, keys[3].look, 30)
assertCamera(7, keys[3].eye, keys[3].look, 30)
keys[2].ease = "cubicIn"
assertCamera(2, Vector3.new(0.5, 2, 0), Vector3.new(0, 0, 0.5), 57.5)
assert(helpers.sampleCamera({}, 0) == nil)

local fovKeys = { { t = 1, fov = 60 }, { t = 3, fov = 44, ease = "cubicIn" } }
assert(helpers.sampleNumber(fovKeys, 0) == 60)
assert(helpers.sampleNumber(fovKeys, 2) == 58)
assert(helpers.sampleNumber(fovKeys, 3) == 44)
assert(helpers.sampleNumber(fovKeys, 9) == 44)
assert(helpers.sampleNumber({}, 0) == nil)

local gate = helpers.FlashGate.new(2)
assert(gate:allow(0))
assert(gate:allow(0.25))
assert(not gate:allow(0.9))
assert(gate:allow(1))
assert(not gate:allow(1.125))
assert(gate:allow(1.25))

local events = { { t = 0 }, { t = 0.25 }, { t = 0.5 }, { t = 1 } }
local initial = helpers.dueEvents(events, -math.huge, 0)
assert(#initial == 1 and initial[1] == events[1])
local skippedFrame = helpers.dueEvents(events, 0, 0.75)
assert(#skippedFrame == 2 and skippedFrame[1] == events[2] and skippedFrame[2] == events[3])
assert(#helpers.dueEvents(events, 0.75, 0.75) == 0)
local lastFrame = helpers.dueEvents(events, 0.75, 1)
assert(#lastFrame == 1 and lastFrame[1] == events[4])
assert(#helpers.dueEvents(events, 1, 1.25) == 0)

print("cutscene helper tests passed")
