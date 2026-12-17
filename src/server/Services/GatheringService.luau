--!strict
-- GatheringService: จุดเก็บสมุนไพร/ขุดแร่ (Part ที่ติด tag Gather_<ItemId>)
--   * กดค้างเก็บ (ProximityPrompt ที่ server สร้างให้) ได้ของเข้ากระเป๋าจริง
--   * จุดหมด = โปร่งใส + prompt ปิด จนเกิดใหม่ตามเวลา (เก็บได้คนเดียวต่อรอบ)
--   * กระเป๋าเต็ม = ไม่ได้ของ และจุดยังไม่หมด
--   * ขุดแร่ได้ Body EXP (BodyService:GrantBodyExp มีเพดานต่อนาที)
-- ผลล่าสุดสำหรับ UI: attribute GatherResult บน Player เช่น "Ok:IronOre:2" / "Fail:InventoryFull"

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local GatheringConfig = require(Shared.Config.GatheringConfig)
local InventoryMath = require(Shared.Util.InventoryMath)
local Signal = require(Shared.Util.Signal)

local BodyService = require(script.Parent.BodyService)
local DataService = require(script.Parent.DataService)

type NodeState = {
	Def: GatheringConfig.NodeDef,
	Depleted: boolean,
	OriginalTransparency: number,
	Prompt: ProximityPrompt,
}

local GatheringService = {
	Priority = 55,
	-- (player, itemId, quantity, node)
	Gathered = Signal.new(),
}

local nodes: { [BasePart]: NodeState } = {}
local rng = Random.new()

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function setDepleted(part: BasePart, state: NodeState, depleted: boolean)
	state.Depleted = depleted
	state.Prompt.Enabled = not depleted
	part.Transparency = if depleted then math.max(state.OriginalTransparency, GatheringConfig.DepletedTransparency) else state.OriginalTransparency
	part:SetAttribute("Depleted", depleted)
end

-- เก็บจากจุด 1 ครั้ง คืน (สำเร็จ, เหตุผล, จำนวนที่ได้)
function GatheringService.Gather(_self: any, player: Player, part: BasePart): (boolean, string, number)
	local state = nodes[part]
	if state == nil then
		return false, "UnknownNode", 0
	end
	if state.Depleted then
		return false, "Depleted", 0
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter", 0
	end
	if (part.Position - root.Position).Magnitude > GatheringConfig.MaxDistance then
		return false, "TooFar", 0
	end

	local def = state.Def
	local quantity = rng:NextInteger(def.MinQuantity, def.MaxQuantity)
	local failReason = "Ok"
	-- ทั้งหมดไม่มี yield: ตรวจ-ให้ของ-ปิดจุด เกิดต่อเนื่อง จึงไม่มีใครเก็บซ้อนได้
	local updated, updateReason = DataService:UpdateSection(player, "Inventory", function(inventory)
		local ok, reason = InventoryMath.applyAdd(inventory, def.ItemId, quantity)
		failReason = reason
		return ok
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason, 0
	end

	setDepleted(part, state, true)
	task.delay(def.RespawnSeconds, function()
		if nodes[part] == state and part.Parent then
			setDepleted(part, state, false)
		end
	end)
	if def.BodyExp > 0 then
		BodyService:GrantBodyExp(player, def.BodyExp, "gather:" .. def.Kind)
	end
	DataService:UpdateSection(player, "Counters", function(counters)
		local key = if def.Kind == "Ore" then "OreMined" elseif def.Kind == "Wood" then "WoodGathered" else "HerbsGathered"
		counters[key] = (counters[key] or 0) + quantity
		return true
	end)
	GatheringService.Gathered:Fire(player, def.ItemId, quantity, part)
	return true, "Ok", quantity
end

local function setupNode(def: GatheringConfig.NodeDef, instance: Instance)
	if not instance:IsA("BasePart") or nodes[instance] then
		return
	end
	local part = instance
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GatherPrompt"
	prompt.ActionText = def.ActionText
	prompt.ObjectText = "เก็บวัตถุดิบ"
	prompt.HoldDuration = def.HoldSeconds
	prompt.MaxActivationDistance = GatheringConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	nodes[part] = {
		Def = def,
		Depleted = false,
		OriginalTransparency = part.Transparency,
		Prompt = prompt,
	}
	part:SetAttribute("Depleted", false)
	prompt.Triggered:Connect(function(player: Player)
		local ok, reason, quantity = GatheringService.Gather(GatheringService, player, part)
		player:SetAttribute("GatherResult", if ok then ("Ok:%s:%d"):format(def.ItemId, quantity) else "Fail:" .. reason)
	end)
	part.AncestryChanged:Connect(function()
		if not part:IsDescendantOf(game) then
			nodes[part] = nil
		end
	end)
end

function GatheringService.Start(_self: any)
	for _, def in GatheringConfig.Nodes do
		for _, instance in CollectionService:GetTagged(def.Tag) do
			setupNode(def, instance)
		end
		CollectionService:GetInstanceAddedSignal(def.Tag):Connect(function(instance)
			setupNode(def, instance)
		end)
	end
end

return GatheringService
