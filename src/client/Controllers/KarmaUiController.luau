--!strict
-- KarmaUiController: UI ของระบบ Karma ฝั่ง client (Issue #39) — อ่าน attribute บน Player อย่างเดียว
--
-- เป็น "ตัวสำรอง" ของ ImmortalHUD (HUD ของคนที่ 5 ทำใน Studio):
--   ImmortalHUD มีสคริปต์ Nameplates / HudData / ZoneBanner อยู่แล้ว → ส่วนนั้นของไฟล์นี้ปิดตัวเอง ไม่แสดงซ้ำ
--   place ที่ไม่มี ImmortalHUD (หรือ HUD รุ่นที่ยังไม่มีส่วนนั้น) → ไฟล์นี้แสดงแทน ด้วยหน้าตาแบบเดียวกับ HUD
--
--   1. ป้ายชื่อเหนือหัว (แทน Nameplates): ชื่อ (สีแดงเมื่อ RedName) + "ยศ · สำนัก" (SectId / SectRank จาก #37)
--   2. Karma / ค่าหัว ของตัวเอง (แทน HudData): ซ่อนเมื่อ Karma = 0 และค่าหัว = 0
--   3. ป้ายบอกเขต (แทน ZoneBanner): CurrentZone จาก #37 ไม่มีค่าก็ซ่อน

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameIds = require(Shared:WaitForChild("Config"):WaitForChild("GameIds"))

local KarmaUiController = {
	Priority = 70,
	-- true = แสดงป้ายเหนือหัวตัวเองด้วย (ใช้ตอนทดสอบคนเดียว)
	NameTagShowSelf = false,
}

local localPlayer = Players.LocalPlayer

local HUD_NAME = "ImmortalHUD"
local HUD_WAIT_SECONDS = 5
-- ส่วนของไฟล์นี้ -> ชื่อสคริปต์ใน ImmortalHUD ที่ทำหน้าที่เดียวกัน
local HUD_PROVIDERS = {
	Nameplates = "Nameplates",
	Karma = "HudData",
	Zone = "ZoneBanner",
}

-- สี / ฟอนต์ เดียวกับ ImmortalHUD (ธีมหมึกและทอง)
local H = Color3.fromHex
local COLOR = {
	Ivory = H("F1E8D2"),
	NameRed = H("E8584A"),
	Sub = H("E0C78E"),
	Ink = H("140F0B"),
	Panel = H("1E1712"),
	BadgeBg = H("6E1F18"),
}
local FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
local FONT_SUB = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.SemiBold)

-- CurrentZone -> ข้อความ + สี (ตรงกับ ZoneBanner)
local ZONES: { [string]: { Text: string, Color: Color3 } } = {
	Safe = { Text = "เขตปลอดภัย · ห้าม PK", Color = H("86C9AE") },
	RighteousTown = { Text = "เมืองฝ่ายธรรมะ · ทหารยามไล่คนชื่อแดง", Color = H("E8C36A") },
	Forbidden = { Text = "ดินแดนต้องห้าม · อันตราย", Color = H("E8584A") },
	Open = { Text = "เขตเปิด · PK ได้", Color = H("D9CBB0") },
}

local function textLabel(parent: Instance, name: string, size: UDim2, maxTextSize: number, font: Font, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = size
	l.FontFace = font
	l.TextScaled = true
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxTextSize
	limit.MinTextSize = 6
	limit.Parent = l
	l.TextColor3 = color
	l.TextStrokeColor3 = COLOR.Ink
	l.TextStrokeTransparency = 0.35
	l.Text = ""
	l.Parent = parent
	return l
end

local function sectLine(player: Player): string?
	local sectId = player:GetAttribute("SectId")
	local rank = player:GetAttribute("SectRank")
	if type(sectId) ~= "string" or sectId == "" then
		return nil
	end
	local factionName = (GameIds.FactionNames :: any)[sectId] or sectId
	local rankName = if type(rank) == "number" then GameIds.SectRankNames[rank] else nil
	return if rankName then rankName .. " · " .. factionName else factionName
end

-- ImmortalHUD มีส่วนนี้แล้วหรือยัง
local function hudProvides(part: string): boolean
	local hud = localPlayer:FindFirstChild("PlayerGui") and localPlayer.PlayerGui:FindFirstChild(HUD_NAME)
	return hud ~= nil and hud:FindFirstChild((HUD_PROVIDERS :: any)[part]) ~= nil
end

-- ---------------------------------------------------------------- 1. ป้ายชื่อเหนือหัว

local nameplatesOn = false
local tagFolder: Folder? = nil
local tags: { [Player]: BillboardGui } = {}
local playerConnections: { RBXScriptConnection } = {}

local function refreshTag(player: Player)
	local bb = tags[player]
	if bb == nil then
		return
	end
	local red = player:GetAttribute("RedName") == true
	local name = bb:FindFirstChild("NameLine") :: TextLabel
	local sect = bb:FindFirstChild("SectLine") :: TextLabel
	name.Text = player.DisplayName
	name.TextColor3 = if red then COLOR.NameRed else COLOR.Ivory
	local line = sectLine(player)
	sect.Text = line or ""
	sect.Visible = line ~= nil
end

local function buildTag(player: Player, head: BasePart)
	local old = tags[player]
	if old then
		old:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "KarmaNameTag_" .. player.UserId
	bb.Adornee = head
	bb.Size = UDim2.fromScale(7, 2) -- ขนาดตาม stud เหมือน InkNameplate
	bb.StudsOffset = Vector3.new(0, 3.3, 0)
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	bb.ResetOnSpawn = false
	local list = Instance.new("UIListLayout")
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Bottom
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = bb
	local name = textLabel(bb, "NameLine", UDim2.fromScale(1, 0.55), 26, FONT, COLOR.Ivory)
	name.LayoutOrder = 1
	local sect = textLabel(bb, "SectLine", UDim2.fromScale(1, 0.4), 18, FONT_SUB, COLOR.Sub)
	sect.LayoutOrder = 2
	bb.Parent = tagFolder
	tags[player] = bb
	refreshTag(player)
end

local function watchPlayer(player: Player)
	if player == localPlayer and not KarmaUiController.NameTagShowSelf then
		return
	end
	local function onCharacter(character: Model)
		if not nameplatesOn then
			return
		end
		local head = character:WaitForChild("Head", 10)
		local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			-- ซ่อนชื่อเดิมของ Roblox (ฝั่ง client นี้เท่านั้น) ไม่ให้ซ้อนกับป้าย
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
		if nameplatesOn and head and head:IsA("BasePart") then
			buildTag(player, head)
		end
	end
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	table.insert(playerConnections, player.CharacterAdded:Connect(onCharacter))
	for _, attr in { "RedName", "SectId", "SectRank" } do
		table.insert(playerConnections, player:GetAttributeChangedSignal(attr):Connect(function()
			refreshTag(player)
		end))
	end
	table.insert(playerConnections, player:GetPropertyChangedSignal("DisplayName"):Connect(function()
		refreshTag(player)
	end))
end

local function startNameplates()
	nameplatesOn = true
	local folder = Instance.new("Folder")
	folder.Name = "KarmaNameTags"
	folder.Parent = localPlayer:WaitForChild("PlayerGui")
	tagFolder = folder
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	table.insert(playerConnections, Players.PlayerAdded:Connect(watchPlayer))
	table.insert(playerConnections, Players.PlayerRemoving:Connect(function(player)
		local bb = tags[player]
		if bb then
			bb:Destroy()
			tags[player] = nil
		end
	end))
end

local function stopNameplates()
	if not nameplatesOn then
		return
	end
	nameplatesOn = false
	for _, c in playerConnections do
		c:Disconnect()
	end
	table.clear(playerConnections)
	table.clear(tags)
	if tagFolder then
		tagFolder:Destroy()
		tagFolder = nil
	end
	-- ชื่อเดิมของ Roblox: ปล่อยให้ Nameplates ของ ImmortalHUD จัดการต่อ
end

-- ---------------------------------------------------------------- 2. Karma / ค่าหัว และ 3. ป้ายเขต

local screen: ScreenGui? = nil
local karmaBox: Frame? = nil
local zoneBox: Frame? = nil
local attrConnections: { RBXScriptConnection } = {}

local function refreshKarma()
	local box = karmaBox
	if box == nil then
		return
	end
	local text = box:FindFirstChild("Value") :: TextLabel
	local badge = box:FindFirstChild("RedBadge") :: TextLabel
	local karma = localPlayer:GetAttribute("Karma")
	local bounty = localPlayer:GetAttribute("Bounty")
	local red = localPlayer:GetAttribute("RedName") == true
	local k = if type(karma) == "number" then karma else 0
	local b = if type(bounty) == "number" then bounty else 0
	box.Visible = k ~= 0 or b ~= 0 or red
	text.Text = ("กรรม %d · ค่าหัว %d"):format(k, b)
	text.TextColor3 = if k < 0 then COLOR.NameRed else COLOR.Ivory
	badge.Visible = red
end

local function refreshZone()
	local box = zoneBox
	if box == nil then
		return
	end
	local zone = localPlayer:GetAttribute("CurrentZone")
	local info = if type(zone) == "string" then ZONES[zone] else nil
	box.Visible = info ~= nil
	if info then
		local text = box:FindFirstChild("Text") :: TextLabel
		local dot = box:FindFirstChild("Dot") :: Frame
		local edge = box:FindFirstChildOfClass("UIStroke") :: UIStroke
		text.Text = info.Text
		text.TextColor3 = info.Color
		dot.BackgroundColor3 = info.Color
		edge.Color = info.Color
	end
end

local function getScreen(): ScreenGui
	if screen == nil then
		local s = Instance.new("ScreenGui")
		s.Name = "KarmaUi"
		s.ResetOnSpawn = false
		s.DisplayOrder = 5
		s.Parent = localPlayer:WaitForChild("PlayerGui")
		screen = s
	end
	return screen :: ScreenGui
end

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function startKarmaBox()
	-- มุมขวาบน ใต้แถบเงิน (ตำแหน่งเดียวกับแถวกรรม/ค่าหัวของ HudData)
	local box = Instance.new("Frame")
	box.Name = "KarmaBox"
	box.AnchorPoint = Vector2.new(1, 0)
	box.Position = UDim2.new(1, -16, 0, 108)
	box.Size = UDim2.fromOffset(190, 50)
	box.BackgroundColor3 = COLOR.Panel
	box.BackgroundTransparency = 0.15
	box.Visible = false
	box.Parent = getScreen()
	corner(box, UDim.new(0, 8))
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR.Sub
	stroke.Transparency = 0.5
	stroke.Parent = box
	local value = textLabel(box, "Value", UDim2.new(1, -16, 0, 22), 17, FONT, COLOR.Ivory)
	value.Position = UDim2.fromOffset(8, 4)
	value.TextXAlignment = Enum.TextXAlignment.Left
	local badge = textLabel(box, "RedBadge", UDim2.fromOffset(70, 16), 13, FONT_SUB, COLOR.Ivory)
	badge.Position = UDim2.fromOffset(8, 28)
	badge.Text = "ชื่อแดง"
	badge.BackgroundTransparency = 0.1
	badge.BackgroundColor3 = COLOR.BadgeBg
	badge.TextStrokeTransparency = 1
	corner(badge, UDim.new(1, 0))
	karmaBox = box
	for _, attr in { "Karma", "Bounty", "RedName" } do
		table.insert(attrConnections, localPlayer:GetAttributeChangedSignal(attr):Connect(refreshKarma))
	end
	refreshKarma()
end

local function startZone()
	-- กลางบน ใต้นาฬิกา (ตำแหน่งเดียวกับ HUD.Zone ของ ZoneBanner): จุดสี + ข้อความ + ขอบสี
	local box = Instance.new("Frame")
	box.Name = "ZoneBadge"
	box.AnchorPoint = Vector2.new(0.5, 0)
	box.Position = UDim2.new(0.5, 0, 0, 62)
	box.Size = UDim2.fromOffset(300, 26)
	box.BackgroundColor3 = COLOR.Panel
	box.BackgroundTransparency = 0.15
	box.Visible = false
	box.Parent = getScreen()
	corner(box, UDim.new(1, 0))
	local edge = Instance.new("UIStroke")
	edge.Transparency = 0.4
	edge.Parent = box
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 12, 0.5, 0)
	dot.Size = UDim2.fromOffset(8, 8)
	dot.BorderSizePixel = 0
	dot.Parent = box
	corner(dot, UDim.new(1, 0))
	local text = textLabel(box, "Text", UDim2.new(1, -36, 1, -6), 15, FONT_SUB, COLOR.Ivory)
	text.Position = UDim2.fromOffset(28, 3)
	text.TextXAlignment = Enum.TextXAlignment.Left
	zoneBox = box
	table.insert(attrConnections, localPlayer:GetAttributeChangedSignal("CurrentZone"):Connect(refreshZone))
	refreshZone()
end

local function stopPart(part: string)
	if part == "Nameplates" then
		stopNameplates()
	elseif part == "Karma" and karmaBox then
		karmaBox:Destroy()
		karmaBox = nil
	elseif part == "Zone" and zoneBox then
		zoneBox:Destroy()
		zoneBox = nil
	end
end

-- ---------------------------------------------------------------- เริ่ม

function KarmaUiController.Start(_self: any)
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	-- รอ ImmortalHUD สักครู่ (ถูกคัดลอกจาก StarterGui หลังตัวละครเกิด)
	playerGui:WaitForChild(HUD_NAME, HUD_WAIT_SECONDS)

	if not hudProvides("Nameplates") then
		startNameplates()
	end
	if not hudProvides("Karma") then
		startKarmaBox()
	end
	if not hudProvides("Zone") then
		startZone()
	end

	-- ImmortalHUD มาทีหลัง → ปิดส่วนที่ซ้ำ
	playerGui.ChildAdded:Connect(function(child)
		if child.Name ~= HUD_NAME then
			return
		end
		task.wait(0.5) -- รอสคริปต์ใน HUD ถูกคัดลอกครบ
		for _, part in { "Nameplates", "Karma", "Zone" } do
			if hudProvides(part) then
				stopPart(part)
			end
		end
	end)
end

return KarmaUiController
