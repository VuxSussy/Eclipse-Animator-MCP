local Scene = require("../plugin/Scene")

local function close(actual, expected)
	assert(math.abs(actual - expected) < 1e-8, string.format("expected %.9f, got %.9f", expected, actual))
end

close(Scene.ease(nil, 0.25), 0.25)
close(Scene.ease("sineInOut", 0.5), 0.5)
close(Scene.ease("cubicIn", 0.5), 0.125)
close(Scene.ease("cubicOut", 0.5), 0.875)
close(Scene.ease("cubicInOut", 0.25), 0.0625)
close(Scene.ease("cubicInOut", 0.75), 0.9375)

local path = {
	{ t = 1, pos = { 0, 2, 0 }, pitch = 10 },
	{ t = 2, pos = { 4, 2, 0 }, yaw = 90, arc = 3 },
	{ t = 2, pos = { 12, 2, 0 }, cut = true, roll = 25 },
	{ t = 3, pos = { 20, 2, 0 }, yaw = 180, cut = true },
}
local before = Scene.sampleTrack(path, 0, { yaw = 30 })
assert(before.pos[1] == 0 and before.yaw == 30, "hold before the first path key")
local arc = Scene.sampleTrack(path, 1.5, { yaw = 30 })
close(arc.pos[1], 2)
close(arc.pos[2], 5)
assert(arc.yaw == 60 and arc.pitch == 10, "interpolate from initial rotation")
local onCut = Scene.sampleTrack(path, 2)
assert(onCut.pos[1] == 12 and onCut.yaw == 90 and onCut.pitch == 10 and onCut.roll == 25, "take the later key at the cut and carry omitted angles")
assert(Scene.sampleTrack(path, 2.99).pos[1] == 12, "hold until a cut")
local after = Scene.sampleTrack(path, 5)
assert(after.pos[1] == 20 and after.yaw == 180 and after.roll == 25, "hold the last path key")
assert(Scene.sampleTrack({}, 0) == nil, "an empty key list has no sample")

local camera = {
	{ t = 0, eye = { 0, 2, 0 }, look = { 0, 2, -10 }, fov = 50 },
	{ t = 2, eye = { 4, 2, 0 }, look_at = { target = "Workspace.Head", offset = { 0, 2, 0 } } },
	{ t = 2, eye = { 8, 2, 0 }, look_at = { target = "Workspace.Head", offset = { 0, 2, 0 } }, cut = true },
	{ t = 4, eye = { 12, 2, 0 }, look = { 0, 2, -10 }, fov = 70 },
}
local function resolve(target, offset, t)
	assert(target == "Workspace.Head", "resolve the requested target")
	return { 2 * t, offset[2], -10 }
end
local eye, look, fov = Scene.sampleCamera(camera, 1, resolve)
assert(eye[1] == 2 and look[1] == 1 and look[2] == 2 and fov == 50, "interpolate a moving look point")
eye, look, fov = Scene.sampleCamera(camera, 2, resolve)
assert(eye[1] == 8 and look[1] == 4 and fov == 50, "take the later camera key at the cut")
eye, look, fov = Scene.sampleCamera(camera, 3, resolve)
assert(eye[1] == 10 and look[1] == 3 and fov == 50, "carry FOV when the starting key omits it")
assert(select(3, Scene.sampleCamera(camera, 5, resolve)) == 70, "hold the last camera FOV")
assert(select(3, Scene.sampleCamera({ camera[1], camera[4] }, 2, resolve)) == 60, "interpolate explicitly keyed FOV")

local time = { { t = 1, rate = 0.25 }, { t = 2, rate = 2 }, { t = 2, rate = 1 } }
local clock, duration = Scene.sceneClock(time, 0, 2, 3)
close(duration, 3)
close(clock(0.25), 0.5)
close(clock(0.5), 1)
close(clock(1.5), 1.5)
close(clock(2.5), 2)
close(clock(10), 3)
local midClock, midDuration = Scene.sceneClock(time, 1.5, 2, 3)
close(midDuration, 1.5)
close(midClock(0.5), 1.75)
close(Scene.sceneClock(time, 1, 2)(0.25), 1.125)

