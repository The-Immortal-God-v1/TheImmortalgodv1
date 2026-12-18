--!strict
-- NpcInteractionController: หน้าต่างคุยกับ NPC ของระบบคนที่ 1 (Issue #34)
--   ร้านค้าในเมือง (Shop_*), จุดแลกเงิน (CurrencyExchangePoint), ตลาดมืด (BlackMarket), NPC สำนัก (Sect_*)
--
-- สร้าง ProximityPrompt "พูดคุย" ฝั่ง client ที่ทุกจุดที่ติด tag → เปิดหน้าต่าง
-- ทุกปุ่มส่งแค่ "ความตั้งใจ" ผ่าน Remote เดิม server ตรวจทุกอย่าง (ระยะ เงิน เกณฑ์)
-- หน้าตาเป็นแบบพื้นฐานที่ใช้งานได้ คนที่ 5 เปลี่ยนหน้าตาได้โดยใช้ Remote เดิม

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local CurrencyConfig = require(Config:WaitForChild("CurrencyConfig"))
local GameIds = require(Config:WaitForChild("GameIds"))
local ItemConfig = require(Config:WaitForChild("ItemConfig"))
local SectConfig = require(Config:WaitForChild("SectConfig"))
local ShopConfig = require(Config:WaitForChild("ShopConfig"))
local Net = require(Shared:WaitForChild("Net"))
local SectMath = require(Shared:WaitForChild("Util"):WaitForChild("SectMath"))

local DataController = require(script.Parent.DataController)

type Kind = "Shop" | "Exchange" | "BlackMarket" | "Sect"
type NpcDef = { Kind: Kind, Tag: string, Arg: string, Title: string }
type Open = { Kind: Kind, Arg: string, Title: string, Anchor: BasePart }

local NpcInteractionController = {
	Priority = 50,
}

local player = Players.LocalPlayer

-- ---------------------------------------------------------------- ค่าตั้ง

local TALK_DISTANCE = 6 -- ระยะกด "พูดคุย" (สั้นกว่าระยะห่างระหว่าง NPC ที่ยืนเรียงกัน ~8 stud และต่ำกว่าที่ server ยอม 12 stud)
local CLOSE_DISTANCE = 14 -- เดินห่างเกินนี้ = ปิดหน้าต่าง

local THEME = {
	Panel = Color3.fromRGB(24, 26, 30),
	Header = Color3.fromRGB(32, 52, 46),
	Row = Color3.fromRGB(36, 39, 44),
	Text = Color3.fromRGB(235, 228, 210),
	Muted = Color3.fromRGB(165, 160, 150),
	Gold = Color3.fromRGB(214, 178, 92),
	Jade = Color3.fromRGB(64, 140, 110),
	Danger = Color3.fromRGB(150, 55, 50),
	Ok = Color3.fromRGB(120, 200, 140),
	Fail = Color3.fromRGB(235, 120, 110),
	Disabled = Color3.fromRGB(70, 70, 74),
}

local CURRENCY_NAMES = {
	GoldTael = "ตำลึงทอง",
	SpiritStone = "หินวิญญาณ",
	HighSpiritStone = "หินวิญญาณระดับสูง",
}

local REASON_TEXT: { [string]: string } = {
	TooFar = "ยืนห่างเกินไป เดินเข้าไปใกล้อีกนิด",
	Insufficient = "เงินไม่พอ",
	InventoryFull = "กระเป๋าเต็ม",
	NotSoldHere = "ร้านนี้ไม่ขายของชิ้นนี้",
	UnknownShop = "ไม่พบร้านค้า",
	InvalidRequest = "คำขอไม่ถูกต้อง",
	InvalidQuantity = "จำนวนไม่ถูกต้อง",
	InvalidAmount = "จำนวนไม่ถูกต้อง",
	NotDivisible = "แลกแล้วไม่ลงตัว",
	TooLarge = "จำนวนมากเกินไปต่อครั้ง",
	Overflow = "ยอดเงินเกินเพดาน",
	SameCurrency = "แลกเป็นเงินชนิดเดียวกันไม่ได้",
	StaleTier = "ระดับคุณสมบัติเปลี่ยนแล้ว ลองใหม่อีกครั้ง",
	MaxTier = "คุณสมบัตินี้อยู่ระดับสูงสุดแล้ว",
	UnknownTalent = "ไม่พบคุณสมบัตินี้",
	AlreadyMember = "คุณมีสำนักอยู่แล้ว ต้องออกจากสำนักเดิมก่อน",
	NotEligible = "คุณสมบัติยังไม่ผ่านเกณฑ์",
	RejoinCooldown = "เพิ่งออกจากสำนัก ยังเข้าใหม่ไม่ได้",
	NotMember = "คุณยังไม่ได้เป็นศิษย์สำนัก",
	MaxRank = "ยศสูงสุดแล้ว",
	NeedTalent = "ระดับคุณสมบัติยังไม่ถึงยศถัดไป",
	NeedContribution = "Contribution ยังไม่ถึงยศถัดไป",
	StipendNotReady = "ยังไม่ถึงเวลารับเบี้ยเลี้ยง",
	NeedActivity = "ต้องมี Contribution ใหม่ก่อนรับเบี้ยเลี้ยงรอบถัดไป",
	NotAccepted = "สำนักไม่รับของชิ้นนี้",
	NotEnoughItems = "มีของไม่พอ",
	NeedConfirm = "ต้องยืนยันก่อน",
	NotLoaded = "ข้อมูลยังโหลดไม่เสร็จ",
	NoCharacter = "ตัวละครยังไม่พร้อม",
	UnknownFaction = "ไม่พบสำนัก",
	Error = "เกิดข้อผิดพลาด ลองใหม่อีกครั้ง",
}

-- ---------------------------------------------------------------- รายชื่อ NPC จาก config

local NPC_DEFS: { NpcDef } = {}
for shopId, shop in ShopConfig.Shops :: any do
	table.insert(NPC_DEFS, { Kind = "Shop", Tag = shop.Tag, Arg = shopId, Title = shop.DisplayName } :: any)
end
table.insert(NPC_DEFS, { Kind = "Exchange", Tag = CurrencyConfig.ExchangePointTag, Arg = "", Title = "จุดแลกเงิน" } :: any)
table.insert(NPC_DEFS, { Kind = "BlackMarket", Tag = ShopConfig.BlackMarket.Tag, Arg = "", Title = ShopConfig.BlackMarket.DisplayName } :: any)
for factionId, def in SectConfig.Factions :: any do
	-- NPC สำนักคือผู้รับสมัคร (ผู้อาวุโส / ขุนนาง / พระลูกวัด) ไม่ใช่เจ้าสำนัก
	table.insert(NPC_DEFS, { Kind = "Sect", Tag = def.Tag, Arg = factionId, Title = def.RecruiterName } :: any)
end

-- ---------------------------------------------------------------- helpers

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local reversed = (string.gsub(string.reverse(s), "(%d%d%d)", "%1,"))
	return (string.gsub(string.reverse(reversed), "^,", ""))
end

local function itemName(itemId: string): string
	local def = ItemConfig.get(itemId)
	return if def then def.DisplayName else itemId
end

local function costText(costs: { [string]: number }): string
	local parts = {}
	for _, id in CurrencyConfig.Order do
		local amount = costs[id]
		if amount then
			table.insert(parts, formatNumber(amount) .. " " .. CURRENCY_NAMES[id])
		end
	end
	return table.concat(parts, " + ")
end

local function reasonText(reason: any): string
	if type(reason) ~= "string" then
		return "ไม่สำเร็จ"
	end
	local text: string = reason
	local base = string.match(text, "^([%a]+)") or text
	return REASON_TEXT[base] or text
end

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function anchorOf(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	elseif instance:IsA("Model") then
		return instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

-- ---------------------------------------------------------------- GUI

local panel: Frame? = nil
local titleLabel: TextLabel? = nil
local body: ScrollingFrame? = nil
local statusLabel: TextLabel? = nil
local current: Open? = nil
local busy = false
local leaveConfirmUntil = 0
local exchangeAmount = 1
local render: () -> () = function() end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, height: number, color: Color3?, bold: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, 0, 0, height)
	l.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	l.TextSize = 16
	l.TextColor3 = color or THEME.Text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, width: number, color: Color3, enabled: boolean, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, width, 0, 38)
	b.BackgroundColor3 = if enabled then color else THEME.Disabled
	b.AutoButtonColor = enabled
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.TextColor3 = THEME.Text
	b.Text = text
	b.Parent = parent
	corner(b, 6)
	if enabled then
		b.Activated:Connect(function()
			onClick()
		end)
	end
	return b
