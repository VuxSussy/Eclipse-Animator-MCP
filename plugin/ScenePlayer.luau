local Scene = require(script.Parent.Scene)
local ScenePlayer = {}

local function pivot(part)
	return if part:IsA("Model") then part:GetPivot() else part.CFrame
end

local function move(part, frame)
	if part:IsA("Model") then part:PivotTo(frame) else part.CFrame = frame end
end

function ScenePlayer.validate(input, deps)
	local rigs, parts, clips = {}, {}, {}
	local partsByPath
	local function inspect(member)
		local rig = rigs[member.rig] or deps.findRig(member.rig)
		local seq = deps.getSequence(rig, member.clip)
		rigs[member.rig], clips[member] = rig, seq
		local length, markers = 0, {}
		for _, key in seq:GetKeyframes() do
			length = math.max(length, key.Time)
			if key.Name ~= "Keyframe" and key.Name ~= "" then
				table.insert(markers, { name = key.Name, time = key.Time })
			end
			for _, marker in key:GetMarkers() do
				table.insert(markers, { name = marker.Name, time = key.Time })
			end
		end
		return { length = length, rig = rig.Name, markers = markers }
	end
	local function resolve(path)
		if not partsByPath then
			partsByPath = {}
			for _, part in workspace:GetDescendants() do
				if part:IsA("BasePart") or part:IsA("Model") then
					local name = part:GetFullName()
					partsByPath[name] = if partsByPath[name] == nil then part else false
				end
			end
		end
		parts[path] = partsByPath[path] or nil
		return parts[path]
	end
	local scene, errors, warnings = Scene.decode(input, inspect, resolve)
	return scene, errors, warnings, { rigs = rigs, parts = parts, clips = clips }
end

local function pathFrame(sample)
	return CFrame.new(Vector3.new(table.unpack(sample.pos)))
		* CFrame.fromOrientation(math.rad(sample.pitch), math.rad(sample.yaw), math.rad(sample.roll))
end

local function orientation(frame)
	local pitch, yaw, roll = frame:ToOrientation()
	return { pitch = math.deg(pitch), yaw = math.deg(yaw), roll = math.deg(roll) }
end

