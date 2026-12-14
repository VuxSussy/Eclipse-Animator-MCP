-- Plays cast clips, camera shots, and screen cues together on the local client.
-- Put this ModuleScript beside a LocalScript in StarterPlayerScripts and require it there.
-- Use uploaded Animation objects and rigs with an Animator under a Humanoid or
-- AnimationController. Models you clone must be Archivable. See Cutscene.client.luau.
-- The first cast clip sets the scene length. Without a cast, the last camera/FOV
-- key, camera clip end, or timed cue sets the end. List camera and FOV keys in time order.
-- play() waits and returns "end", "skip", "died", "cancelled", "load-failed" or "error".
-- Player movement is locked while the scene plays unless config.lockControls is false.
-- Design ideas from the fwjelaa (FWJ STUDIOS) cutscene method; independently written.
local CutscenePlayer = {}
local active

local function ease(name, alpha)
	if name == "sineInOut" then
		return (1 - math.cos(math.pi * alpha)) / 2
	elseif name == "cubicIn" then
		return alpha ^ 3
	elseif name == "cubicOut" then
		return 1 - (1 - alpha) ^ 3
	elseif name == "cubicInOut" then
		return if alpha < 0.5 then 4 * alpha ^ 3 else 1 - (-2 * alpha + 2) ^ 3 / 2
	end
	return alpha
end

local function segment(keys, t)
	local first = keys[1]
	if not first or t <= first.t then return first, first, 0 end
	for i = 2, #keys do
		local nextKey = keys[i]
		if t == nextKey.t then return nextKey, nextKey, 0 end
		if t < nextKey.t then
			local previous = keys[i - 1]
			local alpha = if nextKey.cut then 0 else ease(nextKey.ease, (t - previous.t) / (nextKey.t - previous.t))
			return previous, nextKey, alpha
		end
	end
	local last = keys[#keys]
	return last, last, 0
end

local function sampleCamera(keys, t)
	local a, b, alpha = segment(keys, t)
	if not a then return nil, nil, nil end
	-- Keep the current shot's FOV until the next key if either endpoint omits it.
	local fov = a.fov
	if fov and b.fov then fov += (b.fov - fov) * alpha end
	return a.eye:Lerp(b.eye, alpha), a.look:Lerp(b.look, alpha), fov
end

local function sampleNumber(keys, t)
	local a, b, alpha = segment(keys, t)
	if a then return a.fov + (b.fov - a.fov) * alpha end
	return nil
end

local FlashGate = {}
FlashGate.__index = FlashGate

function FlashGate.new(maxPerSecond)
	return setmetatable({ limit = maxPerSecond, times = {} }, FlashGate)
end

function FlashGate:allow(now)
	local times = self.times
	while times[1] and now - times[1] >= 1 do
		table.remove(times, 1)
	end
	if #times >= self.limit then return false end
	table.insert(times, now)
	return true
end

local function dueEvents(events, prevT, t)
	local due = {}
	for _, event in events do
		if event.t > prevT and event.t <= t then
			table.insert(due, event)
		end
	end
	return due
end

CutscenePlayer._test = {
	ease = ease, sampleCamera = sampleCamera, sampleNumber = sampleNumber,
	FlashGate = FlashGate, dueEvents = dueEvents,
}

local markerTypes = { "Letterbox", "Line", "Shake", "Flash", "Impact", "Grade" }
local renderName = "EclipseCutsceneCamera"
local blendInputName = "EclipseCutsceneCameraInput"
local skipName = "EclipseCutsceneSkip"

local function create(class, parent, properties)
	local instance = Instance.new(class)
	for key, value in properties do instance[key] = value end
	instance.Parent = parent
	return instance
end

local function isSurface(instance)
	return instance:IsA("BasePart") or instance:IsA("Decal")
end

local function cloneRig(model, folder, cameraOnly)
	local clone = assert(model:Clone(), "Cloned cutscene rigs must be Archivable")
	-- Anchor the rig's root, leaving its Motor6D-driven parts free to move.
	local root = clone:FindFirstChild("HumanoidRootPart", true)
	local driven, motors = {}, {}
	for _, child in clone:GetDescendants() do
		if child:IsA("BaseScript") then
			child:Destroy()
		elseif child:IsA("Motor6D") and child.Part0 and child.Part1 then
			driven[child.Part1] = true
			table.insert(motors, child)
		elseif isSurface(child) then
			child.LocalTransparencyModifier = if cameraOnly then 1 else 0
			if child:IsA("BasePart") then
				child.CanCollide, child.CanTouch, child.CanQuery = false, false, false
			end
		end
	end
	if not root then
		for _, motor in motors do
			if not driven[motor.Part0] then
				root = motor.Part0
				break
			end
		end
	end
	root = root or clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true)
	if root then root.Anchored = true end
	clone.Parent = folder
	return clone
