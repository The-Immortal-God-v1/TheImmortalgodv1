--!strict
-- CharacterService: สร้างตัวละครครั้งแรก = สุ่มคุณสมบัติ 4 สายครั้งเดียว (ฝั่ง server เท่านั้น)
-- ใช้ CharacterCreated กันสุ่มซ้ำ: สุ่มและบันทึกใน DataService:Update ครั้งเดียว

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CharacterConfig = require(Shared.Config.CharacterConfig)
local GameIds = require(Shared.Config.GameIds)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)

local CharacterService = {
	Priority = 5, -- หลัง DataService ก่อนระบบอื่นที่อ่าน Talent
	-- (player, talent) ยิงเมื่อสร้างตัวละครใหม่และสุ่มคุณสมบัติแล้ว
	CharacterCreated = Signal.new(),
}

local rng = Random.new()

local TOTAL_WEIGHT = 0
for _, entry in CharacterConfig.StartingTalentWeights do
	TOTAL_WEIGHT += entry.Weight
end

-- สุ่มระดับคุณสมบัติ 1 สาย
function CharacterService.RollTier(_self: any, random: Random): number
	local roll = random:NextInteger(1, TOTAL_WEIGHT)
	for _, entry in CharacterConfig.StartingTalentWeights do
		if roll <= entry.Weight then
			return entry.Tier
		end
		roll -= entry.Weight
	end
	return 0
end

-- สุ่มคุณสมบัติทั้ง 4 สาย (แยกกัน)
function CharacterService.RollTalents(self: any, random: Random): { [string]: number }
	local talent: { [string]: number } = {}
	for _, talentId in GameIds.TalentOrder do
		talent[talentId] = CharacterService.RollTier(self, random)
	end
	return talent
end

-- สร้างตัวละครถ้ายังไม่เคยสร้าง คืน (สร้างใหม่ไหม, คุณสมบัติที่ได้)
function CharacterService.EnsureCreated(self: any, player: Player): (boolean, { [string]: number }?)
	local rolled = CharacterService.RollTalents(self, rng)
	local created = false
	DataService:Update(player, { "CharacterCreated", "Talent" }, function(d)
		if d.CharacterCreated then
			return false -- เคยสร้างแล้ว: ไม่สุ่มซ้ำ
		end
		for talentId, tier in rolled do
			d.Talent[talentId] = tier
		end
		d.CharacterCreated = true
		created = true
		return true
	end)
	if created then
		CharacterService.CharacterCreated:Fire(player, rolled)
		return true, rolled
	end
	return false, nil
end

function CharacterService.Start(self: any)
	DataService.ProfileLoaded:Connect(function(player: Player)
		CharacterService.EnsureCreated(self, player)
	end)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) then
			CharacterService.EnsureCreated(self, player)
		end
	end
end

return CharacterService
