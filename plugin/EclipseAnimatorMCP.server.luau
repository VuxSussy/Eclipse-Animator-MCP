-- Eclipse Animator MCP bridge: long-polls the local MCP server and runs its commands in Studio.
local HttpService = game:GetService("HttpService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local R6 = require(script:WaitForChild("R6"):WaitForChild("R6Bridge")) -- the R6 animation kit
local KeyframeReduction = require(script.R6.KeyframeReduction)
local Vfx = require(script.Vfx)
local Scene = require(script.Scene)
local ScenePlayer = require(script.ScenePlayer)

if RunService:IsRunning() then
	return
end

-- Studio 0.751+ refuses plugin requests to private IPs such as 127.0.0.1 but still allows localhost.
local URL = "http://localhost:" .. (plugin:GetSetting("EclipseMCPPort") or 44755)
local PROTOCOL = 2
local sessionId = HttpService:GenerateGUID(false)
local sessionQuery = "?session=" .. sessionId
local placeName = game.PlaceId == 0 and "Unsaved place" or game.Name
local widget = plugin:CreateDockWidgetPluginGuiAsync(
	"EclipseAnimatorMCP",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, false, 380, 360, 270, 220)
)
widget.Title = "Eclipse Animator MCP"

local function gui(class, parent, props)
	local instance = Instance.new(class)
	for key, value in props do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function label(parent, text, size, options)
	return gui("TextLabel", parent, {
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size,
		FontFace = Font.fromName("BuilderSans", options.bold and Enum.FontWeight.Bold or Enum.FontWeight.Regular),
		Position = options.position or UDim2.fromOffset(0, 0),
		Size = options.size,
		LayoutOrder = options.order or 0,
		AutomaticSize = options.wrap and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = options.wrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		TextWrapped = options.wrap == true,
		TextTruncate = options.wrap and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd,
	})
end

local function connectSignal(instance, event, callback)
	-- The offline plugin fixtures have no Roblox instance signals.
	local ok, signal = pcall(function() return instance[event] end)
	if ok and signal then return signal:Connect(callback) end
end

local body = gui("Frame", widget, { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 })
local statusCard = gui("Frame", body, {
	Position = UDim2.fromOffset(12, 12), Size = UDim2.new(1, -24, 0, 99), BorderSizePixel = 0, ClipsDescendants = true,
})
gui("UICorner", statusCard, { CornerRadius = UDim.new(0, 8) })
local accent = gui("Frame", statusCard, { Size = UDim2.new(0, 3, 1, 0), BorderSizePixel = 0 })
local dot = gui("Frame", statusCard, {
	Position = UDim2.fromOffset(14, 19), Size = UDim2.fromOffset(8, 8), BorderSizePixel = 0,
})
gui("UICorner", dot, { CornerRadius = UDim.new(1, 0) })

local stateLabel = label(statusCard, "", 17, {
	bold = true, position = UDim2.fromOffset(30, 10), size = UDim2.new(1, -42, 0, 25),
})
local hintLabel = label(statusCard, "", 12, {
	position = UDim2.fromOffset(14, 38), size = UDim2.new(1, -26, 0, 17),
})
local placeLabel = label(statusCard, "", 13, {
	bold = true, position = UDim2.fromOffset(14, 59), size = UDim2.new(1, -26, 0, 17),
})
local sessionLabel = label(statusCard, "", 12, {
	position = UDim2.fromOffset(14, 77), size = UDim2.new(1, -26, 0, 16),
})
local scenesRow = gui("Frame", body, {
	Position = UDim2.fromOffset(12, 120), Size = UDim2.new(1, -24, 0, 24), BackgroundTransparency = 1,
})
local scenesLabel = label(scenesRow, "Scenes", 13, { bold = true, size = UDim2.fromOffset(49, 24) })
local sceneNameLabel = label(scenesRow, "No saved scenes", 13, {
	position = UDim2.fromOffset(49, 0), size = UDim2.new(1, -183, 1, 0),
})
local sceneButtons = {}
for _, item in { { "<", 132, 22 }, { ">", 106, 22 }, { "Play", 80, 38 }, { "Stop", 38, 38 } } do
	local caption, offset, width = table.unpack(item)
	local control = gui("TextButton", scenesRow, {
		Text = caption, TextSize = 13, FontFace = Font.fromName("BuilderSans"),
		Position = UDim2.new(1, -offset, 0, 0), Size = UDim2.fromOffset(width, 24), BorderSizePixel = 0,
	})
	gui("UICorner", control, { CornerRadius = UDim.new(0, 5) })
	sceneButtons[caption] = control
end
local heading = label(body, "Recent activity", 14, {
	bold = true, position = UDim2.fromOffset(14, 152), size = UDim2.new(1, -28, 0, 20),
})
local entries = gui("ScrollingFrame", body, {
	BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 179),
	Size = UDim2.new(1, -24, 1, -191), CanvasSize = UDim2.fromOffset(0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollBarThickness = 4, VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
})
gui("UIListLayout", entries, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) })
local empty = label(entries, "MCP activity will appear here.", 13, { size = UDim2.new(1, -8, 0, 26) })

local connected, log, rows = false, {}, {}
local background, surface, main, muted, online, offline, failure
local function render()
	stateLabel.Text = connected and "MCP connected" or "Waiting for MCP"
	hintLabel.Text = connected and "Studio is ready to receive commands." or "Open your MCP-enabled AI app."
	placeLabel.Text = placeName
	sessionLabel.Text = "Studio session " .. string.sub(sessionId, 1, 8)
	dot.BackgroundColor3 = connected and online or offline
	accent.BackgroundColor3 = dot.BackgroundColor3
	empty.Visible = #log == 0
	for _, row in rows do
		row:Destroy()
	end
	table.clear(rows)
	for i, entry in log do
		local card = gui("Frame", entries, {
			Size = UDim2.new(1, -5, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = i,
			BackgroundColor3 = surface, BorderSizePixel = 0,
		})
		gui("UICorner", card, { CornerRadius = UDim.new(0, 5) })
		gui("UIPadding", card, {
			PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
			PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6),
		})
		local stamp = label(card, entry.time, 11, { size = UDim2.fromOffset(41, 16) })
		local message = label(card, entry.text, 13, {
			position = UDim2.fromOffset(43, 0), size = UDim2.new(1, -43, 0, 16), wrap = true,
		})
		stamp.TextColor3 = muted
		message.TextColor3 = entry.error and failure or main
		table.insert(rows, card)
	end
end

