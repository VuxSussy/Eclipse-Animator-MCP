-- Find, stage, and preview VFX markers and their attachments.
local Vfx = {}

local attributes = { EmitCount = "emit_count", EmitDelay = "emit_delay", EmitDuration = "emit_duration" }
local services = { "Workspace", "ReplicatedStorage", "ServerStorage" }
local function excluded(object)
	return object.Name == "AnimSaves" or object:IsA("KeyframeSequence") or object:GetAttribute("EclipseEmitRuntime") == true
end

local function underExcluded(object)
	while object and object ~= game do
		if excluded(object) then
			return true
		end
		object = object.Parent
	end
	return false
end

local function walk(root, visit, skip)
	if excluded(root) or (skip and skip(root)) then
		return
	end
	visit(root)
	for _, child in root:GetChildren() do
		walk(child, visit, skip)
	end
end

local function findPath(path)
	path = path:gsub("^game%.", "")
	local name = path:match("^[^.]+")
	local root = table.find(services, name) and game:GetService(name) or game:FindFirstChild(name)
	local found
	local function search(object, prefix)
		if prefix == path then
			assert(not found, "More than one object has this path.")
			found = object
		elseif path:sub(1, #prefix + 1) == prefix .. "." then
			for _, child in object:GetChildren() do
				search(child, prefix .. "." .. child.Name)
			end
		end
	end
	if root then
		search(root, root.Name)
	end
	assert(found, "Effect path not found: " .. path)
	return found
end

local function playable(object)
	return object:IsA("ParticleEmitter") or object:IsA("Beam") or object:IsA("Trail")
end

local function kind(object)
	if playable(object) or object:IsA("Light") or object:IsA("Fire") or object:IsA("Smoke") or object:IsA("Sparkles") then
		return object.ClassName
	elseif object:IsA("Model") and object:FindFirstChild("Start") and object:FindFirstChild("End") then
		return "MeshPair"
	end
end

local function effectContainer(object)
	return object:IsA("Attachment") or object:IsA("Folder") or object:IsA("Model") or object:IsA("BasePart")
end

local function rigLocation(object, isRig, rigId)
	local part, cue
	while object and object ~= game do
		if isRig(object) then
			return object:GetFullName(), rigId(object), part and part.Name, part and part:GetFullName(), cue
		end
		if not part and (object:IsA("BasePart") or object:IsA("Bone")) then
			part = object
		end
		local label = object:GetAttribute("VfxCue")
		cue = cue or (type(label) == "string" and label or nil)
		object = object.Parent
	end
	return nil, nil, nil, nil, cue
end

local function insideOtherRig(object, rig, isRig)
	while object and object ~= rig do
		if isRig(object) then return true end
		object = object.Parent
	end
	return false
end

function Vfx.list(rig, path, isRig, rigId)
	local roots = {}
	if path then
		local root = findPath(path)
		assert(not rig or root == rig or root:IsDescendantOf(rig) or rig:IsDescendantOf(root), "That path is outside the selected rig.")
		table.insert(roots, rig and rig:IsDescendantOf(root) and rig or root)
	elseif rig then
		table.insert(roots, rig)
	else
		for _, name in services do
			table.insert(roots, game:GetService(name))
		end
	end
	local effects, truncated, totalDetails = {}, false, 0
	local function skip(object)
		return rig and object ~= rig and isRig(object)
	end
	local function inside(object, root)
		return object and (object == root or object:IsDescendantOf(root))
	end
	for _, root in roots do
		if underExcluded(root) or (rig and insideOtherRig(root, rig, isRig)) then continue end
		local objects, counts, groups = {}, {}, {}
		walk(root, function(object)
			if kind(object) then
				table.insert(objects, object)
				local parent = object
				while parent ~= root do
					parent = parent.Parent
					counts[parent] = (counts[parent] or 0) + 1
				end
			end
		end, skip)
		for _, object in objects do
			local effectRoot = object
			local endpoints = object:IsA("Beam") or object:IsA("Trail")
			local ancestor = object
			while ancestor do
				if ancestor:IsA("Attachment") and type(ancestor:GetAttribute("VfxCue")) == "string" then
					effectRoot = ancestor
					break
				end
				if effectRoot == object and effectContainer(ancestor)
					and ((counts[ancestor] or 0) > 1 or (endpoints
						and inside(object.Attachment0, ancestor) and inside(object.Attachment1, ancestor))) then
					effectRoot = ancestor
				end
				if ancestor == root or isRig(ancestor) then break end
				ancestor = ancestor.Parent
			end
			if not groups[effectRoot] then
				if #effects >= 40 then
					truncated = true
					break
				end
				local group = { path = effectRoot:GetFullName(), kinds = {}, emitters = {} }
				groups[effectRoot] = group
				table.insert(effects, group)
				local first = true
				walk(effectRoot, function(member)
					local class = kind(member)
					if not class then return end
					local rigName, id, part, partPath, cue = rigLocation(member, isRig, rigId)
					if first then
						group.rig, group.rig_id, group.part, group.part_path, group.vfx_cue = rigName, id, part, partPath, cue
						first = false
					else
						if group.rig_id ~= id then group.rig, group.rig_id = nil, nil end
						if group.part_path ~= partPath then group.part, group.part_path = nil, nil end
						if group.vfx_cue ~= cue then group.vfx_cue = nil end
					end
					group.kinds[class] = (group.kinds[class] or 0) + 1
					if class == "MeshPair" then return end
					if #group.emitters >= 12 or totalDetails >= 120 then
						group.truncated, truncated = true, true
						return
					end
					local settings = {
						name = member.Name, class = class, enabled = member.Enabled,
						part = part, part_path = partPath, rig_id = id, vfx_cue = cue,
						LifetimeMax = member:IsA("ParticleEmitter") and member.Lifetime.Max
							or (member:IsA("Trail") and member.Lifetime or nil),
					}
					for attribute in attributes do
						local value = member:GetAttribute(attribute)
						if type(value) == "number" and math.abs(value) < math.huge then settings[attribute] = value end
					end
					totalDetails += 1
					table.insert(group.emitters, settings)
				end, skip)
			end
		end
	end
	return { effects = effects, truncated = truncated, tip = truncated and "Use a rig or root to narrow the list." or nil }
end

function Vfx.markers(seq)
	local markers = {}
	for _, key in seq:GetKeyframes() do
		for _, marker in key:GetMarkers() do
			if marker.Name == "VFX" then
				table.insert(markers, { label = marker.Value, time = key.Time })
			end
		end
	end
	table.sort(markers, function(a, b) return a.time < b.time end)
	return markers
end

local function cueTimes(seq, cue)
	local duration, seen, times = 0, {}, {}
	for _, key in seq:GetKeyframes() do
		duration = math.max(duration, key.Time)
		if cue.marker then
			local matches = key.Name == cue.marker
			for _, marker in key:GetMarkers() do
				matches = matches or marker.Name == cue.marker
			end
			if matches and not seen[key.Time] then
				seen[key.Time] = true
				table.insert(times, key.Time)
			end
		end
	end
	if cue.time ~= nil then
		-- Use the engine's time precision for both existing and new keys.
		local key = Instance.new("Keyframe")
		key.Time = cue.time
		local time = key.Time
		key:Destroy()
		assert(time >= 0 and time <= duration, "Cue time is outside the clip.")
		return { time }
	end
	assert(#times > 0, "Marker or keyframe not found: " .. tostring(cue.marker))
	table.sort(times)
	return times
end


local function findPart(rig, name, isRig)
	local found
	walk(rig, function(object)
		if (object:IsA("BasePart") or object:IsA("Bone")) and (object.Name == name or object:GetFullName() == name) then
			assert(not found, "More than one part or bone has this name. Use its full path.")
			found = object
		end
	end, function(object) return object ~= rig and isRig(object) end)
	assert(found, "Part or bone not found: " .. name)
	return found
end

local function spatialFrame(object)
	if object:IsA("Attachment") then
		return object.WorldCFrame
	elseif object:IsA("BasePart") then
		return object.CFrame
	elseif object:IsA("Model") then
		return object:GetPivot()
	end
end

local function cloneEffect(source, cue, label, warnings)
	local attachment = Instance.new("Attachment")
	attachment.Name = label
	attachment:SetAttribute("VfxCue", label)
	for name, value in source:GetAttributes() do
		if name ~= "VfxCue" then
			attachment:SetAttribute(name, value)
		end
	end
	local offset = cue.offset
	if offset then
		local pos, rot = offset.pos or { 0, 0, 0 }, offset.rot or { 0, 0, 0 }
		attachment.CFrame = CFrame.new(table.unpack(pos))
			* CFrame.Angles(math.rad(rot[1]), math.rad(rot[2]), math.rad(rot[3]))
	elseif source:IsA("Attachment") then
		attachment.CFrame = source.CFrame
	end
	local origin
	local ancestor = source
	while ancestor and not origin do
		origin = spatialFrame(ancestor)
		ancestor = ancestor.Parent
	end
	if not origin then
		for _, child in source:GetDescendants() do
			if (child:IsA("BasePart") or child:IsA("Model")) and not underExcluded(child) then
				origin = spatialFrame(child)
				break
			end
		end
	end
	origin = origin or CFrame.identity
	local mounts, objects, skipped = { [source] = attachment }, {}, {}
	local function mount(object)
		if not mounts[object] then
			local child = Instance.new("Attachment")
			child.Name = object.Name
			child.CFrame = origin:ToObjectSpace(spatialFrame(object))
			child.Parent = attachment
			mounts[object] = child
		end
		return mounts[object]
	end
	walk(source, function(object)
		if playable(object) then
			table.insert(objects, object)
		elseif kind(object) or object:IsA("Sound") or object:IsA("PostEffect") then
			table.insert(skipped, object.Name .. " (" .. object.ClassName .. ")")
		end
	end)
	local copied, emitters = 0, 0
	for _, object in objects do
		local particle = object:IsA("ParticleEmitter")
		local a, b
		if not particle then
			a, b = object.Attachment0, object.Attachment1
			local function included(endpoint)
				return endpoint and (endpoint == source or endpoint:IsDescendantOf(source)) and not underExcluded(endpoint)
			end
			if not included(a) or not included(b) then
				table.insert(warnings, object.Name .. " needs both attachments in the source effect.")
				continue
			end
		end
		local clone = object:Clone()
		if not clone then
			table.insert(warnings, "Could not copy " .. object.Name .. ".")
			continue
		end
		clone:ClearAllChildren()
		clone.Enabled = false
		for attribute, key in attributes do
			if cue[key] ~= nil then
				clone:SetAttribute(attribute, cue[key])
			end
		end
		local parent = attachment
		if particle then
			local from = object.Parent
			while from and from ~= source and from:IsDescendantOf(source) do
				if from:IsA("Attachment") or from:IsA("BasePart") then
					parent = mount(from)
					break
				end
				from = from.Parent
			end
			emitters += 1
		else
			clone.Attachment0, clone.Attachment1 = mount(a), mount(b)
		end
		clone.Parent = parent
		copied += 1
	end
	if #skipped > 0 then
		table.insert(warnings, "Skipped unsupported effects: " .. table.concat(skipped, ", ", 1, math.min(#skipped, 8))
			.. (#skipped > 8 and ", and more." or "."))
	end
	if copied == 0 then
		attachment:Destroy()
		error("No supported effects could be attached.", 0)
	end
	return attachment, emitters
end

local function cueAttachments(rig, isRig)
	local attachments = {}
	walk(rig, function(object)
		local label = object:IsA("Attachment") and object:GetAttribute("VfxCue")
		if type(label) == "string" then
			attachments[label] = attachments[label] or {}
			table.insert(attachments[label], object)
		end
	end, function(object) return object ~= rig and isRig(object) end)
	return attachments
end

function Vfx.plan(rig, seq, args, isRig)
	local plan, summaries, bindings = {}, {}, {}
	local existing = cueAttachments(rig, isRig)
	for _, cue in args.cues do
		local summary = { label = cue.label or cue.effect:match("[^.]+$"), part = cue.part, times = {}, emitters = 0, warnings = {} }
		local ok, message = pcall(function()
			local times = cueTimes(seq, cue)
			local part = findPart(rig, cue.part, isRig)
			local source = findPath(cue.effect)
			assert(not underExcluded(source), "Choose a saved effect, not a temporary one.")
			local label = cue.label or source.Name
			assert(label ~= "", "Give this effect a cue label.")
			local binding = bindings[label]
			if binding then
				local first = binding.cue
				local offset = cue.offset or {}
				local original = first.offset or {}
				assert(binding.part == part and binding.source == source
					and table.concat(offset.pos or {}, ",") == table.concat(original.pos or {}, ",")
					and table.concat(offset.rot or {}, ",") == table.concat(original.rot or {}, ",")
					and cue.emit_count == first.emit_count and cue.emit_delay == first.emit_delay and cue.emit_duration == first.emit_duration,
					"Use a different label for an effect with a different part or settings.")
			else
				binding = { label = label, part = part, cue = cue, source = source, emitters = 0, times = {}, requests = {} }
				local current = existing[label]
				if args.replace == false and current then
					assert(#current == 1 and current[1].Parent == part, "This label is already on another part. Use a different label or replace it.")
					walk(current[1], function(object)
						if object:IsA("ParticleEmitter") then binding.emitters += 1 end
					end)
					table.insert(summary.warnings, "Kept the existing attachment and its settings.")
				else
					binding.attachment, binding.emitters = cloneEffect(source, cue, label, summary.warnings)
				end
				bindings[label] = binding
				table.insert(plan, binding)
			end
			for _, time in times do
				binding.times[time] = true
			end
			table.insert(binding.requests, { cue = cue, times = times })
			summary.label, summary.times, summary.emitters, summary.part = label, times, binding.emitters, part.Name
			summary.part_path = part:GetFullName()
		end)
		if not ok then
			table.insert(summary.warnings, (tostring(message):gsub("^.-:%d+: ", "")))
		end
		table.insert(summaries, summary)
	end
	return plan, summaries
end

function Vfx.applyMarkers(seq, plan, replace)
	local byTime, labels, present = {}, {}, {}
	for _, binding in plan do
		labels[binding.label] = true
	end
	for _, key in seq:GetKeyframes() do
		byTime[key.Time] = key
		for _, marker in key:GetMarkers() do
			if marker.Name == "VFX" then
				if replace and labels[marker.Value] then
					marker.Parent = nil
				else
					local at = present[key.Time] or {}
					at[marker.Value] = true
					present[key.Time] = at
				end
			end
		end
	end
	for _, binding in plan do
		for time in binding.times do
			if present[time] and present[time][binding.label] then
				continue
			end
			local key = byTime[time]
			if not key then
				-- Marker-only keys carry no joint samples. Keep them inside the existing clip.
				key = Instance.new("Keyframe")
				key.Time = time
				key.Parent = seq
				byTime[time] = key
			end
			local marker = Instance.new("KeyframeMarker")
			marker.Name, marker.Value = "VFX", binding.label
			key:AddMarker(marker)
		end
	end
end

function Vfx.validatePlan(rig, seq, plan, replace, isRig)
	assert(rig:IsDescendantOf(workspace) and seq.Parent, "The rig or clip was removed.")
	local existing = cueAttachments(rig, isRig)
	for _, binding in plan do
		assert(binding.part:IsDescendantOf(rig) and not insideOtherRig(binding.part, rig, isRig), "A cue part was removed. Build the cues again.")
		if not replace then
			local current = existing[binding.label]
			assert((binding.attachment and not current) or (not binding.attachment and current
				and #current == 1 and current[1].Parent == binding.part), "A cue attachment changed. Build the cues again.")
		end
		for _, request in binding.requests do
			local current = cueTimes(seq, request.cue)
			assert(#current == #request.times, "Clip timing changed. Build the cues again.")
			for i, time in current do
				assert(time == request.times[i], "Clip timing changed. Build the cues again.")
			end
		end
	end
end

function Vfx.applyAttachments(rig, plan, isRig)
	local existing = cueAttachments(rig, isRig)
	for _, binding in plan do
		if binding.attachment then
			for _, old in existing[binding.label] or {} do
				old.Parent = nil
			end
			binding.attachment.Parent = binding.part
		end
	end
end

local function number(object, attribute, default)
	local value = object:GetAttribute(attribute)
	return type(value) == "number" and value >= 0 and value < math.huge and value or default
end

function Vfx.crossed(previous, current, time, fullLoop)
	if fullLoop then
		return true
	elseif current < previous then
		return time > previous or time <= current
	end
	return time > previous and time <= current
end

function Vfx.preview(rig, draft, markers, hold, seconds, isRig)
	local attachments = cueAttachments(rig, isRig)
	local temporary, effects, pending, states = {}, {}, {}, {}
	local clock, freezeAt, frozen = 0, 0, false
	local expected, fired, labels, missing = {}, {}, {}, {}
	local player = { fired = labels, missing = missing }

	function player.stop()
		for effect, state in states do
			if effect.Parent then
				if state.particle or effect:IsA("Trail") then effect:Clear() end
				effect.Enabled = state.enabled
				if state.particle then effect.TimeScale = state.scale end
			end
		end
		for _, attachment in temporary do
			attachment:Destroy()
		end
	end

	function player.queue(label, start, cutoff)
		for _, effect in effects[label] or {} do
			local due = (start or clock) + number(effect, "EmitDelay", 0)
			if not cutoff or due <= cutoff then
				table.insert(pending, { effect = effect, due = due, label = label })
				expected[label] = true
			end
		end
	end

	function player.step(dt)
		if frozen then return end
		clock += dt
		for i = #pending, 1, -1 do
			local item = pending[i]
			if item.due > clock then continue end
			table.remove(pending, i)
			local effect = item.effect
			if not effect:IsDescendantOf(rig) then continue end
			local state = states[effect]
			if state.particle then
				effect:Emit(math.floor(number(effect, "EmitCount", 1)))
			end
			local duration = number(effect, "EmitDuration", 0)
			if not state.particle and duration == 0 then duration = 0.3 end
			if duration > 0 then
				effect.Enabled = true
				state.untilTime = math.max(state.untilTime or 0, item.due + duration)
			end
			if not fired[item.label] then
				fired[item.label] = true
				table.insert(labels, item.label)
			end
		end
		frozen = hold ~= nil and clock >= freezeAt
		for effect, state in states do
			if effect.Parent then
				if state.untilTime and clock >= state.untilTime then
					effect.Enabled = false
					state.untilTime = nil
				end
				if frozen and state.particle then
					effect.Enabled = false
					effect.TimeScale = 0
			elseif frozen and effect:IsA("Trail") then
				effect.Enabled = false
				end
			end
		end
	end

	function player.ready()
		if hold then return frozen end
		for label in expected do
			if not fired[label] then return false end
		end
		return true
	end

	function player.poseTime(dt)
		return hold - math.max(freezeAt - clock - dt, 0)
	end

	local ok, message = pcall(function()
		for _, binding in draft and draft.plan or {} do
			if binding.attachment and binding.part:IsDescendantOf(rig) then
				local clone = binding.attachment:Clone()
				clone:SetAttribute("EclipseEmitRuntime", true)
				table.insert(temporary, clone)
				clone.Parent = binding.part
				attachments[binding.label] = { clone }
			end
		end
		local initialized = {}
		for _, marker in markers do
			if hold and (marker.time > hold or hold - marker.time > 0.6) then continue end
			if not hold and marker.time > seconds then continue end
			local label = marker.label
			if not initialized[label] then
				initialized[label] = true
				local list = {}
				for _, attachment in attachments[label] or {} do
					for _, effect in attachment:GetDescendants() do
						local particle = effect:IsA("ParticleEmitter")
						if (particle or effect:IsA("Trail") or effect:IsA("Beam")) and not states[effect] then
							states[effect] = { enabled = effect.Enabled, particle = particle, scale = particle and effect.TimeScale or nil }
							effect.Enabled = false
							table.insert(list, effect)
						end
					end
				end
				effects[label] = list
				if #list == 0 then table.insert(missing, label) end
			end
			if hold and #effects[label] > 0 then
				freezeAt = math.max(freezeAt, hold - marker.time)
			elseif not hold then
				for _, effect in effects[label] do
					if marker.time + number(effect, "EmitDelay", 0) <= seconds then expected[label] = true end
				end
			end
		end
		if hold then
			for _, marker in markers do
				local age = hold - marker.time
				if age >= 0 and age <= 0.6 then
					player.queue(marker.label, freezeAt - age, freezeAt)
				end
			end
		end
	end)
	if not ok then
		player.stop()
		error(message, 0)
	end
	return player
end

return Vfx
