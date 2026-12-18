--!strict
-- JobGuideController: เส้นนำทางไปจุดรับ/ส่งงานในเมือง (Issue #43) — ฝั่ง client อย่างเดียว
--
-- อ่าน attribute ที่ JobsService ตั้งบน Player:
--   JobTarget (Vector3)  ตำแหน่งจุดของขั้นถัดไป (nil = ไม่มีงาน)
--   JobStepText (string) คำบอกขั้นถัดไป
--   JobKind / JobPay     ชื่องานและค่าจ้าง
--
-- แสดง 3 อย่างเมื่อมีงาน และหายเองเมื่องานจบ / ยกเลิก / ตาย / หมดเวลา (server ลบ attribute)
--   1. เส้น Beam จากเท้าผู้เล่นไปจุดหมาย + ลำแสงตั้งขึ้นที่จุดหมาย
--   2. ป้ายที่จุดหมาย: ขั้นถัดไป + ระยะทาง
--   3. แถบบอกงานกลางจอด้านบน: ชื่องาน · ค่าจ้าง / ขั้นถัดไป
-- ของทั้งหมดสร้างใน client (อยู่ใต้ Camera / PlayerGui) คนอื่นไม่เห็น

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local JobsConfig = require(Shared:WaitForChild("Config"):WaitForChild("JobsConfig"))

local JobGuideController = {
	Priority = 75,
}

local localPlayer = Players.LocalPlayer

-- สี / ฟอนต์ ชุดเดียวกับ ImmortalHUD
local H = Color3.fromHex
local COLOR = {
	Line = H("E8C36A"),
	Ivory = H("F1E8D2"),
	Sub = H("E0C78E"),
	Ink = H("140F0B"),
	Panel = H("1E1712"),
}
local FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
local FONT_SUB = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.SemiBold)

local FOOT_OFFSET = Vector3.new(0, -2.5, 0) -- เส้นเริ่มที่ระดับเท้า
local PILLAR_HEIGHT = 14
local DISTANCE_REFRESH_SECONDS = 0.2

-- ---------------------------------------------------------------- ของในฉาก (สร้างครั้งเดียว)

local anchor: Part
local targetAttachment: Attachment
local pillarTop: Attachment
local guideBeam: Beam
local pillarBeam: Beam
local marker: BillboardGui
local markerStep: TextLabel
local markerDistance: TextLabel
local panel: Frame
local panelTitle: TextLabel
local panelStep: TextLabel
local rootAttachment: Attachment? = nil

local function textLabel(parent: Instance, name: string, font: Font, color: Color3, maxSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextColor3 = color
	l.TextStrokeColor3 = COLOR.Ink
	l.TextStrokeTransparency = 0.4
	l.TextScaled = true
	l.Text = ""
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize
	limit.MinTextSize = 8
	limit.Parent = l
	l.Parent = parent
	return l
end

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function buildWorld()
	local camera = Workspace.CurrentCamera

	anchor = Instance.new("Part")
	anchor.Name = "JobGuideTarget"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)

	targetAttachment = Instance.new("Attachment")
	targetAttachment.Name = "Target"
	targetAttachment.Parent = anchor
	pillarTop = Instance.new("Attachment")
	pillarTop.Name = "PillarTop"
	pillarTop.Position = Vector3.new(0, PILLAR_HEIGHT, 0)
	pillarTop.Parent = anchor

	guideBeam = Instance.new("Beam")
	guideBeam.Name = "GuideLine"
	guideBeam.Attachment1 = targetAttachment
	guideBeam.Color = ColorSequence.new(COLOR.Line)
	guideBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.15, 0.15),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	guideBeam.Width0 = 0.35
	guideBeam.Width1 = 0.35
	guideBeam.LightEmission = 0.7
	guideBeam.LightInfluence = 0
	guideBeam.FaceCamera = true
	guideBeam.Segments = 1
	guideBeam.Enabled = false
	guideBeam.Parent = anchor

	pillarBeam = Instance.new("Beam")
	pillarBeam.Name = "TargetPillar"
	pillarBeam.Attachment0 = targetAttachment
	pillarBeam.Attachment1 = pillarTop
	pillarBeam.Color = ColorSequence.new(COLOR.Line)
	pillarBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	pillarBeam.Width0 = 1.6
	pillarBeam.Width1 = 0.4
	pillarBeam.LightEmission = 1
	pillarBeam.LightInfluence = 0
	pillarBeam.FaceCamera = true
	pillarBeam.Enabled = false
	pillarBeam.Parent = anchor

	-- ป้ายที่จุดหมาย: ขนาดคงที่บนจอ (ลำแสงตั้งขึ้นช่วยให้เห็นจากไกล)
	-- AlwaysOnTop = false: ทดสอบแล้วว่าแบบ true ไม่แสดงในภาพจับจอของ Studio จึงใช้แบบที่ยืนยันได้
	marker = Instance.new("BillboardGui")
	marker.Name = "JobGuideMarker"
	marker.Adornee = anchor
	marker.AlwaysOnTop = false
	marker.LightInfluence = 0
	marker.Size = UDim2.fromOffset(230, 46)
	marker.StudsOffsetWorldSpace = Vector3.new(0, 8, 0) -- สูงกว่าป้ายบอกหน้าที่ของจุด ไม่ให้ทับกัน
	marker.MaxDistance = 1000
	marker.Enabled = false
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = COLOR.Panel
	frame.BackgroundTransparency = 0.2
	frame.Parent = marker
	corner(frame, UDim.new(0, 8))
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR.Line
	stroke.Transparency = 0.3
	stroke.Parent = frame
	markerStep = textLabel(frame, "Step", FONT, COLOR.Ivory, 16)
	markerStep.Position = UDim2.fromOffset(8, 3)
	markerStep.Size = UDim2.new(1, -16, 0, 22)
	markerDistance = textLabel(frame, "Distance", FONT_SUB, COLOR.Sub, 13)
	markerDistance.Position = UDim2.fromOffset(8, 25)
	markerDistance.Size = UDim2.new(1, -16, 0, 17)
	marker.Parent = anchor

	anchor.Parent = camera