end

-- แถว: ข้อความซ้าย + ปุ่มขวา
local function row(height: number?): (Frame, Frame)
	local r = Instance.new("Frame")
	r.BackgroundColor3 = THEME.Row
	r.Size = UDim2.new(1, -6, 0, height or 52)
	r.Parent = body
	corner(r, 6)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = r
	local right = Instance.new("Frame")
	right.BackgroundTransparency = 1
	right.AnchorPoint = Vector2.new(1, 0.5)
	right.Position = UDim2.new(1, 0, 0.5, 0)
	right.Size = UDim2.new(0, 200, 1, 0)
	right.Parent = r
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 6)
	layout.Parent = right
	return r, right
end

local function rowText(r: Frame, title: string, subtitle: string?)
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.new(1, -205, 1, 0)
	holder.Parent = r
	local t = label(holder, title, 22, THEME.Text, true)
	t.Position = UDim2.new(0, 0, 0, if subtitle then 5 else 15)
	if subtitle then
		local s = label(holder, subtitle, 20, THEME.Muted)
		s.TextSize = 14
		s.Position = UDim2.new(0, 0, 0, 26)
	end
end

local function section(text: string)
	local l = label(body :: any, text, 26, THEME.Gold, true)
	l.TextSize = 15
end

local function setStatus(ok: boolean, text: string)
	if statusLabel then
		statusLabel.Text = text
		statusLabel.TextColor3 = if ok then THEME.Ok else THEME.Fail
	end