local events = {
	{ t = 0, type = "Letterbox", fade = 0.5, height = 0.1 },
	{ t = 0, type = "Grade", saturation = -1, contrast = 1, tint = { 55, 155, 255 }, fade = 2 },
	{ t = 1, type = "Grade", saturation = 1, brightness = 0.2, fade = 1 },
	{ t = 1, type = "Flash", frames = 2, color = { 240, 10, 20 } },
	{ t = 1, type = "Shake", duration = 0.6, amplitude = 0.5 },
	{ t = 1, type = "Impact", duration = 0.4 },
	{ t = 1, type = "Line", speaker = "Keeper", text = "Not today.", duration = 1.5 },
	{ t = 2.5, type = "Letterbox", fade = 0, height = 0 },
}
local due = Scene.dueEvents(events, -math.huge, 0)
assert(#due == 2 and due[1] == events[1] and due[2] == events[2], "start events fire in author order")
assert(#Scene.dueEvents(events, 0, 0.999) == 0, "events stay pending before the cue")
assert(#Scene.dueEvents(events, 0, 1) == 5, "include the right crossing boundary")
assert(#Scene.dueEvents(events, 1, 1) == 0, "exclude the left crossing boundary")
assert(#Scene.dueEvents(events, 2, 0) == 0, "a rewind does not fire events")

local function effect(t) return Scene.effectState(events, t) end
close(effect(0.25).letterbox, 0.05)
close(effect(1).letterbox, 0.1)
close(effect(2.5).letterbox, 0)
local grade = effect(1.5).grade
close(grade.saturation, 0.25)
close(grade.contrast, 0.75)
close(grade.brightness, 0.1)
close(grade.tint[1], 105)
assert(effect(1).flash.visible and effect(1).flash.color[2] == 10, "flash starts at the cue with its authored color")
assert(effect(1 + 1 / 60).flash.visible and not effect(1 + 2 / 60).flash.visible, "flash ends after two scene frames")
assert(effect(1).line.text == "Keeper: Not today." and effect(2.5).line.text == nil, "line duration and speaker formatting")
assert(effect(0.9).impact.phase == nil and effect(1).impact.phase == "dark", "impact starts in the dark phase")
assert(effect(1.2).impact.phase == "light" and effect(1.4).impact.phase == nil, "impact shifts to light halfway and ends on time")
local shake = effect(1.25).shake.offsetCFrameParams
close(shake[1], math.noise(1.25 * 25 + 1, 0.4) * 0.5 * (1 - 0.25 / 0.6))
close(effect(1.6).shake.offsetCFrameParams[1], 0)
close(effect(1.25).shake.offsetCFrameParams[1], shake[1])

local function has(messages, fragment)
	for _, message in messages do
		if string.find(message, fragment, 1, true) then return true end
	end
	return false
end

local scene, errors, warnings = Scene.decode({
	name = "Broken",
	cast = { { rig = "Rig", path = { { t = 1, pos = { 0, 0, 0 } }, { t = 0 } } } },
	props = { { part = "Missing" } },
	camera = { keys = { { t = 0, eye = { 0, 0, 1 } } } },
	time = { { t = 0, rate = 0 } },
	events = { { t = 1, type = "Line" } },
}, nil, function() end)
assert(scene == nil, "invalid scene must be rejected")
for _, fragment in { ".clip", "unsorted", ".pos", "could not resolve part", ".path", "look_at", ".rate", ".text" } do
	assert(has(errors, fragment), table.concat(errors, "\n"))
end
assert(not Scene.decode({ name = "No cast" }), "cast is required")
assert(not Scene.decode({ name = "Bad path", cast = {}, props = { { part = "Prop", path = {} } } }), "prop paths need a key")
local unresolved = Scene.decode({
	name = "Bad camera", cast = {},
	camera = { keys = { { t = 0, eye = { 0, 0, 0 }, look_at = { target = "Missing" } } } },
}, nil, function() end)
assert(not unresolved, "camera target must resolve")

local castMarkers = {
	{
		rig = "Striker", start = 0.1,
		markers = { { name = "Kick", time = 2.5 }, { name = "Kick", time = 2.5 }, { name = "Beat", time = 0 }, { name = "Solo", time = 0 }, { name = "Solo", time = 1 } },
	},
	{
		rig = "Keeper", start = 0.5,
		markers = { { name = "Kick", time = 2.15 }, { name = "Beat", time = 0.1 + 1 / 60 - 0.5 } },
	},
}
warnings = Scene.markerWarnings(castMarkers)
assert(#warnings == 1 and warnings[1] == "Kick: Striker 2.600 s, Keeper 2.650 s", "report both mismatched contact times")
local repeats = { { name = "Beat", time = 0 }, { name = "Beat", time = 1 } }
assert(#Scene.markerWarnings({ { rig = "A", markers = repeats }, { rig = "B", markers = repeats } }) == 0, "aligned repeated contacts do not warn")

scene, errors, warnings = Scene.decode({
	name = "Match", cast = { { rig = "Striker", clip = "Kick", start = 0.1 }, { rig = "Keeper", clip = "Save", start = 0.5 } },
	events = { { t = 5, type = "Flash" } },
}, function(member)
	local index = if member.rig == "Striker" then 1 else 2
	return { length = 3, markers = castMarkers[index].markers }
end)
assert(#errors == 0 and scene.length == 3.5, "duration defaults to the latest cast end")
assert(has(warnings, "Kick") and has(warnings, "No camera") and has(warnings, "past scene length"), "emit all scene warnings")
scene = Scene.decode({ name = "Camera only", cast = {}, camera = { keys = camera } })
assert(scene.length == 4, "duration falls back to camera keys")
assert(Scene.decode({ name = "Effects only", cast = {}, events = events }).length == 2.5, "duration falls back to events")

-- Spline: through every key, no stop at the middle one, straight at the ends, and never across a cut.
local sweep = {
	{ t = 0, eye = { 0, 0, 0 }, look = { 0, 0, -10 }, fov = 40 },
	{ t = 1, eye = { 10, 0, 0 }, look = { 0, 0, -10 }, fov = 60, ease = "spline", roll = 10 },
	{ t = 2, eye = { 20, 5, 0 }, look = { 0, 0, -10 }, fov = 60, ease = "spline" },
	{ t = 2, eye = { 90, 0, 0 }, look = { 0, 0, -10 }, cut = true, roll = 0, handheld = 0.5 },
	{ t = 3, eye = { 94, 0, 0 }, look = { 0, 0, -10 }, ease = "spline" },
}
local function sweepAt(t) return Scene.sampleCamera(sweep, t) end
close(sweepAt(1)[1], 10)
local step = 1e-4
local into = (sweepAt(1)[1] - sweepAt(1 - step)[1]) / step
local out = (sweepAt(1 + step)[1] - sweepAt(1)[1]) / step
assert(math.abs(into - 10) < 0.01 and math.abs(out - 10) < 0.01, "a spline passes a key at speed")
assert(sweepAt(2 - 1e-6)[1] < 20.001 and sweepAt(2)[1] == 90, "a spline stays inside its shot")
close(sweepAt(2.5)[1], 92)
assert(select(4, sweepAt(1)) == 10 and select(4, sweepAt(1.5)) == 10 and select(4, sweepAt(2)) == 0, "roll carries until a key changes it")
assert(select(5, sweepAt(1)) == 0 and select(5, sweepAt(3)) == 0.5, "handheld carries")
local bare = { { t = 0, eye = { 0, 0, 0 }, look = { 0, 0, -1 } }, { t = 1, eye = { 1, 0, 0 }, look = { 0, 0, -1 }, fov = 50 },
	{ t = 2, eye = { 2, 0, 0 }, look = { 0, 0, -1 }, fov = 30, ease = "spline" } }
close(select(3, Scene.sampleCamera(bare, 1.5)), 40)

local followed = Scene.sampleCamera({ { t = 0, eye_at = { target = "Root", offset = { 1, 2, 3 }, lag = 0.2 }, look = { 0, 0, 0 } } }, 4,
	function(target, offset, t, lag) return { t - lag, offset[2], offset[3] } end)
close(followed[1], 3.8)
assert(followed[2] == 2, "eye_at resolves like look_at")

local film = Scene.filmClock({ { t = 1, rate = 0.25 }, { t = 1.5, rate = 1 } })
close(film(1), 1)
close(film(1.5), 3)
close(film(2), 3.5)
close(Scene.filmClock(nil)(2), 2)

local blow = { { t = 1, type = "Kick", push = { 0, 0, -1 }, pitch = 10, roll = 90, fov = -12, duration = 0.5 } }
local contact = Scene.effectState(blow, 1).shake
close(contact.offsetCFrameParams[3], -1)
close(contact.fov, -12)
close(contact.pitch, math.rad(10))
close(contact.offsetCFrameParams[4], math.rad(90))
assert(Scene.effectState(blow, 1.2).shake.fov > 0, "a kick springs back past rest")
assert(Scene.effectState(blow, 0.99).shake.fov == 0 and Scene.effectState(blow, 1.5).shake.fov == 0, "a kick starts on contact and ends on time")
close(Scene.effectState(blow, 1.25, film).shake.fov, 0)
assert(Scene.effectState(blow, 1.05, film).shake.fov ~= Scene.effectState(blow, 1.05).shake.fov, "a kick runs in film time")
local rattle = { { t = 0, type = "Shake", duration = 0.2, pitch = 5 }, { t = 0.1, type = "Shake", duration = 0.4, pitch = 5 } }
local last = Scene.effectState(rattle, 0.199999).shake.pitch
assert(math.abs(Scene.effectState(rattle, 0.200001).shake.pitch - last) < 1e-3, "a shake does not jump when an earlier one ends")

local p1, y1 = Scene.handheld(1, 3.3)
local p2, y2 = Scene.handheld(1, 3.3)
assert(p1 == p2 and y1 == y2 and p1 ~= y1, "handheld is the same on every take")
for i = 0, 400 do
	local pitch, yaw = Scene.handheld(1, i / 30)
	assert(math.abs(pitch) < 2.2 and math.abs(yaw) < 2.2, "handheld stays small")
end

local _, bad = Scene.decode({ name = "Bad", cast = {}, camera = { keys = {
	{ t = 0, eye = { 0, 0, 0 }, eye_at = { target = "A" }, look = { 0, 0, 1 }, roll = 400 },
	{ t = 1, eye_at = { target = "A", lag = 9 }, look = { 0, 0, 1 }, handheld = -1 },
} }, events = { { t = 0, type = "Kick", push = { 1, 2 } } } })
for _, fragment in { "eye or eye_at", ".roll", ".lag", ".handheld", ".push" } do
	assert(has(bad, fragment), fragment .. ": " .. table.concat(bad, "\n"))
end

print("scene tests passed")