end

local function buildPanel()
	local screen = Instance.new("ScreenGui")
	screen.Name = "JobGuideUi"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 5
	screen.Parent = localPlayer:WaitForChild("PlayerGui")

	-- กลางจอด้านบน ใต้นาฬิกาและป้ายเขต
	panel = Instance.new("Frame")
	panel.Name = "JobPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.Position = UDim2.new(0.5, 0, 0, 96)
	panel.Size = UDim2.fromOffset(340, 50)
	panel.BackgroundColor3 = COLOR.Panel
	panel.BackgroundTransparency = 0.15
	panel.Visible = false
	panel.Parent = screen
	corner(panel, UDim.new(0, 8))
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR.Line
	stroke.Transparency = 0.45
	stroke.Parent = panel
	panelTitle = textLabel(panel, "Title", FONT, COLOR.Line, 16)
	panelTitle.Position = UDim2.fromOffset(10, 4)
	panelTitle.Size = UDim2.new(1, -20, 0, 21)
	panelStep = textLabel(panel, "Step", FONT_SUB, COLOR.Ivory, 14)
	panelStep.Position = UDim2.fromOffset(10, 26)
	panelStep.Size = UDim2.new(1, -20, 0, 19)
end

-- ---------------------------------------------------------------- อัปเดต

local function attachToCharacter(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local old = root:FindFirstChild("JobGuideFoot")
	if old then
		old:Destroy()
	end
	local a = Instance.new("Attachment")
	a.Name = "JobGuideFoot"
	a.Position = FOOT_OFFSET
	a.Parent = root
	rootAttachment = a
	guideBeam.Attachment0 = a
end

local function currentTarget(): Vector3?
	local value = localPlayer:GetAttribute("JobTarget")
	return if typeof(value) == "Vector3" then value else nil
end

local function refresh()
	local target = currentTarget()
	local active = target ~= nil
	if target then
		anchor.CFrame = CFrame.new(target)
	end
	local step = localPlayer:GetAttribute("JobStepText")
	local stepText = if type(step) == "string" and step ~= "" then step else "ไปยังจุดหมาย"
	markerStep.Text = stepText

	local kind = localPlayer:GetAttribute("JobKind")
	local pay = localPlayer:GetAttribute("JobPay")
	local def = if type(kind) == "string" then (JobsConfig.Jobs :: any)[kind] else nil
	local jobName = if def then def.DisplayName else (if type(kind) == "string" then kind else "งาน")
	panelTitle.Text = if type(pay) == "number" then ("งาน: %s · ค่าจ้าง %d ตำลึง"):format(jobName, pay) else ("งาน: %s"):format(jobName)
	panelStep.Text = "ขั้นถัดไป: " .. stepText

	guideBeam.Enabled = active and rootAttachment ~= nil and rootAttachment.Parent ~= nil
	pillarBeam.Enabled = active
	marker.Enabled = active
	panel.Visible = active
end

local function refreshDistance()
	local target = currentTarget()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if target == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
	markerDistance.Text = ("อีก %d เมตร"):format(math.floor(flat.Magnitude + 0.5))
	-- เส้นอาจหลุดตอนตัวละครเปลี่ยน ให้ต่อใหม่
	if not guideBeam.Enabled and rootAttachment ~= nil and rootAttachment.Parent ~= nil then
		guideBeam.Enabled = true
	end
end

-- ---------------------------------------------------------------- เริ่ม

function JobGuideController.Start(_self: any)
	buildWorld()
	buildPanel()

	if localPlayer.Character then
		task.spawn(attachToCharacter, localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(function(character)
		rootAttachment = nil
		guideBeam.Enabled = false
		attachToCharacter(character)
		refresh()
	end)

	for _, attr in { "JobTarget", "JobStepText", "JobKind", "JobPay" } do
		localPlayer:GetAttributeChangedSignal(attr):Connect(refresh)
	end
	refresh()

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < DISTANCE_REFRESH_SECONDS then
			return
		end
		elapsed = 0
		if panel.Visible then
			refreshDistance()
		end
	end)
end

return JobGuideController