function ScenePlayer.start(scene, opts, deps)
	local bindings = opts.bindings
	if not bindings then
		local validated, errors, _, resources = ScenePlayer.validate(scene, deps)
		assert(validated, table.concat(errors, "\n"))
		scene, bindings = validated, resources
	end
	local run = game:GetService("RunService")
	local provider = game:GetService("KeyframeSequenceProvider")
	local from, to, hold = opts.from or 0, opts.to or scene.length, opts.at
	local speed = opts.speed or 1
	local clock, duration = Scene.sceneClock(scene.time, from, speed, to)
	local filmClock = Scene.filmClock(scene.time)
	local seconds = opts.seconds or (if hold then 60 elseif opts.loop then 120 else (duration or (to - from) / speed) + 1)
	local loop = not hold and opts.loop and duration > 0
	local cast, props, actors, cleanup, watched, destroyed = {}, {}, {}, {}, {}, {}
	local savedPivots, transforms, highlights, travels = {}, {}, {}, {}
	local oldest, elapsed, total, cycle = -math.huge, 0, 0, 0
	local conn, vfxPlayers, camera, savedCamera, grade, top, bottom, flash, line
	local ended, ready = false, false
	local controller = { name = scene.name, rigs = actors, stopped = false }

	local function stop(message)
		if controller.stopped then return end
		controller.stopped = true
		if conn then conn:Disconnect() end
		for _, player in vfxPlayers or {} do
			local ok, err = pcall(player.stop)
			if not ok then message = message or err end
		end
		for i = #cleanup, 1, -1 do
			local ok, err = pcall(cleanup[i])
			if not ok then message = message or err end
		end
		if opts.onStop then opts.onStop(controller) end
		if message then deps.note("Scene stopped: " .. tostring(message), true) end
	end
	controller.stop = stop

	local function watch(instance)
		if watched[instance] then return end
		watched[instance] = true
		local connection = instance.Destroying:Connect(function()
			destroyed[instance] = true
			stop()
		end)
		table.insert(cleanup, function() connection:Disconnect() end)
	end

	local function create(class, parent, properties)
		local instance = Instance.new(class)
		table.insert(cleanup, function() instance:Destroy() end)
		for key, value in properties do instance[key] = value end
		instance.Parent = parent
		return instance
	end

	local function savePivot(part)
		if savedPivots[part] then return end
		local depth, ancestor = 0, part.Parent
		while ancestor do
			depth += 1
			ancestor = ancestor.Parent
		end
		savedPivots[part] = { part = part, frame = pivot(part), depth = depth }
	end

	-- The path that carries a camera target, if any: its rig's, or the prop's.
	local function travelOf(part)
		if travels[part] == nil then
			travels[part] = false
			for _, mover in { cast, props } do
				for _, entry in mover do
					local owner = entry.rig or entry.part
					if entry.path and (part == owner or part:IsDescendantOf(owner)) then travels[part] = entry.path end
				end
			end
		end
		return travels[part]
	end

	-- lag: the operator is that many seconds behind the subject's travel (negative leads it).
	local function followPoint(target, offset, t, lag)
		local part = bindings.parts[target]
		local point = pivot(part).Position
		if offset then point += Vector3.new(table.unpack(offset)) end
		local path = lag and lag ~= 0 and travelOf(part)
		if path then
			local now, late = Scene.sampleTrack(path, t).pos, Scene.sampleTrack(path, t - lag).pos
			point += Vector3.new(late[1] - now[1], late[2] - now[2], late[3] - now[3])
		end
		return { point.X, point.Y, point.Z }
	end

	local function startVfx()
		vfxPlayers = {}
		for rig, actor in actors do
			if #actor.markers > 0 then
				vfxPlayers[rig] = deps.Vfx.preview(rig, nil, actor.markers, hold, hold or to, deps.isRig)
			end
		end
	end

	local function stepVfx(t, previous)
		for rig, player in vfxPlayers do
			if hold then
				player.step(math.max(0, hold - player.poseTime(0)))
			else
				for _, marker in Scene.dueEvents(actors[rig].markers, previous, t) do
					player.queue(marker.label, marker.t - from)
				end
				player.step(t - math.max(from, previous))
			end
		end
	end

	local function prepare()
		table.insert(cleanup, function()
			for joint, frame in transforms do
				if joint.Parent then joint.Transform = frame end
			end
		end)
		table.insert(cleanup, function()
			local ordered = {}
			for _, saved in savedPivots do table.insert(ordered, saved) end
			table.sort(ordered, function(a, b) return a.depth < b.depth end)
			for _, saved in ordered do
				if not destroyed[saved.part] and saved.part.Parent then move(saved.part, saved.frame) end
			end
		end)

		-- Capture poses and pivots before playing any tracks.
		for _, member in scene.cast do
			local rig, seq = bindings.rigs[member.rig], bindings.clips[member]
			local actor = actors[rig]
			if not actor then
				watch(rig)
				local root, joints = deps.rigJoints(rig)
				local humanoidRoot = rig:FindFirstChild("HumanoidRootPart")
				if humanoidRoot and humanoidRoot:IsA("BasePart") then root = humanoidRoot end
				root = root or rig.PrimaryPart or rig:FindFirstChildWhichIsA("BasePart", true)
				actor = { root = root, markers = {} }
				actors[rig] = actor
				savePivot(rig)
				for _, joint in joints do transforms[joint.inst] = joint.inst.Transform end
				for _, joint in rig:GetDescendants() do
					if joint:IsA("Motor6D") then transforms[joint] = joint.Transform end
				end
			end
			local initial
			if member.path then
				local root = assert(actor.root, "No root for " .. rig.Name)
				watch(root)
				initial = { yaw = orientation(root.CFrame).yaw }
			end
			local start, clipLength = member.start or 0, 0
			for _, key in seq:GetKeyframes() do clipLength = math.max(clipLength, key.Time) end
			if opts.vfx ~= false then
				for _, marker in deps.Vfx.markers(seq) do
					table.insert(actor.markers, { t = start + marker.time, label = marker.label })
				end
			end
			table.insert(cast, { rig = rig, actor = actor, seq = seq, start = start, length = clipLength, path = member.path, initial = initial })
		end
		for _, prop in scene.props or {} do
			local part = bindings.parts[prop.part]
			watch(part)
			savePivot(part)
			table.insert(props, { part = part, path = prop.path, initial = orientation(savedPivots[part].frame) })
		end
		for _, part in bindings.parts do watch(part) end
		for rig, actor in actors do
			table.sort(actor.markers, function(a, b) return a.t < b.t end)
			local animator, temporary = deps.getAnimator(rig)
			actor.animator = animator
			if temporary then table.insert(cleanup, function() animator:Destroy() end) end
		end
		for _, member in cast do
			local id = provider:RegisterKeyframeSequence(member.seq)
			local anim = create("Animation", nil, { AnimationId = id })
			local track = member.actor.animator:LoadAnimation(anim)
			member.track = track
			table.insert(cleanup, function()
				track:Stop(0)
				track:Destroy()
			end)
			track.Looped = false
			track:Play(0, 1, 0)
		end

		local effects = scene.events and #scene.events > 0
		if scene.camera or effects then
			camera = workspace.CurrentCamera
			if scene.camera then
				assert(camera, "No current camera")
				savedCamera = {
					kind = camera.CameraType, frame = camera.CFrame, focus = camera.Focus,
					fov = camera.FieldOfView, subject = camera.CameraSubject,
				}
				table.insert(cleanup, function()
					if not camera.Parent then return end
					camera.CFrame, camera.Focus = savedCamera.frame, savedCamera.focus
					camera.FieldOfView = savedCamera.fov
					if camera.CameraSubject ~= savedCamera.subject then camera.CameraSubject = savedCamera.subject end
					camera.CameraType = savedCamera.kind
				end)
				camera.CameraType = Enum.CameraType.Scriptable
			end
		end
		if effects then
			local black, white = Color3.new(), Color3.new(1, 1, 1)
			local overlay = create("ScreenGui", game:GetService("CoreGui"), {
				Name = "EclipseScenePreview", IgnoreGuiInset = true, ScreenInsets = Enum.ScreenInsets.None, DisplayOrder = 100,
			})
			top = create("Frame", overlay, {
				BackgroundColor3 = black, BorderSizePixel = 0, Size = UDim2.fromScale(1, 0),
			})
			bottom = create("Frame", overlay, {
				BackgroundColor3 = black, BorderSizePixel = 0, Size = UDim2.fromScale(1, 0),
				AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1),
			})
			line = create("TextLabel", overlay, {
				AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromScale(0.85, 0.07),
				TextScaled = true, TextWrapped = true, Font = Enum.Font.GothamMedium, BackgroundTransparency = 1,
				TextColor3 = white, TextStrokeColor3 = black, TextStrokeTransparency = 0, Visible = false, ZIndex = 3,
			})
			create("UITextSizeConstraint", line, { MinTextSize = 12, MaxTextSize = 32 })
			flash = create("Frame", overlay, { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, Visible = false, ZIndex = 4 })
			if camera then
				grade = create("ColorCorrectionEffect", camera, { Name = "EclipseSceneGrade" })
				for _, event in scene.events do
					if event.type ~= "Impact" then continue end
					local seen = {}
					for _, member in cast do
						if #highlights == 8 then break end
						if seen[member.rig] then continue end
						seen[member.rig] = true
						table.insert(highlights, create("Highlight", camera, {
							Adornee = member.rig, FillTransparency = 0, OutlineTransparency = 1,
							DepthMode = Enum.HighlightDepthMode.Occluded, Enabled = false,
						}))
					end
					break
				end
			end
		end
		startVfx()
	end

	local function render(t)
		for _, member in cast do
			member.track.TimePosition = math.clamp(t - member.start, 0, member.track.Length)
		end
		for _, actor in actors do actor.animator:StepAnimations(0) end
		for _, member in cast do
			if member.path then
				local target = pathFrame(Scene.sampleTrack(member.path, t, member.initial))
				member.rig:PivotTo(target * member.actor.root.CFrame:ToObjectSpace(member.rig:GetPivot()))
			end
		end
		for _, prop in props do move(prop.part, pathFrame(Scene.sampleTrack(prop.path, t, prop.initial))) end

		local state = Scene.effectState(scene.events, t, filmClock)
		if savedCamera then
			local eye, look, fov, keyRoll, handheld = Scene.sampleCamera(scene.camera.keys, t, followPoint)
			local eyePoint, lookPoint = Vector3.new(table.unpack(eye)), Vector3.new(table.unpack(look))
			local x, y, z, roll = table.unpack(state.shake.offsetCFrameParams)
			local frame = if eyePoint == lookPoint then CFrame.new(eyePoint) * savedCamera.frame.Rotation else CFrame.lookAt(eyePoint, lookPoint)
			local pitch, yaw = state.shake.pitch, state.shake.yaw
			roll += math.rad(keyRoll)
			if handheld > 0 then
				local handPitch, handYaw, handRoll, handX, handY = Scene.handheld(handheld, filmClock(t))
				pitch, yaw, roll = pitch + math.rad(handPitch), yaw + math.rad(handYaw), roll + math.rad(handRoll)
				x, y = x + handX, y + handY
			end
			camera.CFrame = frame * CFrame.new(x, y, z) * CFrame.Angles(pitch, yaw, roll)
			camera.Focus = CFrame.new(lookPoint)
			camera.FieldOfView = math.clamp((fov or savedCamera.fov) + state.shake.fov, 1, 120)
		end
		if grade then
			local phase, values = state.impact.phase, state.grade
			grade.Saturation = if phase then -1 else values.saturation
			grade.Brightness = if phase == "dark" then -1 elseif phase then 1 else values.brightness
			grade.Contrast = if phase then 0 else values.contrast
			grade.TintColor = if phase then Color3.new(1, 1, 1) else Color3.fromRGB(table.unpack(values.tint))
			for _, highlight in highlights do
				highlight.Enabled = phase ~= nil
				highlight.FillColor = if phase == "light" then Color3.new() else Color3.new(1, 1, 1)
			end
		end
		if top then
			top.Size, bottom.Size = UDim2.fromScale(1, state.letterbox), UDim2.fromScale(1, state.letterbox)
			flash.Visible = state.flash.visible
			flash.BackgroundColor3 = Color3.fromRGB(table.unpack(state.flash.color))
			line.Visible = state.line.text ~= nil
			line.Text = state.line.text or ""
			line.Position = UDim2.fromScale(0.5, 1 - math.max(state.letterbox / 2, 0.055))
		end
	end

	local ok, message = pcall(prepare)
	if not ok then
		stop()
		error(message, 0)
	end

	local function tick(dt)
		if ended or run:IsRunning() or (camera and camera ~= workspace.CurrentCamera) then stop() return end
		for instance in watched do
			if not instance:IsDescendantOf(workspace) then stop() return end
		end
		local step = math.min(dt, math.max(0, seconds - total))
		total += dt
		if not ready then
			for _, member in cast do
				if member.length > 0 and member.track.Length <= 0 then
					assert(total < 3, "Animation did not load: " .. member.seq.Name)
					if total >= seconds then stop() end
					return
				end
			end
			step, ready = 0, true
		end
		elapsed += step
		local nextCycle = if loop then math.floor(elapsed / duration) else 0
		local t = hold or clock(if nextCycle == 0 then elapsed else elapsed % duration)
		render(t)
		if cycle < nextCycle and next(vfxPlayers) then
			stepVfx(to, oldest)
			for _, player in vfxPlayers do player.stop() end
			startVfx()
			oldest = -math.huge
		end
		cycle = nextCycle
		stepVfx(t, oldest)
		oldest = t
		ended = total >= seconds or (not hold and not loop and t >= to)
	end

	conn = run.Heartbeat:Connect(function(dt)
		local stepped, err = pcall(tick, dt)
		if not stepped then stop(err) end
	end)
	local rendered, err = pcall(tick, 0)
	if not rendered then
		stop()
		error(err, 0)
	end
	return controller
end

return ScenePlayer
