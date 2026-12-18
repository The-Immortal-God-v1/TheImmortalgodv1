--!strict
-- CarryPropController: ก้อนหินระหว่างมือตอนแบกหิน (Issue #55) — ฝั่ง client อย่างเดียว
--
-- BodyService ตั้ง attribute CarryingRock = true บน Player ระหว่างแบกหิน แต่ไม่มีของในมือ
-- ไฟล์นี้สร้างก้อนหินเชื่อมกับตัวละครของ "ทุกผู้เล่น" ที่กำลังแบก (ทำในทุกเครื่อง ผู้เล่นอื่นจึงเห็นด้วย)
-- หายเองเมื่อ CarryingRock เป็น false (วางหิน / วางคืน / หินหล่นเพราะหมดเวลา) หรือตัวละครหาย
-- ตำแหน่งวัดจากท่าแบก (Carry): มือขวา ~(1.5, -0.2, -0.65) มือซ้าย ~(-1.8, -0.35, -0.55) เทียบ HumanoidRootPart

local Players = game:GetService("Players")

local CarryPropController = {
	Priority = 90,
}

local ROCK_NAME = "CarriedRock"
local ROCK_SIZE = Vector3.new(2.9, 1.7, 1.5)
-- กลางระหว่างมือ ยื่นไปข้างหน้าลำตัว (หน้าตัวละคร = -Z)
local ROCK_OFFSET = CFrame.new(-0.15, -0.3, -1.05)
local ROCK_COLOR = Color3.fromRGB(110, 110, 115)

local rocks: { [Player]: BasePart } = {}

local function removeRock(player: Player)
	local rock = rocks[player]
	if rock then
		rock:Destroy()
		rocks[player] = nil
	end
end

local function refresh(player: Player)
	local carrying = player:GetAttribute("CarryingRock") == true
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not carrying or root == nil or not root:IsA("BasePart") then
		removeRock(player)
		return
	end
	local existing = rocks[player]
	if existing and existing.Parent ~= nil and existing:IsDescendantOf(character :: Model) then
		return
	end
	removeRock(player)
	local rock = Instance.new("Part")
	rock.Name = ROCK_NAME
	rock.Size = ROCK_SIZE
	rock.Color = ROCK_COLOR
	rock.Material = Enum.Material.Slate
	rock.CanCollide = false
	rock.CanQuery = false
	rock.CanTouch = false
	rock.Massless = true
	rock.CastShadow = true
	rock.CFrame = root.CFrame * ROCK_OFFSET
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = rock
	weld.Parent = rock
	rock.Parent = character
	rocks[player] = rock
end

local function watchPlayer(player: Player)
	player:GetAttributeChangedSignal("CarryingRock"):Connect(function()
		refresh(player)
	end)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart", 10)
		refresh(player)
	end)
	refresh(player)
end

function CarryPropController.Start(_self: any)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(removeRock)
end

return CarryPropController