end

local function loadTrack(model, animation, isClone)
	local controller = model:FindFirstChildWhichIsA("Humanoid", true)
		or model:FindFirstChildWhichIsA("AnimationController", true)
	if not controller and isClone then
		controller = create("AnimationController", model, {})
	end
	local animator = controller and controller:FindFirstChildOfClass("Animator")
	if not animator and isClone then animator = create("Animator", controller, {}) end
	assert(animator, "Live cutscene rigs need an Animator")
	return animator:LoadAnimation(animation)
end

local function newEffects(gui, cast, tweenService, reducedMotion)
	local white, black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local gate = FlashGate.new(2)
	local warned = false
	local camera, grade, impact
	local highlights, tweens = {}, {}
	local lineUntil, flashUntil, impactStart, impactDuration
	local shakes = {}
	local top = create("Frame", gui, { BackgroundColor3 = black, BorderSizePixel = 0, ZIndex = 2 })
	local bottom = create("Frame", gui, {
		BackgroundColor3 = black, BorderSizePixel = 0, ZIndex = 2,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1),
	})
	top.Size, bottom.Size = UDim2.fromScale(1, 0), UDim2.fromScale(1, 0)
	local line = create("TextLabel", gui, {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.945),
		Size = UDim2.fromScale(0.85, 0.07), TextScaled = true, TextWrapped = true,
		Font = Enum.Font.GothamMedium, BackgroundTransparency = 1, TextColor3 = white,
		TextStrokeColor3 = black, TextStrokeTransparency = 0, Visible = false, ZIndex = 3,
	})
	create("UITextSizeConstraint", line, { MinTextSize = 12, MaxTextSize = 32 })
	local flash = create("Frame", gui, {
		Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, Visible = false, ZIndex = 4,
	})

	local function clearTween(instance)
		local tween = tweens[instance]
		if tween then
			tween:Cancel()
			tween:Destroy()
			tweens[instance] = nil
		end
	end

	local function tweenTo(instance, seconds, goal)
		clearTween(instance)
		if seconds <= 0 then
			for key, value in goal do instance[key] = value end
			return
		end
		local tween = tweenService:Create(instance, TweenInfo.new(seconds), goal)
		tweens[instance] = tween
		tween:Play()
	end

	local function clearImpact()
		if impact then impact:Destroy() end
		impact = nil
		for _, highlight in highlights do highlight:Destroy() end
		table.clear(highlights)
	end

	local effects = {}

	function effects.setCamera(nextCamera)
		if camera == nextCamera then return end
		clearImpact()
		if grade then
			-- Roblox can destroy the old camera and its children on replacement.
			local properties = {
				Saturation = grade.Saturation, Contrast = grade.Contrast,
				Brightness = grade.Brightness, TintColor = grade.TintColor,
			}
			clearTween(grade)
			grade:Destroy()
			grade = create("ColorCorrectionEffect", nextCamera, properties)
		end
		camera = nextCamera
	end

	function effects.fire(event, now)
		local kind = event.type
		if reducedMotion and (kind == "Shake" or kind == "Flash" or kind == "Impact") then return end
		if (kind == "Flash" or kind == "Impact") and not gate:allow(now) then
			if not warned then
				warned = true
				warn("CutscenePlayer skipped a Flash or Impact cue. Limit: two in one second.")
			end
			return
		end

		if kind == "Letterbox" then
			local height = math.clamp(event.height or 0.11, 0, 0.5)
			local goal = { Size = UDim2.fromScale(1, height) }
			local fade = if reducedMotion then 0 else event.fade or 0.25
			tweenTo(top, fade, goal)
			tweenTo(bottom, fade, goal)
		elseif kind == "Line" then
			local text = event.text or ""
			line.Text = if event.speaker then event.speaker .. ": " .. text else text
			line.Visible = true
			lineUntil = now + (event.duration or math.max(1.5, #text * 0.06))
		elseif kind == "Shake" then
			table.insert(shakes, { now, event.duration or 0.3, event.amplitude or 0.3, math.rad(event.roll or 2) })
		elseif kind == "Flash" then
			flash.BackgroundColor3 = event.color or white
			flash.Visible = true
			flashUntil = now + (event.frames or 2) / 60
		elseif kind == "Impact" then
			clearImpact()
			impact = create("ColorCorrectionEffect", camera, { Saturation = -1, Brightness = -1 })
			impactStart, impactDuration = now, event.duration or 0.1
			local seen = {}
			for _, model in cast do
				if #highlights == 8 then break end
				if seen[model] then continue end
				seen[model] = true
				table.insert(highlights, create("Highlight", camera, {
					Adornee = model, FillColor = white, FillTransparency = 0,
					OutlineTransparency = 1, DepthMode = Enum.HighlightDepthMode.Occluded,
				}))
			end
		elseif kind == "Grade" then
			grade = grade or create("ColorCorrectionEffect", camera, {})
			local goal = {}
			if event.saturation ~= nil then goal.Saturation = event.saturation end
			if event.contrast ~= nil then goal.Contrast = event.contrast end
			if event.brightness ~= nil then goal.Brightness = event.brightness end
			if event.tint ~= nil then goal.TintColor = event.tint end
			if next(goal) then tweenTo(grade, event.fade or 0.2, goal) end
		end
	end

	function effects.update(now, frame)
		line.Visible = lineUntil ~= nil and now < lineUntil
		flash.Visible = flashUntil ~= nil and now < flashUntil
		line.Position = UDim2.fromScale(0.5, 1 - math.max(bottom.Size.Y.Scale / 2, 0.055))
		if impact then
			local elapsed = now - impactStart
			if elapsed >= impactDuration then
				clearImpact()
			elseif elapsed >= impactDuration / 2 and impact.Brightness < 0 then
				impact.Brightness = 1
				for _, highlight in highlights do highlight.FillColor = black end
			end
		end
		if grade then grade.Enabled = impact == nil end

		-- Apply shake to this frame's shot so movement never accumulates.
		for i = #shakes, 1, -1 do
			local shake = shakes[i]
			local elapsed = now - shake[1]
			if elapsed >= shake[2] then
				table.remove(shakes, i)
			else
				local decay = 1 - elapsed / shake[2]
				local phase = now * 25 + i
				local x, y, z = math.noise(phase, 0.4), math.noise(phase, 6.6), math.noise(phase, 9.1)
				frame *= CFrame.new(Vector3.new(x, y, z) * shake[3] * decay)
					* CFrame.Angles(0, 0, z * shake[4] * decay)
			end
		end
		return frame
	end

	function effects.destroy()
		for instance in tweens do clearTween(instance) end
		clearImpact()
		if grade then grade:Destroy() end
		gui:Destroy()
	end

	return effects
end

function CutscenePlayer.stop()
	if active then active("cancelled") end
end

function CutscenePlayer.play(config)
	CutscenePlayer.stop()
	local player = game:GetService("Players").LocalPlayer
	local run = game:GetService("RunService")
	local actions = game:GetService("ContextActionService")
	local tweenService = game:GetService("TweenService")
	local priority = Enum.RenderPriority.Camera.Value
	local readMotion, reducedMotion = pcall(function()
		return game:GetService("GuiService").ReducedMotionEnabled
	end)
	local phase, result = "loading", nil
	local connections, tracks, hidden, cast = {}, {}, {}, {}
	local folder, gui, effects, saved, oldHumanoid
	local lastSceneFrame, gameFrame
	local renderBound, blendInputBound, skipBound, controls
	local blendTime = config.blendBack or 0.55

	local function currentHumanoid()
		local character = player.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end

	local function restoreCamera(state, subject)
		local camera = state.camera
		camera.FieldOfView = state.fov
		camera.CFrame = state.frame
		if subject then camera.CameraSubject = subject end
		camera.CameraType = state.kind
	end

	local function finish(reason)
		if phase == "done" or phase == "cleaning" then return end
		if renderBound then run:UnbindFromRenderStep(renderName) end
		renderBound = false
		if phase == "blending" then
			if blendInputBound then run:UnbindFromRenderStep(blendInputName) end
			if workspace.CurrentCamera == saved.camera then
				saved.camera.CFrame = gameFrame
				local humanoid = currentHumanoid()
				if humanoid then saved.camera.CameraSubject = humanoid end
			end
		else
			phase = "cleaning"
			if skipBound then actions:UnbindAction(skipName) end
			if controls then
				pcall(function() controls:Enable() end)
				controls = nil
			end
			for _, track in tracks do
				track:Stop(0)
				track:Destroy()
			end
			if effects then effects.destroy() elseif gui then gui:Destroy() end
			if folder then folder:Destroy() end
			for instance, transparency in hidden do instance.LocalTransparencyModifier = transparency end
			if saved then
				local subject = currentHumanoid()
				if not subject and saved.subject and saved.subject ~= oldHumanoid and saved.subject.Parent then
					subject = saved.subject
				end
				restoreCamera(saved, subject)
			end

			if saved and lastSceneFrame and blendTime > 0 and (reason == "end" or reason == "skip") then
				phase = "blending"
				local camera, started = saved.camera, os.clock()
				gameFrame = saved.frame
				camera.CFrame = lastSceneFrame
				-- Give the gameplay camera its own previous frame as input to its next update.
				run:BindToRenderStep(blendInputName, priority - 1, function()
					if workspace.CurrentCamera == camera then camera.CFrame = gameFrame end
				end)
				blendInputBound = true
				run:BindToRenderStep(renderName, priority + 1, function()
					if workspace.CurrentCamera ~= camera then
						finish(reason)
						return
					end
					gameFrame = camera.CFrame
					local alpha = math.min((os.clock() - started) / blendTime, 1)
					camera.CFrame = lastSceneFrame:Lerp(gameFrame, ease("cubicOut", alpha))
					if alpha == 1 then finish(reason) end
				end)
				renderBound = true
				return
			end
		end
		for _, connection in connections do connection:Disconnect() end
		phase, result = "done", reason
		if active == finish then active = nil end
	end
	active = finish

	local function watch(signal, callback)
		table.insert(connections, signal:Connect(callback))
	end

	local function ownCamera(camera)
		if saved and saved.camera == camera then return end
		if saved then restoreCamera(saved, saved.subject) end
		saved = {
			camera = camera, kind = camera.CameraType, subject = camera.CameraSubject,
			fov = camera.FieldOfView, frame = camera.CFrame,
		}
		camera.CameraType = Enum.CameraType.Scriptable
		effects.setCamera(camera)
	end

	local function prepare()
		oldHumanoid = currentHumanoid()
		watch(player.CharacterAdded, function() finish("died") end)
		if oldHumanoid then
			watch(oldHumanoid.Died, function() finish("died") end)
			if oldHumanoid.Health <= 0 then finish("died") return end
		end

		local originals = {}
		local function addTrack(model, animation, shouldClone, cameraOnly)
			if shouldClone then
				folder = folder or create("Folder", workspace, { Name = "EclipseCutsceneCast" })
				if not cameraOnly then table.insert(originals, model) end
				model = cloneRig(model, folder, cameraOnly)
			end
			local track = loadTrack(model, animation, shouldClone)
			table.insert(tracks, track)
			return model, track
		end

		for _, member in config.cast or {} do
			local model = addTrack(member.model, member.animation, member.clone, false)
			table.insert(cast, model)
		end
		-- Clone all actors before hiding any original so repeated cast entries copy cleanly.
		local function hide(instance)
			if phase == "loading" or phase == "playing" then
				if isSurface(instance) and hidden[instance] == nil then
					hidden[instance] = instance.LocalTransparencyModifier
					instance.LocalTransparencyModifier = 1
				end
			end
		end
		for _, original in originals do
			watch(original.DescendantAdded, hide)
			for _, instance in original:GetDescendants() do hide(instance) end
		end

		local source = config.camera or {}
		local keys = source.keys or {}
		local anchor = source.anchor or CFrame.identity
		local cameraPart, cameraTrack, lastRigFrame
		if source.rig then
			local rig
			rig, cameraTrack = addTrack(source.rig, source.animation, source.clone, true)
			cameraPart = rig:FindFirstChild(source.part or "CamPart", true)
			assert(cameraPart and cameraPart:IsA("BasePart"), "Cutscene camera rig needs a camera part")
		end

		local deadline = os.clock() + (config.loadTimeout or 5)
		while phase == "loading" do
			local ready = true
			for _, track in tracks do
				if track.Length <= 0 then ready = false break end
			end
			if ready then break end
			if os.clock() >= deadline then finish("load-failed") return end
			task.wait()
		end
		if phase ~= "loading" then return end

		gui = create("ScreenGui", player:FindFirstChildOfClass("PlayerGui"), {
			Name = "EclipseCutscene", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 100,
			ScreenInsets = Enum.ScreenInsets.None,
		})
		effects = newEffects(gui, cast, tweenService, readMotion and reducedMotion == true)
		ownCamera(assert(workspace.CurrentCamera, "No current camera"))
		local first = if #cast > 0 then tracks[1] else nil
		local clipLength = if first then first.Length else 0
		local firstEnded = false
		if first then
			watch(first.Stopped, function() firstEnded = true end)
			for _, kind in markerTypes do
				watch(first:GetMarkerReachedSignal(kind), function(value)
					if phase ~= "playing" then return end
					local event = { type = kind }
					if kind == "Line" then
						event.text = value
					elseif kind == "Shake" then
						local amplitude, duration = string.match(value or "", "^([^,]+),([^,]+)$")
						event.amplitude, event.duration = tonumber(amplitude), tonumber(duration)
					end
					effects.fire(event, os.clock())
				end)
			end
		end

		local fovKeys = if type(config.fov) == "table" then config.fov else {}
		local events = table.clone(config.events or {})
		-- Preserve author order for cues that share a timestamp.
		for i = 2, #events do
			local j = i
			while j > 1 and events[j].t < events[j - 1].t do
				events[j], events[j - 1] = events[j - 1], events[j]
				j -= 1
			end
		end
		local length = if first then clipLength else math.max(
			cameraTrack and cameraTrack.Length or 0,
			keys[#keys] and keys[#keys].t or 0,
			fovKeys[#fovKeys] and fovKeys[#fovKeys].t or 0,
			events[#events] and events[#events].t or 0
		)
		local prevT, reachedEnd = -math.huge, false
		local started = os.clock()
		if config.letterbox then effects.fire({ type = "Letterbox" }, started) end
		if config.grade then
			local grade = table.clone(config.grade)
			grade.type = "Grade"
			effects.fire(grade, started)
		end
		if config.skippable ~= false then
			actions:BindAction(skipName, function(_, state)
				if phase ~= "playing" or os.clock() - started < (config.skipAfter or 1) then
					return Enum.ContextActionResult.Pass
				end
				if state == Enum.UserInputState.Begin then finish("skip") end
				return Enum.ContextActionResult.Sink
			end, true, Enum.KeyCode.Space, Enum.KeyCode.ButtonB)
			skipBound = true
			actions:SetTitle(skipName, "Skip")
		end

		local function render()
			if reachedEnd then finish("end") return end
			local now = os.clock()
			local t = if first then (if firstEnded then length else first.TimePosition) else now - started
			t = math.clamp(t, math.max(0, prevT), length)
			local camera = assert(workspace.CurrentCamera, "No current camera")
			ownCamera(camera)
			for instance in hidden do
				if instance.LocalTransparencyModifier ~= 1 then instance.LocalTransparencyModifier = 1 end
			end
			for _, event in dueEvents(events, prevT, t) do effects.fire(event, now) end
			prevT = t

			local frame, fov = saved.frame, nil
			if cameraPart then
				if cameraTrack.IsPlaying or not lastRigFrame then lastRigFrame = cameraPart.CFrame end
				frame = lastRigFrame
			elseif #keys > 0 then
				local eye, look
				eye, look, fov = sampleCamera(keys, t)
				eye, look = anchor:PointToWorldSpace(eye), anchor:PointToWorldSpace(look)
				local direction = (lastSceneFrame or frame).LookVector
				frame = CFrame.lookAt(eye, if eye == look then eye + direction else look)
			end
			camera.FieldOfView = fov or sampleNumber(fovKeys, t)
				or (if type(config.fov) == "number" then config.fov else saved.fov)
			lastSceneFrame = effects.update(now, frame)
			camera.CFrame = lastSceneFrame
			reachedEnd = t >= length
		end

		if config.lockControls ~= false then
			local ok, found = pcall(function()
				local scripts = player:FindFirstChildOfClass("PlayerScripts")
				local module = scripts and scripts:FindFirstChild("PlayerModule")
				return module and require(module):GetControls()
			end)
			if ok and found then
				controls = found
				controls:Disable()
			end
		end

		phase = "playing"
		for _, track in tracks do
			track.Looped = false
			track.Priority = Enum.AnimationPriority.Action4
			track:Play(0)
		end
		run:BindToRenderStep(renderName, priority + 1, function()
			local ok, message = pcall(render)
			if not ok then
				warn("CutscenePlayer: " .. tostring(message))
				finish("error")
			end
		end)
		renderBound = true
	end

	local ok, message = pcall(prepare)
	if not ok then
		warn("CutscenePlayer: " .. tostring(message))
		finish("load-failed")
	end
	while not result do task.wait() end
	return result
end

return CutscenePlayer
