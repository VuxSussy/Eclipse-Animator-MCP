local Scene = {}

local eases = {
	linear = function(a) return a end,
	sineInOut = function(a) return (1 - math.cos(math.pi * a)) / 2 end,
	cubicIn = function(a) return a ^ 3 end,
	cubicOut = function(a) return 1 - (1 - a) ^ 3 end,
	cubicInOut = function(a) return if a < 0.5 then 4 * a ^ 3 else 1 - (-2 * a + 2) ^ 3 / 2 end,
	expoIn = function(a) return if a <= 0 then 0 else 2 ^ (10 * a - 10) end,
	expoOut = function(a) return if a >= 1 then 1 else 1 - 2 ^ (-10 * a) end,
}

function Scene.ease(name, alpha)
	return (eases[name] or eases.linear)(alpha)
end

local function segment(keys, t)
	local first = keys[1]
	if not first or t < first.t then return 1, 1, 0 end
	for i = 2, #keys do
		local b = keys[i]
		if t < b.t then
			if b.cut then return i - 1, i - 1, 0 end
			local a = keys[i - 1]
			return i - 1, i, Scene.ease(b.ease, (t - a.t) / (b.t - a.t))
		end
	end
	return #keys, #keys, 0
end

local function lerp(a, b, alpha)
	return a + (b - a) * alpha
end

local function lerpVector(a, b, alpha)
	return { lerp(a[1], b[1], alpha), lerp(a[2], b[2], alpha), lerp(a[3], b[3], alpha) }
end

local function carried(keys, index, field, default)
	for i = index, 1, -1 do
		if keys[i][field] ~= nil then return keys[i][field] end
	end
	return default
end

function Scene.sampleTrack(keys, t, initial)
	local i, j, alpha = segment(keys, t)
	local a, b = keys[i], keys[j]
	if not a then return nil end
	local sample = { pos = lerpVector(a.pos, b.pos, alpha) }
	if i ~= j and b.arc then sample.pos[2] += b.arc * math.sin(math.pi * alpha) end
	for _, field in { "yaw", "pitch", "roll" } do
		local start = carried(keys, i, field, initial and initial[field] or 0)
		sample[field] = lerp(start, b[field] or start, alpha)
	end
	return sample
end

-- How much each key counts at time t. A "spline" key is reached on a Catmull-Rom curve through its neighbours in the
-- same shot, so a move over several keys never stops at one, and a shot is already moving when it is cut to.
local function cameraMix(keys, t)
	local i, j, alpha = segment(keys, t)
	if i == j or alpha == 0 then return { [i] = 1 } end
	local a, b = keys[i], keys[j]
	if b.ease ~= "spline" then return { [i] = 1 - alpha, [j] = alpha } end
	local s = (t - a.t) / (b.t - a.t)
	local before = if i > 1 and not a.cut then i - 1 else i
	local after = if keys[j + 1] and not keys[j + 1].cut then j + 1 else j
	local mix = {}
	local function add(index, weight) mix[index] = (mix[index] or 0) + weight end
	add(i, 2 * s ^ 3 - 3 * s ^ 2 + 1)
	add(j, 3 * s ^ 2 - 2 * s ^ 3)
	local leave = (s ^ 3 - 2 * s ^ 2 + s) * (b.t - a.t) / (b.t - keys[before].t)
	add(j, leave)
	add(before, -leave)
	local arrive = (s ^ 3 - s ^ 2) * (b.t - a.t) / (keys[after].t - a.t)
	add(after, arrive)
	add(i, -arrive)
	return mix
end

