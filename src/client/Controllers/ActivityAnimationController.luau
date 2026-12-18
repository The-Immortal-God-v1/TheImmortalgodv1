--!strict
-- ActivityAnimationController: เล่นท่าของระบบคนที่ 2 (Issue #45) — ฝั่ง client อย่างเดียว
--
-- ท่าค้างตามสถานะ (attribute ที่ server ตั้งบน Player) เล่นตลอดที่สถานะยังอยู่:
--   Resting = true              -> Rest (นอนพัก)
--   CarryingRock = true หรือ JobKind = "Delivery" -> Carry (แบกหิน / แบกลัง)
--   WaterfallTraining = true    -> Waterfall (ยืนใต้น้ำตก)
--   FishingState มีค่า          -> Fishing (ตกปลา)
-- ท่าตอนกด E (อ่านจากชื่อ ProximityPrompt ที่ server สร้าง + tag ของจุด):
--   กดค้าง (HoldDuration > 0) -> เล่นระหว่างค้าง หยุดเมื่อปล่อย / ทำเสร็จ / เดินออก
--   กดครั้งเดียว              -> เล่น OneShotSeconds แล้วหยุด (ชกเสา, ปรุงยา)
-- ท่ากระบี่ / ต่อสู้ / นั่งสมาธิ ไม่อยู่ที่นี่ (Issue #8)
-- ProximityPromptService ยิง event ใน client ของคนที่กดเท่านั้น คนอื่นเห็นท่าผ่านการ replicate ของ Animator ตามปกติ

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local ActivityAnimationConfig = require(Config:WaitForChild("ActivityAnimationConfig"))
local GatheringConfig = require(Config:WaitForChild("GatheringConfig"))

type ClipId = ActivityAnimationConfig.ClipId

local ActivityAnimationController = {
	Priority = 80,
}

local localPlayer = Players.LocalPlayer
local FADE = ActivityAnimationConfig.FadeSeconds

-- tag จุดเก็บ -> ชนิด (Herb / Ore / Wood)
local gatherKindByTag: { [string]: string } = {}
for _, node in GatheringConfig.Nodes do
	gatherKindByTag[node.Tag] = node.Kind
end

local animator: Animator? = nil
local tracks: { [ClipId]: AnimationTrack } = {}
local stateClip: ClipId? = nil
local actionClip: ClipId? = nil
local actionToken = 0

-- ---------------------------------------------------------------- track

local function getTrack(id: ClipId): AnimationTrack?
	local existing = tracks[id]
	if existing then
		return existing
	end
	local def = (ActivityAnimationConfig.Clips :: any)[id] :: ActivityAnimationConfig.ClipDef?
	if animator == nil or def == nil or def.AnimationId == "" then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.Name = "Activity_" .. id
	animation.AnimationId = def.AnimationId
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(animation)
	end)
	if not ok or track == nil then
		warn(("[ActivityAnimation] โหลดท่า %s ไม่ได้: %s"):format(id, tostring(track)))
		return nil
	end
	track.Looped = def.Looped
	tracks[id] = track
	return track
end

local function play(id: ClipId, priority: Enum.AnimationPriority, forceLoop: boolean)
	local track = getTrack(id)
	if track == nil then
		return
	end
	local def = (ActivityAnimationConfig.Clips :: any)[id] :: ActivityAnimationConfig.ClipDef
	track.Priority = priority
	track.Looped = forceLoop or def.Looped
	if not track.IsPlaying then
		track:Play(FADE, 1, def.Speed or 1)
	end
end

local function stop(id: ClipId?)
	if id == nil then
		return
	end
	local track = tracks[id]
	if track and track.IsPlaying then
		track:Stop(FADE)
	end
end

-- ---------------------------------------------------------------- ท่าค้างตามสถานะ

local function stateActive(id: ClipId): boolean
	if id == "Rest" then
		return localPlayer:GetAttribute("Resting") == true
	elseif id == "Carry" then
		return localPlayer:GetAttribute("CarryingRock") == true or localPlayer:GetAttribute("JobKind") == "Delivery"
	elseif id == "Waterfall" then
		return localPlayer:GetAttribute("WaterfallTraining") == true
	elseif id == "Fishing" then
		return type(localPlayer:GetAttribute("FishingState")) == "string"
	end
	return false
end

local function refreshState()
	local wanted: ClipId? = nil
	for _, id in ActivityAnimationConfig.StateOrder do
		if stateActive(id) then
			wanted = id
			break
		end
	end
	if wanted == stateClip then
		return
	end
	stop(stateClip)
	stateClip = wanted
	if wanted then
		play(wanted, Enum.AnimationPriority.Action, true)
	end
end

-- ---------------------------------------------------------------- ท่าตอนกด E

local function clipForPrompt(prompt: ProximityPrompt): ClipId?
	local direct = (ActivityAnimationConfig.PromptClips :: any)[prompt.Name] :: ClipId?
	if direct then
		return direct
	end
	local part = prompt.Parent
	if part == nil then
		return nil
	end
	if prompt.Name == "BodyTrainingPrompt" then
		for tag, id in ActivityAnimationConfig.BodyTagClips do
			if CollectionService:HasTag(part, tag) then
				return id
			end
		end
	elseif prompt.Name == "GatherPrompt" then
		for _, tag in CollectionService:GetTags(part) do
			local kind = gatherKindByTag[tag]
			if kind then
				return (ActivityAnimationConfig.GatherKindClips :: any)[kind]
			end
		end
	end
	return nil
end

local function stopAction()
	actionToken += 1
	stop(actionClip)
	actionClip = nil
end

local function startAction(id: ClipId, seconds: number?, holding: boolean)
	stopAction()
	actionClip = id
	play(id, Enum.AnimationPriority.Action2, holding)
	if seconds then
		local token = actionToken
		task.delay(seconds, function()
			if token == actionToken then
				stopAction()
			end
		end)
	end
end

-- ---------------------------------------------------------------- ตัวละคร

local function onCharacter(character: Model)
	stopAction()
	stateClip = nil
	table.clear(tracks)
	animator = nil
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid == nil or not humanoid:IsA("Humanoid") then
		return
	end
	local found = humanoid:WaitForChild("Animator", 10)
	if found and found:IsA("Animator") then
		animator = found
		refreshState()
	end
end

function ActivityAnimationController.Start(_self: any)
	if localPlayer.Character then
		task.spawn(onCharacter, localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(onCharacter)

	for _, attr in { "Resting", "CarryingRock", "JobKind", "WaterfallTraining", "FishingState" } do
		localPlayer:GetAttributeChangedSignal(attr):Connect(refreshState)
	end

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt, player)
		if player ~= localPlayer then
			return
		end
		local id = clipForPrompt(prompt)
		if id then
			startAction(id, nil, true)
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt, player)
		if player ~= localPlayer or prompt.HoldDuration <= 0 then
			return
		end
		if actionClip ~= nil and actionClip == clipForPrompt(prompt) then
			stopAction()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
		if player ~= localPlayer then
			return
		end
		local id = clipForPrompt(prompt)
		if id == nil then
			return
		end
		local def = (ActivityAnimationConfig.Clips :: any)[id] :: ActivityAnimationConfig.ClipDef
		if def.OneShotSeconds then
			startAction(id, def.OneShotSeconds, false)
		elseif actionClip == id then
			-- กดค้างจนเสร็จ: ปล่อยท่าต่ออีกนิดให้ดูจบสวย
			local token = actionToken
			task.delay(0.3, function()
				if token == actionToken then
					stopAction()
				end
			end)
		end
	end)

	-- เดินออกระหว่างท่าตอนกด E = หยุดท่า
	RunService.Heartbeat:Connect(function()
		if actionClip == nil then
			return
		end
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local v = root.AssemblyLinearVelocity
			if Vector3.new(v.X, 0, v.Z).Magnitude > ActivityAnimationConfig.MoveCancelSpeed then
				stopAction()
			end
		end
	end)
end

return ActivityAnimationController