end

local function clearBody()
	if body then
		for _, child in body:GetChildren() do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
	end
end

local function close()
	current = nil
	if panel then
		panel.Visible = false
	end
end

local function buildGui()
	local screen = Instance.new("ScreenGui")
	screen.Name = "NpcInteraction"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = false
	screen.DisplayOrder = 20
	screen.Parent = player:WaitForChild("PlayerGui")

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(0.9, 0.75)
	frame.BackgroundColor3 = THEME.Panel
	frame.Visible = false
	frame.Parent = screen
	corner(frame, 10)
	local stroke = Instance.new("UIStroke")
	stroke.Color = THEME.Gold
	stroke.Thickness = 1.5
	stroke.Parent = frame
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(480, 560)
	limit.Parent = frame

	local header = Instance.new("Frame")
	header.BackgroundColor3 = THEME.Header
	header.Size = UDim2.new(1, 0, 0, 48)
	header.Parent = frame
	corner(header, 10)
	local title = label(header, "", 48, THEME.Gold, true)
	title.TextSize = 19
	title.Position = UDim2.new(0, 14, 0, 0)
	title.Size = UDim2.new(1, -70, 1, 0)
	local closeButton = button(header, "X", 40, THEME.Danger, true, close)
	closeButton.AnchorPoint = Vector2.new(1, 0.5)
	closeButton.Position = UDim2.new(1, -6, 0.5, 0)

	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.Position = UDim2.new(0, 10, 0, 56)
	scroll.Size = UDim2.new(1, -20, 1, -100)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BorderSizePixel = 0
	scroll.Parent = frame
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll

	local status = label(frame, "", 34, THEME.Muted)
	status.AnchorPoint = Vector2.new(0, 1)
	status.Position = UDim2.new(0, 14, 1, -6)
	status.Size = UDim2.new(1, -28, 0, 34)
	status.TextSize = 15

	panel, titleLabel, body, statusLabel = frame, title, scroll, status
end

-- ส่งคำขอไป server (กันกดรัวระหว่างรอคำตอบ)
local function invoke(name: string, ...: any): (boolean, any, any)
	if busy then
		return false, "Busy", nil
	end
	busy = true
	local ok, a, b, c = pcall(Net.invokeServer, name, ...)
	busy = false
	if not ok then
		return false, "Error", nil
	end
	return a == true, b, c
end

-- ---------------------------------------------------------------- หน้าต่างแต่ละแบบ

local function balanceLine()
	local currency = DataController:Get("Currency") or {}
	local parts = {}
	for _, id in CurrencyConfig.Order do
		table.insert(parts, CURRENCY_NAMES[id] .. " " .. formatNumber(currency[id] or 0))
	end
	local l = label(body :: any, "เงินของคุณ: " .. table.concat(parts, " · "), 24, THEME.Muted)
	l.TextSize = 14
end

