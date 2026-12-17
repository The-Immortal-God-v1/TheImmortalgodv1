--!strict
-- เขตพื้นที่จาก Part ที่ติด tag (เช่น SafeZone, RighteousTown)
-- Part กำหนดเขตเป็นกล่องตามขนาดและการหมุนของ Part (ไม่ต้องมองเห็นหรือชนได้)

local CollectionService = game:GetService("CollectionService")

local Zone = {}

-- ตำแหน่งอยู่ในกล่องของ Part หรือไม่
function Zone.contains(part: BasePart, position: Vector3): boolean
	local relative = part.CFrame:PointToObjectSpace(position)
	local half = part.Size / 2
	return math.abs(relative.X) <= half.X and math.abs(relative.Y) <= half.Y and math.abs(relative.Z) <= half.Z
end

-- Part แรกที่ติด tag และครอบตำแหน่งนี้ (nil ถ้าไม่มี)
function Zone.find(tag: string, position: Vector3): BasePart?
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(workspace) and Zone.contains(instance, position) then
			return instance
		end
	end
	return nil
end

return table.freeze(Zone)