-- resolvePoint(target, offset, t, lag) gives the world point a look_at or eye_at key follows.
-- Returns eye, look, fov, roll (degrees) and handheld (0 = tripod).
function Scene.sampleCamera(keys, t, resolvePoint)
	if not keys[1] then return nil end
	local i, j, alpha = segment(keys, t)
	local mix = cameraMix(keys, t)
	local eye, look = { 0, 0, 0 }, { 0, 0, 0 }
	local function add(total, point, weight)
		for axis = 1, 3 do total[axis] += point[axis] * weight end
	end
	local function at(point, follow)
		return point or resolvePoint(follow.target, follow.offset, t, follow.lag)
	end
	for index, weight in mix do
		local key = keys[index]
		add(eye, at(key.eye, key.eye_at), weight)
		add(look, at(key.look, key.look_at), weight)
	end
	-- Lens, tilt and hand go straight from key to key: a curve through them would overshoot.
	local fov = carried(keys, i, "fov")
	if keys[i].fov and keys[j].fov then fov = lerp(keys[i].fov, keys[j].fov, alpha) end
	local function level(field)
		return lerp(carried(keys, i, field, 0), carried(keys, j, field, 0), alpha)
	end
	return eye, look, fov, level("roll"), level("handheld")
end

function Scene.sceneClock(keys, from, speed, to)
	local segments = {}
	local rate, t, wall = 1, from, 0
	local function addSegment(untilTime)
		table.insert(segments, { wall = wall, t = t, rate = rate * speed })
		wall += (untilTime - t) / (rate * speed)
		t = untilTime
	end
	for _, key in keys or {} do
		if to and key.t >= to then break end
		if key.t > from then addSegment(key.t) end
		rate = key.rate
	end
	if to then
		addSegment(to)
	else
		table.insert(segments, { wall = wall, t = t, rate = rate * speed })
	end
	return function(elapsed)
		if to and elapsed >= wall then return to end
		for i = #segments, 1, -1 do
			local step = segments[i]
			if elapsed == step.wall then return step.t end
			if elapsed > step.wall then return step.t + (elapsed - step.wall) * step.rate end
		end
		return from
	end, if to then wall else nil
end

-- Seconds of film from scene time 0 to t. Slow motion slows the fighters, not the hand that holds the camera, so
-- shakes and kicks run on this clock.
function Scene.filmClock(keys)
	return function(t)
		local film, last, rate = 0, 0, 1
		for _, key in keys or {} do
			if key.t >= t then break end
			if key.t > last then
				film += (key.t - last) / rate
				last = key.t
			end
			rate = key.rate
		end
		return film + (t - last) / rate
	end
end

function Scene.dueEvents(events, prevT, t)
	local due = {}
	for _, event in events or {} do
		if event.t > t then break end
		if event.t > prevT then table.insert(due, event) end
	end
	return due
end

local white = table.freeze({ 255, 255, 255 })
local gradeDefaults = { saturation = 0, contrast = 0, brightness = 0, tint = white }

local function fadeValue(fade, t)
	local alpha = if fade.duration == 0 then 1 else math.clamp((t - fade.t) / fade.duration, 0, 1)
	if type(fade.goal) == "table" then return lerpVector(fade.from, fade.goal, alpha) end
	return lerp(fade.from, fade.goal, alpha)
end

-- A hand on the camera: a slow drift with a small tremor on top. Degrees of pitch, yaw and roll, then studs.
function Scene.handheld(amount, film)
	local function wave(seed)
		return math.noise(film * 0.9, seed) * 1.7 + math.noise(film * 5, seed + 40) * 0.5
	end
	return wave(1.3) * amount, wave(12.7) * amount, wave(23.1) * 0.7 * amount,
		wave(31.9) * 0.08 * amount, wave(47.3) * 0.08 * amount
end