local function applyTheme()
	local theme = settings().Studio.Theme
	background = theme:GetColor(Enum.StudioStyleGuideColor.MainBackground)
	main = theme:GetColor(Enum.StudioStyleGuideColor.MainText)
	local dark = background.R * 0.2126 + background.G * 0.7152 + background.B * 0.0722 < 0.5
	muted = main:Lerp(background, 0.30)
	surface = background:Lerp(main, dark and 0.065 or 0.045)
	online = dark and Color3.fromRGB(101, 222, 164) or Color3.fromRGB(22, 120, 71)
	offline = dark and Color3.fromRGB(236, 180, 106) or Color3.fromRGB(142, 85, 14)
	failure = dark and Color3.fromRGB(255, 162, 153) or Color3.fromRGB(158, 44, 37)
	body.BackgroundColor3 = background
	statusCard.BackgroundColor3 = surface
	entries.ScrollBarImageColor3 = muted
	for _, item in { stateLabel, placeLabel, heading, scenesLabel, sceneNameLabel } do
		item.TextColor3 = main
	end
	for _, control in sceneButtons do
		control.TextColor3, control.BackgroundColor3 = main, surface
	end
	for _, item in { hintLabel, sessionLabel, empty } do
		item.TextColor3 = muted
	end
	render()
end
applyTheme()
local themeConnection = settings().Studio.ThemeChanged:Connect(applyTheme)
local function note(line, failed)
	table.insert(log, 1, { time = os.date("%H:%M"), text = line, error = failed })
	log[9] = nil
	render()
	entries.CanvasPosition = Vector2.zero
end

task.spawn(function()
	if game.PlaceId ~= 0 then
		local marketplace = game:GetService("MarketplaceService")
		local ok, info = pcall(marketplace.GetProductInfoAsync, marketplace, game.PlaceId)
		if ok and type(info.Name) == "string" then
			placeName = info.Name
			render()
		end
	end
end)

local button = plugin:CreateToolbar("Eclipse Animator MCP"):CreateButton("AI Status", "Show MCP connection and recent activity", "")
button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)

local function round(n)
	return math.round(n * 1e4) / 1e4
end

local function isRig(m)
	return m:IsA("Model") and (m:FindFirstChildWhichIsA("Humanoid") or m:FindFirstChildWhichIsA("AnimationController")) ~= nil
end

-- One pending draft per rig, kept out of the place until explicitly saved.
local rigIds, drafts, rigConnections = {}, {}, {}
local function discardDraft(draft)
	draft.seq:Destroy()
	for _, binding in draft.vfx and draft.vfx.plan or {} do
		if binding.attachment and not binding.attachment.Parent then
			binding.attachment:Destroy()
		end
	end
end

local function rigId(rig)
	if not rigIds[rig] then
		rigIds[rig] = "rig:" .. HttpService:GenerateGUID(false)
		rigConnections[rig] = connectSignal(rig, "Destroying", function()
			local draft = drafts[rig]
			rigIds[rig], drafts[rig], rigConnections[rig] = nil, nil, nil
			if draft then discardDraft(draft) end
		end)
	end
	return rigIds[rig]
end

local function findRig(name)
	local full, short = {}, {}
	for _, d in workspace:GetDescendants() do
		if isRig(d) then
			if rigIds[d] == name then
				return d
			elseif d:GetFullName() == name then
				table.insert(full, d)
			elseif d.Name == name then
				table.insert(short, d)
			end
		end
	end
	local matches = #full > 0 and full or short
	if #matches == 1 then
		return matches[1]
	elseif #matches > 1 then
		local choices = {}
		for _, rig in matches do
			table.insert(choices, rig:GetFullName() .. " (" .. rigId(rig) .. ")")
		end
		error("Multiple rigs named " .. name .. ". Pass a rig ID: " .. table.concat(choices, ", "), 0)
	end
	error("rig not found: " .. tostring(name) .. ". Call list_rigs to see the rigs in Workspace.", 0)
end

-- root part and its joints ordered parents-first
-- A joint is a Motor6D, an AnimationConstraint (Roblox's avatar joint upgrade) or a Bone (skinned
-- meshes: creatures, wings, tails). All pose Part1 as Part0 * C0 * Transform * C1:Inverse(); a Bone
-- is its own Part1, posed against its parent (a part or another bone) with C0 = Bone.CFrame.
local function asJoint(d)
	if d:IsA("Bone") and (d.Parent:IsA("BasePart") or d.Parent:IsA("Bone")) then
		return { inst = d, Name = d.Name, Part0 = d.Parent, Part1 = d, C0 = d.CFrame, C1 = CFrame.identity, bone = true }
	end
	if d:IsA("Motor6D") and d.Part0 and d.Part1 then
		return { inst = d, Name = d.Name, Part0 = d.Part0, Part1 = d.Part1, C0 = d.C0, C1 = d.C1 }
	end
	local a0, a1 = d:IsA("AnimationConstraint") and d.Attachment0, d:IsA("AnimationConstraint") and d.Attachment1
	if a0 and a1 and a0.Parent:IsA("BasePart") and a1.Parent:IsA("BasePart") then
		return { inst = d, Name = d.Name, Part0 = a0.Parent, Part1 = a1.Parent, C0 = a0.CFrame, C1 = a1.CFrame }
	end
end

local function rigJoints(rig)
	local children, isChild = {}, {}
	for _, d in rig:GetDescendants() do
		local j = not d:FindFirstAncestor("AnimSaves") and not d:FindFirstAncestorWhichIsA("KeyframeSequence") and asJoint(d)
		if j then
			children[j.Part0] = children[j.Part0] or {}
			table.insert(children[j.Part0], j)
			isChild[j.Part1] = true
		end
	end
	local root = rig:FindFirstChild("HumanoidRootPart")
	if not (root and children[root]) then
		for part in children do
			if not isChild[part] then
				root = part
			end
		end
	end
	local order, queue, seen = {}, { root }, {}
	while #queue > 0 do
		local part = table.remove(queue, 1)
		for _, m in children[part] or {} do
			if not seen[m.Part1] then
				seen[m.Part1] = true
				table.insert(order, m)
				table.insert(queue, m.Part1)
			end
		end
	end
	return root, order
end

local function animSaves(rig)
	local folder = rig:FindFirstChild("AnimSaves")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "AnimSaves"
		folder.Parent = rig
	end
	return folder
end

-- Roblox's own Animation Editor saves to ServerStorage.RBX_ANIMSAVES.<ObjectValue pointing at the rig>
local function editorSaves(rig)
	local list = {}
	local store = game:GetService("ServerStorage"):FindFirstChild("RBX_ANIMSAVES")
	for _, link in store and store:GetChildren() or {} do
		if link:IsA("ObjectValue") and link.Value == rig then
			for _, ks in link:GetChildren() do
				if ks:IsA("KeyframeSequence") then
					table.insert(list, ks)
				end
			end
		end
	end
	return list