local function renderShop(shopId: string)
	local shop = ShopConfig.getShop(shopId)
	if shop == nil then
		return
	end
	balanceLine()
	section("สินค้า")
	local entries = {}
	for itemId, price in shop.Items :: any do
		table.insert(entries, { Id = itemId, Price = price })
	end
	table.sort(entries, function(a, b)
		return (a.Price.GoldTael or 0) < (b.Price.GoldTael or 0)
	end)
	for _, e in entries do
		local def = ItemConfig.get(e.Id)
		local r, right = row()
		rowText(r, itemName(e.Id), costText(e.Price))
		local function buy(quantity: number)
			local ok, reason = invoke("ShopBuy", shopId, e.Id, quantity)
			setStatus(ok, if ok then ("ซื้อ %s x%d แล้ว"):format(itemName(e.Id), quantity) else reasonText(reason))
		end
		if def and not def.Unique then
			button(right, "ซื้อ 5", 70, THEME.Jade, true, function()
				buy(5)
			end)
		end
		button(right, "ซื้อ 1", 70, THEME.Jade, true, function()
			buy(1)
		end)
	end
end

local function renderExchange()
	balanceLine()
	local values = CurrencyConfig.ValueInGoldTael
	local stoneInGold = values.SpiritStone / values.GoldTael
	local highInStone = values.HighSpiritStone / values.SpiritStone

	section("จำนวนชุดที่จะแลก")
	local r, right = row(48)
	rowText(r, "แลกครั้งละ", "พิมพ์จำนวนชุด (จำนวนเต็ม)")
	local box = Instance.new("TextBox")
	box.Size = UDim2.new(0, 90, 0, 36)
	box.BackgroundColor3 = THEME.Panel
	box.TextColor3 = THEME.Text
	box.Font = Enum.Font.GothamBold
	box.TextSize = 16
	box.Text = tostring(exchangeAmount)
	box.ClearTextOnFocus = false
	box.Parent = right
	corner(box, 6)
	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if n and n >= 1 and n == math.floor(n) and n <= 100000 then
			exchangeAmount = n
		end
		box.Text = tostring(exchangeAmount)
		render()
	end)

	section("อัตราแลก")
	local pairs_ = {
		{ From = "GoldTael", To = "SpiritStone", FromAmount = exchangeAmount * stoneInGold, ToAmount = exchangeAmount },
		{ From = "SpiritStone", To = "GoldTael", FromAmount = exchangeAmount, ToAmount = exchangeAmount * stoneInGold },
		{ From = "SpiritStone", To = "HighSpiritStone", FromAmount = exchangeAmount * highInStone, ToAmount = exchangeAmount },
		{ From = "HighSpiritStone", To = "SpiritStone", FromAmount = exchangeAmount, ToAmount = exchangeAmount * highInStone },
	}
	for _, p in pairs_ do
		local pr, pright = row()
		rowText(pr, ("%s → %s"):format(CURRENCY_NAMES[p.From], CURRENCY_NAMES[p.To]), ("จ่าย %s ได้ %s"):format(formatNumber(p.FromAmount), formatNumber(p.ToAmount)))
		button(pright, "แลก", 80, THEME.Gold, true, function()
			local ok, reason, received = invoke("CurrencyExchange", p.From, p.To, p.FromAmount)
			setStatus(ok, if ok then ("ได้ %s %s"):format(formatNumber(received or p.ToAmount), CURRENCY_NAMES[p.To]) else reasonText(reason))
		end)
	end
end

local function renderBlackMarket()
	balanceLine()
	section("อัปเกรดคุณสมบัติ (ทีละขั้น)")
	local talent = DataController:Get("Talent") or {}
	for _, talentId in GameIds.TalentOrder do
		local tier = talent[talentId] or 0
		local names = (GameIds.TalentTierNames :: any)[talentId]
		local currentName = if tier > 0 then names[tier] else "ไม่มี"
		local r, right = row()
		if tier >= GameIds.MaxTalentTier then
			rowText(r, ("%s: %s"):format((GameIds.TalentNames :: any)[talentId], currentName), "ระดับสูงสุดแล้ว")
			button(right, "สูงสุด", 90, THEME.Jade, false, function() end)
		else
			local cost = (ShopConfig.BlackMarket.TalentUpgradeCost :: any)[tier + 1]
			rowText(r, ("%s: %s → %s"):format((GameIds.TalentNames :: any)[talentId], currentName, names[tier + 1]), "ราคา " .. costText(cost))
			button(right, "อัปเกรด", 90, THEME.Gold, true, function()
				local ok, reason, newTier = invoke("BlackMarketUpgradeTalent", talentId, tier)
				setStatus(ok, if ok then ("%s เป็นระดับ %s แล้ว"):format((GameIds.TalentNames :: any)[talentId], names[newTier or tier + 1]) else reasonText(reason))
			end)
		end
	end
end