function Scene.effectState(events, t, filmClock)
	local film = filmClock or function(at) return at end
	local now = film(t)
	local grade = table.clone(gradeDefaults)
	local state = {
		letterbox = 0, grade = grade, flash = { visible = false, color = white },
		shake = { offsetCFrameParams = { 0, 0, 0, 0 }, pitch = 0, yaw = 0, fov = 0 }, impact = {}, line = {},
	}
	local fades, letterbox, shakes, shakeCount = {}, nil, {}, 0
	local kick = { 0, 0, 0, pitch = 0, yaw = 0, roll = 0 }
	for _, event in events or {} do
		if event.t > t then break end
		local kind, start = event.type, event.t
		if kind == "Letterbox" then
			letterbox = {
				t = start, duration = event.fade or 0.25,
				from = letterbox and fadeValue(letterbox, start) or 0,
				goal = math.clamp(event.height or 0.11, 0, 0.5),
			}
		elseif kind == "Grade" then
			for field, default in gradeDefaults do
				if event[field] ~= nil then
					fades[field] = {
						t = start, duration = event.fade or 0.2,
						from = fades[field] and fadeValue(fades[field], start) or default, goal = event[field],
					}
				end
			end
		elseif kind == "Flash" then
			state.flash.visible = t < start + (event.frames or 2) / 60
			state.flash.color = event.color or white
		elseif kind == "Line" then
			local text = event.text
			local visible = t < start + (event.duration or math.max(1.5, #text * 0.06))
			state.line.text = if visible then (event.speaker and event.speaker .. ": " or "") .. text else nil
		elseif kind == "Impact" then
			local duration = event.duration or 0.1
			state.impact.phase = if t >= start + duration then nil elseif t < start + duration / 2 then "dark" else "light"
		elseif kind == "Shake" then
			local duration, elapsed = event.duration or 0.3, now - film(start)
			shakeCount += 1
			if elapsed < duration then table.insert(shakes, { event, 1 - elapsed / duration, shakeCount }) end
		elseif kind == "Kick" then
			-- A blow to the camera: fully displaced on the contact frame, then it springs back past rest and settles.
			local duration, elapsed = event.duration or 0.35, now - film(start)
			if elapsed < duration then
				local x = elapsed / duration
				local spring = math.exp(-5 * x) * math.cos(2.5 * math.pi * x)
				local push = event.push or { 0, 0, 0 }
				for axis = 1, 3 do kick[axis] += push[axis] * spring end
				for _, field in { "pitch", "yaw", "roll" } do kick[field] += (event[field] or 0) * spring end
				state.shake.fov += (event.fov or 0) * spring
			end
		end
	end
	if letterbox then state.letterbox = fadeValue(letterbox, t) end
	for field, fade in fades do grade[field] = fadeValue(fade, t) end

	local offset = state.shake.offsetCFrameParams
	for i = #shakes, 1, -1 do
		local event, decay, seed = table.unpack(shakes[i])
		local phase = now * 25 + seed
		local amplitude = (event.amplitude or 0.3) * decay
		local x, y, z = math.noise(phase, 0.4), math.noise(phase, 6.6), math.noise(phase, 9.1)
		local c, s = math.cos(offset[4]), math.sin(offset[4])
		offset[1] += (c * x - s * y) * amplitude
		offset[2] += (s * x + c * y) * amplitude
		offset[3] += z * amplitude
		offset[4] += z * math.rad(event.roll or 2) * decay
		if event.pitch then state.shake.pitch += math.noise(phase, 13.7) * math.rad(event.pitch) * decay end
		if event.yaw then state.shake.yaw += math.noise(phase, 17.3) * math.rad(event.yaw) * decay end
	end
	for axis = 1, 3 do offset[axis] += kick[axis] end
	offset[4] += math.rad(kick.roll)
	state.shake.pitch += math.rad(kick.pitch)
	state.shake.yaw += math.rad(kick.yaw)
	return state
end

function Scene.markerWarnings(castMarkers)
	local groups, warnings = {}, {}
	for _, member in castMarkers do
		local times = {}
		for _, marker in member.markers do
			local name, t = marker.name, (member.start or 0) + marker.time
			times[name] = times[name] or {}
			times[name][t] = true
		end
		for name, unique in times do
			local sorted = {}
			for t in unique do table.insert(sorted, t) end
			table.sort(sorted)
			groups[name] = groups[name] or {}
			table.insert(groups[name], { rig = member.rig, times = sorted })
		end
	end
	for name, group in groups do
		if #group < 2 then continue end
		local minTimes, maxTimes, labels = {}, {}, {}
		local mismatch = false
		for _, member in group do
			if #member.times ~= #group[1].times then mismatch = true end
			for i, t in member.times do
				minTimes[i], maxTimes[i] = math.min(minTimes[i] or t, t), math.max(maxTimes[i] or t, t)
				table.insert(labels, string.format("%s %.3f s", member.rig, t))
				if maxTimes[i] - minTimes[i] > 1 / 60 + 1e-9 then mismatch = true end
			end
		end
		if mismatch then
			table.insert(warnings, name .. ": " .. table.concat(labels, ", "))
		end
	end
	table.sort(warnings)
	return warnings
end

local function finite(value)
	return type(value) == "number" and math.abs(value) < math.huge
end

local function vector(value, min, max)
	if type(value) ~= "table" or #value ~= 3 then return false end
	local count = 0
	for k, v in value do
		if (k ~= 1 and k ~= 2 and k ~= 3) or not finite(v) or v < min or v > max then return false end
		count += 1
	end
	return count == 3
end

local eventFields = {
	Letterbox = { height = true, fade = true },
	Grade = { saturation = true, brightness = true, contrast = true, tint = true, fade = true },
	Flash = { frames = true, color = true },
	Shake = { duration = true, amplitude = true, roll = true, pitch = true, yaw = true },
	Kick = { duration = true, push = true, pitch = true, yaw = true, roll = true, fov = true },
	Impact = { duration = true },
	Line = { text = true, speaker = true, duration = true },
}

-- Resolvers are optional. inspectClip returns { length, rig, markers }.
function Scene.decode(input, inspectClip, resolvePart)
	local errors, warnings = {}, {}
	local function problem(label, message)
		table.insert(errors, label .. " " .. message)
	end
	local function number(value, label, min, max, optional)
		if value == nil and optional then return false end
		if not finite(value) or value < min or value > max then
			problem(label, "must be a number in range")
			return false
		end
		return true
	end
	local function stringField(value, label, optional)
		if value == nil and optional then return false end
		if type(value) ~= "string" or value == "" then
			problem(label, "must be a nonempty string")
			return false
		end
		return true
	end
	local function array(value, label, optional)
		if value == nil and optional then return {} end
		if type(value) == "table" then
			local count, valid = 0, true
			for k in value do
				count += 1
				if not finite(k) or k % 1 ~= 0 or k < 1 or k > #value then valid = false end
			end
			if valid and count == #value then return value end
		end
		problem(label, "must be an array")
		return {}
	end
	local function checkPart(value, label)
		if stringField(value, label) and resolvePart then
			local ok, part = pcall(resolvePart, value)
			if not ok or not part then problem(label, "could not resolve part or model " .. value) end
		end
	end
	local lastTime, lastClip, timed, castMarkers = 0, nil, {}, {}
	local function keys(value, label, check, optional, nonempty)
		local previous = -math.huge
		local list = array(value, label, optional)
		if nonempty and #list == 0 and value ~= nil then problem(label, "must contain a key") end
		for i, key in list do
			local at = label .. "[" .. i .. "]"
			if type(key) ~= "table" then
				problem(at, "must be a table")
				continue
			end
			if number(key.t, at .. ".t", -math.huge, math.huge) then
				if key.t < previous then problem(at .. ".t", "is unsorted") end
				previous = key.t
				lastTime = math.max(lastTime, key.t)
				table.insert(timed, { key.t, at })
			end
			check(key, at)
		end
	end
	local function motion(key, at, spline)
		if key.ease ~= nil and not eases[key.ease] and not (spline and key.ease == "spline") then
			problem(at .. ".ease", "is unknown")
		end
		if key.cut ~= nil and type(key.cut) ~= "boolean" then problem(at .. ".cut", "must be a boolean") end
	end
	local function pathKey(key, at)
		motion(key, at)
		if not vector(key.pos, -math.huge, math.huge) then problem(at .. ".pos", "must be [x, y, z]") end
		for _, field in { "yaw", "pitch", "roll", "arc" } do
			number(key[field], at .. "." .. field, -math.huge, math.huge, true)
		end
	end
	if type(input) ~= "table" then return nil, { "scene must be a table" }, warnings end
	if stringField(input.name, "scene.name") then
		local length = utf8.len(input.name)
		if not length or length > 100 then problem("scene.name", "must be 1 to 100 characters") end
	end
	number(input.length, "scene.length", 0, math.huge, true)

	for i, member in array(input.cast, "cast") do
		local at = "cast[" .. i .. "]"
		if type(member) ~= "table" then problem(at, "must be a table") continue end
		local rig = stringField(member.rig, at .. ".rig")
		local clip = stringField(member.clip, at .. ".clip")
		local validStart = member.start == nil or number(member.start, at .. ".start", -math.huge, math.huge)
		keys(member.path, at .. ".path", pathKey, true, true)
		if rig and clip and validStart and inspectClip then
			local ok, info = pcall(inspectClip, member)
			if not ok or not info then
				problem(at, ok and "could not resolve rig or clip" or tostring(info))
			else
				lastClip = math.max(lastClip or 0, (member.start or 0) + info.length)
				table.insert(castMarkers, { rig = info.rig or member.rig, start = member.start, markers = info.markers or {} })
			end
		end
	end
	for i, prop in array(input.props, "props", true) do
		local at = "props[" .. i .. "]"
		if type(prop) ~= "table" then problem(at, "must be a table") continue end
		checkPart(prop.part, at .. ".part")
		keys(prop.path, at .. ".path", pathKey, false, true)
	end
	if input.camera == nil then
		table.insert(warnings, "No camera track. Studio keeps its viewport camera.")
	elseif type(input.camera) ~= "table" then
		problem("camera", "must be a table")
	else
		keys(input.camera.keys, "camera.keys", function(key, at)
			motion(key, at, true)
			for _, field in { "eye", "look" } do
				local point, follow, followAt = key[field], key[field .. "_at"], at .. "." .. field .. "_at"
				if (point == nil) == (follow == nil) then
					problem(at, "must have one of " .. field .. " or " .. field .. "_at")
				elseif point ~= nil and not vector(point, -math.huge, math.huge) then
					problem(at .. "." .. field, "must be [x, y, z]")
				elseif follow ~= nil and type(follow) ~= "table" then
					problem(followAt, "must be a table")
				elseif follow ~= nil then
					checkPart(follow.target, followAt .. ".target")
					if follow.offset ~= nil and not vector(follow.offset, -math.huge, math.huge) then
						problem(followAt .. ".offset", "must be [x, y, z]")
					end
					number(follow.lag, followAt .. ".lag", -2, 2, true)
				end
			end
			number(key.fov, at .. ".fov", 1, 120, true)
			number(key.roll, at .. ".roll", -180, 180, true)
			number(key.handheld, at .. ".handheld", 0, 5, true)
		end, false, true)
	end
	keys(input.time, "time", function(key, at)
		number(key.rate, at .. ".rate", 0.05, 4)
	end, true)
	keys(input.events, "events", function(event, at)
		local fields = eventFields[event.type]
		if not fields then problem(at .. ".type", "is unknown") return end
		for field in fields do
			local value = event[field]
			if field == "text" then
				if type(value) ~= "string" then problem(at .. ".text", "must be a string") end
			elseif field == "speaker" then
				stringField(value, at .. ".speaker", true)
			elseif field == "color" or field == "tint" then
				if value ~= nil and not vector(value, 0, 255) then problem(at .. "." .. field, "must be [r, g, b] in 0..255") end
			elseif field == "push" then
				if value ~= nil and not vector(value, -math.huge, math.huge) then problem(at .. ".push", "must be [x, y, z]") end
			else
				local nonnegative = field == "fade" or field == "duration" or field == "frames"
				number(value, at .. "." .. field, nonnegative and 0 or -math.huge, math.huge, true)
			end
		end
	end, true)

	if #errors > 0 then return nil, errors, warnings end
	local scene = table.clone(input)
	scene.length = input.length or lastClip or lastTime
	for _, entry in timed do
		if entry[1] > scene.length then table.insert(warnings, entry[2] .. ".t is past scene length") end
	end
	for _, warning in Scene.markerWarnings(castMarkers) do table.insert(warnings, warning) end
	return scene, errors, warnings
end

return Scene