end

-- every animation of a rig: AnimSaves (Eclipse Animator), the model itself, the Animation Editor's saves.
-- A name kept in more than one place is listed once: the first one found, the one getSequence reads.
local function rigSequences(rig)
	local list, seen = {}, {}
	local function add(s)
		if s:IsA("KeyframeSequence") and not seen[s.Name] then
			seen[s.Name] = true
			table.insert(list, s)
		end
	end
	local saves = rig:FindFirstChild("AnimSaves")
	for _, s in saves and saves:GetChildren() or {} do
		add(s)
	end
	for _, s in rig:GetChildren() do
		add(s)
	end
	for _, s in editorSaves(rig) do
		add(s)
	end
	return list
end

local function getSequence(rig, name)
	local seq
	for _, s in rigSequences(rig) do
		if s.Name == name then
			seq = s
			break
		end
	end
	if not (seq and seq:IsA("KeyframeSequence")) then
		error("no animation named " .. tostring(name) .. " on " .. rig.Name .. ". Call list_rigs to see its animations.", 0)
	end
	return seq
end

local function recordEdit(label, apply)
	local recording = ChangeHistoryService:TryBeginRecording(label)
	assert(recording, "Studio could not start an Undo recording. Stop the playtest or finish the current edit and retry.")
	local ok, message = pcall(function()
		apply()
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end)
	if not ok then
		pcall(ChangeHistoryService.FinishRecording, ChangeHistoryService, recording, Enum.FinishRecordingOperation.Cancel)
		error(message, 0)
	end
end

