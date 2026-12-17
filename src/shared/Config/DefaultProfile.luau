--!strict
-- ค่าเริ่มต้นของผู้เล่นใหม่
-- ค่าที่มีป้าย [PROTOTYPE DEFAULT] ไม่ได้มาจากเอกสาร Setting โลก ปรับได้ภายหลัง (ดู docs/DATA_SCHEMA.md)

local DataConfig = require(script.Parent.DataConfig)
local GameIds = require(script.Parent.GameIds)
local PlayerData = require(script.Parent.Parent.Types.PlayerData)

type Profile = PlayerData.Profile

local DefaultProfile = {}

DefaultProfile.Starting = table.freeze({
	GoldTael = 100, -- [PROTOTYPE DEFAULT]
	Age = 18, -- [PROTOTYPE DEFAULT]
	Hunger = 100,
	Thirst = 100,
})

-- สร้างตารางข้อมูลผู้เล่นใหม่ (ได้ตารางใหม่ทุกครั้ง แก้ได้)
function DefaultProfile.create(): Profile
	local loadout = table.create(GameIds.SkillSlotCount, "")

	return {
		SchemaVersion = DataConfig.SchemaVersion,
		CharacterCreated = false,
		CreatedAt = 0, -- DataService ใส่ os.time() ตอนสร้างผู้เล่นใหม่
		Identity = {
			DisplayName = "",
			Age = DefaultProfile.Starting.Age,
			Origin = "",
			Title = "",
		},
		Talent = {
			SpiritualRoot = 0,
			Bone = 0,
			Physique = 0,
			Bloodline = 0,
		},
		QiCultivation = { Realm = 0, Stage = 0, EXP = 0 },
		BodyCultivation = { Realm = 0, Stage = 0, EXP = 0 },
		Life = {
			Hunger = DefaultProfile.Starting.Hunger,
			Thirst = DefaultProfile.Starting.Thirst,
			InjuryUntil = 0,
		},
		Currency = {
			GoldTael = DefaultProfile.Starting.GoldTael,
			SpiritStone = 0,
			HighSpiritStone = 0,
		},
		Sect = {
			Id = GameIds.Faction.None,
			Rank = 0,
			Contribution = 0,
			JoinedAt = 0,
			LeftAt = 0,
			LastStipendAt = 0,
			ContributionSinceStipend = 0,
		},
		Inventory = {
			Slots = {},
			NextUid = 1,
		},
		Equipment = {
			Weapon = "",
			Armor = "",
		},
		KnownTechniques = {},
		SkillLoadout = loadout,
		Mastery = {},
		LearnedRecipes = {},
		Karma = { Value = 0, Bounty = 0 },
		Titles = {},
		Counters = {},
		ProcessedTransactions = {},
	}
end

return table.freeze(DefaultProfile)
