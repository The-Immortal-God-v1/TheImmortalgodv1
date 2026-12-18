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
--   ก่อนเล่นท่าจะหันหน้าเข้าหาจุด (ชกเสาขยับไปยืนห่างเสา StandDistance ให้หมัดถึงเสา)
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
	-- ท่าครั้งเดียวเริ่มกลางคลิปได้ (กดซ้ำก็เริ่มใหม่จากจุดนี้)
	if def.StartSeconds and not forceLoop then
		track.TimePosition = def.StartSeconds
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

-- หันหน้าเข้าหาจุด (และขยับไปยืนห่าง StandDistance ถ้าตั้งไว้) ก่อนเล่นท่าตอนกด E (#53)
-- ตัวละครเป็นของ client อยู่แล้ว ขยับแค่ไม่กี่ stud และ server ยังตรวจระยะจากจุดเหมือนเดิม
local function faceStation(prompt: ProximityPrompt, id: ClipId)
	local part = prompt.Parent
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if part == nil or not part:IsA("BasePart") or root == nil or not root:IsA("BasePart") then
		return
	end
	local def = (ActivityAnimationConfig.Clips :: any)[id] :: ActivityAnimationConfig.ClipDef
	local target = part.Position
	local pos = root.Position
	local away = Vector3.new(pos.X - target.X, 0, pos.Z - target.Z)
	if away.Magnitude < 0.05 then
		away = -root.CFrame.LookVector * Vector3.new(1, 0, 1)
		if away.Magnitude < 0.05 then
			return
		end
	end
	local stand = if def.StandDistance
		then Vector3.new(target.X, pos.Y, target.Z) + away.Unit * def.StandDistance
		else pos
	root.CFrame = CFrame.lookAt(stand, Vector3.new(target.X, stand.Y, target.Z))
	root.AssemblyLinearVelocity = Vector3.zero
end

-- ---------------------------------------------------------------- ท่าอยู่กับที่ (#53)
-- ท่าจาก AI บางท่าก้าวตัวไปมา (ลำตัวเลื่อนห่าง HumanoidRootPart สูงสุด ~1.8 stud)
-- ระหว่างที่ตัวละครเล่นท่าในตารางนี้ ตัดการเลื่อนแนวนอนของ joint Root ทิ้งทุกเฟรม
-- (เก็บการหมุน/บิดตัวและขึ้นลงไว้ เช่น ย่อตัวเก็บของ) ทำให้ทุกตัวละครในเครื่องนี้ ผู้เล่นอื่นจึงเห็นอยู่กับที่ด้วย

local activityAnimationIds: { [string]: boolean } = {}
for _, def in ActivityAnimationConfig.Clips do
	if def.AnimationId ~= "" then
		activityAnimationIds[def.AnimationId] = true
	end
end

local function isPlayingActivity(characterAnimator: Animator): boolean
	for _, track in characterAnimator:GetPlayingAnimationTracks() do
		local animation = track.Animation
		if animation and activityAnimationIds[animation.AnimationId] then
			return true
		end
	end
	return false
end

-- เรียกใน PreSimulation: Animator ตั้ง Motor6D.Transform ไว้แล้ว ค่าที่ตั้งตรงนี้จะทับของเฟรมนี้
-- joint Root ของ R15 อาจเป็น Motor6D (rig แบบเดิม) หรือ AnimationConstraint (rig แบบใหม่) ทั้งคู่มี Transform
local function lockRootMotion()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local lowerTorso = character and character:FindFirstChild("LowerTorso")
		local rootJoint = lowerTorso and lowerTorso:FindFirstChild("Root")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local characterAnimator = humanoid and humanoid:FindFirstChildOfClass("Animator")
		if
			rootJoint
			and (rootJoint:IsA("Motor6D") or rootJoint:IsA("AnimationConstraint"))
			and characterAnimator
			and isPlayingActivity(characterAnimator)
		then
			local joint = rootJoint :: any
			local transform: CFrame = joint.Transform
			joint.Transform = CFrame.new(0, transform.Y, 0) * transform.Rotation
		end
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
			faceStation(prompt, id)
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
			faceStation(prompt, id)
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

	-- ท่าอยู่กับที่ ไม่ก้าวเดินเอง
	RunService.PreSimulation:Connect(lockRootMotion)
end

return ActivityAnimationController
