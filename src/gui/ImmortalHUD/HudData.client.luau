-- HudData: ผูก HUD กับข้อมูลจริงของทีม (server เป็นเจ้าของข้อมูล client อ่านอย่างเดียว)
--   ข้อ 5: แถบเงิน 3 ระดับ  ← DataController "Currency"
--   ข้อ 6: หน้าต่างคุณสมบัติ ← DataController "Talent" + GameIds + SectMath.meetsRequirement (ไม่มีปุ่มอัปเกรด)
--   ข้อ 7: แผงสำนัก        ← DataController "Sect" + SectConfig (ไม่มีปุ่ม ทำทุกอย่างที่ NPC สำนัก)
--   ข้อ 9: Karma / ค่าหัว   ← attribute บน Player (Karma, Bounty, RedName)
-- ถ้า place นี้ยังไม่มีโค้ดของทีม (DataController / Shared.Config) จะแสดง "—" หรือ "ยังไม่มีข้อมูล" ไม่ใช้ค่าปลอม
--
-- ไฟล์นี้ดูแลผ่าน Rojo (Issue #41): Rojo จัดการเฉพาะสคริปต์นี้ใน StarterGui.ImmortalHUD
-- ส่วนอื่นของ ImmortalHUD (Frame, สคริปต์อื่น) ยังทำใน Studio เหมือนเดิม — แก้สคริปต์นี้ที่ repo เท่านั้น
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local gui = script.Parent
-- place ที่ยังไม่มีหน้าตา HUD (Rojo สร้าง ImmortalHUD เปล่าให้) → ไม่ทำอะไร ไม่ค้างรอ
local HUD = gui:WaitForChild("HUD", 10)
if not HUD then
	warn("[HudData] ไม่พบ ImmortalHUD.HUD ใน place นี้ ข้าม HudData")
	return
end
local Windows = gui:WaitForChild("Windows")
local cur = HUD:WaitForChild("Currency")
local karma = HUD:WaitForChild("Karma")
local attrContent = Windows:WaitForChild("AttrWindow"):WaitForChild("Content")
local sectWindow = Windows:WaitForChild("SectWindow")
local sectContent = sectWindow:WaitForChild("Content")

local H = Color3.fromHex
local IVORY, MUTED, GOLD, RED, JADE = H("E9DFC8"), H("B8A585"), H("E8C36A"), H("E07A6A"), H("86C9AE")

local function fmt(n: any): string
	if type(n) ~= "number" then
		return "—"
	end
	local s = tostring(math.floor(math.abs(n)))
	local k
	repeat
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return (n < 0 and "-" or "") .. s
end

-- ---------- โค้ดของทีม (โหลดถ้ามี) ----------
local GameIds, SectConfig, SectMath = nil, nil, nil
do
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local config = shared and shared:FindFirstChild("Config")
	local util = shared and shared:FindFirstChild("Util")
	local function load(folder, name)
		local m = folder and folder:FindFirstChild(name)
		if not m then
			return nil
		end
		local ok, res = pcall(require, m)
		return if ok then res else nil
	end
	GameIds = load(config, "GameIds")
	SectConfig = load(config, "SectConfig")
	SectMath = load(util, "SectMath")
end
local hasConfig = GameIds ~= nil and SectConfig ~= nil and SectMath ~= nil

local data: { [string]: any } = {}

-- ---------- ข้อ 5: เงิน ----------
local function renderCurrency()
	local c = if type(data.Currency) == "table" then data.Currency else {}
	cur.Gold.Amount.Text = fmt(c.GoldTael)
	cur.Spirit.Amount.Text = fmt(c.SpiritStone)
	cur.HighSpirit.Amount.Text = fmt(c.HighSpiritStone)
end

-- ---------- ข้อ 6: คุณสมบัติ ----------
local function renderAttr()
	local talent = data.Talent
	local ready = hasConfig and type(talent) == "table"
	attrContent.NoData.Visible = not ready
	attrContent.Rows.Visible = ready
	attrContent.Eligible.Visible = ready
	if not ready then
		return
	end
	for i, id in GameIds.TalentOrder do
		local row = attrContent.Rows:FindFirstChild("Talent" .. i)
		if row then
			local tier = math.clamp(math.floor(talent[id] or 0), 0, GameIds.MaxTalentTier)
			row.Title.Text = GameIds.TalentNames[id] or id
			if tier > 0 then
				row.Tier.Text = ("%s (%d/%d)"):format(GameIds.TalentTierNames[id][tier], tier, GameIds.MaxTalentTier)
				row.Tier.TextColor3 = GOLD
			else
				row.Tier.Text = "ไม่มี"
				row.Tier.TextColor3 = MUTED
			end
			for j = 1, 4 do
				local pip = row.Pips["Pip" .. j]
				pip.ImageColor3 = if j <= tier then Color3.new(1, 1, 1) else MUTED
				pip.ImageTransparency = if j <= tier then 0 else 0.55
			end
		end
	end
	local names = {}
	for _, id in { "ImmortalSword", "DivineMedicine", "HeavenlyDemon", "MingDynasty", "Buddhist" } do
		if SectConfig.Factions[id] and SectMath.meetsRequirement(id, talent) then
			table.insert(names, SectConfig.Factions[id].DisplayName)
		end
	end
	if #names > 0 then
		attrContent.Eligible.Text = "สำนักที่เข้าได้: " .. table.concat(names, ", ")
		attrContent.Eligible.TextColor3 = JADE
	else
		attrContent.Eligible.Text = "สำนักที่เข้าได้: ยังไม่มี"
		attrContent.Eligible.TextColor3 = MUTED
	end
end

-- ---------- ข้อ 7: แผงสำนัก ----------
local FACTION_LIST = { "ImmortalSword", "DivineMedicine", "HeavenlyDemon", "MingDynasty", "Buddhist" }

local function duration(sec: number): string
	if sec >= 3600 then
		return ("อีก %d ชม. %d นาที"):format(sec // 3600, (sec % 3600) // 60)
	elseif sec >= 60 then
		return ("อีก %d นาที"):format(math.ceil(sec / 60))
	end
	return ("อีก %d วินาที"):format(math.max(1, math.ceil(sec)))
end

local function renderSect()
	local sect = data.Sect
	local ready = hasConfig and type(sect) == "table"
	sectContent.NoData.Visible = not ready
	local member = ready and SectMath.isMember(sect)
	sectContent.Member.Visible = ready and member
	sectContent.NonMember.Visible = ready and not member
	if not ready then
		return
	end
	if not member then
		for i, id in FACTION_LIST do
			local def = SectConfig.Factions[id]
			local row = sectContent.NonMember:FindFirstChild("Faction" .. i)
			if row and def then
				row.Title.Text = def.DisplayName
				row.Dir.Text = "ทิศ" .. def.Direction
			end
		end
		return
	end
	local m = sectContent.Member
	local rank = math.clamp(sect.Rank, 1, GameIds.MaxSectRank)
	local def = SectConfig.Factions[sect.Id]
	m.Heading.Text = ("%s · %s"):format(def and def.DisplayName or sect.Id, GameIds.SectRankNames[rank])
	local contribution = sect.Contribution or 0
	local target = SectConfig.RankContribution[rank + 1]
	if target then
		m.Progress.Text = ("Contribution %s / %s ไป%s"):format(fmt(contribution), fmt(target), GameIds.SectRankNames[rank + 1])
		m.Bar.Fill.Size = UDim2.fromScale(math.clamp(contribution / target, 0, 1), 1)
	else
		m.Progress.Text = ("Contribution %s · ยศสูงสุดแล้ว"):format(fmt(contribution))
		m.Bar.Fill.Size = UDim2.fromScale(1, 1)
	end
	-- เบี้ยเลี้ยง: ครบรอบทุก StipendIntervalSeconds และต้องมี Contribution ใหม่ตั้งแต่รอบก่อน
	local now = workspace:GetServerTimeNow()
	local left = (sect.LastStipendAt or 0) + SectConfig.StipendIntervalSeconds - now
	if left > 0 then
		m.Stipend.Value.Text = duration(left)
		m.Stipend.Value.TextColor3 = GOLD
	else
		m.Stipend.Value.Text = "รับได้แล้ว"
		m.Stipend.Value.TextColor3 = JADE
	end
	local need = SectConfig.StipendMinContribution - (sect.ContributionSinceStipend or 0)
	m.StipendNote.Text = if need > 0
		then ("ต้องได้ Contribution ใหม่อีก %d ก่อนรับรอบถัดไป · รับที่ NPC สำนัก"):format(need)
		else "รับเบี้ยเลี้ยงที่ NPC สำนัก"
	local ally = "—"
	for _, pair in SectConfig.DefensiveAlliances do
		if pair[1] == sect.Id then
			ally = GameIds.FactionNames[pair[2]] or pair[2]
		elseif pair[2] == sect.Id then
			ally = GameIds.FactionNames[pair[1]] or pair[1]
		end
	end
	m.Ally.Value.Text = ally
end

local RENDER = { Currency = renderCurrency, Talent = renderAttr, Sect = renderSect }
for _, f in RENDER do
	f()
end

task.spawn(function()
	local scripts = player:WaitForChild("PlayerScripts")
	local client = scripts:WaitForChild("Client", 15)
	local controllers = client and client:WaitForChild("Controllers", 5)
	local module = controllers and controllers:WaitForChild("DataController", 5)
	if not module then
		warn("[HudData] ไม่พบ DataController ใน place นี้ เงิน/คุณสมบัติ/สำนักแสดง — จนกว่าจะมีโค้ดระบบข้อมูลของทีม")
		return
	end
	local ok, DataController = pcall(require, module)
	if not ok then
		warn("[HudData] โหลด DataController ไม่ได้: " .. tostring(DataController))
		return
	end
	DataController.Changed:Connect(function(section, value)
		if RENDER[section] then
			data[section] = value
			RENDER[section]()
		end
	end)
	DataController:WaitUntilReady()
	for section, f in RENDER do
		data[section] = DataController:Get(section)
		f()
	end
end)

-- นับถอยหลังเบี้ยเลี้ยงขณะเปิดแผงสำนัก
task.spawn(function()
	while gui.Parent do
		task.wait(1)
		if sectWindow.Visible then
			renderSect()
		end
	end
end)

-- ---------- ข้อ 9: Karma และค่าหัว ----------
-- แถว "กรรม" แสดงตลอดแม้เป็น 0 (ผู้เล่นใหม่เห็นว่ามีระบบ Karma) — 0 สีปกติ, บวกสีหยก, ลบสีแดง
-- แถว "ค่าหัว" ซ่อนเมื่อเป็น 0, ป้าย "ชื่อแดง" แสดงเมื่อ RedName
local function refreshKarma()
	local kv = player:GetAttribute("Karma")
	local bv = player:GetAttribute("Bounty")
	kv = if type(kv) == "number" then kv else 0
	bv = if type(bv) == "number" then bv else 0
	local red = player:GetAttribute("RedName") == true
	karma.Visible = true
	karma.KarmaRow.Amount.Text = fmt(kv)
	karma.KarmaRow.Amount.TextColor3 = if kv < 0 then RED elseif kv > 0 then JADE else IVORY
	karma.BountyRow.Visible = bv ~= 0
	karma.BountyRow.Amount.Text = fmt(bv)
	karma.RedTag.Visible = red
end
for _, attr in { "Karma", "Bounty", "RedName" } do
	player:GetAttributeChangedSignal(attr):Connect(refreshKarma)
end
refreshKarma()
