--!strict
-- LiftPropController: ก้อนหินในมือตอนยกหินที่จุดยกหิน (Issue #59) — ฝั่ง client อย่างเดียว
--
-- จุดยกหิน (tag Body_RockPickup) ใช้ท่ายกน้ำหนัก (ActivityAnimationConfig.Clips.LiftWeights)
-- ไฟล์นี้วางก้อนหินยาวไว้ระหว่างมือทั้งสองข้างทุกเฟรม ขณะที่ตัวละครเล่นท่านั้นใกล้จุดยกหิน
-- ทำกับทุกผู้เล่นในเครื่อง (ท่าของผู้เล่นอื่น replicate มาอยู่แล้ว) ผู้เล่นอื่นจึงเห็นก้อนหินด้วย
-- ท่ายกน้ำหนักยกมือขึ้นเหนือหัวและกางมือ 2.75–5.3 stud จึงใช้หินแท่งยาว 4.6 stud ให้อยู่ในมือตลอดท่า

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local ActivityAnimationConfig = require(Config:WaitForChild("ActivityAnimationConfig"))
local BodyConfig = require(Config:WaitForChild("BodyConfig"))

local LiftPropController = {
	Priority = 90,
}

local ROCK_TAG = (BodyConfig.Stations :: any).RockPickup.Tag :: string
local LIFT_ANIMATION_ID = ActivityAnimationConfig.Clips.LiftWeights.AnimationId
local NEAR_DISTANCE = BodyConfig.StationMaxDistance + 2
local ROCK_SIZE = Vector3.new(4.6, 1.2, 1.2)
local ROCK_COLOR = Color3.fromRGB(110, 110, 115)

local rocks: { [Player]: BasePart } = {}

local function removeRock(player: Player)
	local rock = rocks[player]
	if rock then
		rock:Destroy()
		rocks[player] = nil
	end
end

local function isLifting(character: Model): boolean
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator == nil then
		return false
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		local animation = track.Animation
		if animation and animation.AnimationId == LIFT_ANIMATION_ID then
			return true
		end
	end
	return false
end

local function nearRockStation(position: Vector3): boolean
	for _, part in CollectionService:GetTagged(ROCK_TAG) do
		if part:IsA("BasePart") and (part.Position - position).Magnitude <= NEAR_DISTANCE then
			return true
		end
	end
	return false
end

-- เก็บก้อนหินไว้ใน Workspace (สร้างฝั่ง client จึงอยู่แค่ในเครื่องนี้)
local propFolder: Folder? = nil
local function folder(): Folder
	if propFolder == nil or propFolder.Parent == nil then
		local f = Instance.new("Folder")
		f.Name = "LocalLiftProps"
		f.Parent = Workspace
		propFolder = f
	end
	return propFolder :: Folder
end

local function getRock(player: Player): BasePart
	local rock = rocks[player]
	if rock and rock.Parent ~= nil then
		return rock
	end
	local part = Instance.new("Part")
	part.Name = "LiftedRock"
	part.Size = ROCK_SIZE
	part.Color = ROCK_COLOR
	part.Material = Enum.Material.Slate
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.Parent = folder()
	rocks[player] = part
	return part
end

local function update()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local rightHand = character and character:FindFirstChild("RightHand")
		local leftHand = character and character:FindFirstChild("LeftHand")
		if
			character
			and root
			and root:IsA("BasePart")
			and rightHand
			and rightHand:IsA("BasePart")
			and leftHand
			and leftHand:IsA("BasePart")
			and isLifting(character)
			and nearRockStation(root.Position)
		then
			-- กลางระหว่างมือ แกนยาวของหินชี้จากมือซ้ายไปมือขวา
			local mid = (rightHand.Position + leftHand.Position) / 2
			local along = rightHand.Position - leftHand.Position
			if along.Magnitude < 0.1 then
				along = root.CFrame.RightVector
			end
			along = along.Unit
			local up = root.CFrame.UpVector
			up = (up - along * up:Dot(along))
			if up.Magnitude < 0.1 then
				up = root.CFrame.LookVector
			end
			getRock(player).CFrame = CFrame.fromMatrix(mid, along, up.Unit)
		else
			removeRock(player)
		end
	end
end

function LiftPropController.Start(_self: any)
	Players.PlayerRemoving:Connect(removeRock)
	RunService.RenderStepped:Connect(update)
end

return LiftPropController