local function renderSect(factionId: string)
	local def = SectConfig.getFaction(factionId)
	if def == nil then
		return
	end
	local sect = DataController:Get("Sect") or {}
	local talent = DataController:Get("Talent") or {}
	balanceLine()

	if sect.Id == nil or sect.Id == "" then
		section("สมัครเป็นศิษย์")
		label(body :: any, "เกณฑ์: " .. def.RequirementText, 44, THEME.Text)
		local eligible = SectMath.meetsRequirement(factionId, talent)
		label(body :: any, if eligible then "คุณสมบัติของคุณผ่านเกณฑ์" else "คุณสมบัติของคุณยังไม่ผ่านเกณฑ์ (ซื้อเพิ่มได้ที่ตลาดมืด)", 24, if eligible then THEME.Ok else THEME.Fail)
		local r, right = row()
		rowText(r, "ค่าสมัคร", costText(SectConfig.JoinFee :: any))
		button(right, "สมัคร", 90, THEME.Jade, true, function()
			local ok, reason, requirement = invoke("SectJoin", factionId)
			if ok then
				setStatus(true, "ยินดีต้อนรับสู่" .. def.DisplayName)
			elseif reason == "NotEligible" and requirement then
				setStatus(false, "ยังไม่ผ่านเกณฑ์: " .. tostring(requirement))
			else
				setStatus(false, reasonText(reason))
			end
		end)
		return
	end

	if sect.Id ~= factionId then
		local other = SectConfig.getFaction(sect.Id)
		label(body :: any, ("คุณเป็นศิษย์%s อยู่แล้ว ต้องออกจากสำนักเดิมก่อนจึงจะสมัครที่นี่ได้"):format(if other then other.DisplayName else sect.Id), 50, THEME.Muted)
		return
	end

	-- ศิษย์ของสำนักนี้
	local rank = sect.Rank or 1
	section("ข้อมูลศิษย์")
	label(body :: any, ("ยศ: %s · Contribution: %s"):format(GameIds.SectRankNames[rank] or tostring(rank), formatNumber(sect.Contribution or 0)), 24)

	local pr, pright = row()
	if rank >= GameIds.MaxSectRank then
		rowText(pr, "เลื่อนยศ", "ยศสูงสุดแล้ว")
		button(pright, "สูงสุด", 100, THEME.Jade, false, function() end)
	else
		local need = SectConfig.RankContribution[rank + 1]
		rowText(pr, "เลื่อนเป็น " .. GameIds.SectRankNames[rank + 1], ("ต้องมี Contribution %s และคุณสมบัติระดับ %d"):format(formatNumber(need), rank + 1))
		button(pright, "ขอเลื่อนยศ", 100, THEME.Gold, true, function()
			local ok, reason, newRank = invoke("SectRequestPromotion")
			setStatus(ok, if ok then "เลื่อนเป็น " .. (GameIds.SectRankNames[newRank or rank + 1] or "") .. " แล้ว" else reasonText(reason))
		end)
	end

	local stipend = SectMath.stipendFor(rank)
	local sr, sright = row()
	rowText(sr, "เบี้ยเลี้ยงรายชั่วโมง", if stipend then costText(stipend) else "-")
	button(sright, "รับ", 100, THEME.Gold, true, function()
		local ok, reason, extra = invoke("SectClaimStipend")
		if ok then
			setStatus(true, "ได้รับ " .. (if type(extra) == "table" then costText(extra) else "เบี้ยเลี้ยง"))
		elseif reason == "StipendNotReady" and type(extra) == "number" then
			setStatus(false, ("ยังไม่ถึงเวลา รออีกประมาณ %d นาที"):format(math.ceil(extra / 60)))
		else
			setStatus(false, reasonText(reason))
		end
	end)

	section("บริจาคให้สำนัก (ได้ Contribution)")
	local inventory = DataController:Get("Inventory")
	local any = false
	for itemId, value in SectConfig.DonationValue :: any do
		local count = 0
		if inventory then
			for _, slot in inventory.Slots do
				if slot.ItemId == itemId then
					count += slot.Quantity
				end
			end
		end
		if count > 0 then
			any = true
			local quantity = math.min(count, SectConfig.MaxDonationQuantity)
			local dr, dright = row()
			rowText(dr, ("%s x%d"):format(itemName(itemId), count), ("ชิ้นละ %d Contribution"):format(value))
			button(dright, ("บริจาค %d"):format(quantity), 100, THEME.Jade, true, function()
				local ok, reason, gained = invoke("SectDonate", itemId, quantity)
				setStatus(ok, if ok then ("ได้ Contribution +%s"):format(formatNumber(gained or 0)) else reasonText(reason))
			end)
		end
	end
	if not any then
		label(body :: any, "ยังไม่มีของที่สำนักรับบริจาคในกระเป๋า", 24, THEME.Muted)
	end

	section("ออกจากสำนัก")
	local lr, lright = row()
	local confirming = os.clock() < leaveConfirmUntil
	rowText(lr, "ออกจากสำนัก", if confirming then "กดอีกครั้งเพื่อยืนยัน: ยศและ Contribution จะหาย" else "วิชาที่เรียนแล้วยังอยู่ แต่ต้องรอก่อนเข้าสำนักใหม่")
	button(lright, if confirming then "ยืนยัน" else "ออก", 100, THEME.Danger, true, function()
		if os.clock() < leaveConfirmUntil then
			leaveConfirmUntil = 0
			local ok, reason = invoke("SectLeave", true)
			setStatus(ok, if ok then "ออกจากสำนักแล้ว" else reasonText(reason))
		else
			leaveConfirmUntil = os.clock() + 5
			setStatus(false, "กด \"ยืนยัน\" ภายใน 5 วินาทีเพื่อออกจากสำนัก")
			render()
		end
	end)
