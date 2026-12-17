--!strict
-- ตรวจว่าผู้เล่นยืนใกล้จุดที่ติด tag หรือไม่ (ใช้กับ NPC ร้านค้า ตลาดมืด ฯลฯ)
-- จุดต้องเป็น BasePart หรือ Model ที่อยู่ใน Workspace

local CollectionService = game:GetService("CollectionService")

export type Result = "Ok" | "NoCharacter" | "TooFar"

local Proximity = {}

-- ตำแหน่งรากตัวละครที่ยังมีชีวิตอยู่ หรือ nil
function Proximity.rootPosition(player: Player): Vector3?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root.Position
end

local function pointPosition(point: Instance): Vector3?
	if point:IsA("BasePart") then
		return point.Position
	elseif point:IsA("Model") then
		return point:GetPivot().Position
	end
	return nil
end

-- true ถ้ามีจุดที่ติด tag อยู่ห่างไม่เกิน maxDistance stud
function Proximity.isNearTagged(player: Player, tag: string, maxDistance: number): (boolean, Result)
	local position = Proximity.rootPosition(player)
	if position == nil then
		return false, "NoCharacter"
	end
	for _, point in CollectionService:GetTagged(tag) do
		if point:IsDescendantOf(workspace) then
			local target = pointPosition(point)
			if target and (target - position).Magnitude <= maxDistance then
				return true, "Ok"
			end
		end
	end
	return false, "TooFar"
end

return table.freeze(Proximity)
