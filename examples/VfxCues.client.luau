-- VfxCues: plays one animation and shows its VFX on the local player's character.
-- Put this LocalScript in StarterCharacterScripts. Add an Animation named Clip under it
-- and set its AnimationId to your uploaded clip. Use a clip with "VFX" markers.
-- The character needs the cue attachments on its parts or bones when the clip plays.
-- For example, keep the attachments in ReplicatedStorage and copy them onto the matching
-- parts when the character spawns. Keep each attachment's VfxCue attribute and its children.
local character = script.Parent
local humanoid = character:WaitForChild("Humanoid")
local animator = humanoid:WaitForChild("Animator")
local track = animator:LoadAnimation(script:WaitForChild("Clip"))

local active, states, connections, pending = true, {}, {}, {}
local function number(effect, attribute, default)
	local value = effect:GetAttribute(attribute)
	return type(value) == "number" and value >= 0 and value < math.huge and value or default
end

local function after(seconds, run)
	local thread
	thread = task.delay(seconds, function()
		pending[thread] = nil
		if active then run() end
	end)
	pending[thread] = true
end

local function fire(label)
	local seen = {}
	for _, attachment in character:GetDescendants() do
		if not attachment:IsA("Attachment") or attachment:GetAttribute("VfxCue") ~= label then continue end
		for _, effect in attachment:GetDescendants() do
			local particle = effect:IsA("ParticleEmitter")
			if seen[effect] or not (particle or effect:IsA("Beam") or effect:IsA("Trail")) then continue end
			seen[effect] = true
			after(number(effect, "EmitDelay", 0), function()
				if not effect:IsDescendantOf(character) then return end
				local state = states[effect]
				if not state then
					state = { enabled = effect.Enabled, untilTime = 0 }
					states[effect] = state
				end
				if particle then effect:Emit(math.floor(number(effect, "EmitCount", 1))) end
				local duration = number(effect, "EmitDuration", 0)
				if not particle and duration == 0 then duration = 0.3 end
				if duration > 0 then
					effect.Enabled = true
					state.untilTime = math.max(state.untilTime, os.clock() + duration)
					after(duration, function()
						if effect:IsDescendantOf(character) and os.clock() >= state.untilTime then
							effect.Enabled = false
						end
					end)
				end
			end)
		end
	end
end

local function cleanup()
	if not active then return end
	active = false
	for _, connection in connections do connection:Disconnect() end
	for thread in pending do task.cancel(thread) end
	table.clear(pending)
	for effect, state in states do
		if effect.Parent then
			if effect:IsA("ParticleEmitter") or effect:IsA("Trail") then effect:Clear() end
			effect.Enabled = state.enabled
		end
	end
	table.clear(states)
end

connections = {
	track:GetMarkerReachedSignal("VFX"):Connect(fire),
	track.Stopped:Connect(cleanup),
	humanoid.Died:Connect(function()
		cleanup()
		track:Stop(0)
	end),
}
track:Play()