end

render = function()
	local open = current
	if open == nil or body == nil then
		return
	end
	clearBody()
	if titleLabel then
		titleLabel.Text = open.Title
	end
	if open.Kind == "Shop" then
		renderShop(open.Arg)
	elseif open.Kind == "Exchange" then
		renderExchange()
	elseif open.Kind == "BlackMarket" then
		renderBlackMarket()
	elseif open.Kind == "Sect" then
		renderSect(open.Arg)
	end
end

-- เปิดหน้าต่าง (ใช้ได้จากระบบอื่นฝั่ง client ด้วย)
function NpcInteractionController.Open(_self: any, kind: Kind, arg: string, title: string, anchor: BasePart)
	if panel == nil then
		buildGui()
	end
	current = { Kind = kind, Arg = arg, Title = title, Anchor = anchor }
	leaveConfirmUntil = 0
	setStatus(true, "")
	render()
	if panel then
		panel.Visible = true
	end
end

function NpcInteractionController.Close(_self: any)
	close()
end

function NpcInteractionController.IsOpen(_self: any): boolean
	return current ~= nil
end

-- ---------------------------------------------------------------- prompts

local function attachPrompt(def: NpcDef, instance: Instance)
	local anchor = anchorOf(instance)
	if anchor == nil or anchor:FindFirstChild("NpcTalkPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "NpcTalkPrompt"
	prompt.ActionText = "พูดคุย"
	prompt.ObjectText = def.Title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = TALK_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor
	prompt.Triggered:Connect(function()
		NpcInteractionController.Open(NpcInteractionController, def.Kind, def.Arg, def.Title, anchor)
	end)
end

function NpcInteractionController.Start(_self: any)
	for _, def in NPC_DEFS do
		for _, instance in CollectionService:GetTagged(def.Tag) do
			attachPrompt(def, instance)
		end
		CollectionService:GetInstanceAddedSignal(def.Tag):Connect(function(instance)
			attachPrompt(def, instance)
		end)
	end

	-- StreamingEnabled: Model ของ NPC มาถึง client ก่อนชิ้นส่วน (ตอนติด tag ยังไม่มี PrimaryPart)
	-- และชิ้นส่วนถูกสร้างใหม่เมื่อ stream ออกแล้วกลับเข้ามา จึงตรวจซ้ำเป็นระยะ (มี NPC ไม่กี่ตัว ไม่หนัก)
	task.spawn(function()
		while true do
			task.wait(2)
			for _, def in NPC_DEFS do
				for _, instance in CollectionService:GetTagged(def.Tag) do
					attachPrompt(def, instance)
				end
			end
		end
	end)

	DataController.Changed:Connect(function(section: string)
		if current and (section == "Currency" or section == "Inventory" or section == "Talent" or section == "Sect") then
			render()
		end
	end)

	-- ปิดเองเมื่อเดินออกห่าง / NPC หาย
	task.spawn(function()
		while true do
			task.wait(0.5)
			local open = current
			if open then
				local root = rootPart()
				if root == nil or not open.Anchor:IsDescendantOf(workspace) or (open.Anchor.Position - root.Position).Magnitude > CLOSE_DISTANCE then
					close()
				end
			end
		end
	end)
end

return NpcInteractionController
