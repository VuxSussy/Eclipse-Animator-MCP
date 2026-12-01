-- Reduce saved sequences in place. The Studio caller supplies a clone for existing clips.
local Sequence = require(script.Parent.Sequence)
local Reduction = {}

local function reduceTrack(track, removed, degrees, studs)
	table.sort(track, function(a, b) return a.time < b.time end)
	if #track < 3 then return end

	local function errorAt(a, b, time, actual)
		local guess = Sequence.blend(a.cf, b.cf, (time - a.time) / (b.time - a.time))
		return math.max(
			Sequence.angleBetween(guess, actual) / degrees,
			(guess.Position - actual.Position).Magnitude / studs
		)
	end

	-- Each span runs between protected keys. Compare against the original
	-- interpolated motion as well as the keys to catch rotation reversals.
	local function reduceSpan(first, last)
		local stack = { { first, last } }
		while #stack > 0 do
			local interval = table.remove(stack)
			local i, j = interval[1], interval[2]
			if j - i < 2 then continue end
			local a, b = track[i], track[j]
			local worst, split = 1, nil
			for k = i, j - 1 do
				local left, right = track[k], track[k + 1]
				if k > i then
					local err = errorAt(a, b, left.time, left.cf)
					if err > worst then worst, split = err, k end
				end
				for _, fraction in { 0.25, 0.5, 0.75 } do
					local time = left.time + (right.time - left.time) * fraction
					local err = errorAt(a, b, time, Sequence.blend(left.cf, right.cf, fraction))
					if err > worst then worst, split = err, math.min(k + 1, j - 1) end
				end
			end
			if split then
				table.insert(stack, { i, split })
				table.insert(stack, { split, j })
			else
				for k = i + 1, j - 1 do removed[track[k].pose] = true end
			end
		end
	end

	local anchors = { [1] = true, [#track] = true }
	for i, item in track do
		if item.protected then anchors[i] = true end
		if item.special or (i > 1 and item.time == track[i - 1].time) then
			anchors[i - 1], anchors[i], anchors[i + 1] = true, true, true
		end
	end
	local start = 1
	for i = 2, #track do
		if anchors[i] then
			reduceSpan(start, i)
			start = i
		end
	end
end

function Reduction.run(seq, options)
	local degrees = options.rotation_error or 2
	local studs = options.position_error or 0.025
	assert(degrees > 0 and studs > 0, "Keyframe error tolerances must be positive")
	local frames = {}
	for _, child in seq:GetChildren() do
		if child:IsA("Keyframe") then table.insert(frames, child) end
	end
	table.sort(frames, function(a, b) return a.Time < b.Time end)
	local tracks, removed, protected = {}, {}, {}
	local poseCount = 0
	for i, frame in frames do
		local special = i == 1 or i == #frames or frame.Name ~= "Keyframe"
			or next(frame:GetAttributes()) ~= nil or #frame:GetTags() > 0
		for _, child in frame:GetChildren() do
			if not child:IsA("Pose") then special = true end
		end
		protected[frame] = special
		local function read(parent, path)
			for _, pose in parent:GetChildren() do
				if not pose:IsA("Pose") then continue end
				local posePath = path .. #pose.Name .. ":" .. pose.Name
				if pose.Weight > 0 then
					local custom = next(pose:GetAttributes()) ~= nil or #pose:GetTags() > 0
					for _, child in pose:GetChildren() do
						if not child:IsA("Pose") then custom = true end
					end
					tracks[posePath] = tracks[posePath] or {}
					table.insert(tracks[posePath], {
						pose = pose, time = frame.Time, cf = pose.CFrame, protected = special,
						special = custom or pose.Weight ~= 1 or pose.EasingStyle ~= Enum.PoseEasingStyle.Linear,
					})
					poseCount += 1
				end
				read(pose, posePath)
			end
		end
		read(frame, "")
	end
	for _, track in tracks do reduceTrack(track, removed, degrees, studs) end

	local posesRemoved, framesRemoved = 0, 0
	local function prune(parent)
		local changed = false
		for _, pose in parent:GetChildren() do
			if not pose:IsA("Pose") then continue end
			local childChanged = prune(pose)
			if removed[pose] then
				posesRemoved += 1
				pose.Weight = 0
				pose.CFrame = CFrame.identity
			end
			if (removed[pose] or childChanged) and pose.Weight == 0 and #pose:GetChildren() == 0
				and next(pose:GetAttributes()) == nil and #pose:GetTags() == 0 then
				pose:Destroy()
				changed = true
			end
		end
		return changed
	end
	for _, frame in frames do
		if prune(frame) and not protected[frame] and #frame:GetChildren() == 0 then
			frame:Destroy()
			framesRemoved += 1
		end
	end
	return {
		keyframes_before = #frames,
		keyframes_after = #frames - framesRemoved,
		pose_keys_before = poseCount,
		pose_keys_after = poseCount - posesRemoved,
		rotation_error = degrees,
		position_error = studs,
	}
end

return Reduction