local function commitVfx(rig, seq, plan, replace)
	recordEdit("Eclipse MCP: add effects to " .. seq.Name, function()
		Vfx.applyMarkers(seq, plan, replace)
		Vfx.applyAttachments(rig, plan, isRig)
	end)
	note("Added effects to " .. seq.Name .. " on " .. rig.Name)
	return { saved = seq:GetFullName(), keyframes = #seq:GetKeyframes() }
end

local function saveSequence(rig, seq, args, check, batch, applyEffects)
	check()
	assert(rig:IsDescendantOf(workspace), "Rig was removed before saving")
	local saves = rig:FindFirstChild("AnimSaves")
	assert(not saves or saves:IsA("Folder"), "AnimSaves exists and is not a Folder")
	local replace = {}
	for _, existing in saves and saves:GetChildren() or {} do
		if existing.Name == seq.Name then
			assert(existing:IsA("KeyframeSequence"), "The name is used by a non-animation object in AnimSaves")
			table.insert(replace, existing)
		end
	end
	if args.overwrite ~= true then
		for _, existing in rigSequences(rig) do
			if existing.Name == seq.Name then
				local reason = "An animation named " .. seq.Name .. " already exists. Choose a new name or pass overwrite:true."
				if batch then
					return { skipped = seq.Name, reason = reason }
				end
				error(reason, 0)
			end
		end
	end
	recordEdit("Eclipse MCP: save " .. seq.Name, function()
		seq.Parent = animSaves(rig)
		for _, old in replace do
			old.Parent = nil
		end
		if applyEffects then
			applyEffects()
		end
	end)
	note("Saved " .. seq.Name .. " on " .. rig.Name)
	return { saved = seq:GetFullName(), keyframes = #seq:GetKeyframes() }
end

local function finishSequence(rig, seq, args, check, audit, vfx)
	if not args.draft then
		local result = saveSequence(rig, seq, args, check)
		result.audit = audit
		return result
	end
	check()
	assert(rig:IsDescendantOf(workspace), "Rig was removed from Workspace")
	local previous = drafts[rig]
	local id = HttpService:GenerateGUID(false)
	drafts[rig] = { id = id, seq = seq, audit = audit, requireClean = args.require_clean, vfx = vfx }
	if previous then
		discardDraft(previous)
	end
	return { draft_id = id, name = seq.Name, rig_id = rigId(rig), keyframes = #seq:GetKeyframes(), audit = audit }
end

local function getDraft(rig, id)
	local draft = drafts[rig]
	assert(draft and draft.id == id, "Draft expired or was replaced. Build it again for this rig.")
	return draft
end

-- frames: { { time, poses = { [partName] = { cf, easing?, direction? } } } } -> KeyframeSequence
local function buildSequence(rig, name, loop, priority, frames)
	local parents = {}
	for _, m in select(2, rigJoints(rig)) do
		parents[m.Part1.Name] = m.Part0.Name
	end
	local seq = Instance.new("KeyframeSequence")
	seq.Name = name
	seq.Loop = loop == true
	seq.Priority = Enum.AnimationPriority[priority or "Action"]
	for _, frame in frames do
		local kf = Instance.new("Keyframe")
		kf.Time = frame.time
		if frame.name then
			kf.Name = frame.name
		end
		for _, entry in frame.markers or {} do
			local marker = Instance.new("KeyframeMarker")
			marker.Name = entry.name
			marker.Value = entry.value or ""
			kf:AddMarker(marker)
		end
		local made = {}
		local function poseFor(part)
			if not made[part] then
				local pose = Instance.new("Pose")
				pose.Name = part
				pose.Weight = 0 -- structural parent only, unless keyed below
				pose.Parent = parents[part] and poseFor(parents[part]) or kf
				made[part] = pose
			end
			return made[part]
		end
		for part, p in frame.poses do
			if not parents[part] then
				error("no joint drives part " .. part .. " in " .. rig.Name .. ". Use the part names from list_rigs.", 0)
			end
			local pose = poseFor(part)
			pose.Weight = p.weight or 1
			pose.CFrame = p.cf
			pose.EasingStyle = Enum.PoseEasingStyle[p.easing or "Linear"]
			pose.EasingDirection = Enum.PoseEasingDirection[p.direction or "In"]
		end
		kf.Parent = seq
	end
	return seq
end

-- Retarget: body points in character space (X right, Y up, facing -Z) -> joint rotations.
local DOWN, FORWARD = Vector3.new(0, -1, 0), Vector3.new(0, 0, -1)
local RECIPES = {
	LowerTorso = { right = { "lHip", "rHip" }, up = { "hipC", "shC" } },
	UpperTorso = { right = { "lShoulder", "rShoulder" }, up = { "hipC", "shC" } },
	Torso = { right = { "lShoulder", "rShoulder" }, up = { "hipC", "shC" } },
	Head = { right = { "lEar", "rEar" }, forward = { "earC", "nose" } },
}
for s, Side in { l = "Left", r = "Right" } do
	RECIPES[Side .. "UpperArm"] = { aim = { s .. "Shoulder", s .. "Elbow" }, axis = DOWN }
	RECIPES[Side .. "LowerArm"] = { aim = { s .. "Elbow", s .. "Wrist" }, axis = DOWN }
	RECIPES[Side .. "Hand"] = { aim = { s .. "Wrist", s .. "HandTip" }, axis = DOWN }
	RECIPES[Side .. " Arm"] = { aim = { s .. "Shoulder", s .. "Wrist" }, axis = DOWN }
	RECIPES[Side .. "UpperLeg"] = { aim = { s .. "Hip", s .. "Knee" }, axis = DOWN }
	RECIPES[Side .. "LowerLeg"] = { aim = { s .. "Knee", s .. "Ankle" }, axis = DOWN }
	RECIPES[Side .. "Foot"] = { aim = { s .. "Heel", s .. "Toe" }, axis = FORWARD }
	RECIPES[Side .. " Leg"] = { aim = { s .. "Hip", s .. "Ankle" }, axis = DOWN }
end

local function dir(pts, pair)
	local a, b = pts[pair[1]], pts[pair[2]]
	local v = a and b and b - a
	return v and v.Magnitude > 1e-6 and v.Unit or nil
end

local function arc(a, b) -- shortest rotation taking unit vector a to unit vector b
	local axis, d = a:Cross(b), math.clamp(a:Dot(b), -1, 1)
	if axis.Magnitude < 1e-6 then
		return d > 0 and CFrame.identity
			or CFrame.fromAxisAngle(a:Cross(math.abs(a.X) < 0.9 and Vector3.xAxis or Vector3.yAxis).Unit, math.pi)
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(d))
end

-- shortcut: rotations only, no root motion; add hip translation when moves need to travel.
-- prev: each part's world rotation in the previous frame, so aims stay continuous (no flips near 180 degrees)
local function solveFrame(root, order, rest, pts, prev)
	pts.hipC = pts.lHip and pts.rHip and (pts.lHip + pts.rHip) / 2
	pts.shC = pts.lShoulder and pts.rShoulder and (pts.lShoulder + pts.rShoulder) / 2
	pts.earC = pts.lEar and pts.rEar and (pts.lEar + pts.rEar) / 2
	local cf, poses = { [root] = CFrame.identity }, {}
	for _, m in order do
		local q, p = m.Part0, m.Part1
		local base = cf[q] * m.C0 * m.C1:Inverse()
		local r, want = RECIPES[p.Name], nil
		if r and r.aim then
			local d = dir(pts, r.aim)
			local from = prev[p] or base.Rotation
			want = d and arc(from:VectorToWorldSpace(r.axis), d) * from
		elseif r then
			local right, other = dir(pts, r.right), dir(pts, r.up or r.forward)
			if right and other then
				local x, y, z
				if r.up then
					y = other
					x = (right - y * right:Dot(y)).Unit
					z = x:Cross(y)
				else
					x = right
					z = -(other - x * other:Dot(x)).Unit
					y = z:Cross(x)
				end
				want = CFrame.fromMatrix(Vector3.zero, x, y, z) * rest[p].Rotation
			end
		end
		local t = want and m.C0.Rotation:Inverse() * cf[q].Rotation:Inverse() * want * m.C1.Rotation or CFrame.identity
		cf[p] = cf[q] * m.C0 * t * m.C1:Inverse()
		prev[p] = cf[p].Rotation
		if want then
			poses[p.Name] = { cf = t }
		end
	end
	return poses
end

local function fk(root, order, transforms)
	local cf = { [root] = CFrame.identity }
	for _, m in order do
		cf[m.Part1] = cf[m.Part0] * m.C0 * (transforms[m] or CFrame.identity) * m.C1:Inverse()
	end
	return cf
end

-- frames: { { t, p = { [point] = Vector3 } } } -> KeyframeSequence on rig
local function retarget(rig, name, loop, frames)
	local root, order = rigJoints(rig)
	local rest, prev = fk(root, order, {}), {}
	local out = {}
	for _, f in frames do
		table.insert(out, { time = f.t, poses = solveFrame(root, order, rest, f.p, prev) })
	end
	return buildSequence(rig, name, loop, "Action", out)
end

local function getAnimator(rig)
	local controller = rig:FindFirstChildWhichIsA("Humanoid") or rig:FindFirstChildWhichIsA("AnimationController")
	local animator = controller:FindFirstChildWhichIsA("Animator")
	if animator then
		return animator, false
	end
	animator = Instance.new("Animator")
	animator.Parent = controller
	return animator, true
end

-- Sample an R15 animation on a stock R15 body, as body points for retarget().
local function samplePoints(seq, fps)
	local body = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	body:PivotTo(CFrame.new(0, -10000, 0))
	body.Parent = workspace
	local ok, result = pcall(function()
		local root, order = rigJoints(body)
		local anim = Instance.new("Animation")
		anim.AnimationId = KeyframeSequenceProvider:RegisterKeyframeSequence(seq)
		local animator = getAnimator(body)
		local track = animator:LoadAnimation(anim)
		track:Play(0)
		local length = 0
		for _, kf in seq:GetKeyframes() do
			length = math.max(length, kf.Time)
		end
		local joint, frames = {}, {}
		for _, m in order do
			joint[m.Name] = m
		end
		for i = 0, math.floor(length * fps + 0.5) do
			local t = math.min(i / fps, length)
			track.TimePosition = t
			animator:StepAnimations(0)
			local transforms = {}
			for _, m in order do
				transforms[m] = m.inst.Transform
			end
			local cf = fk(root, order, transforms)
			local function at(jointName)
				local m = joint[jointName]
				return m and (cf[m.Part0] * m.C0).Position
			end
			local function on(partName, offset)
				local part = body:FindFirstChild(partName)
				return part and cf[part] and cf[part] * offset
			end
			local p = { nose = on("Head", Vector3.new(0, 0, -0.5)), lEar = on("Head", Vector3.new(-0.5, 0, 0)), rEar = on("Head", Vector3.new(0.5, 0, 0)) }
			for s, Side in { l = "Left", r = "Right" } do
				p[s .. "Shoulder"], p[s .. "Elbow"], p[s .. "Wrist"] = at(Side .. "Shoulder"), at(Side .. "Elbow"), at(Side .. "Wrist")
				p[s .. "Hip"], p[s .. "Knee"], p[s .. "Ankle"] = at(Side .. "Hip"), at(Side .. "Knee"), at(Side .. "Ankle")
				p[s .. "HandTip"] = on(Side .. "Hand", Vector3.new(0, -0.3, 0))
				p[s .. "Heel"], p[s .. "Toe"] = on(Side .. "Foot", Vector3.new(0, 0, 0.3)), on(Side .. "Foot", Vector3.new(0, 0, -0.3))
			end
			table.insert(frames, { t = t, p = p })
		end
		track:Stop(0)
		return frames
	end)
	body:Destroy()
	if not ok then
		error(result, 0)
	end
	return result
end

-- bundle id -> its animations, or a single animation asset id
local function packAnimations(id, check)
	local ok, details = pcall(AssetService.GetBundleDetailsAsync, AssetService, id)
	if not ok then
		return "Animation " .. id, { { name = "Animation " .. id, id = "rbxassetid://" .. id } }, {}
	end
	local list, failures = {}, {}
	for _, item in details.Items do
		if item.Type == "Asset" then
			check()
			local loaded, model = pcall(InsertService.LoadAsset, InsertService, item.Id)
			if loaded and model then
				local anims = {}
				for _, a in model:GetDescendants() do
					if a:IsA("Animation") then
						table.insert(anims, a)
					end
				end
				for i, a in anims do
					table.insert(list, { name = item.Name .. (#anims > 1 and " " .. i or ""), id = a.AnimationId })
				end
				model:Destroy()
			else
				table.insert(failures, { failed = item.Name, error = tostring(model or "Roblox returned no asset model") })
			end
		end
	end
	return details.Name, list, failures
end

local handlers = {}
local previewing = {}
local activeScene
local sceneFolderName = "EclipseAnimatorScenes"
local sceneDeps = {
	findRig = findRig, getSequence = getSequence, getAnimator = getAnimator,
	rigJoints = rigJoints, isRig = isRig, Vfx = Vfx, note = note,
}

local function sceneFolder()
	local folder = game:GetService("ServerStorage"):FindFirstChild(sceneFolderName)
	assert(not folder or folder:IsA("Folder"), sceneFolderName .. " must be a Folder")
	return folder
end

local function sceneValues()
	local values = {}
	local folder = sceneFolder()
	for _, item in folder and folder:GetChildren() or {} do
		if item:IsA("StringValue") then table.insert(values, item) end
	end
	table.sort(values, function(a, b) return a.Name < b.Name end)
	return values
end

local selectedScene
local function selectScene(delta)
	local values = sceneValues()
	local index = 1
	for i, value in values do
		if value.Name == selectedScene then
			index = (i - 1 + delta) % #values + 1
			break
		end
	end
	selectedScene = values[index] and values[index].Name or nil
	sceneNameLabel.Text = selectedScene or "No saved scenes"
end

local function storedScene(name)
	assert(type(name) == "string" and name ~= "", "Provide a scene name")
	local folder = sceneFolder()
	local value = folder and folder:FindFirstChild(name)
	assert(value and value:IsA("StringValue"), "No saved scene named " .. name)
	return HttpService:JSONDecode(value.Value)
end

function handlers.save_scene(args, check)
	local scene, errors, warnings, bindings = ScenePlayer.validate(args.scene, sceneDeps)
	assert(scene, table.concat(errors, "\n"))
	local cast = {}
	for i, member in scene.cast do
		local rig = bindings.rigs[member.rig]
		local fullName = rig:GetFullName()
		local ok, resolved = pcall(findRig, fullName)
		cast[i] = table.clone(member)
		if ok and resolved == rig then
			cast[i].rig = fullName
		elseif string.sub(member.rig, 1, 4) == "rig:" then
			table.insert(warnings, fullName .. " shares a name with another rig. This rig ID works only in this Studio session.")
		end
	end
	scene.cast = cast
	local json = HttpService:JSONEncode(scene)
	check()
	local folder = sceneFolder()
	local item = folder and folder:FindFirstChild(scene.name)
	assert(not item or (item:IsA("StringValue") and args.overwrite == true), "Scene already exists: " .. scene.name)
	recordEdit("Save scene " .. scene.name, function()
		folder = folder or gui("Folder", game:GetService("ServerStorage"), { Name = sceneFolderName })
		if item then
			item.Value = json
		else
			item = gui("StringValue", folder, { Name = scene.name, Value = json })
		end
	end)
	selectedScene = scene.name
	selectScene(0)
	return { saved = item:GetFullName(), length = scene.length, warnings = warnings }
end

function handlers.get_scene(args)
	local scene, errors = Scene.decode(storedScene(args.name))
	assert(scene, table.concat(errors, "\n"))
	return { scene = scene, length = scene.length }
end

function handlers.list_scenes()
	local list = {}
	for _, item in sceneValues() do
		local ok, scene = pcall(HttpService.JSONDecode, HttpService, item.Value)
		if ok then scene = Scene.decode(scene) end
		if ok and scene then
			local cast = {}
			for _, member in scene.cast do
				local name = member.rig
				if string.sub(name, 1, 4) == "rig:" then
					local found, rig = pcall(findRig, name)
					if found then name = rig:GetFullName() end
				end
				table.insert(cast, name)
			end
			table.insert(list, { name = item.Name, length = scene.length, cast = cast })
		end
	end
	return list
end

local function previewScene(args, check)
	local function option(name, default, min, max)
		local value = args[name]
		if value == nil then return default end
		assert(type(value) == "number" and value >= min and value <= max and value < math.huge, "Invalid " .. name)
		return value
	end
	if check then check() end
	assert(not RunService:IsRunning(), "Scene preview requires Studio edit mode")
	local scene, errors, warnings, bindings = ScenePlayer.validate(storedScene(args.name), sceneDeps)
	assert(scene, table.concat(errors, "\n"))
	local from = option("from", 0, 0, scene.length)
	local to = option("to", scene.length, from, scene.length)
	local at = option("at", nil, 0, scene.length)
	local speed = option("speed", 1, 0, math.huge)
	assert(speed > 0, "Speed must be positive")
	assert(args.loop == nil or type(args.loop) == "boolean", "Loop must be a boolean")
	assert(args.vfx == nil or type(args.vfx) == "boolean", "VFX must be a boolean")
	-- Unset, the player picks it: it knows how much slow motion adds.
	local seconds = option("seconds", nil, 0, math.huge)
	if activeScene then activeScene.stop() end
	for _, rig in bindings.rigs do
		if previewing[rig] then previewing[rig]() end
	end
	local controller = ScenePlayer.start(scene, {
		from = from, to = to, at = at, speed = speed, seconds = seconds, loop = args.loop, vfx = args.vfx,
		bindings = bindings,
		onStop = function(controller)
			if activeScene == controller then activeScene = nil end
		end,
	}, sceneDeps)
	if not controller.stopped then activeScene = controller end
	note("Previewing scene " .. scene.name)
	return {
		playing = scene.name, length = scene.length, from = from, to = to, at = at, warnings = warnings,
		tip = "Watch the Studio viewport. Stop from the Scenes row or call stop_scene.",
	}
end
handlers.preview_scene = previewScene

function handlers.stop_scene(_, check)
	if check then check() end
	local scene = activeScene
	if scene then scene.stop() end
	return { stopped = scene and scene.name }
end

local function sceneAction(action)
	return function(...)
		local ok, message = pcall(action, ...)
		if not ok then note(tostring(message), true) end
	end
end
local sceneConnections = {}
local function connectSceneControl(instance, event, callback)
	local connection = connectSignal(instance, event, sceneAction(callback))
	if connection then table.insert(sceneConnections, connection) end
end
connectSceneControl(sceneButtons["<"], "Activated", function() selectScene(-1) end)
connectSceneControl(sceneButtons[">"], "Activated", function() selectScene(1) end)
connectSceneControl(sceneButtons.Play, "Activated", function()
	selectScene(0)
	if selectedScene then previewScene({ name = selectedScene }) end
end)
connectSceneControl(sceneButtons.Stop, "Activated", function()
	local result = handlers.stop_scene()
	if result.stopped then note("Stopped scene " .. result.stopped) end
end)
connectSceneControl(widget, "Changed", function(property)
	if property == "Enabled" and widget.Enabled then selectScene(0) end
end)
sceneAction(function() selectScene(0) end)()

function handlers.list_vfx(args)
	local rig = (args.rig_id or args.rig) and findRig(args.rig_id or args.rig)
	return Vfx.list(rig, args.root, isRig, rigId)
end

function handlers.add_vfx_cues(args, check)
	local rig = findRig(args.rig_id or args.rig)
	local seq = getSequence(rig, args.name)
	local plan, summaries = Vfx.plan(rig, seq, args, isRig)
	if #plan == 0 then
		return { cues = summaries, tip = "No effects were added. Check the cue warnings." }
	end
	local replace = args.replace ~= false
	local result
	if args.draft then
		local copy = assert(seq:Clone(), "This clip cannot be copied.")
		Vfx.applyMarkers(copy, plan, replace)
		result = finishSequence(rig, copy, args, check, nil, { source = seq, plan = plan, replace = replace })
		note("Drafted effects for " .. seq.Name .. " on " .. rig.Name)
	else
		check()
		if previewing[rig] then previewing[rig]() end
		Vfx.validatePlan(rig, seq, plan, replace, isRig)
		result = commitVfx(rig, seq, plan, replace)
	end
	result.cues = summaries
	return result
end

function handlers.list_rigs()
	local rigs = {}
	for _, d in workspace:GetDescendants() do
		if isRig(d) then
			local parts, bones, anims = {}, {}, {}
			for _, m in select(2, rigJoints(d)) do
				table.insert(m.bone and bones or parts, m.Part1.Name)
			end
			table.sort(parts)
			for _, s in rigSequences(d) do
				table.insert(anims, s.Name)
			end
			-- bones stay parents-first (Root, Body, Wing1_L, Wing2_L...): their order says the chain
			table.insert(rigs, { rig = d:GetFullName(), rig_id = rigId(d), r6 = R6.isR6(d), parts = parts, bones = #bones > 0 and bones or nil, animations = anims })
		end
	end
	return rigs
end

function handlers.get_animation(args)
	local rig = findRig(args.rig)
	local seq = getSequence(rig, args.name)
	-- only parts and bones a joint drives: imported animations can carry extra root poses (an
	-- armature node such as "PhoenixRig") that save_animation could not put back on the rig
	local driven, ignored = {}, {}
	for _, m in select(2, rigJoints(rig)) do
		driven[m.Part1.Name] = true
	end
	local keyframes = {}
	for _, kf in seq:GetKeyframes() do
		local poses = {}
		local function walk(list)
			for _, p in list do
				if p.Weight > 0 and not driven[p.Name] then
					ignored[p.Name] = true
				elseif p.Weight > 0 then
					local rx, ry, rz = p.CFrame:ToEulerAnglesXYZ()
					local pos = p.CFrame.Position
					poses[p.Name] = {
						pos = { round(pos.X), round(pos.Y), round(pos.Z) },
						rot = { round(math.deg(rx)), round(math.deg(ry)), round(math.deg(rz)) },
						easing = p.EasingStyle.Name,
						direction = p.EasingDirection.Name,
						weight = p.Weight ~= 1 and p.Weight or nil,
					}
				end
				walk(p:GetSubPoses())
			end
		end
		walk(kf:GetPoses())
		local markers = {}
		for _, marker in kf:GetMarkers() do
			table.insert(markers, { name = marker.Name, value = marker.Value })
		end
		table.insert(keyframes, { time = kf.Time, name = kf.Name, poses = poses, markers = #markers > 0 and markers or nil })
	end
	table.sort(keyframes, function(a, b)
		return a.time < b.time
	end)
	local cues = Vfx.markers(seq)
	local skipped = {}
	for name in ignored do
		table.insert(skipped, name)
	end
	-- an Eclipse Animator project keeps its own data beside the keys: overwriting it would lose that data
	local eclipse = seq:FindFirstChild("EclipseKeyframeData") ~= nil or nil
	return { rig_id = rigId(rig), loop = seq.Loop, priority = seq.Priority.Name, keyframes = keyframes, vfx_cues = #cues > 0 and cues or nil, ignored = #skipped > 0 and skipped or nil, eclipse_project = eclipse }
end

function handlers.save_animation(args, check)
	local rig = findRig(args.rig)
	local frames = {}
	for _, k in args.keyframes do
		local poses = {}
		for part, p in k.poses do
			local pos, rot = p.pos or { 0, 0, 0 }, p.rot or { 0, 0, 0 }
			poses[part] = {
				cf = CFrame.new(pos[1], pos[2], pos[3]) * CFrame.fromEulerAnglesXYZ(math.rad(rot[1]), math.rad(rot[2]), math.rad(rot[3])),
				easing = p.easing,
				direction = p.direction,
				weight = p.weight,
			}
		end
		table.insert(frames, { time = k.time, name = k.name, markers = k.markers, poses = poses })
	end
	local seq = buildSequence(rig, args.name, args.loop, args.priority, frames)
	local optimization = args.optimize and KeyframeReduction.run(seq, args.optimize)
	local result = finishSequence(rig, seq, args, check)
	result.optimization = optimization
	return result
end

function handlers.optimize_animation(args, check)
	local rig = findRig(args.rig)
	local source = getSequence(rig, args.name)
	assert(not source:FindFirstChild("EclipseKeyframeData"), "Export this Eclipse project as a standard Roblox KeyframeSequence before optimizing.")
	local seq = source:Clone()
	seq.Name = args.new_name or (args.name .. " Optimized")
	local optimization = KeyframeReduction.run(seq, args)
	local result = finishSequence(rig, seq, args, check)
	result.optimization = optimization
	return result
end

function handlers.save_animation_draft(args, check)
	local rig = findRig(args.rig)
	local draft = getDraft(rig, args.draft_id)
	assert(not draft.requireClean or draft.audit.ok, "This draft must pass the R6 audit before saving. Review its audit notes and rebuild.")
	local vfx = draft.vfx
	local result
	if vfx then
		check()
		if previewing[rig] then previewing[rig]() end
		assert(getSequence(rig, vfx.source.Name) == vfx.source, "The saved clip was replaced. Build the cues again.")
		Vfx.validatePlan(rig, vfx.source, vfx.plan, vfx.replace, isRig)
		if not args.name or args.name == vfx.source.Name then
			result = commitVfx(rig, vfx.source, vfx.plan, vfx.replace)
		else
			local seq = assert(vfx.source:Clone(), "This clip cannot be copied.")
			seq.Name = args.name
			Vfx.applyMarkers(seq, vfx.plan, vfx.replace)
			result = saveSequence(rig, seq, args, check, false, function()
				Vfx.applyAttachments(rig, vfx.plan, isRig)
			end)
		end
	else
		local seq = draft.seq:Clone()
		seq.Name = args.name or seq.Name
		result = saveSequence(rig, seq, args, check)
	end
	result.audit = draft.audit
	drafts[rig] = nil
	discardDraft(draft)
	return result
end

function handlers.preview_animation(args, check)
	local rig = findRig(args.rig)
	assert((args.name ~= nil) ~= (args.draft_id ~= nil), "Provide either name or draft_id")
	local draft = args.draft_id and getDraft(rig, args.draft_id)
	local seq = draft and draft.seq or getSequence(rig, args.name)
	check()
	if activeScene and activeScene.rigs[rig] then activeScene.stop() end
	if previewing[rig] then
		previewing[rig]()
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = KeyframeSequenceProvider:RegisterKeyframeSequence(seq)
	local animator, temporary = getAnimator(rig)
	local transforms = {}
	for _, m in select(2, rigJoints(rig)) do
		transforms[m.inst] = m.inst.Transform
	end
	local conn, track, player, previewError
	local function stop()
		if conn then
			conn:Disconnect()
		end
		previewing[rig] = nil
		if player then player.stop() end
		if track then
			track:Stop(0)
			track:Destroy()
		end
		for joint, transform in transforms do
			if joint:IsDescendantOf(rig) then
				joint.Transform = transform
			end
		end
		if temporary then
			animator:Destroy()
		end
		anim:Destroy()
	end
	previewing[rig] = stop
	local seconds, hold = args.seconds or 6, args.at
	local left, previous = seconds, 0
	local markers = args.vfx ~= false and Vfx.markers(seq) or {}
	local ok, message = pcall(function()
		track = animator:LoadAnimation(anim)
		track.Looped = true
		track:Play(0)
		if hold then
			local waited = 0
			while track.Length == 0 and waited < 3 and previewing[rig] == stop do
				waited += task.wait()
			end
			assert(previewing[rig] == stop, "Preview stopped")
			track:AdjustSpeed(0)
			hold = math.clamp(hold, 0, track.Length)
		end
		if #markers > 0 then player = Vfx.preview(rig, draft and draft.vfx, markers, hold, seconds, isRig) end
		if hold then
			track.TimePosition = player and player.poseTime(0) or hold
			animator:StepAnimations(0)
			if player then player.step(0) end
		elseif player and markers[1].time == 0 then
			animator:StepAnimations(0)
			for _, marker in markers do
				if marker.time ~= 0 then break end
				player.queue(marker.label)
			end
			player.step(0)
		end

		conn = RunService.Heartbeat:Connect(function(dt)
			if not rig.Parent then return stop() end
			local stepped, err = pcall(function()
				local holding = hold and player and not player.ready()
				local step = math.min(dt, left)
				if holding then
					track.TimePosition = player.poseTime(step)
				end
				animator:StepAnimations(hold and 0 or step)
				if player then
					player.step(step)
					if not hold then
						local current = track.TimePosition
						local fullLoop = track.Length > 0 and step >= track.Length
						for _, marker in markers do
							if Vfx.crossed(previous, current, marker.time, fullLoop) then
								player.queue(marker.label)
							end
						end
						player.step(0)
						previous = current
					end
				end
				if not holding then left -= dt end
			end)
			if not stepped then
				previewError = tostring(err)
				stop()
				note("Preview stopped: " .. previewError, true)
			elseif left <= 0 then
				stop()
			end
		end)
		note("Previewing " .. seq.Name)
		-- Return after the effects actually fire. The viewport keeps playing until its timer runs out.
		local waited = 0
		while player and not player.ready() and previewing[rig] == stop do
			waited += task.wait()
			if waited >= 1 then
				check()
				waited = 0
			end
		end
		if previewError then error(previewError, 0) end
	end)
	if not ok then
		if previewing[rig] == stop then stop() end
		error(message, 0)
	end
	return {
		playing = seq.Name,
		seconds = seconds,
		at = hold,
		vfx_fired = player and player.fired or {},
		vfx_missing = player and #player.missing > 0 and player.missing or nil,
		tip = "Look at the rig in the Studio viewport.",
	}
end

function handlers.retarget(args, check)
	local rig = findRig(args.rig)
	local frames = {}
	for _, f in args.frames do
		local p = {}
		for n, v in f.p do
			p[n] = Vector3.new(v[1], v[2], v[3])
		end
		table.insert(frames, { t = f.t, p = p })
	end
	local seq = retarget(rig, args.name, args.loop, frames)
	local optimization = args.optimize ~= false and KeyframeReduction.run(seq, {}) or nil
	local result = saveSequence(rig, seq, args, check)
	result.optimization = optimization
	return result
end

local CANCELLED = "Studio command cancelled or expired."

function handlers.import_pack(args, check)
	local rig = findRig(args.rig)
	local parts = {}
	local _, joints = rigJoints(rig)
	for _, m in joints do
		parts[m.Part1.Name] = true
	end
	check()
	local packName, list, results = packAnimations(args.id, check)
	if #list == 0 and #results == 0 then
		error("no animations found in pack " .. args.id, 0)
	end
	for _, a in list do
		check()
		local ok, result = pcall(function()
			local seq = KeyframeSequenceProvider:GetKeyframeSequenceAsync(a.id):Clone() -- the original is a shared cache entry
			if #seq:GetKeyframes() == 0 then
				error("Roblox returned an empty animation; restart Studio and try again", 0)
			end
			local direct = true
			for _, pose in seq:GetDescendants() do
				if pose:IsA("Pose") and pose.Weight > 0 and not parts[pose.Name] then
					direct = false -- the pack was made for another body type (e.g. R15 pack on an R6 rig)
				end
			end
			if direct then
				seq.Name = a.name
				return saveSequence(rig, seq, args, check, true)
			end
			return saveSequence(rig, retarget(rig, a.name, seq.Loop, samplePoints(seq, 30)), args, check, true)
		end)
		if not ok and result == CANCELLED then
			error(result, 0)
		end
		table.insert(results, ok and result or { failed = a.name, error = tostring(result) })
	end
	return { pack = packName, animations = results }
end

-- R6 kit: named angles + slides, curve/tension/weight timing, audited before saving
local function r6Rig(name)
	local rig = findRig(name)
	if not R6.isR6(rig) then
		error(rig.Name .. " is not a six-part R6 rig (Torso, Head, Left/Right Arm, Left/Right Leg). Use save_animation instead.", 0)
	end
	return rig
end

local function r6BodySizes(rig)
	local sizes = {}
	for _, name in { "Torso", "Right Leg", "Left Leg" } do
		local part = rig:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			sizes[name] = part.Size
		end
	end
	return sizes
end

function handlers.save_r6_animation(args, check)
	local rig = r6Rig(args.rig)
	local seq, audit = R6.build(args, r6BodySizes(rig))
	if args.require_clean and not audit.ok and not args.draft then
		seq:Destroy()
		error("not saved, the audit found problems:\n- " .. table.concat(audit.notes, "\n- "), 0)
	end
	return finishSequence(rig, seq, args, check, audit)
end

function handlers.study_animation(args)
	local seq = getSequence(findRig(args.rig), args.name)
	local result = R6.study(seq, { keys = args.frames, fit = args.fit, tip = args.tip, rootLegs = args.root_legs })
	local cues = Vfx.markers(seq)
	result.vfx_cues = #cues > 0 and cues or nil
	return result
end

function handlers.smooth_r6_animation(args, check)
	local rig = r6Rig(args.rig)
	local seq, audit = R6.smooth(getSequence(rig, args.name), {
		name = args.new_name or (args.name .. " Smooth"),
		tension = args.tension,
		weight = args.weight,
		tolerance = args.tolerance,
	}, r6BodySizes(rig))
	return finishSequence(rig, seq, args, check, audit)
end

function handlers.import_r6_kit(args, check)
	local rig = r6Rig(args.rig)
	local results = {}
	local sizes = r6BodySizes(rig)
	assert(not args.draft or (args.names and #args.names == 1), "Choose one R6 clip name for a draft")
	for _, name in args.names or R6.kitNames() do
		check()
		local ok, result = pcall(function()
			local seq, audit = R6.kit(name, sizes)
			if args.draft then
				return finishSequence(rig, seq, { draft = true, require_clean = args.allow_audit_warnings ~= true }, check, audit)
			end
			if not audit.ok and args.allow_audit_warnings ~= true then
				seq:Destroy()
				return { skipped = name, reason = "Full R6 audit flagged this clip.", audit = audit }
			end
			local saved = saveSequence(rig, seq, args, check, true)
			saved.audit = audit
			return saved
		end)
		if not ok and result == CANCELLED then
			error(result, 0)
		end
		table.insert(results, ok and result or { failed = name, error = tostring(result) })
	end
	return results
end

local active = true
plugin.Unloading:Connect(function()
	active = false
	if themeConnection then themeConnection:Disconnect() end
	if activeScene then activeScene.stop() end
	for _, connection in sceneConnections do connection:Disconnect() end
	for _, stop in previewing do
		stop()
	end
	for _, draft in drafts do
		discardDraft(draft)
	end
	for _, connection in rigConnections do connection:Disconnect() end
	table.clear(rigConnections)
	table.clear(drafts)
	table.clear(rigIds)
end)

task.spawn(function()
	while active do
		local pollUrl = URL .. "/poll" .. sessionQuery .. "&protocol=" .. PROTOCOL
			.. "&place_id=" .. game.PlaceId .. "&place=" .. HttpService:UrlEncode(placeName)
		local ok, res = pcall(HttpService.RequestAsync, HttpService, { Url = pollUrl, Method = "GET" })
		if not active then
			break
		end
		local wasConnected = ok and (res.StatusCode == 200 or res.StatusCode == 204)
		if connected ~= wasConnected then
			connected = wasConnected
			render()
		end
		if ok and res.StatusCode == 200 then
			local decoded, cmd = pcall(HttpService.JSONDecode, HttpService, res.Body)
			if not decoded or type(cmd) ~= "table" or type(cmd.id) ~= "string" or type(cmd.deadline) ~= "number" then
				note("Invalid Studio bridge command. Update both the server and plugin.", true)
				task.wait(2)
				continue
			end
			local function check()
				local now = DateTime.now().UnixTimestampMillis
				if not active or now >= cmd.deadline then
					error(CANCELLED, 0)
				end
				local sent, permit = pcall(HttpService.RequestAsync, HttpService, {
					Url = URL .. "/permit" .. sessionQuery .. "&id=" .. HttpService:UrlEncode(cmd.id),
					Method = "GET",
				})
				if not sent or permit.StatusCode ~= 204 or not active or DateTime.now().UnixTimestampMillis >= cmd.deadline then
					error(CANCELLED, 0)
				end
			end
			local good, out = pcall(function()
				local handler = handlers[cmd.tool]
				assert(handler, "unknown tool " .. tostring(cmd.tool))
				note("AI command: " .. cmd.tool)
				return handler(cmd.args or {}, check)
			end)
			if not good then
				note("Error: " .. tostring(out), true)
			end
			pcall(function()
				local body
				if good and cmd.tool == "stop_scene" and out.stopped == nil then
					-- JSONEncode drops nil object fields.
					body = '{"id":' .. HttpService:JSONEncode(cmd.id) .. ',"ok":true,"result":{"stopped":null}}'
				else
					body = HttpService:JSONEncode({ id = cmd.id, ok = good, result = good and out or nil, error = not good and tostring(out) or nil })
				end
				HttpService:RequestAsync({
					Url = URL .. "/result" .. sessionQuery,
					Method = "POST",
					Headers = { ["Content-Type"] = "application/json" },
					Body = body,
				})
			end)
		elseif not ok or res.StatusCode ~= 204 then
			task.wait(2) -- server not running yet
		end
	end
end)
