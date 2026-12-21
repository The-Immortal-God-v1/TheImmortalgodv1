-- SmokeTest (Issue #61): ทดสอบซ้ำระบบที่แก้ไปแล้ว ก่อนส่งทุก PR — กันระบบเก่าพังกลับมา
--
-- วิธีรัน (ดู docs/TESTING.md):
--   1. Rojo ต่อกับ place ทดสอบ (ui test) และ branch ที่จะส่ง
--   2. กด Play ใน Studio รอเข้าเกม ~6 วิ
--   3. รันไฟล์นี้ในฝั่ง Client (Studio MCP execute_luau datamodel = Client หรือ Command Bar ฝั่ง client)
--   4. ได้รายงาน PASS / FAIL / SKIP ทีละข้อ — ต้องไม่มี FAIL ก่อนส่ง PR
--
-- ไฟล์นี้ไม่ได้ sync เข้าเกม (อยู่นอก src/) และไม่แก้ข้อมูลถาวร (Studio ใช้ Mock DataStore)
-- หาจุดในฉากจาก tag (ไม่ผูกชื่อ Part) ค่าที่คาดหวังอ่านจาก config เว้นค่าที่ทีมตกลงแล้วด้านล่าง

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- ---------------------------------------------------------------- ค่าที่ทีมตกลงแล้ว (เปลี่ยนต้องตั้งใจ)
local AGREED = {
	-- #57 Stamina
	Stamina = { PunchPost = 10, LiftWeights = 20, RockPickup = 25, Waterfall = 1 },
	StaminaRegen = { Idle = 4, Walking = 2, Rest = 20 },
	-- #53 ท่าชกต้องหันเข้าเสา และหมัดถึงเสา
	PunchFacingMaxDegrees = 10,
	-- #53 ท่าในตารางต้องอยู่กับที่ (ลำตัวห่าง HumanoidRootPart แนวนอนไม่เกิน)
	InPlaceMaxStuds = 0.35,
}

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")

local results = {}
local function report(status: string, name: string, detail: string?)
	table.insert(results, ("%s  %s%s"):format(status, name, if detail then " — " .. detail else ""))
end
local function check(name: string, ok: boolean, detail: string?)
	report(if ok then "PASS" else "FAIL", name, detail)
end
local function skip(name: string, why: string)
	report("SKIP", name, why)
end
local function run(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		report("FAIL", name, "error: " .. tostring(err))
	end
end

local function loadConfig(name: string): any
	local m = Config:FindFirstChild(name)
	return if m then require(m) else nil
end

local BodyConfig = loadConfig("BodyConfig")
local LifeConfig = loadConfig("LifeConfig")
local ActivityAnimationConfig = loadConfig("ActivityAnimationConfig")
local JobsConfig = loadConfig("JobsConfig")
local SectConfig = loadConfig("SectConfig")

local function character(): Model
	local c = player.Character or player.CharacterAdded:Wait()
	c:WaitForChild("HumanoidRootPart")
	return c
end

local function root(): BasePart
	return character():FindFirstChild("HumanoidRootPart") :: BasePart
end

local function firstTagged(tag: string): BasePart?
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(Workspace) then
			return inst
		end
	end
	return nil
end

local function promptOf(part: Instance, name: string): ProximityPrompt?
	local p = part:FindFirstChild(name)
	return if p and p:IsA("ProximityPrompt") then p else nil
end

-- ยืนห่างจุด distance stud แล้วหันหน้าไปทาง facing (มุมเทียบทิศเข้าหาจุด)
local function standNear(part: BasePart, distance: number, faceAway: boolean?)
	local dir = Vector3.new(1, 0, 0.6).Unit
	local pos = Vector3.new(part.Position.X, part.Position.Y + 3, part.Position.Z) + dir * distance
	local look = if faceAway then pos + dir else Vector3.new(part.Position.X, pos.Y, part.Position.Z)
	local r = root()
	r.AssemblyLinearVelocity = Vector3.zero
	character():PivotTo(CFrame.lookAt(pos, look))
	task.wait(0.4)
end

local function waitForStamina(minimum: number, timeout: number)
	local t0 = os.clock()
	while (player:GetAttribute("Stamina") or 0) < minimum and os.clock() - t0 < timeout do
		task.wait(0.25)
	end
end

local function playingAnimationIds(): { [string]: boolean }
	local ids = {}
	local humanoid = character():FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, t in animator:GetPlayingAnimationTracks() do
			if t.Animation then
				ids[t.Animation.AnimationId] = true
			end
		end
	end
	return ids
end

-- ปิดปุ่มอื่นชั่วคราว (ฝั่ง client) ให้ Roblox เลือกปุ่มที่จะทดสอบแน่นอน
-- (จุดอยู่ใกล้กัน ปุ่มที่โชว์คือปุ่มที่ใกล้สุด ปุ่มอื่นจะไม่รับ InputHoldBegin)
local function isolate(target: ProximityPrompt): () -> ()
	local disabled = {}
	for _, p in Workspace:GetDescendants() do
		if p:IsA("ProximityPrompt") and p ~= target and p.Enabled then
			p.Enabled = false
			table.insert(disabled, p)
		end
	end
	return function()
		for _, p in disabled do
			p.Enabled = true
		end
	end
end

-- กดจุด: กดครั้งเดียวหรือกดค้างตาม HoldDuration แล้วคืนว่าเห็นท่าอะไรเล่นระหว่างนั้น
local function usePrompt(prompt: ProximityPrompt, watchId: string?): (boolean, number)
	local restore = isolate(prompt)
	task.wait(0.3)
	local seen = false
	local maxBody = 0
	local stop = false
	task.spawn(function()
		while not stop do
			if watchId and playingAnimationIds()[watchId] then
				seen = true
			end
			local c = character()
			local lt = c:FindFirstChild("LowerTorso")
			if lt and lt:IsA("BasePart") then
				local off = root().CFrame:PointToObjectSpace(lt.Position)
				maxBody = math.max(maxBody, Vector3.new(off.X, 0, off.Z).Magnitude)
			end
			task.wait(0.05)
		end
	end)
	prompt:InputHoldBegin()
	task.wait(prompt.HoldDuration + 0.25)
	prompt:InputHoldEnd()
	task.wait(0.8)
	stop = true
	restore()
	return seen, maxBody
end

-- ---------------------------------------------------------------- 1. config ที่ตกลงแล้ว

run("config: Stamina ของจุดฝึก (#57)", function()
	if BodyConfig == nil then
		return skip("config: Stamina ของจุดฝึก (#57)", "ไม่มี BodyConfig")
	end
	for kind, expected in AGREED.Stamina do
		local def = BodyConfig.Stations[kind]
		if def then
			check(("config: Stamina %s = %s"):format(kind, expected), def.Stamina == expected, "ได้ " .. tostring(def.Stamina))
		end
	end
end)

run("config: Stamina ฟื้น (#57)", function()
	if LifeConfig == nil then
		return skip("config: Stamina ฟื้น (#57)", "ไม่มี LifeConfig")
	end
	for activity, expected in AGREED.StaminaRegen do
		local got = LifeConfig.StaminaRegenPerSecond[activity]
		check(("config: ฟื้น %s = %s/วิ"):format(activity, expected), got == expected, "ได้ " .. tostring(got))
	end
end)

run("config: ท่าทุกท่ามี Animation ID", function()
	if ActivityAnimationConfig == nil then
		return skip("config: ท่าทุกท่ามี Animation ID", "ไม่มี ActivityAnimationConfig")
	end
	local missing = {}
	for id, def in ActivityAnimationConfig.Clips do
		if def.AnimationId == "" then
			table.insert(missing, id)
		end
	end
	check("config: ท่าทุกท่ามี Animation ID", #missing == 0, if #missing > 0 then table.concat(missing, ", ") else nil)
end)

-- ---------------------------------------------------------------- 2. ท่าโหลดได้และอยู่กับที่ (#45 / #49 / #53)

run("ท่า: โหลดได้และอยู่กับที่", function()
	if ActivityAnimationConfig == nil then
		return skip("ท่า: โหลดได้และอยู่กับที่", "ไม่มี ActivityAnimationConfig")
	end
	local c = character()
	local humanoid = c:FindFirstChildOfClass("Humanoid") :: Humanoid
	local animator = humanoid:FindFirstChildOfClass("Animator") :: Animator
	local r = root()
	r.Anchored = true
	for id, def in ActivityAnimationConfig.Clips do
		local anim = Instance.new("Animation")
		anim.AnimationId = def.AnimationId
		local track = animator:LoadAnimation(anim)
		track.Priority = Enum.AnimationPriority.Action4
		track:Play(0)
		local t0 = os.clock()
		while track.Length == 0 and os.clock() - t0 < 5 do
			task.wait(0.1)
		end
		if track.Length == 0 then
			check("ท่า " .. id .. " โหลดได้", false, "Length = 0 (ID เสีย หรือไม่ใช่ของกลุ่มเจ้าของเกม)")
		else
			track:AdjustSpeed(0)
			local maxOff = 0
			for i = 0, 9 do
				track.TimePosition = track.Length * i / 10
				task.wait(0.06)
				local off = r.CFrame:PointToObjectSpace((c:FindFirstChild("LowerTorso") :: BasePart).Position)
				maxOff = math.max(maxOff, Vector3.new(off.X, 0, off.Z).Magnitude)
			end
			check(
				("ท่า %s อยู่กับที่"):format(id),
				maxOff <= AGREED.InPlaceMaxStuds,
				("ลำตัวเลื่อนมากสุด %.2f stud (ไม่เกิน %.2f)"):format(maxOff, AGREED.InPlaceMaxStuds)
			)
		end
		track:Stop(0)
		track:Destroy()
	end
	r.Anchored = false
end)

-- ---------------------------------------------------------------- 3. จุดฝึกกาย: ปุ่มตรง config และกดจริงได้ผล

run("จุดฝึก: ปุ่มตรง config", function()
	if BodyConfig == nil then
		return skip("จุดฝึก: ปุ่มตรง config", "ไม่มี BodyConfig")
	end
	for kind, def in BodyConfig.Stations do
		local part = firstTagged(def.Tag)
		if part == nil then
			skip("จุดฝึก " .. kind, "ไม่มี Part ติด tag " .. def.Tag .. " ในฉาก")
		else
			local prompt = promptOf(part, "BodyTrainingPrompt")
			check("จุดฝึก " .. kind .. " มีปุ่ม", prompt ~= nil)
			if prompt then
				check("จุดฝึก " .. kind .. " ข้อความปุ่ม", prompt.ActionText == def.ActionText, ("%q (config %q)"):format(prompt.ActionText, def.ActionText))
				if def.HoldSeconds then
					check("จุดฝึก " .. kind .. " กดค้าง", math.abs(prompt.HoldDuration - def.HoldSeconds) < 0.01, ("%.1f วิ"):format(prompt.HoldDuration))
				end
			end
		end
	end
end)

-- ชกเสา: หันเข้าเสา, ระยะยืน, ท่าเล่น, Stamina ลดตาม config, ได้ EXP (#53 / #57)
run("ชกเสา", function()
	if BodyConfig == nil or ActivityAnimationConfig == nil then
		return skip("ชกเสา", "ไม่มี config")
	end
	local def = BodyConfig.Stations.PunchPost
	local post = def and firstTagged(def.Tag)
	local prompt = post and promptOf(post, "BodyTrainingPrompt")
	if post == nil or prompt == nil then
		return skip("ชกเสา", "ไม่มีเสาไม้ในฉาก")
	end
	waitForStamina(def.Stamina + 1, 30)
	standNear(post, 6, true) -- ยืนเฉียงหันหลังให้เสา
	local before = player:GetAttribute("Stamina") or 0
	local clip = ActivityAnimationConfig.Clips.Punch
	local seen = usePrompt(prompt, clip and clip.AnimationId)
	local r = root()
	local toPost = Vector3.new(post.Position.X - r.Position.X, 0, post.Position.Z - r.Position.Z)
	local angle = math.deg(math.acos(math.clamp(r.CFrame.LookVector:Dot(toPost.Unit), -1, 1)))
	local result = tostring(player:GetAttribute("BodyTrainResult"))
	check("ชกเสา: ได้ผล Ok", result:sub(1, 3) == "Ok:", result)
	check("ชกเสา: เล่นท่าชก", seen)
	check("ชกเสา: หันเข้าเสา", angle <= AGREED.PunchFacingMaxDegrees, ("%.0f°"):format(angle))
	if clip and clip.StandDistance then
		check("ชกเสา: ยืนระยะหมัดถึง", math.abs(toPost.Magnitude - clip.StandDistance) < 0.3, ("%.2f stud"):format(toPost.Magnitude))
	end
	local used = before - (player:GetAttribute("Stamina") or 0)
	check("ชกเสา: ใช้ Stamina ตาม config", math.abs(used - def.Stamina) < 1, ("ใช้ %.1f (config %s)"):format(used, def.Stamina))
end)

-- จุดฝึกแบบกดค้าง (ยกน้ำหนัก / ยกหิน): ได้ EXP ทันที ไม่ค้างสถานะแบก (#59)
run("จุดฝึกกดค้าง", function()
	if BodyConfig == nil then
		return skip("จุดฝึกกดค้าง", "ไม่มี BodyConfig")
	end
	for kind, def in BodyConfig.Stations do
		if def.HoldSeconds and def.Exp > 0 then
			local part = firstTagged(def.Tag)
			local prompt = part and promptOf(part, "BodyTrainingPrompt")
			if part == nil or prompt == nil then
				skip(kind, "ไม่มีจุดในฉาก")
			else
				waitForStamina(def.Stamina + 1, 40)
				standNear(part, 3.5)
				local liftId = ActivityAnimationConfig and ActivityAnimationConfig.Clips.LiftWeights and ActivityAnimationConfig.Clips.LiftWeights.AnimationId
				local rockSeen = false
				local watching = true
				task.spawn(function()
					while watching do
						local props = Workspace:FindFirstChild("LocalLiftProps")
						if props and #props:GetChildren() > 0 then
							rockSeen = true
						end
						task.wait(0.05)
					end
				end)
				local seen = usePrompt(prompt, liftId)
				watching = false
				local result = tostring(player:GetAttribute("BodyTrainResult"))
				check(kind .. ": กดค้างแล้วได้ EXP", result:sub(1, 4) == "Ok:+" and result ~= "Ok:+0", result)
				check(kind .. ": เล่นท่ายก", seen)
				check(kind .. ": ไม่ค้างสถานะแบก", player:GetAttribute("CarryingRock") ~= true)
				if def.Tag == "Body_RockPickup" then
					check(kind .. ": มีก้อนหินในมือระหว่างยก", rockSeen)
				end
			end
		end
	end
end)

-- ---------------------------------------------------------------- 4. งานส่งของ: เส้นนำทาง ลังในมือ ท่าแบก (#43 / #55)

run("งานส่งของ", function()
	if JobsConfig == nil then
		return skip("งานส่งของ", "ไม่มี JobsConfig")
	end
	local step = JobsConfig.Jobs.Delivery and JobsConfig.Jobs.Delivery.Steps[1]
	local part = step and firstTagged(step.Tag)
	local prompt = part and promptOf(part, "JobPrompt")
	if part == nil or prompt == nil then
		return skip("งานส่งของ", "ไม่มีโกดังในฉาก")
	end
	standNear(part, 3.5)
	local carryId = ActivityAnimationConfig and ActivityAnimationConfig.Clips.Carry and ActivityAnimationConfig.Clips.Carry.AnimationId
	local seen = usePrompt(prompt, carryId)
	check("งานส่งของ: เริ่มงาน", player:GetAttribute("JobKind") == "Delivery", tostring(player:GetAttribute("JobResult")))
	check("งานส่งของ: เล่นท่าแบก", seen)
	local crate = character():FindFirstChild("JobCrate")
	if crate and crate:IsA("BasePart") then
		local rel = root().CFrame:PointToObjectSpace(crate.Position)
		check("งานส่งของ: ลังอยู่ที่มือ ไม่ลอยเหนือหัว", rel.Y < 1 and rel.Z < 0, ("ลังอยู่ (%.1f, %.1f, %.1f)"):format(rel.X, rel.Y, rel.Z))
	else
		check("งานส่งของ: มีลัง", false)
	end
	local gui = player.PlayerGui:FindFirstChild("JobGuideUi")
	local panel = gui and gui:FindFirstChild("JobPanel")
	check("งานส่งของ: แถบบอกงานขึ้น", panel ~= nil and (panel :: any).Visible == true)
	local Net = require(Shared:WaitForChild("Net"))
	pcall(function()
		Net.invokeServer("JobCancel")
	end)
	task.wait(0.5)
	check("งานส่งของ: ยกเลิกแล้วแถบหาย", panel == nil or (panel :: any).Visible == false)
end)

-- ---------------------------------------------------------------- 5. NPC สำนัก = ผู้รับสมัคร ไม่ใช่ผู้นำ (#47)

run("NPC สำนัก", function()
	if SectConfig == nil then
		return skip("NPC สำนัก", "ไม่มี SectConfig")
	end
	for id, def in SectConfig.Factions do
		local npc = firstTagged(def.Tag)
		if npc == nil then
			for _, inst in CollectionService:GetTagged(def.Tag) do
				npc = inst :: any
			end
		end
		if npc == nil then
			skip("NPC " .. id, "ไม่มีในฉาก")
		elseif def.RecruiterName == nil then
			skip("NPC " .. id, "config ยังไม่มี RecruiterName")
		else
			local prompt = npc:FindFirstChildWhichIsA("ProximityPrompt", true)
			check("NPC " .. id .. " ชื่อผู้รับสมัคร", prompt ~= nil and prompt.ObjectText == def.RecruiterName, prompt and prompt.ObjectText or "ไม่มีปุ่ม")
		end
	end
end)

-- ---------------------------------------------------------------- สรุป

local pass, fail, skipped = 0, 0, 0
for _, line in results do
	if line:sub(1, 4) == "PASS" then
		pass += 1
	elseif line:sub(1, 4) == "FAIL" then
		fail += 1
	else
		skipped += 1
	end
end
table.insert(results, 1, ("Smoke test: PASS %d / FAIL %d / SKIP %d"):format(pass, fail, skipped))
local text = table.concat(results, "\n")
print(text)
return text
