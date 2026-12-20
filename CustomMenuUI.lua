-- CustomMenuUI V5 (Full Stable) - Auto Farm / Bring Mobs / Finisher / Auto Chest / Auto Bounty / Admin Utility
-- LocalScript: chi quan sat cac doi tuong da duoc replicate den client.
-- Chuc nang server khong the duoc bao dam khi game khong cai ServerScript tuong ung.
-- Cách dùng:
--   • Cách 1 (1 file duy nhất - nhanh gọn): Đặt làm LocalScript trong StarterPlayer > StarterPlayerScripts.
--     Menu chạy ở chế độ Client; tính năng cần quyền server không được xác nhận.
--   • Cách 2 (Có phân quyền Server): Dán cùng file này vào 1 Script trong ServerScriptService
--     và 1 LocalScript trong StarterPlayerScripts. Script sẽ tự nhận diện Server / Client.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

-- ==========================================
-- CẤU HÌNH CHUNG (DÙNG CHO CẢ SERVER & CLIENT)
-- ==========================================
local FRUIT_CONFIG = {
	-- Đặt false nếu chỉ cho phép UserId trong ALLOWED_USER_IDS dùng (áp dụng khi chạy kèm Server Script)
	ALLOW_ALL_PLAYERS = true,
	ALLOWED_USER_IDS = {
		-- [12345678] = true,
	},

	-- Tên các thư mục chứa trái trong Workspace
	FRUIT_FOLDERS = { "Fruits", "SpawnedFruits", "DevilFruits" },

	-- Tag CollectionService gắn trên trái (tùy chọn)
	FRUIT_TAG = "Fruit",


	-- Thời gian chờ giữa các lần dịch chuyển (giây)
	TELEPORT_COOLDOWN = 1.0,

	-- Chu kỳ quét tự động khi bật Tự dịch chuyển (giây)
	AUTO_SCAN_INTERVAL = 1.5,

	-- Độ cao đặt nhân vật phía trên trái để tránh kẹt đất
	TELEPORT_OFFSET = Vector3.new(0, 3.5, 0),

	-- Bỏ qua tự dịch chuyển nếu đã đứng gần trái trong phạm vi này (studs)
	MIN_TELEPORT_DISTANCE = 6,

	-- Khoảng cách tự nhặt trái / kích hoạt ProximityPrompt (studs)
	AUTO_COLLECT_DISTANCE = 14,
}

-- ==========================================
-- CẤU HÌNH TỰ CÀY LEVEL (AUTO FARM NPC / QUÁI)
-- ==========================================
local FARM_CONFIG = {
	-- Tên các thư mục chứa quái / NPC trong Workspace
	ENEMY_FOLDERS = { "Enemies", "Monsters", "Mobs", "NPCs", "Hostiles", "Bosses" },

	-- Tag CollectionService gắn trên quái (tùy chọn)
	ENEMY_TAG = "Enemy",

	-- Chu kỳ cập nhật vị trí & đánh quái (giây)
	SCAN_INTERVAL = 0.12,

	-- Khoảng thời gian giữa 2 lần kích hoạt Tool:Activate() (giây)
	ATTACK_COOLDOWN = 0.15,

	-- Cấu hình tự gom quái (Bring Mobs)
	BRING_MOBS_ENABLED = true,
	BRING_MOBS_RADIUS = 180,
	BRING_MOBS_MAX = 8,
	BRING_MOBS_COOLDOWN = 0.25,

	-- Ngưỡng % máu quái để tự chuyển từ Melee sang Súng / Trái Blox kết liễu (0.25 = 25% HP)
	FINISH_HP_RATIO = 0.25,

	-- Tên các thư mục chứa NPC giao nhiệm vụ trong Workspace
	QUEST_FOLDERS = { "QuestNPCs", "Quests", "QuestGivers" },

	-- Tag CollectionService gắn trên NPC nhiệm vụ (tùy chọn)
	QUEST_TAG = "QuestGiver",

	-- Từ khóa nhận diện ProximityPrompt nhiệm vụ dự phòng
	QUEST_KEYWORDS = { "quest", "nhiệm vụ", "nhiem vu", "mission" },

	-- Thời gian chờ tối thiểu giữa các lần tự nhận nhiệm vụ (giây)
	QUEST_RETRY_COOLDOWN = 5.0,
}

local DEFAULT_FARM_HEIGHT = 8
local MIN_FARM_HEIGHT = 2
local MAX_FARM_HEIGHT = 25
local STEP_FARM_HEIGHT = 1

-- ==========================================
-- HÀM TÌM TRÁI DÙNG CHUNG
-- ==========================================
local function isInsidePlayerCharacter(instance)
	local current = instance
	while current and current ~= workspace do
		if current:IsA("Model") and Players:GetPlayerFromCharacter(current) then
			return true
		end
		current = current.Parent
	end
	return false
end

-- Cùng một BasePart được dùng cho vị trí, khoảng cách và Billboard.
local function getWorldPart(item)
	if not item or not item:IsDescendantOf(workspace) then return nil end
	if item:IsA("BasePart") then return item end
	if item:IsA("Tool") then
		local handle = item:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then return handle end
		return nil -- không nhận Tool chưa có Handle hoặc chưa stream xong
	end
	if item:IsA("Model") then
		return item.PrimaryPart or item:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function getItemPosition(item)
	if not item or isInsidePlayerCharacter(item) then return nil end
	local part = getWorldPart(item)
	return part and part.Position or nil
end

local FruitTracker = { indexed = {}, connections = {}, started = false }

function FruitTracker.metadataName(item)
	if not item then return nil end
	local name = item:GetAttribute("FruitName")
	if typeof(name) == "string" and name:match("%S") then return name end
	local value = item:FindFirstChild("FruitName")
	if value and value:IsA("StringValue") and value.Value:match("%S") then
		return value.Value
	end
	return nil
end

function FruitTracker.name(item)
	local name = FruitTracker.metadataName(item) or FruitTracker.metadataName(getWorldPart(item))
	if name then return name end
	return item.Name
end

function FruitTracker.explicit(item)
	return CollectionService:HasTag(item, FRUIT_CONFIG.FRUIT_TAG)
		or item:GetAttribute("IsFruit") == true
		or FruitTracker.metadataName(item) ~= nil
end

function FruitTracker.inContainer(item)
	local node = item.Parent
	while node and node ~= workspace do
		for _, name in ipairs(FRUIT_CONFIG.FRUIT_FOLDERS) do
			if node:IsA("Folder") and node.Name == name then return true end
		end
		node = node.Parent
	end
	return false
end

function FruitTracker.nameMatches(item)
	local name = string.lower(item.Name):match("^%s*(.-)%s*$")
	return name == "fruit" or name:match("%sfruit$") ~= nil
		or name:match("^fruit%s+.+") ~= nil
end

function FruitTracker.inCharacterOrStorage(item)
	local node = item
	while node and node ~= workspace do
		if node:IsA("Backpack") or (node:IsA("Model") and
			(Players:GetPlayerFromCharacter(node) or node:FindFirstChildOfClass("Humanoid"))) then
			return true
		end
		node = node.Parent
	end
	return false
end

function FruitTracker.isFruit(item)
	if not item or not item:IsDescendantOf(workspace) then return false end
	if FruitTracker.inCharacterOrStorage(item) then return false end
	if not getWorldPart(item) then return false end
	if FruitTracker.explicit(item) then return true end
	if item:IsA("Tool") then
		-- Fallback thận trọng: Tool có Handle, tên trái rõ ràng hoặc thư mục trái.
		return FruitTracker.nameMatches(item) or FruitTracker.inContainer(item)
	end
	-- Model / mesh trang trí không được tự nhận chỉ vì tên chứa 'fruit'.
	return item:IsA("Model") and FruitTracker.inContainer(item) and FruitTracker.nameMatches(item)
end

function FruitTracker.canonical(item)
	-- Tag có thể nằm ở Handle/mesh, tránh sinh ESP trùng trên Tool và part con.
	local node = item
	local candidate = nil
	while node and node ~= workspace do
		if node:IsA("Tool") then
			if FruitTracker.isFruit(node) then return node end
			if FruitTracker.explicit(item) and getWorldPart(node)
				and not FruitTracker.inCharacterOrStorage(node) then return node end
			return nil
		end
		if (node:IsA("BasePart") or node:IsA("Model")) and FruitTracker.isFruit(node) then
			candidate = node
		end
		node = node.Parent
	end
	return candidate
end

function FruitTracker.index(item)
	if not (item:IsA("Tool") or item:IsA("Model") or item:IsA("BasePart")) then
		-- FruitName có thể đến sau model khi streaming.
		if item.Name == "FruitName" and item:IsA("StringValue") and item.Parent then
			FruitTracker.index(item.Parent)
		end
		return
	end
	if item:IsA("Tool") or FruitTracker.explicit(item) or
		(item:IsA("Model") and FruitTracker.inContainer(item) and FruitTracker.nameMatches(item)) then
		FruitTracker.indexed[item] = true
	end
end

function FruitTracker.start()
	if FruitTracker.started then return end
	FruitTracker.started = true
	-- Connect trước khi snapshot để không bỏ lỡ trái xuất hiện lúc index.
	table.insert(FruitTracker.connections, workspace.DescendantAdded:Connect(FruitTracker.index))
	table.insert(FruitTracker.connections, workspace.DescendantRemoving:Connect(function(item)
		FruitTracker.indexed[item] = nil
	end))
	for _, item in ipairs(workspace:GetDescendants()) do FruitTracker.index(item) end
end

function FruitTracker.stop()
	for _, conn in ipairs(FruitTracker.connections) do conn:Disconnect() end
	table.clear(FruitTracker.connections)
	table.clear(FruitTracker.indexed)
	FruitTracker.started = false
end

local function collectFruits()
	FruitTracker.start()
	local seen = {}
	local candidates = {}
	local function add(item)
		local canonical = FruitTracker.canonical(item)
		if canonical and not seen[canonical] then
			seen[canonical] = true
			table.insert(candidates, canonical)
		end
	end
	-- Tag thay đổi trên instance đã tồn tại cũng được nhận diện.
	for _, tagged in ipairs(CollectionService:GetTagged(FRUIT_CONFIG.FRUIT_TAG)) do add(tagged) end
	for item in pairs(FruitTracker.indexed) do
		if item:IsDescendantOf(workspace) then add(item) else FruitTracker.indexed[item] = nil end
	end
	return candidates
end

local function findNearestFruit(rootPart)
	local origin = rootPart.Position
	local nearestObj = nil
	local nearestPos = nil
	local nearestDist = math.huge

	for _, item in ipairs(collectFruits()) do
		local pos = getItemPosition(item)
		if pos then
			local dist = (pos - origin).Magnitude
			if dist < nearestDist then
				nearestDist = dist
				nearestObj = item
				nearestPos = pos
			end
		end
	end

	return nearestObj, nearestPos, nearestDist
end

-- ==========================================
-- PHẦN 1: CHẠY TRÊN SERVER (Script)
-- ==========================================
if RunService:IsServer() then
	local fruitRemote = ReplicatedStorage:FindFirstChild("FruitTeleportEvent")
	if not fruitRemote then
		fruitRemote = Instance.new("RemoteEvent")
		fruitRemote.Name = "FruitTeleportEvent"
		fruitRemote.Parent = ReplicatedStorage
	end

	local autoEnabled = {}
	local noEnergyPlayers = {}
	local godModePlayers = {}
	local energyMaxCache = {}
	local lastTeleportTime = {}

	local ENERGY_NAMES = { energy = true, stamina = true, nangluong = true, ["năng lượng"] = true }
	local MAX_ENERGY_NAMES = { maxenergy = true, maxstamina = true, maxnangluong = true }

	local function refillPlayerEnergyServer(targetPlayer)
		local containers = { targetPlayer, targetPlayer.Character }
		for _, container in ipairs(containers) do
			if container then
				for _, desc in ipairs(container:GetDescendants()) do
					if desc:IsA("NumberValue") or desc:IsA("IntValue") then
						local lower = string.lower(desc.Name)
						if ENERGY_NAMES[lower] then
							local maxVal = nil
							if desc.Parent then
								for _, sib in ipairs(desc.Parent:GetChildren()) do
									if (sib:IsA("NumberValue") or sib:IsA("IntValue")) and MAX_ENERGY_NAMES[string.lower(sib.Name)] then
										maxVal = sib.Value
										break
									end
								end
							end
							if not maxVal then
								if not energyMaxCache[desc] or desc.Value > energyMaxCache[desc] then
									energyMaxCache[desc] = desc.Value
								end
								maxVal = energyMaxCache[desc]
							end
							if maxVal and desc.Value < maxVal then
								desc.Value = maxVal
							end
						end
					end
				end
			end
		end
	end

	local function isAuthorized(targetPlayer)
		if FRUIT_CONFIG.ALLOW_ALL_PLAYERS then
			return true
		end
		return FRUIT_CONFIG.ALLOWED_USER_IDS[targetPlayer.UserId] == true
	end

	local function teleportPlayerToNearestFruit(targetPlayer, isAuto)
		local char = targetPlayer.Character
		local rootPart = char and char:FindFirstChild("HumanoidRootPart")
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")

		if not char or not rootPart or not humanoid or humanoid.Health <= 0 then
			if not isAuto then
				fruitRemote:FireClient(targetPlayer, "Nhân vật chưa sẵn sàng")
			end
			return
		end

		local now = os.clock()
		if lastTeleportTime[targetPlayer] and (now - lastTeleportTime[targetPlayer]) < FRUIT_CONFIG.TELEPORT_COOLDOWN then
			if not isAuto then
				fruitRemote:FireClient(targetPlayer, "Vui lòng chờ giây lát...")
			end
			return
		end

		local fruit, pos, dist = findNearestFruit(rootPart)
		if not fruit or not pos then
			if not isAuto then
				fruitRemote:FireClient(targetPlayer, "Không tìm thấy trái nào trên bản đồ")
			end
			return
		end

		if isAuto and dist <= FRUIT_CONFIG.MIN_TELEPORT_DISTANCE then
			return
		end

		lastTeleportTime[targetPlayer] = now
		rootPart.AssemblyLinearVelocity = Vector3.zero
		char:PivotTo(CFrame.new(pos + FRUIT_CONFIG.TELEPORT_OFFSET))
		fruitRemote:FireClient(targetPlayer, "Đã tới: " .. fruit.Name)
	end

	fruitRemote.OnServerEvent:Connect(function(targetPlayer, action, value)
		if not isAuthorized(targetPlayer) then
			autoEnabled[targetPlayer] = false
			fruitRemote:FireClient(targetPlayer, "Không có quyền sử dụng")
			return
		end

		if action == "toggle" then
			local isOn = (value == true)
			autoEnabled[targetPlayer] = isOn
			if isOn then
				fruitRemote:FireClient(targetPlayer, "Đang bật tự tìm trái...")
				teleportPlayerToNearestFruit(targetPlayer, true)
			else
				fruitRemote:FireClient(targetPlayer, "Trạng thái: Đã tắt tự tìm")
			end
		elseif action == "teleport_now" then
			teleportPlayerToNearestFruit(targetPlayer, false)
		elseif action == "no_energy" then
			local isOn = (value == true)
			noEnergyPlayers[targetPlayer] = isOn
			if isOn then
				refillPlayerEnergyServer(targetPlayer)
			end
		elseif action == "collect_fruit" and typeof(value) == "Instance" and value:IsDescendantOf(workspace) then
			local char = targetPlayer.Character
			local rootPart = char and char:FindFirstChild("HumanoidRootPart")
			local pos = getItemPosition(value)
			if rootPart and pos and (pos - rootPart.Position).Magnitude <= FRUIT_CONFIG.AUTO_COLLECT_DISTANCE + 8 then
				char:PivotTo(CFrame.new(pos + Vector3.new(0, 1.5, 0)))
			end
		elseif action == "admin_tp" and typeof(value) == "CFrame" then
			local p = value.Position
			if p.X == p.X and p.Y == p.Y and p.Z == p.Z then
				local char = targetPlayer.Character
				local rootPart = char and char:FindFirstChild("HumanoidRootPart")
				local humanoid = char and char:FindFirstChildOfClass("Humanoid")
				if char and rootPart and humanoid and humanoid.Health > 0 then
					rootPart.AssemblyLinearVelocity = Vector3.zero
					rootPart.AssemblyAngularVelocity = Vector3.zero
					char:PivotTo(value)
				end
			end
		elseif action == "admin_bring_mobs" and typeof(value) == "table" then
			local targetPos = value.targetPos
			local models = value.models
			if typeof(targetPos) == "Vector3" and typeof(models) == "table"
				and targetPos.X == targetPos.X and targetPos.Y == targetPos.Y and targetPos.Z == targetPos.Z then
				local moved = 0
				for _, model in ipairs(models) do
					if moved >= 12 then break end
					if typeof(model) == "Instance" and model:IsA("Model") and model:IsDescendantOf(workspace)
						and not Players:GetPlayerFromCharacter(model) then
						local hum = model:FindFirstChildOfClass("Humanoid")
						local mRoot = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
						if hum and hum.Health > 0 and mRoot and mRoot:IsA("BasePart")
							and (mRoot.Position - targetPos).Magnitude <= 250 then
							pcall(function()
								mRoot.CanCollide = false
								mRoot.AssemblyLinearVelocity = Vector3.zero
								mRoot.AssemblyAngularVelocity = Vector3.zero
								model:PivotTo(CFrame.new(targetPos))
							end)
							moved += 1
						end
					end
				end
			end
		elseif action == "admin_godmode" then
			local isOn = (value == true)
			godModePlayers[targetPlayer] = isOn
			if isOn then
				local char = targetPlayer.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then hum.Health = hum.MaxHealth end
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(FRUIT_CONFIG.AUTO_SCAN_INTERVAL)
			for targetPlayer, isOn in pairs(autoEnabled) do
				if isOn and targetPlayer.Parent == Players then
					teleportPlayerToNearestFruit(targetPlayer, true)
				end
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.25)
			for targetPlayer, isOn in pairs(noEnergyPlayers) do
				if isOn and targetPlayer.Parent == Players then
					refillPlayerEnergyServer(targetPlayer)
				end
			end
			for targetPlayer, isOn in pairs(godModePlayers) do
				if isOn and targetPlayer.Parent == Players then
					local char = targetPlayer.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
						hum.Health = hum.MaxHealth
					end
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(targetPlayer)
		autoEnabled[targetPlayer] = nil
		noEnergyPlayers[targetPlayer] = nil
		godModePlayers[targetPlayer] = nil
		lastTeleportTime[targetPlayer] = nil
	end)

	return
end

-- ==========================================
-- PHẦN 2: CHẠY TRÊN CLIENT (LocalScript)
-- ==========================================
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local GuiService = game:GetService("GuiService")
local VirtualUser = nil
pcall(function()
	VirtualUser = game:GetService("VirtualUser")
end)

local player = Players.LocalPlayer
if not player then
	return
end

local playerGui = player:WaitForChild("PlayerGui")

local existingGui = playerGui:FindFirstChild("CustomMenuUI")
if existingGui then
	existingGui:Destroy()
end

-- ==========================================
-- CẤU HÌNH & TRẠNG THÁI CLIENT
-- ==========================================
local DEFAULT_SPEED = 16
local MIN_SPEED = 16
local MAX_SPEED = 200
local STEP_SPEED = 5

local DEFAULT_JUMP = 50
local MIN_JUMP = 50
local MAX_JUMP = 300
local STEP_JUMP = 10

local DEFAULT_FLY_SPEED = 60
local MIN_FLY_SPEED = 20
local MAX_FLY_SPEED = 250
local STEP_FLY_SPEED = 10

local DEFAULT_DASH_SPEED = 95
local MIN_DASH_SPEED = 40
local MAX_DASH_SPEED = 200
local STEP_DASH_SPEED = 10
local DASH_DURATION = 0.18
local DASH_COOLDOWN = 0.25

local DEFAULT_GRAVITY = workspace.Gravity
local MIN_GRAVITY = 20
local MAX_GRAVITY = 300
local STEP_GRAVITY = 15

local DEFAULT_FOV = workspace.CurrentCamera and workspace.CurrentCamera.FieldOfView or 70
local MIN_FOV = 60
local MAX_FOV = 120
local STEP_FOV = 5

local state = {
	-- Di chuyển
	speedEnabled = false,
	targetSpeed = 50,
	jumpEnabled = false,
	targetJump = 100,
	infJumpEnabled = false,
	flyEnabled = false,
	flySpeed = DEFAULT_FLY_SPEED,
	noclipEnabled = false,
	dashEnabled = false,
	dashSpeed = DEFAULT_DASH_SPEED,
	noEnergyEnabled = false,
	gravityEnabled = false,
	targetGravity = 75,

	-- Vật phẩm & Cày Level
	autoFruitEnabled = false,
	autoCollectEnabled = false,
	fruitEspEnabled = false,
	fruitNotifyEnabled = false,
	chestEspEnabled = false,
	autoChestEnabled = false,
	autoBountyEnabled = false,
	autoFarmEnabled = false,
	autoQuestEnabled = true,
	autoEquipEnabled = true,
	bringMobsEnabled = true,
	farmFinishModeEnabled = true,
	finishHpPercent = 25,
	farmWeaponName = nil,
	farmHeight = DEFAULT_FARM_HEIGHT,

	-- Tiện ích
	godModeEnabled = false,
	playerEspEnabled = false,
	fullbrightEnabled = false,
	antiAfkEnabled = false,
	fovValue = DEFAULT_FOV,
	selectedTargetPlayer = nil,
	savedCFrame = nil,

	-- Cài đặt
	keepOnRespawn = true,
	clampToScreen = true,
	fpsBoostEnabled = false,
	minimized = false,
	activeTab = "movement",
}

local isAlive = true
local connections = {}

local walkSpeedConn = nil
local jumpPowerConn = nil
local flyRenderConn = nil
local noclipSteppedConn = nil
local antiAfkConn = nil
local noclipCachedParts = {}

local flyAttachment = nil
local flyLinearVel = nil
local flyAlignOri = nil

local localLastTeleport = 0
local lastDashTime = 0
local lastFarmAttackTime = 0
local lastQuestTryTime = -math.huge
local clientEnergyMaxCache = {}
local fruitRemote = ReplicatedStorage:WaitForChild("FruitTeleportEvent", 2)
if fruitRemote and not fruitRemote:IsA("RemoteEvent") then fruitRemote = nil end

local function moveCharacterTo(char, root, targetCFrame)
	if not char or not root or typeof(targetCFrame) ~= "CFrame" then return end
	local p = targetCFrame.Position
	if p.X ~= p.X or p.Y ~= p.Y or p.Z ~= p.Z then return end
	local rootOffset = char:GetPivot():ToObjectSpace(root.CFrame)
	local pivotCF = targetCFrame * rootOffset:Inverse()
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	char:PivotTo(pivotCF)
	if fruitRemote then
		fruitRemote:FireServer("admin_tp", pivotCF)
	end
end

-- Lưu trạng thái gốc của Lighting để khôi phục khi tắt Fullbright
local origLighting = {
	Brightness = Lighting.Brightness,
	ClockTime = Lighting.ClockTime,
	FogEnd = Lighting.FogEnd,
	GlobalShadows = Lighting.GlobalShadows,
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
}

-- Lưu trữ ESP
local fruitEspObjects = {} -- [Instance] = { Highlight, Billboard, Label }
local playerEspObjects = {} -- [Player] = { Highlight, Billboard, Label }
local fpsBoostOrig = {} -- [Instance] = original value

local uiRefs = {}

local function trackConn(conn)
	if conn then
		table.insert(connections, conn)
	end
	return conn
end

local function syncMiniIndicator()
	if uiRefs.miniDot then
		local active = state.speedEnabled
			or state.jumpEnabled
			or state.infJumpEnabled
			or state.flyEnabled
			or state.noclipEnabled
			or state.dashEnabled
			or state.noEnergyEnabled
			or state.gravityEnabled
			or state.autoFruitEnabled
			or state.autoCollectEnabled
			or state.autoFarmEnabled
			or state.fruitEspEnabled
			or state.chestEspEnabled
			or state.autoChestEnabled
			or state.autoBountyEnabled
			or state.playerEspEnabled
			or state.fullbrightEnabled
			or state.antiAfkEnabled
			or state.fpsBoostEnabled
		uiRefs.miniDot.BackgroundColor3 = active and uiRefs.accentColor or uiRefs.mutedColor
	end
end

-- ==========================================
-- HÀM HỖ TRỢ NHÂN VẬT
-- ==========================================
local function getCharacterParts(character)
	local char = character or player.Character
	if not char then
		return nil, nil, nil
	end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local rootPart = char:FindFirstChild("HumanoidRootPart")
	return char, humanoid, rootPart
end

local MovementDiagnostics = { generation = 0 }
function MovementDiagnostics.move(char, rootPart, target, label, description)
	MovementDiagnostics.generation += 1
	local token = MovementDiagnostics.generation
	local rootOffset = char:GetPivot():ToObjectSpace(rootPart.CFrame)
	local expected = target * rootOffset
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	char:PivotTo(target)
	if label and label.Parent then label.Text = "Đang kiểm tra TP: " .. description end
	task.delay(0.9, function()
		if not isAlive or token ~= MovementDiagnostics.generation or player.Character ~= char then return end
		if not label or not label.Parent or not rootPart.Parent then return end
		local deviation = (rootPart.Position - expected.Position).Magnitude
		if deviation <= 15 then
			label.Text = "Client gần đích: " .. description .. " (chưa xác nhận server)"
		else
			label.Text = string.format("Đã lệch đích %.0f studs; có thể bị server chỉnh", deviation)
		end
	end)
end


-- ==========================================
-- LOGIC WALKSPEED, JUMPPOWER & GRAVITY
-- ==========================================
local function bindHumanoid(humanoid)
	if walkSpeedConn then
		walkSpeedConn:Disconnect()
		walkSpeedConn = nil
	end
	if jumpPowerConn then
		jumpPowerConn:Disconnect()
		jumpPowerConn = nil
	end
	if not humanoid then
		return
	end

	if state.speedEnabled then
		humanoid.WalkSpeed = state.targetSpeed
	end

	if state.jumpEnabled then
		humanoid.UseJumpPower = true
		humanoid.JumpPower = state.targetJump
	end

	walkSpeedConn = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if isAlive and state.speedEnabled and humanoid.Parent and humanoid.WalkSpeed ~= state.targetSpeed then
			humanoid.WalkSpeed = state.targetSpeed
		end
	end)

	jumpPowerConn = humanoid:GetPropertyChangedSignal("JumpPower"):Connect(function()
		if isAlive and state.jumpEnabled and humanoid.Parent and humanoid.JumpPower ~= state.targetJump then
			humanoid.UseJumpPower = true
			humanoid.JumpPower = state.targetJump
		end
	end)
end

local function applySpeed()
	local _, humanoid = getCharacterParts()
	if not humanoid then
		return
	end

	if state.speedEnabled then
		humanoid.WalkSpeed = state.targetSpeed
		bindHumanoid(humanoid)
	else
		humanoid.WalkSpeed = DEFAULT_SPEED
		if not state.jumpEnabled and walkSpeedConn then
			walkSpeedConn:Disconnect()
			walkSpeedConn = nil
		end
	end
end

local function applyJump()
	local _, humanoid = getCharacterParts()
	if not humanoid then
		return
	end

	humanoid.UseJumpPower = true
	if state.jumpEnabled then
		humanoid.JumpPower = state.targetJump
		bindHumanoid(humanoid)
	else
		humanoid.JumpPower = DEFAULT_JUMP
		if not state.speedEnabled and jumpPowerConn then
			jumpPowerConn:Disconnect()
			jumpPowerConn = nil
		end
	end
end

local function applyGravity()
	if state.gravityEnabled then
		workspace.Gravity = state.targetGravity
	else
		workspace.Gravity = DEFAULT_GRAVITY
	end
end

local function applyFov()
	local camera = workspace.CurrentCamera
	if camera then
		camera.FieldOfView = state.fovValue
	end
end

-- ==========================================
-- LOGIC NHẢY VÔ HẠN (INFINITE JUMP)
-- ==========================================
trackConn(UserInputService.JumpRequest:Connect(function()
	if not isAlive or not state.infJumpEnabled or state.flyEnabled then
		return
	end
	local _, humanoid = getCharacterParts()
	if humanoid and humanoid.Health > 0 then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end))

-- ==========================================
-- LOGIC BAY (FLY - HỖ TRỢ MOBILE & PC)
-- ==========================================
local function stopFly()
	if flyRenderConn then
		flyRenderConn:Disconnect()
		flyRenderConn = nil
	end
	if flyLinearVel then
		flyLinearVel:Destroy()
		flyLinearVel = nil
	end
	if flyAlignOri then
		flyAlignOri:Destroy()
		flyAlignOri = nil
	end
	if flyAttachment then
		flyAttachment:Destroy()
		flyAttachment = nil
	end

	local _, humanoid = getCharacterParts()
	if humanoid then
		humanoid.PlatformStand = false
	end
end

local function startFly()
	stopFly()

	local _, humanoid, rootPart = getCharacterParts()
	if not humanoid or not rootPart then
		return
	end

	humanoid.PlatformStand = true

	flyAttachment = Instance.new("Attachment")
	flyAttachment.Name = "CustomFlyAttachment"
	flyAttachment.Parent = rootPart

	flyLinearVel = Instance.new("LinearVelocity")
	flyLinearVel.Name = "CustomFlyVelocity"
	flyLinearVel.Attachment0 = flyAttachment
	flyLinearVel.RelativeTo = Enum.ActuatorRelativeTo.World
	flyLinearVel.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	flyLinearVel.MaxForce = math.huge
	flyLinearVel.VectorVelocity = Vector3.zero
	flyLinearVel.Parent = rootPart

	flyAlignOri = Instance.new("AlignOrientation")
	flyAlignOri.Name = "CustomFlyOrientation"
	flyAlignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	flyAlignOri.Attachment0 = flyAttachment
	flyAlignOri.MaxTorque = math.huge
	flyAlignOri.Responsiveness = 40
	flyAlignOri.CFrame = rootPart.CFrame
	flyAlignOri.Parent = rootPart

	flyRenderConn = RunService.RenderStepped:Connect(function()
		if not isAlive or not state.flyEnabled then
			stopFly()
			return
		end

		local _, curHumanoid, curRoot = getCharacterParts()
		local camera = workspace.CurrentCamera
		if not curHumanoid or not curRoot or not camera or curHumanoid.Health <= 0 then
			return
		end
		if not flyLinearVel or not flyLinearVel.Parent then
			return
		end

		local camCF = camera.CFrame
		local moveDir = curHumanoid.MoveDirection
		local velocity = Vector3.zero

		if moveDir.Magnitude > 0.01 then
			local flatLook = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
			local flatRight = Vector3.new(camCF.RightVector.X, 0, camCF.RightVector.Z)
			if flatLook.Magnitude > 0.001 then
				flatLook = flatLook.Unit
			end
			if flatRight.Magnitude > 0.001 then
				flatRight = flatRight.Unit
			end

			local forwardAmount = moveDir:Dot(flatLook)
			local rightAmount = moveDir:Dot(flatRight)
			velocity = (camCF.LookVector * forwardAmount) + (camCF.RightVector * rightAmount)
		end

		if not UserInputService:GetFocusedTextBox() then
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then
				velocity += Vector3.new(0, 1, 0)
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then
				velocity -= Vector3.new(0, 1, 0)
			end
		end

		if velocity.Magnitude > 0.01 then
			velocity = velocity.Unit * state.flySpeed
		else
			velocity = Vector3.zero
		end

		flyLinearVel.VectorVelocity = velocity
		flyAlignOri.CFrame = camCF
	end)
end

local function applyFly()
	if state.flyEnabled then
		startFly()
	else
		stopFly()
	end
end

-- ==========================================
-- LOGIC ĐI XUYÊN TƯỜNG (NOCLIP)
-- ==========================================
local function stopNoclip()
	if noclipSteppedConn then
		noclipSteppedConn:Disconnect()
		noclipSteppedConn = nil
	end

	for part in pairs(noclipCachedParts) do
		if part and part.Parent then
			part.CanCollide = true
		end
	end
	table.clear(noclipCachedParts)
end

local function startNoclip()
	stopNoclip()
	noclipSteppedConn = RunService.Stepped:Connect(function()
		if not isAlive or not state.noclipEnabled then
			stopNoclip()
			return
		end
		local char = player.Character
		if not char then
			return
		end
		for _, desc in ipairs(char:GetDescendants()) do
			if desc:IsA("BasePart") and desc.CanCollide then
				noclipCachedParts[desc] = true
				desc.CanCollide = false
			end
		end
	end)
end

local function applyNoclip()
	if state.noclipEnabled then
		startNoclip()
	else
		stopNoclip()
	end
end

-- ==========================================
-- LOGIC LƯỚT KHÔNG TỐN NĂNG LƯỢNG (DASH)
-- ==========================================
local function performDash()
	if not isAlive or not state.dashEnabled then
		return
	end
	local now = os.clock()
	if (now - lastDashTime) < DASH_COOLDOWN then
		return
	end

	local _, humanoid, rootPart = getCharacterParts()
	local camera = workspace.CurrentCamera
	if not humanoid or not rootPart or not camera or humanoid.Health <= 0 then
		return
	end

	lastDashTime = now

	local dir = humanoid.MoveDirection
	if dir.Magnitude < 0.05 then
		local look = camera.CFrame.LookVector
		dir = Vector3.new(look.X, 0, look.Z)
	end
	if dir.Magnitude < 0.01 then
		return
	end
	dir = dir.Unit

	local dashAtt = Instance.new("Attachment")
	dashAtt.Name = "CustomDashAttachment"
	dashAtt.Parent = rootPart

	local dashVel = Instance.new("LinearVelocity")
	dashVel.Name = "CustomDashVelocity"
	dashVel.Attachment0 = dashAtt
	dashVel.RelativeTo = Enum.ActuatorRelativeTo.World
	dashVel.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	dashVel.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	dashVel.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	dashVel.MaxForce = math.huge
	dashVel.PlaneVelocity = Vector2.new(dir.X * state.dashSpeed, dir.Z * state.dashSpeed)
	dashVel.Parent = rootPart

	task.delay(DASH_DURATION, function()
		if dashVel and dashVel.Parent then dashVel:Destroy() end
		if dashAtt and dashAtt.Parent then dashAtt:Destroy() end
	end)
end

-- ==========================================
-- LOGIC GIỮ ĐẦY NĂNG LƯỢNG (STAMINA / ENERGY)
-- ==========================================
local CLIENT_ENERGY_NAMES = { energy = true, stamina = true, nangluong = true, ["năng lượng"] = true }
local CLIENT_MAX_ENERGY_NAMES = { maxenergy = true, maxstamina = true, maxnangluong = true }

local function refillEnergyClient()
	local containers = { player, player.Character }
	for _, container in ipairs(containers) do
		if container then
			for _, desc in ipairs(container:GetDescendants()) do
				if desc:IsA("NumberValue") or desc:IsA("IntValue") then
					local lower = string.lower(desc.Name)
					if CLIENT_ENERGY_NAMES[lower] then
						local maxVal = nil
						if desc.Parent then
							for _, sib in ipairs(desc.Parent:GetChildren()) do
								if (sib:IsA("NumberValue") or sib:IsA("IntValue")) and CLIENT_MAX_ENERGY_NAMES[string.lower(sib.Name)] then
									maxVal = sib.Value
									break
								end
							end
						end
						if not maxVal then
							if not clientEnergyMaxCache[desc] or desc.Value > clientEnergyMaxCache[desc] then
								clientEnergyMaxCache[desc] = desc.Value
							end
							maxVal = clientEnergyMaxCache[desc]
						end
						if maxVal and desc.Value < maxVal then
							desc.Value = maxVal
						end
					end
				end
			end
		end
	end
end

local function applyNoEnergy()
	if fruitRemote then
		fruitRemote:FireServer("no_energy", state.noEnergyEnabled)
	end
	if state.noEnergyEnabled then
		refillEnergyClient()
	end
end

local function syncDashButton()
	if uiRefs.dashFloatBtn then
		uiRefs.dashFloatBtn.Visible = state.dashEnabled
	end
end

-- ==========================================
-- LOGIC FULLBRIGHT, ANTI-AFK & FPS BOOST
-- ==========================================
local function applyFullbright()
	if state.fullbrightEnabled then
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.FogEnd = 100000
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(200, 200, 200)
		Lighting.OutdoorAmbient = Color3.fromRGB(200, 200, 200)
	else
		Lighting.Brightness = origLighting.Brightness
		Lighting.ClockTime = origLighting.ClockTime
		Lighting.FogEnd = origLighting.FogEnd
		Lighting.GlobalShadows = origLighting.GlobalShadows
		Lighting.Ambient = origLighting.Ambient
		Lighting.OutdoorAmbient = origLighting.OutdoorAmbient
	end
end

local function applyAntiAfk()
	if antiAfkConn then
		antiAfkConn:Disconnect()
		antiAfkConn = nil
	end
	if state.antiAfkEnabled and VirtualUser then
		antiAfkConn = player.Idled:Connect(function()
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new(0, 0))
			end)
		end)
	end
end

local function applyFpsBoost()
	if state.fpsBoostEnabled then
		fpsBoostOrig.GlobalShadows = Lighting.GlobalShadows
		Lighting.GlobalShadows = false
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Smoke") or obj:IsA("Fire") or obj:IsA("Sparkles") then
				if fpsBoostOrig[obj] == nil then
					fpsBoostOrig[obj] = obj.Enabled
				end
				obj.Enabled = false
			end
		end
	else
		if fpsBoostOrig.GlobalShadows ~= nil then
			Lighting.GlobalShadows = fpsBoostOrig.GlobalShadows
			fpsBoostOrig.GlobalShadows = nil
		end
		for obj, origEnabled in pairs(fpsBoostOrig) do
			if typeof(obj) == "Instance" and obj.Parent then
				pcall(function()
					obj.Enabled = origEnabled
				end)
			end
		end
		table.clear(fpsBoostOrig)
	end
end

-- ==========================================
-- LOGIC ESP (TRÁI CÂY & NGƯỜI CHƠI)
-- ==========================================
local previousEsp = playerGui:FindFirstChild("CustomMenuESP")
if previousEsp then previousEsp:Destroy() end
local espFolder = Instance.new("Folder")
espFolder.Name = "CustomMenuESP"
espFolder.Parent = playerGui
-- Highlight ở thư mục 3D riêng (tạo local), Billboard trong PlayerGui.
local highlightFolder = Instance.new("Folder")
highlightFolder.Name = "CustomMenuLocalHighlights_" .. tostring(player.UserId)
local oldHighlights = workspace:FindFirstChild(highlightFolder.Name)
if oldHighlights then oldHighlights:Destroy() end
highlightFolder.Parent = workspace

local function makeBillboard(adornee, textColor)
	local bb = Instance.new("BillboardGui")
	bb.AlwaysOnTop = true
	bb.Size = UDim2.new(0, 230, 0, 28)
	bb.StudsOffset = Vector3.new(0, 2.8, 0)
	bb.Adornee = adornee
	bb.MaxDistance = 0 -- không giới hạn khoảng cách của đối tượng đã stream
	bb.Parent = espFolder

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = textColor
	lbl.TextStrokeTransparency = 0.25
	lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.Text = ""
	lbl.Parent = bb

	return bb, lbl
end

local function makeHighlight(target, fillColor, outlineColor)
	local hl = Instance.new("Highlight")
	hl.FillColor = fillColor
	hl.OutlineColor = outlineColor
	hl.FillTransparency = 0.65
	hl.OutlineTransparency = 0.1
	hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	hl.Adornee = target
	hl.Parent = highlightFolder
	return hl
end

local function clearFruitEsp()
	for obj, data in pairs(fruitEspObjects) do
		if data.Highlight then data.Highlight:Destroy() end
		if data.Billboard then data.Billboard:Destroy() end
		fruitEspObjects[obj] = nil
	end
end

local function clearPlayerEsp()
	for plr, data in pairs(playerEspObjects) do
		if data.Highlight then data.Highlight:Destroy() end
		if data.Billboard then data.Billboard:Destroy() end
		playerEspObjects[plr] = nil
	end
end

local function updateFruitEsp(rootPart, fruits)
	if not state.fruitEspEnabled then
		if next(fruitEspObjects) ~= nil then clearFruitEsp() end
		return #fruits
	end
	local activeSet = {}
	for _, item in ipairs(fruits) do
		local adornee = getWorldPart(item)
		if adornee then
			activeSet[item] = true
			local data = fruitEspObjects[item]
			-- Tool không phải kiểu Adornee phù hợp của Highlight; dùng Handle.
			local highlightTarget = item:IsA("Model") and item or adornee
			if not data then
				local hl = makeHighlight(highlightTarget, Color3.fromRGB(255, 196, 61), Color3.fromRGB(255, 232, 120))
				local bb, lbl = makeBillboard(adornee, Color3.fromRGB(255, 214, 92))
				data = { Highlight = hl, Billboard = bb, Label = lbl }
				fruitEspObjects[item] = data
			else
				data.Highlight.Adornee = highlightTarget
				data.Billboard.Adornee = adornee
			end
			local distance = rootPart and string.format(" [%.0f studs]", (adornee.Position - rootPart.Position).Magnitude) or ""
			data.Label.Text = FruitTracker.name(item) .. distance
		end
	end
	for obj, data in pairs(fruitEspObjects) do
		if not activeSet[obj] then
			data.Highlight:Destroy()
			data.Billboard:Destroy()
			fruitEspObjects[obj] = nil
		end
	end
	return #fruits
end

-- Không coi đối tượng vừa stream vào là chắc chắn vừa spawn trên server.
-- Weak keys: không giữ tham chiếu tới trái đã bị hủy / nhặt.
FruitTracker.notified = setmetatable({}, { __mode = "k" })
FruitTracker.baselineReady = false
function FruitTracker.updateNotifications(fruits)
	if not state.fruitNotifyEnabled then
		FruitTracker.baselineReady = false
		return
	end
	local fresh = {}
	for _, item in ipairs(fruits) do
		if not FruitTracker.notified[item] then
			FruitTracker.notified[item] = true
			if FruitTracker.baselineReady then table.insert(fresh, FruitTracker.name(item)) end
		end
	end
	FruitTracker.baselineReady = true
	if #fresh == 0 then return end
	local message = table.concat(fresh, ", ", 1, math.min(#fresh, 3))
	if #fresh > 3 then message = message .. " +" .. tostring(#fresh - 3) end
	if uiRefs.fruitNotificationLabel then
		uiRefs.fruitNotificationLabel.Text = "Mới phát hiện: " .. message
	end
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", {
			Title = "Phát hiện trái ở client", Text = message, Duration = 5,
		})
	end)
end

-- ==========================================
-- CASH CHEST ESP + AUTO CASH CHEST (TP local có kiểm tra)
-- Chỉ chấp nhận tín hiệu phần thưởng tiền rõ ràng; tên Chest không đủ.
-- Không giả lập sự kiện chạm hoặc gọi remote chưa xác minh.
-- ==========================================
-- Chỉ một thao tác tự động được điều khiển vị trí ở mỗi thời điểm.
local Activity = { farmUntil = 0, errors = {} }
function Activity.reserveFarm(seconds)
    Activity.farmUntil = os.clock() + seconds
end
function Activity.farmBusy()
    return state.autoFarmEnabled and os.clock() < Activity.farmUntil
end
function Activity.fruitBusy()
    return state.autoFruitEnabled and (fruitRemote~=nil or os.clock()<(Activity.fruitUntil or 0))
end
local ChestTracker = {
	pool = {}, connections = {}, esp = {}, started = false,
	retryAfter = setmetatable({}, { __mode = "k" }),
	maxRange = 0, unlimitedRange = true, pending = nil, nextAttempt = 0,
	moneyTypes = { silver=true, gold=true, golden=true, diamond=true, mirage=true },
	excludedTypes = {
		fragment=true, fragments=true, cursed=true,
		decoration=true, decorations=true, decorative=true, decor=true,
		prop=true, props=true, furniture=true, scenery=true, statue=true,
		display=true, fake=true, dummy=true, visual=true, static=true,
		environment=true, interior=true, shipdecor=true,
	},
	currencyTypes = { money=true, beli=true, cash=true },
	tags = {"Chest", "TreasureChest", "LootChest", "MoneyChest", "BeliChest", "CashChest"},
}

function ChestTracker.normalize(value)
	if typeof(value) ~= "string" then return "" end
	return string.lower(value):gsub("[%s_%-]", "")
end

function ChestTracker.value(item, key)
	if not item then return nil end
	local attr = item:GetAttribute(key)
	if attr ~= nil then return attr end
	local child = item:FindFirstChild(key)
	if child and (child:IsA("StringValue") or child:IsA("NumberValue") or child:IsA("IntValue") or child:IsA("BoolValue")) then
		return child.Value
	end
	return nil
end

function ChestTracker.kind(item)
	local name = ChestTracker.normalize(item.Name)
	local typ = ChestTracker.normalize(ChestTracker.value(item, "ChestType"))
	if typ ~= "" then
		return typ:match("^([a-z]+)chest$") or typ:match("^chest([a-z]+)$") or typ
	end
	return name:match("^([a-z]+)chest$") or name:match("^chest([a-z]+)$") or ""
end

function ChestTracker.hasAnyTag(item, tags)
	for _, tag in ipairs(tags) do if CollectionService:HasTag(item, tag) then return true end end
	return false
end

function ChestTracker.potential(item)
	if not item or not (item:IsA("Model") or item:IsA("BasePart")) then return false end
	if not item:IsDescendantOf(workspace) then return false end
	local name = ChestTracker.normalize(item.Name)
	return string.find(name, "chest", 1, true) ~= nil or item:GetAttribute("IsChest") == true
		or item:GetAttribute("ChestType")~=nil or item:FindFirstChild("ChestType")~=nil
		or item:GetAttribute("IsMoneyChest") == true or item:GetAttribute("IsLootChest") == true
		or ChestTracker.hasAnyTag(item, ChestTracker.tags)
end

function ChestTracker.visiblePart(item)
	if not item or ChestTracker.value(item,"Collected") == true or ChestTracker.value(item,"IsCollected") == true
		or ChestTracker.value(item,"Available") == false or ChestTracker.value(item,"IsDecoration") == true
		or ChestTracker.value(item,"Decorative") == true then return nil end
	local part = getWorldPart(item)
	if part and part.Transparency < 0.99 and part.LocalTransparencyModifier < 0.99 then return part end
	if item:IsA("Model") then
		for _, child in ipairs(item:GetDescendants()) do
			if child:IsA("BasePart") and child.Transparency < 0.99 and child.LocalTransparencyModifier < 0.99 then return child end
		end
	end
	return nil
end

function ChestTracker.touchPart(item)
	local function isTouch(part)
		return part:IsA("BasePart") and part.CanTouch and part:FindFirstChildOfClass("TouchTransmitter") ~= nil
	end
	if isTouch(item) then return item end
	if item:IsA("Model") then
		for _, child in ipairs(item:GetDescendants()) do if isTouch(child) then return child end end
	end
	return nil
end

function ChestTracker.hasChestIdentity(item)
	local name = ChestTracker.normalize(item.Name)
	return name == "chest" or name == "treasurechest" or name == "moneychest" or name == "belichest" or name == "cashchest"
		or name:match("^chest%d+$") ~= nil or ChestTracker.moneyTypes[ChestTracker.kind(item)] == true
		or ChestTracker.value(item,"IsChest") == true or ChestTracker.value(item,"IsLootChest") == true
		or ChestTracker.value(item,"IsMoneyChest") == true or ChestTracker.hasAnyTag(item,ChestTracker.tags)
end

-- Chỉ kết hợp thông tin thuộc cùng rương, kể cả khi điểm chạm là một part ẩn.
function ChestTracker.readReward(node)
	local cash=false
	for _,key in ipairs({"RewardType","RewardCurrency","Currency"}) do
		local value=ChestTracker.normalize(ChestTracker.value(node,key))
		if value~="" then
			if not ChestTracker.currencyTypes[value] then return false,"Phần thưởng khác: "..value end
			cash=true
		end
	end
	for _,key in ipairs({"MoneyReward","BeliReward","CashReward"}) do
		local value=ChestTracker.value(node,key)
		if typeof(value)=="number" and value>0 then cash=true end
	end
	if ChestTracker.value(node,"IsMoneyChest")==true or ChestTracker.hasAnyTag(node,{"MoneyChest","BeliChest","CashChest"}) then cash=true end
	if cash then return true end
	return nil
end
function ChestTracker.veto(node)
	if ChestTracker.value(node,"Collected")==true or ChestTracker.value(node,"IsCollected")==true
		or ChestTracker.value(node,"Available")==false or ChestTracker.value(node,"IsDecoration")==true
		or ChestTracker.value(node,"Decorative")==true then return "Trang trí, đã nhặt hoặc chưa sẵn sàng" end
	local norm=ChestTracker.normalize(node.Name)
	local kind=ChestTracker.kind(node)
	if ChestTracker.excludedTypes[kind] or ChestTracker.excludedTypes[norm] then return "Loại trang trí/bị loại: "..(kind~="" and kind or node.Name) end
	for _,bad in ipairs({"decor","prop","furniture","scenery","statue","display","fake","dummy","visual"}) do
		if string.find(norm, bad, 1, true) then return "Rương trang trí ("..node.Name..")" end
	end
	return nil
end
function ChestTracker.moneyEvidence(item)
	if not ChestTracker.potential(item) or not ChestTracker.hasChestIdentity(item) then return nil,"Chưa rõ loại rương" end
	if FruitTracker.inCharacterOrStorage(item) then return nil,"Trong nhân vật/NPC" end
	local current=item
	while current and current~=workspace do
		local veto=ChestTracker.veto(current)
		if veto then return nil,veto end
		if current==item or ChestTracker.potential(current) then
			local value,why=ChestTracker.readReward(current)
			if value==false then return nil,why end
		end
		current=current.Parent
	end
	local visible=ChestTracker.visiblePart(item)
	if not visible then return nil,"Ẩn hoặc thiếu phần hiển thị" end
	local kind=ChestTracker.kind(item)
	local touch=ChestTracker.touchPart(item)
	local cash,why=ChestTracker.readReward(item)
	if cash==false then return nil,why end
	local loot=ChestTracker.value(item,"IsLootChest")==true or ChestTracker.hasAnyTag(item,{"LootChest","TreasureChest"})
	local related={visible,touch,item:FindFirstChild("Reward"),item:FindFirstChild("Rewards"),item:FindFirstChild("Loot")}
	for _,child in pairs(related) do
		if child~=item and child:IsDescendantOf(item) then
			local veto=ChestTracker.veto(child)
			if veto then return nil,veto end
			local value,reason=ChestTracker.readReward(child)
			if value==false then return nil,reason end
			cash=cash or value
			if kind=="" then kind=ChestTracker.kind(child) end
			loot=loot or ChestTracker.value(child,"IsLootChest")==true or ChestTracker.hasAnyTag(child,{"LootChest","TreasureChest"})
		end
	end
	if cash then return "moneyReward" end
	local prompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
	local click = item:FindFirstChildWhichIsA("ClickDetector", true)
	if touch then return "touchChest" end
	if prompt and prompt.Enabled then return "promptChest" end
	if click then return "clickChest" end
	if ChestTracker.sampleMatches(item,visible) then return "confirmedSpot" end
	return nil,"Bỏ qua rương trang trí (không có điểm chạm/prompt/metadata thưởng)"
end
function ChestTracker.canonical(item)
	local root=nil
	local node=item
	while node and node~=workspace do
		if ChestTracker.potential(node) and ChestTracker.hasChestIdentity(node) then root=node end
		node=node.Parent
	end
	if root and ChestTracker.moneyEvidence(root) then return root end
	return nil
end

-- Người dùng có thể xác nhận một điểm rương thiếu metadata. Chỉ ghi nhớ vị trí này trong phiên.
ChestTracker.samples={}
function ChestTracker.sampleMatches(item,part)
	for _,sample in ipairs(ChestTracker.samples) do
		if sample.name==item.Name and sample.class==item.ClassName and sample.parent==item.Parent
			and (sample.pos-part.Position).Magnitude<=2 then return true end
	end
	return false
end
function ChestTracker.confirmNear()
	local _,_,root=getCharacterParts()
	if not root then ChestTracker.status("Chờ nhân vật");return end
	ChestTracker.start()
	local candidates={}
	for item in pairs(ChestTracker.pool) do
		if item:IsDescendantOf(workspace) and ChestTracker.hasChestIdentity(item) and not FruitTracker.inCharacterOrStorage(item) then
			local part=ChestTracker.visiblePart(item)
			if part and (part.Position-root.Position).Magnitude<=12 then
				local outer=item
				local parent=item.Parent
				while parent and parent~=workspace do
					if ChestTracker.potential(parent) and ChestTracker.hasChestIdentity(parent) then outer=parent end
					parent=parent.Parent
				end
				candidates[outer]=true
			end
		end
	end
	local item=next(candidates)
	if not item then ChestTracker.status("Không thấy model rương trong 12 studs");return end
	if next(candidates,item) then ChestTracker.status("Có nhiều rương trong 12 studs. Đứng sát một rương riêng.");return end
	local evidence,reason=ChestTracker.moneyEvidence(item)
	if evidence then ChestTracker.status("Rương đã có trong danh sách: "..item.Name);return end
	if not reason or not reason:find("Thiếu dữ liệu tiền",1,true) then ChestTracker.status(reason or "Rương không phù hợp");return end
	local part=ChestTracker.visiblePart(item)
	if not part or (part.Position-root.Position).Magnitude>12 then ChestTracker.status("Đứng gần hơn để xác nhận");return end
	if ChestTracker.preview~=item or os.clock()>(ChestTracker.previewUntil or 0) then
		ChestTracker.preview=item;ChestTracker.previewUntil=os.clock()+8
		uiRefs.sampleButton.Text="Xác nhận "..item.Name.." là rương tiền?"
		ChestTracker.status("Bấm lại trong 8 giây nếu đây là rương tiền thật.")
		task.delay(8.1,function()
			if isAlive and os.clock()>=(ChestTracker.previewUntil or 0) then
				ChestTracker.preview=nil;uiRefs.sampleButton.Text="Ghi nhớ rương tiền gần đây"
			end
		end)
		return
	end
	table.insert(ChestTracker.samples,{name=item.Name,class=item.ClassName,parent=item.Parent,pos=part.Position})
	ChestTracker.preview=nil;uiRefs.sampleButton.Text="Ghi nhớ rương tiền gần đây"
	ChestTracker.status("Đã ghi nhớ riêng điểm rương này trong phiên.")
end

function ChestTracker.index(item)
	if ChestTracker.potential(item) then ChestTracker.pool[item] = true end
	-- Metadata hoặc TouchInterest có thể xuất hiện sau khi rương được replicate.
	if item.Parent and (item:IsA("ValueBase") or item:IsA("TouchTransmitter")) then
		local node = item.Parent
		while node and node ~= workspace do
			if ChestTracker.potential(node) then ChestTracker.pool[node] = true end
			node = node.Parent
		end
	end
end

function ChestTracker.start()
	if ChestTracker.started then return end
	ChestTracker.started = true
	table.insert(ChestTracker.connections, workspace.DescendantAdded:Connect(ChestTracker.index))
	table.insert(ChestTracker.connections, workspace.DescendantRemoving:Connect(function(item) ChestTracker.pool[item] = nil end))
	for _, item in ipairs(workspace:GetDescendants()) do ChestTracker.index(item) end
end

function ChestTracker.collect()
	ChestTracker.start()
	local seen, rejected, list = {}, {}, {}
	local function add(item)
		if not item:IsDescendantOf(workspace) then return end
		local root = ChestTracker.canonical(item)
		if root then
			if seen[root] then return end
			local part = ChestTracker.touchPart(root) or ChestTracker.visiblePart(root)
			if part then
				seen[root] = true
				table.insert(list, {Item=root, Part=part})
			end
		elseif ChestTracker.visiblePart(item) and ChestTracker.potential(item) then
			rejected[item] = true
		end
	end
	for item in pairs(ChestTracker.pool) do
		if item:IsDescendantOf(workspace) then add(item) else ChestTracker.pool[item] = nil end
	end
	for _, tag in ipairs(ChestTracker.tags) do
		for _, item in ipairs(CollectionService:GetTagged(tag)) do add(item) end
	end
	local rejectedCount = 0
	for _ in pairs(rejected) do rejectedCount = rejectedCount + 1 end
	return list, rejectedCount
end

function ChestTracker.status(message)
	ChestTracker.lastStatus=message
	if uiRefs.chestStatusLabel then uiRefs.chestStatusLabel.Text = message end
end

function ChestTracker.clearEsp()
	for item, entry in pairs(ChestTracker.esp) do
		entry.Highlight:Destroy(); entry.Billboard:Destroy(); ChestTracker.esp[item] = nil
	end
end

function ChestTracker.updateEsp(list, rootPart)
	if not state.chestEspEnabled then ChestTracker.clearEsp(); return end
	local active = {}
	for _, entry in ipairs(list) do
		local item, part = entry.Item, entry.Part
		active[item] = true
		local markup = ChestTracker.esp[item]
		local target = item:IsA("Model") and item or part
		if not markup then
			local hl = makeHighlight(target, Color3.fromRGB(67, 212, 249), Color3.fromRGB(158, 238, 255))
			local bb, lbl = makeBillboard(part, Color3.fromRGB(140, 235, 255))
			markup = {Highlight=hl, Billboard=bb, Label=lbl}
			ChestTracker.esp[item] = markup
		end
		markup.Highlight.Adornee = target; markup.Billboard.Adornee = part
		local dist = rootPart and string.format(" [%.0f studs]", (part.Position-rootPart.Position).Magnitude) or ""
		markup.Label.Text = (ChestTracker.sampleMatches(item,ChestTracker.visiblePart(item) or part) and "Đã ghi nhớ: " or "Rương tiền: ") .. item.Name .. dist
	end
	for item, entry in pairs(ChestTracker.esp) do
		if not active[item] then entry.Highlight:Destroy(); entry.Billboard:Destroy(); ChestTracker.esp[item] = nil end
	end
end

function ChestTracker.cancelPending()
	ChestTracker.pending = nil
end

function ChestTracker.nearest(list, origin, now, range)
	local limit = (ChestTracker.unlimitedRange or not range or range <= 0) and math.huge or range
	local best, bestDist = nil, limit
	for _, entry in ipairs(list) do
		if (ChestTracker.retryAfter[entry.Item] or 0) <= now then
			local dist = (entry.Part.Position-origin).Magnitude
			if dist <= bestDist then best, bestDist = entry, dist end
		end
	end
	return best, bestDist
end

function ChestTracker.balance()
	-- Không giả định một đường dẫn Blox Fruits cụ thể; đọc giá trị công khai nếu có.
	for _, container in pairs({player, player:FindFirstChild("Data"), player:FindFirstChild("leaderstats")}) do
		for _, key in ipairs({"Beli", "Money", "Cash"}) do
			local value = ChestTracker.value(container,key)
			if typeof(value) == "number" then return value end
		end
	end
	return nil
end

function ChestTracker.step(list, rejectedCount)
	if not state.autoChestEnabled then ChestTracker.cancelPending(); return end
	if not ChestTracker.pending and Activity.bountyBusy then ChestTracker.status("Chờ Auto Bounty");return end
	if not ChestTracker.pending and (Activity.farmBusy() or Activity.fruitBusy() or state.flyEnabled) then
		ChestTracker.status("Chờ nhân vật rảnh (đánh quái, nhận nhiệm vụ, tìm trái hoặc bay)")
		return
	end
	local char, hum, root = getCharacterParts()
	if not char or not hum or not root or hum.Health <= 0 then ChestTracker.cancelPending(); return end
	if hum.Sit then hum.Sit = false end
	local now = os.clock()
	local pending = ChestTracker.pending
	if pending then
		if pending.character ~= char then ChestTracker.cancelPending(); return end
		local stillPresent = false
		for _, entry in ipairs(list) do if entry.Item == pending.item then stillPresent = true; break end end
		local cash = ChestTracker.balance()
		local increase = cash and pending.balance and cash - pending.balance or 0
		if stillPresent and increase <= 0 and now - pending.at < 1.4 then return end
		local deviation = (root.Position-pending.position).Magnitude
		if not stillPresent then
			if increase > 0 then ChestTracker.status(string.format("Rương không còn thấy; tiền tăng %.0f (chưa xác nhận nguồn)", increase))
			else ChestTracker.status("Rương không còn thấy; tiền nhận chưa xác nhận") end
		elseif increase > 0 then
			ChestTracker.status(string.format("Tiền tăng %.0f sau khi tới rương (chưa xác nhận nguồn)", increase))
		elseif deviation > 15 then
			ChestTracker.status(string.format("TP lệch %.0f studs; có thể server kéo lại", deviation))
			ChestTracker.nextAttempt = now + 2
		else
			ChestTracker.status("TP gần rương nhưng chưa thấy thu thưởng; thử rương khác")
		end
		ChestTracker.retryAfter[pending.item] = now + (deviation > 15 and 4 or 8)
		ChestTracker.cancelPending()
		return
	end
	if now < ChestTracker.nextAttempt or (ChestTracker.preview and now<(ChestTracker.previewUntil or 0)) then return end
	local chosen = ChestTracker.nearest(list, root.Position, now, ChestTracker.maxRange)
	if not chosen then
		if ChestTracker.preview and now<(ChestTracker.previewUntil or 0) then return end
		if #list==0 then ChestTracker.status("Không còn rương nào trên bản đồ.")
		else
			local limit = (ChestTracker.unlimitedRange or ChestTracker.maxRange <= 0) and math.huge or ChestTracker.maxRange
			local nearest=math.huge
			for _,entry in ipairs(list) do nearest=math.min(nearest,(entry.Part.Position-root.Position).Magnitude) end
			if nearest>limit then
				ChestTracker.status(string.format("Gần nhất %.0f studs, ngoài phạm vi %d.",nearest,limit))
			else ChestTracker.status("Đang chờ hồi lượt thử lại các rương còn lại.") end
		end
		return
	end
	if not ChestTracker.moneyEvidence(chosen.Item) or not chosen.Part:IsDescendantOf(workspace) then return end
	local pos = chosen.Part.Position + Vector3.new(0, 1, 0)
	ChestTracker.pending = {item=chosen.Item, character=char, at=now, position=pos, balance=ChestTracker.balance()}
	ChestTracker.nextAttempt = now + 0.6
	moveCharacterTo(char, root, CFrame.new(pos))
	local prompt = chosen.Item:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt and prompt.Enabled then
		task.spawn(function()
			pcall(function()
				prompt:InputHoldBegin()
				task.wait(math.clamp(prompt.HoldDuration or 0, 0, 1.5) + 0.05)
				prompt:InputHoldEnd()
			end)
		end)
	end
	ChestTracker.status((fruitRemote and "TP server tới rương: " or "TP local tới rương: ") .. chosen.Item.Name .. "; chờ kiểm tra")
end

function ChestTracker.stop()
	ChestTracker.cancelPending(); ChestTracker.clearEsp()
	for _, connection in ipairs(ChestTracker.connections) do connection:Disconnect() end
	table.clear(ChestTracker.connections); table.clear(ChestTracker.pool)
	ChestTracker.started = false
end

local function updatePlayerEsp(rootPart)
	if not state.playerEspEnabled then
		if next(playerEspObjects) ~= nil then
			clearPlayerEsp()
		end
		return
	end

	local activeSet = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and plr.Character then
			local otherRoot = plr.Character:FindFirstChild("HumanoidRootPart")
			local otherHum = plr.Character:FindFirstChildOfClass("Humanoid")
			if otherRoot and otherHum and otherHum.Health > 0 then
				activeSet[plr] = true
				local data = playerEspObjects[plr]
				if not data then
					local hl = makeHighlight(plr.Character, Color3.fromRGB(72, 132, 244), Color3.fromRGB(165, 200, 255))
					local bb, lbl = makeBillboard(otherRoot, Color3.fromRGB(185, 215, 255))
					data = { Highlight = hl, Billboard = bb, Label = lbl }
					playerEspObjects[plr] = data
				else
					data.Highlight.Adornee = plr.Character
					data.Billboard.Adornee = otherRoot
				end

				local distText = ""
				if rootPart then
					distText = string.format(" [%.0fm]", (otherRoot.Position - rootPart.Position).Magnitude)
				end
				data.Label.Text = plr.DisplayName .. distText
			end
		end
	end

	for plr, data in pairs(playerEspObjects) do
		if not activeSet[plr] or plr.Parent ~= Players then
			if data.Highlight then data.Highlight:Destroy() end
			if data.Billboard then data.Billboard:Destroy() end
			playerEspObjects[plr] = nil
		end
	end
end

-- ==========================================
-- TỰ NHẶT TRÁI (PROXIMITY PROMPT)
-- ==========================================
local function tryAutoCollectFruits(rootPart)
	if not rootPart then
		return
	end
	for _, item in ipairs(collectFruits()) do
		local pos = getItemPosition(item)
		if pos and (pos - rootPart.Position).Magnitude <= FRUIT_CONFIG.AUTO_COLLECT_DISTANCE then
			if fruitRemote then
				fruitRemote:FireServer("collect_fruit", item)
			else
				local prompt = item:FindFirstChildWhichIsA("ProximityPrompt", true)
				if prompt and prompt.Enabled then
					pcall(function()
						prompt:InputHoldBegin()
						task.wait(math.min(prompt.HoldDuration or 0, 0.15))
						prompt:InputHoldEnd()
					end)
				end
			end
		end
	end
end

-- ==========================================
-- LOGIC TỰ CÀY LEVEL (AUTO FARM NPC / QUÁI)
-- ==========================================
-- Auto Farm: state machine có xác nhận nhiệm vụ, chỉ dùng dữ liệu client quan sát được.
local QuestMetadata = {
	lastGuiScan=-math.huge, guiCache=nil,
	promptPool={}, promptConnections={}, promptStarted=false,
	-- Các place chính công khai; place khác phải có Sea metadata rõ ràng.
	placeSea={[2753915549]=1,[4442272183]=2,[7449423635]=3},
	-- Bảng gợi ý quái thường theo cấp, không phải quest ID / remote của server.
	-- Nguồn đối chiếu cấp độ: https://bffr.fr/wiki/en/quetes/quests/
	-- https://skinstashery.com/roblox/blox-fruits/ (Update 30); có thể đổi theo bản game.
	routes={
		[1]={{0,"Bandit"},{0,"Trainee"},{10,"Monkey"},{15,"Gorilla"},{30,"Pirate"},{40,"Brute"},{60,"Desert Bandit"},{75,"Desert Officer"},{90,"Snow Bandit"},{100,"Snowman"},{120,"Chief Petty Officer"},{150,"Sky Bandit"},{175,"Dark Master"},{190,"Prisoner"},{210,"Dangerous Prisoner"},{225,"Ruthless Prisoner"},{250,"Toga Warrior"},{275,"Gladiator"},{300,"Military Soldier"},{325,"Military Spy"},{375,"Fishman Warrior"},{400,"Fishman Commando"},{450,"God's Guard"},{475,"Shanda"},{525,"Royal Squad"},{550,"Royal Soldier"},{625,"Galley Pirate"},{650,"Galley Captain"}},
		[2]={{700,"Raider"},{725,"Mercenary"},{775,"Swan Pirate"},{800,"Factory Staff"},{875,"Marine Lieutenant"},{900,"Marine Captain"},{950,"Zombie"},{975,"Vampire"},{1000,"Snow Trooper"},{1050,"Winter Warrior"},{1100,"Lab Subordinate"},{1125,"Horned Warrior"},{1175,"Magma Ninja"},{1200,"Lava Pirate"},{1250,"Ship Deckhand"},{1275,"Ship Engineer"},{1300,"Ship Steward"},{1325,"Ship Officer"},{1350,"Arctic Warrior"},{1375,"Snow Lurker"},{1425,"Sea Soldier"},{1450,"Water Fighter"}},
		[3]={{1500,"Pirate Millionaire"},{1525,"Pistol Billionaire"},{1575,"Dragon Crew Warrior"},{1600,"Dragon Crew Archer"},{1625,"Hydra Enforcer"},{1650,"Venomous Assailant"},{1700,"Marine Commodore"},{1725,"Marine Rear Admiral"},{1775,"Fishman Raider"},{1800,"Fishman Captain"},{1825,"Forest Pirate"},{1850,"Mythological Pirate"},{1900,"Jungle Pirate"},{1925,"Musketeer Pirate"},{1975,"Reborn Skeleton"},{2000,"Living Zombie"},{2025,"Demonic Soul"},{2050,"Possessed Mummy"},{2075,"Peanut Scout"},{2100,"Peanut President"},{2125,"Ice Cream Chef"},{2150,"Ice Cream Commander"},{2200,"Cookie Crafter"},{2225,"Cake Guard"},{2250,"Baking Staff"},{2275,"Head Baker"},{2300,"Cocoa Warrior"},{2325,"Chocolate Bar Battler"},{2350,"Sweet Thief"},{2375,"Candy Rebel"},{2400,"Candy Pirate"},{2425,"Snow Demon"},{2450,"Isle Outlaw"},{2475,"Island Boy"},{2500,"Sun-kissed Warrior"},{2525,"Isle Champion"},{2550,"Serpent Hunter"},{2575,"Skull Slayer"},{2600,"Reef Bandit"},{2625,"Coral Pirate"},{2650,"Sea Chanter"},{2675,"Ocean Prophet"},{2675,"High Disciple"},{2700,"Grand Devotee"}},
	},
}
local FarmRuntime = { pending=nil, target=nil, questKey=nil, lastScan=-math.huge, lastBring=-math.huge, enemies={}, retry=setmetatable({}, {__mode="k"}), phase="Idle", lastHp=nil, progressAt=0 }

function QuestMetadata.value(container, name)
	if not container then return nil end
	local attribute = container:GetAttribute(name)
	if attribute ~= nil then return attribute end
	local value = container:FindFirstChild(name)
	if value and value:IsA("ValueBase") then return value.Value end
	return nil
end
function QuestMetadata.string(container, names)
	for _, name in ipairs(names) do
		local val=QuestMetadata.value(container,name)
		if typeof(val)=="string" and val:match("%S") and not ({none=true, nilvalue=true, falsevalue=true, ["false"]=true, ["0"]=true})[string.lower(val)] then return val end
	end
	return nil
end
function QuestMetadata.number(container, names)
	for _,name in ipairs(names) do local val=QuestMetadata.value(container,name);if typeof(val)=="number" then return val end end
	return nil
end
function QuestMetadata.level()
	for _,c in pairs({player,player:FindFirstChild("Data"),player:FindFirstChild("leaderstats")}) do
		local raw=QuestMetadata.value(c,"Level")
		if typeof(raw)=="string" then raw=tonumber((raw:match("^%s*(%d+)%s*$"))) end
		if typeof(raw)=="number" and raw>=0 and raw<math.huge then return raw end
	end
	return nil
end
function QuestMetadata.sea()
	-- Không dùng level để suy ra Sea; người chơi có thể quay lại Sea thấp hơn.
	local place=QuestMetadata.placeSea[game.PlaceId]
	if place then return place end
	for _,container in pairs({player,player:FindFirstChild("Data"),workspace}) do
		for _,key in ipairs({"Sea","SeaId","CurrentSea"}) do
			local val=QuestMetadata.value(container,key)
			if val==1 or val==2 or val==3 then return val end
			if typeof(val)=="string" then
				local sea=string.lower(val):match("^sea%s*([123])$") or string.lower(val):match("^([123])$")
				if sea then return tonumber(sea) end
			end
		end
	end
	return nil
end
function QuestMetadata.recommend(sea,level)
	local list=QuestMetadata.routes[sea]
	if not list or not level or level<0 then return {} end
	-- Nguồn công khai có khác biệt từ 2675; hai lựa chọn cùng gate được giữ, NPC quyết định.
	-- Không đoán các nhiệm vụ mới sau mốc dữ liệu hiện có.
	if sea==3 and level>=2800 then return {} end
	local out,best={},-math.huge
	for _,row in ipairs(list) do
		if row[1]<=level and row[1]>=best then
			if row[1]>best then out={};best=row[1] end
			table.insert(out,{level=row[1],enemy=row[2]})
		end
	end
	return out
end
function QuestMetadata.normalizeName(value)
	if typeof(value)~="string" then return "" end
	local str=string.lower(value):gsub("<[^>]->", " ")
	str=str:gsub("%s*%[lv%.?%s*%d+%]", ""):gsub("%s*%(lv%.?%s*%d+%)", "")
	str=str:gsub("%s+"," "):match("^%s*(.-)%s*$")
	return str or ""
end
function QuestMetadata.nameVariants(name)
	local n=QuestMetadata.normalizeName(name)
	local variants={[n]=true}
	if n:match("men$") then variants[n:sub(1,-4).."man"]=true end
	if n:match("ies$") then variants[n:sub(1,-4).."y"]=true end
	if n:match("[sxz]es$") or n:match("ches$") or n:match("shes$") then variants[n:sub(1,-3)]=true end
	if n:match("s$") and not n:match("ss$") then variants[n:sub(1,-2)]=true end
	return variants
end
function QuestMetadata.sameName(a,b)
	if QuestMetadata.normalizeName(a)=="" or QuestMetadata.normalizeName(b)=="" then return false end
	local right=QuestMetadata.nameVariants(b)
	for name in pairs(QuestMetadata.nameVariants(a)) do if right[name] then return true end end
	return false
end
function QuestMetadata.enemyMatches(model,wanted)
	-- ID nội bộ khác tên hiển thị. Luôn so khớp toàn tên, không tìm chuỗi con.
	for _,key in ipairs({"EnemyName","MobName","EnemyId"}) do
		if QuestMetadata.sameName(QuestMetadata.string(model,{key}),wanted) then return true end
	end
	return QuestMetadata.sameName(model.Name,wanted)
end

-- Ví dụ tiêu đề hợp lệ: Defeat 8 Bandits (0/8). Không dùng tìm chuỗi con tên quái.
function QuestMetadata.cleanText(value)
	if typeof(value)~="string" then return "" end
	return (value:gsub("<[^>]->"," "):gsub(" "," "):gsub("%s+"," "):match("^%s*(.-)%s*$"))
end
function QuestMetadata.parseObjective(text)
	local clean=QuestMetadata.cleanText(text)
	local lower=string.lower(clean):gsub("^Đ","đ")
	local body=lower:match("^defeat%s+(.+)$") or lower:match("^kill%s+(.+)$")
		or lower:match("^đánh bại%s+(.+)$") or lower:match("^tiêu diệt%s+(.+)$")
	if not body then return nil end
	local current,total=body:match("[(%[]%s*(%d+)%s*/%s*(%d+)%s*[%)%]]%s*[%.!]?%s*$")
	if current then
		body=body:gsub("[(%[]%s*%d+%s*/%s*%d+%s*[%)%]]%s*[%.!]?%s*$","")
	else
		current,total=body:match("%s+(%d+)%s*/%s*(%d+)%s*$")
		if current then body=body:gsub("%s+%d+%s*/%s*%d+%s*$","") end
	end
	local count,rest=body:match("^(%d+)%s+(.+)$")
	local progress,goal=tonumber(current),tonumber(total)
	if not count and not goal then return nil end
	count=tonumber(count) or goal
	if count<=0 or (goal and (count~=goal or progress>goal)) then return nil end
	local target=QuestMetadata.normalizeName((rest or body):gsub("%s*[%.!]+%s*$",""))
	if target=="" or target:find("/",1,true) or target:find("[%[%]()]") then return nil end
	return {target=target,count=count,progress=progress,total=goal}
end
function QuestMetadata.visibleGui(obj)
	local node=obj
	while node and node~=playerGui do
		if node.Name=="CustomMenuUI" then return false end
		if node:IsA("GuiObject") and not node.Visible then return false end
		if node:IsA("ScreenGui") and not node.Enabled then return false end
		node=node.Parent
	end
	return node==playerGui
end
function QuestMetadata.questPanel(obj)
	local node=obj.Parent
	local panel
	while node and node~=playerGui do
		local name=string.lower(node.Name):gsub("[%s_%-]","")
		for _,marker in ipairs({"dialog","selection","offer","preview","chat","questlist","questgiver","shop"}) do
			if name:find(marker,1,true) then return nil end
		end
		if name=="quest" or name=="questtracker" or name=="activequest" or name=="questprogress"
			or name=="currentquest" or name=="questpanel" or name=="questframe" or name=="questhud" or name=="missiontracker" then
			panel=panel or node
		end
		node=node.Parent
	end
	return panel
end
function QuestMetadata.guiSnapshot()
	local now=os.clock()
	local cached=QuestMetadata.guiCache
	if now-QuestMetadata.lastGuiScan<0.35 and (not cached or (QuestMetadata.visibleGui(cached.label)
		and cached.label.Text==cached.raw and (not cached.counter or (QuestMetadata.visibleGui(cached.counter) and cached.counter.Text==cached.rawCounter)))) then
		return cached
	end
	QuestMetadata.lastGuiScan=now; QuestMetadata.guiCache=nil
	local found
	for _,obj in ipairs(playerGui:GetDescendants()) do
		if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and QuestMetadata.visibleGui(obj) then
			local panel=QuestMetadata.questPanel(obj)
			local q=panel and QuestMetadata.parseObjective(obj.Text)
			if q then
				if q.progress==nil then
					for _,p in ipairs(panel:GetDescendants()) do
						if p:IsA("TextLabel") and p~=obj and QuestMetadata.visibleGui(p) then
							local c,t=QuestMetadata.cleanText(p.Text):match("^[(%[]?%s*(%d+)%s*/%s*(%d+)%s*[%)%]]?$")
							if tonumber(t)==q.count then
								q.progress=tonumber(c);q.total=tonumber(t);q.counter=p;q.rawCounter=p.Text
								break
							end
						end
					end
				end
				if q.progress~=nil and q.total and q.progress<=q.total then
					if found and not QuestMetadata.sameName(found.target,q.target) then
						return {active=true,source="UI",ambiguous=true}
					end
					q.active=q.progress<q.total;q.complete=not q.active;q.source="UI";q.label=obj;q.raw=obj.Text
					found=q
				end
			end
		end
	end
	QuestMetadata.guiCache=found
	return found
end
function QuestMetadata.snapshot()
	local ui=QuestMetadata.guiSnapshot()
	if ui then return ui end
	local active,target,explicitTarget=nil,nil,nil
	for _,container in pairs({player,player:FindFirstChild("QuestData"),player:FindFirstChild("Data")}) do
		local flag=QuestMetadata.value(container,"HasQuest")
		if typeof(flag)=="boolean" then active=flag end
		for _,key in ipairs({"ActiveQuest","CurrentQuest"}) do
			local val=QuestMetadata.value(container,key)
			if val==true or (typeof(val)=="string" and val:match("%S") and string.lower(val)~="none" and string.lower(val)~="false") or typeof(val)=="Instance" then active=true end
		end
		explicitTarget=explicitTarget or QuestMetadata.string(container,{"ActiveQuestTarget"})
		target=target or QuestMetadata.string(container,{"QuestTarget","EnemyName","TargetName"})
	end
	if active==false then return {active=false,source="metadata"} end
	return {active=active==true or explicitTarget~=nil,target=explicitTarget or target,source="metadata"}
end

function FarmRuntime.status(message)
	FarmRuntime.lastStatus=message
	if uiRefs.farmStatusLabel then uiRefs.farmStatusLabel.Text=message end
end
function FarmRuntime.reset()
	Activity.farmUntil=0
	if FarmRuntime.pending and FarmRuntime.pending.holding then
		local prompt=FarmRuntime.pending.giver.Prompt
		pcall(function() prompt:InputHoldEnd() end)
	end
	FarmRuntime.pending=nil;FarmRuntime.target=nil;FarmRuntime.questKey=nil;FarmRuntime.blockedQuest=nil;FarmRuntime.phase="Idle"
	FarmRuntime.lastHp=nil;FarmRuntime.lastActivate=nil;FarmRuntime.progressAt=0;FarmRuntime.lastScan=-math.huge
	table.clear(FarmRuntime.retry)
	QuestMetadata.lastGuiScan=-math.huge;QuestMetadata.guiCache=nil
	lastQuestTryTime=-math.huge
end
-- Mục tiêu phải là Model quái sống có nguồn xác nhận, không phải player hoặc model lồng trong player.
function FarmRuntime.playerLinked(model)
	if not model then return true end
	if isInsidePlayerCharacter(model) then return true end
	local node=model
	while node and node~=workspace do
		if node:IsA("Model") then
			-- Chặn cả bản sao nhân vật chưa khớp GetPlayerFromCharacter khi streaming/respawn.
			local owner=Players:FindFirstChild(node.Name)
			if owner and owner:IsA("Player") then return true end
			if node:GetAttribute("IsPlayer")==true then return true end
			local uid=node:GetAttribute("UserId") or node:GetAttribute("PlayerUserId")
			if typeof(uid)=="number" and uid>0 and Players:GetPlayerByUserId(uid) then return true end
		end
		local name=string.lower(node.Name):gsub("[%s_%-]","")
		if name=="playercharacters" or name=="characters" or name=="players" then return true end
		node=node.Parent
	end
	return false
end
function FarmRuntime.isQuestNpc(model)
	if not model then return false end
	if model:GetAttribute("IsQuestGiver")==true or CollectionService:HasTag(model,FARM_CONFIG.QUEST_TAG) then return true end
	for _,fname in ipairs(FARM_CONFIG.QUEST_FOLDERS) do
		local f=workspace:FindFirstChild(fname)
		if f and model:IsDescendantOf(f) then return true end
	end
	local lowerName=string.lower(model.Name)
	if lowerName:find("quest",1,true) or lowerName:find("shop",1,true) or lowerName:find("dealer",1,true) or lowerName:find("vendor",1,true) then return true end
	local prompt=model:FindFirstChildWhichIsA("ProximityPrompt",true)
	if prompt then
		local txt=string.lower((prompt.ActionText or "").." "..(prompt.ObjectText or ""))
		for _,kw in ipairs(FARM_CONFIG.QUEST_KEYWORDS) do
			if txt:find(kw,1,true) then return true end
		end
	end
	return false
end
function FarmRuntime.enemyIdentity(model)
	if not model or not model:IsA("Model") or not model:IsDescendantOf(workspace) then return false,"Không phải Model đang ở Workspace" end
	if FarmRuntime.playerLinked(model) then return false,"Player/nhân vật" end
	if FarmRuntime.isQuestNpc(model) then return false,"NPC nhiệm vụ/cửa hàng" end
	if model:GetAttribute("IsEnemy")==false then return false,"Không thù địch" end
	if CollectionService:HasTag(model,FARM_CONFIG.ENEMY_TAG) or model:GetAttribute("IsEnemy")==true then return true,"Marker Enemy" end
	for _,name in ipairs(FARM_CONFIG.ENEMY_FOLDERS) do
		local folder=workspace:FindFirstChild(name)
		if folder and model:IsDescendantOf(folder) then return true,"Folder "..name end
	end
	local hum=model:FindFirstChildOfClass("Humanoid")
	local root=model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if hum and hum.Health>0 and root and root:IsA("BasePart") then return true,"Workspace Humanoid" end
	return false,"Không có marker/folder quái"
end
function FarmRuntime.validEnemy(data)
	if not data or not data.Model or not data.Root or not data.Humanoid then return false end
	if not FarmRuntime.enemyIdentity(data.Model) then return false end
	return data.Root:IsA("BasePart") and data.Root:IsDescendantOf(data.Model) and data.Humanoid.Parent==data.Model and data.Humanoid.Health>0
end
function FarmRuntime.collectEnemies()
	local now=os.clock()
	if now-FarmRuntime.lastScan<0.6 then return FarmRuntime.enemies end
	FarmRuntime.lastScan=now
	local list,seen={},{}
	local function add(obj)
		if not obj or seen[obj] or not FarmRuntime.enemyIdentity(obj) then return end
		local hum=obj:FindFirstChildOfClass("Humanoid");local root=obj:FindFirstChild("HumanoidRootPart") or obj.PrimaryPart
		local candidate={Model=obj,Humanoid=hum,Root=root}
		if FarmRuntime.validEnemy(candidate) then seen[obj]=true;table.insert(list,candidate) end
	end
	for _,tagged in ipairs(CollectionService:GetTagged(FARM_CONFIG.ENEMY_TAG)) do add(tagged) end
	for _,name in ipairs(FARM_CONFIG.ENEMY_FOLDERS) do
		local folder=workspace:FindFirstChild(name)
		if folder then for _,child in ipairs(folder:GetDescendants()) do if child:IsA("Model") then add(child) end end end
	end
	if #list==0 then
		for _,child in ipairs(workspace:GetDescendants()) do
			if child:IsA("Humanoid") and child.Parent and child.Parent:IsA("Model") then add(child.Parent) end
		end
	end
	FarmRuntime.enemies=list;return list
end
function FarmRuntime.bringMobs(target, wanted, now)
	if not FARM_CONFIG.BRING_MOBS_ENABLED or not state.bringMobsEnabled or not target or not target.Root then return end
	if now - FarmRuntime.lastBring < FARM_CONFIG.BRING_MOBS_COOLDOWN then return end
	FarmRuntime.lastBring = now
	local anchorPos = target.Root.Position
	local models = {}
	local matchName = wanted or target.Model.Name
	for _, enemy in ipairs(FarmRuntime.collectEnemies()) do
		if #models >= FARM_CONFIG.BRING_MOBS_MAX then break end
		if enemy.Model ~= target.Model and FarmRuntime.validEnemy(enemy) then
			local sameGroup = wanted and QuestMetadata.enemyMatches(enemy.Model, wanted) or QuestMetadata.sameName(enemy.Model.Name, matchName)
			if sameGroup and (enemy.Root.Position - anchorPos).Magnitude <= FARM_CONFIG.BRING_MOBS_RADIUS then
				table.insert(models, enemy.Model)
				if not fruitRemote then
					pcall(function()
						enemy.Root.CanCollide = false
						enemy.Root.AssemblyLinearVelocity = Vector3.zero
						enemy.Root.AssemblyAngularVelocity = Vector3.zero
						enemy.Model:PivotTo(CFrame.new(anchorPos))
					end)
				end
			end
		end
	end
	if fruitRemote and #models > 0 then
		fruitRemote:FireServer("admin_bring_mobs", { targetPos = anchorPos, models = models })
	end
end
function FarmRuntime.pickEnemy(root,wanted)
	local current=FarmRuntime.target
	if FarmRuntime.validEnemy(current) and (not wanted or QuestMetadata.enemyMatches(current.Model,wanted)) and (FarmRuntime.retry[current.Model] or 0)<=os.clock() then return current end
	local best,bestDist=nil,math.huge
	for _,enemy in ipairs(FarmRuntime.collectEnemies()) do
		if FarmRuntime.validEnemy(enemy) and (not wanted or QuestMetadata.enemyMatches(enemy.Model,wanted)) and (FarmRuntime.retry[enemy.Model] or 0)<=os.clock() then
			local dist=(enemy.Root.Position-root.Position).Magnitude
			if dist<bestDist then best,bestDist=enemy,dist end
		end
	end
	FarmRuntime.target=best;FarmRuntime.lastHp=best and best.Humanoid.Health or nil;FarmRuntime.lastActivate=nil;FarmRuntime.progressAt=os.clock()
	return best
end
function FarmRuntime.weaponKind(tool)
	if not tool or not tool:IsA("Tool") then return "other" end
	local category=QuestMetadata.string(tool,{"WeaponType","Category"}) or tool.ToolTip or ""
	local check=string.lower(category.." "..tool.Name)
	if check:find("gun",1,true) or check:find("rifle",1,true) or check:find("pistol",1,true) or check:find("flintlock",1,true)
		or check:find("slingshot",1,true) or check:find("musket",1,true) or check:find("cannon",1,true) or check:find("bazooka",1,true)
		or check:find("kabucha",1,true) or check:find("acidum",1,true) or check:find("guitar",1,true) or check:find("bow",1,true) then
		return "gun"
	end
	if check:find("blox fruit",1,true) or check:find("devil fruit",1,true) or (check:find("fruit",1,true) and not check:find("sword",1,true))
		or check:find("dough",1,true) or check:find("buddha",1,true) or check:find("light",1,true) or check:find("ice",1,true)
		or check:find("magma",1,true) or check:find("flame",1,true) or check:find("quake",1,true) or check:find("rumble",1,true)
		or check:find("venom",1,true) or check:find("dragon",1,true) or check:find("leopard",1,true) or check:find("kitsune",1,true)
		or check:find("mammoth",1,true) or check:find("portal",1,true) or check:find("phoenix",1,true) or check:find("blizzard",1,true)
		or check:find("shadow",1,true) or check:find("control",1,true) or check:find("spirit",1,true) or check:find("t-rex",1,true)
		or check:find("trex",1,true) or check:find("yeti",1,true) or check:find("gas",1,true) then
		if not check:find("talon",1,true) and not check:find("breath",1,true) and not check:find("trident",1,true) then
			return "fruit"
		end
	end
	if check:find("melee",1,true) or check:find("combat",1,true) or check:find("fist",1,true) or check:find("step",1,true)
		or check:find("karate",1,true) or check:find("claw",1,true) or check:find("kung fu",1,true) or check:find("electric",1,true)
		or check:find("superhuman",1,true) or check:find("godhuman",1,true) or check:find("sanguine",1,true)
		or check:find("talon",1,true) or check:find("breath",1,true) then
		return "melee"
	end
	if check:find("sword",1,true) or check:find("katana",1,true) or check:find("saber",1,true) or check:find("blade",1,true)
		or check:find("cutlass",1,true) or check:find("bisento",1,true) or check:find("pole",1,true) or check:find("trident",1,true)
		or check:find("scythe",1,true) or check:find("yama",1,true) or check:find("tushita",1,true) or check:find("yoru",1,true)
		or check:find("rengoku",1,true) or check:find("pipe",1,true) or check:find("anchor",1,true) then
		return "sword"
	end
	return "other"
end
function FarmRuntime.isWeapon(tool)
	return FarmRuntime.weaponKind(tool)~="other"
end
function FarmRuntime.weaponList()
	local list,seen={},{}
	for _,container in pairs({player.Character, player:FindFirstChildOfClass("Backpack")}) do
		for _,tool in ipairs(container:GetChildren()) do
			if tool:IsA("Tool") and not seen[tool.Name] then seen[tool.Name]=true;table.insert(list,tool.Name) end
		end
	end
	table.sort(list);return list
end
function FarmRuntime.findToolByName(char,backpack,name)
	if not name then return nil end
	local current=char and char:FindFirstChildOfClass("Tool")
	if current and current.Name==name then return current end
	local exact=backpack and backpack:FindFirstChild(name)
	if exact and exact:IsA("Tool") then return exact end
	return nil
end
function FarmRuntime.findMelee(char,backpack)
	local current=char and char:FindFirstChildOfClass("Tool")
	if current and FarmRuntime.weaponKind(current)=="melee" then return current end
	local fallbackSword=current and FarmRuntime.weaponKind(current)=="sword" and current or nil
	if backpack then
		for _,tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") then
				local k=FarmRuntime.weaponKind(tool)
				if k=="melee" then return tool end
				if not fallbackSword and k=="sword" then fallbackSword=tool end
			end
		end
	end
	return fallbackSword
end
function FarmRuntime.equip(char,hum,target)
	local current=char:FindFirstChildOfClass("Tool")
	if not state.autoEquipEnabled then return current,"Thủ công" end
	local backpack=player:FindFirstChildOfClass("Backpack")
	local primary=nil
	if state.farmWeaponName then
		primary=FarmRuntime.findToolByName(char,backpack,state.farmWeaponName)
		if not primary then return nil,"Không thấy vũ khí: "..state.farmWeaponName end
	else
		if current and FarmRuntime.isWeapon(current) then
			primary=current
		elseif backpack then
			for _,tool in ipairs(backpack:GetChildren()) do
				if FarmRuntime.isWeapon(tool) then primary=tool;break end
			end
			if not primary then
				for _,tool in ipairs(backpack:GetChildren()) do
					if tool:IsA("Tool") and not FruitTracker.nameMatches(tool) then primary=tool;break end
				end
			end
		end
		primary=primary or current
	end
	if not primary then return nil,"Chưa có vũ khí" end
	local chosen=primary
	local modeLabel="Đánh"
	local pKind=FarmRuntime.weaponKind(primary)
	if state.farmFinishModeEnabled and (pKind=="gun" or pKind=="fruit") and target and target.Humanoid then
		local maxHp=math.max(target.Humanoid.MaxHealth or 1, 1)
		local hpRatio=target.Humanoid.Health/maxHp
		local finishRatio=math.clamp((state.finishHpPercent or 25)/100, 0.05, 0.8)
		if hpRatio>finishRatio then
			local melee=FarmRuntime.findMelee(char,backpack)
			if melee then
				chosen=melee
				modeLabel=string.format("Melee cấu máu (%.0f%%)", hpRatio*100)
			end
		else
			chosen=primary
			modeLabel=string.format("Kết liễu %s (%.0f%%)", primary.Name, hpRatio*100)
		end
	end
	if chosen.Parent~=char then
		hum:EquipTool(chosen)
	end
	return chosen,modeLabel
end
function QuestMetadata.promptPosition(prompt)
	local parent=prompt.Parent
	if parent and parent:IsA("Attachment") then return parent.WorldPosition end
	if parent and parent:IsA("BasePart") then return parent.Position end
	return getItemPosition(parent)
end
function QuestMetadata.startPrompts()
	if QuestMetadata.promptStarted then return end
	QuestMetadata.promptStarted=true
	table.insert(QuestMetadata.promptConnections,workspace.DescendantAdded:Connect(function(obj)
		if obj:IsA("ProximityPrompt") then QuestMetadata.promptPool[obj]=true end
	end))
	table.insert(QuestMetadata.promptConnections,workspace.DescendantRemoving:Connect(function(obj)
		QuestMetadata.promptPool[obj]=nil
	end))
	for _,obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("ProximityPrompt") then QuestMetadata.promptPool[obj]=true end
	end
end
function QuestMetadata.stopPrompts()
	for _,conn in ipairs(QuestMetadata.promptConnections) do conn:Disconnect() end
	table.clear(QuestMetadata.promptConnections)
	table.clear(QuestMetadata.promptPool)
	QuestMetadata.promptStarted=false
end
function QuestMetadata.collectGivers()
	QuestMetadata.startPrompts()
	local list,seen={},{}
	local function add(prompt)
		if not prompt or seen[prompt] or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return end
		seen[prompt]=true
		local npc=prompt:FindFirstAncestorOfClass("Model") or prompt.Parent
		if not npc or FarmRuntime.playerLinked(npc) then return end
		local wanted=QuestMetadata.string(prompt,{"QuestTarget","EnemyName","TargetName"}) or QuestMetadata.string(npc,{"QuestTarget","EnemyName","TargetName"})
		local parsed=QuestMetadata.parseObjective(prompt.ActionText) or QuestMetadata.parseObjective(prompt.ObjectText)
		if wanted and parsed and not QuestMetadata.sameName(wanted,parsed.target) then return end
		wanted=wanted or (parsed and parsed.target)
		if not wanted then
			-- Hỗ trợ lời mời ghi tên quái thay cho câu "Defeat N ...".
			local action=QuestMetadata.normalizeName(prompt.ActionText)
			local object=QuestMetadata.normalizeName(prompt.ObjectText)
			local marked=CollectionService:HasTag(npc,FARM_CONFIG.QUEST_TAG) or npc:GetAttribute("IsQuestGiver")==true
			local isQuest=marked or action:find("quest",1,true) or object:find("quest",1,true)
				or action:find("nhiệm vụ",1,true) or object:find("nhiệm vụ",1,true)
			if isQuest then
				for _,row in ipairs(QuestMetadata.recommend(QuestMetadata.sea(),QuestMetadata.level())) do
					local candidate=action:gsub("^accept quest%s*[:%-]?%s*",""):gsub("^quest%s*[:%-]?%s*","")
					if QuestMetadata.sameName(candidate,row.enemy) or QuestMetadata.sameName(object,row.enemy) then wanted=row.enemy;break end
				end
			end
		end
		local isGenericQuest=false
		if not wanted then
			local txt=string.lower((prompt.ActionText or "").." "..(prompt.ObjectText or "").." "..npc.Name)
			local inFolder=false
			for _,fname in ipairs(FARM_CONFIG.QUEST_FOLDERS) do
				local f=workspace:FindFirstChild(fname)
				if f and npc:IsDescendantOf(f) then inFolder=true;break end
			end
			local kwHit=false
			for _,kw in ipairs(FARM_CONFIG.QUEST_KEYWORDS) do
				if txt:find(kw,1,true) then kwHit=true;break end
			end
			if inFolder or kwHit or CollectionService:HasTag(npc,FARM_CONFIG.QUEST_TAG) or npc:GetAttribute("IsQuestGiver")==true then
				isGenericQuest=true
			end
		end
		local min=QuestMetadata.number(prompt,{"MinLevel","RequiredLevel","QuestLevel"}) or QuestMetadata.number(npc,{"MinLevel","RequiredLevel","QuestLevel"})
		local max=QuestMetadata.number(prompt,{"MaxLevel"}) or QuestMetadata.number(npc,{"MaxLevel"})
		local sea=QuestMetadata.number(prompt,{"Sea","SeaId"}) or QuestMetadata.number(npc,{"Sea","SeaId"})
		local pos=QuestMetadata.promptPosition(prompt)
		if (wanted or isGenericQuest) and pos then table.insert(list,{Instance=npc,Prompt=prompt,Position=pos,Target=wanted or npc.Name,Generic=isGenericQuest,MinLevel=min,MaxLevel=max,Sea=sea}) end
	end
	-- Dùng danh sách prompt đã index bằng DescendantAdded để tránh quét toàn bộ Workspace mỗi lần nhận quest.
	for obj in pairs(QuestMetadata.promptPool) do
		if obj:IsDescendantOf(workspace) then add(obj) else QuestMetadata.promptPool[obj]=nil end
	end
	return list
end
function QuestMetadata.selectGiver(givers,level,sea,origin,recommended)
	local best,bestLevel,bestDist=nil,-math.huge,math.huge
	if level then
		for _,g in ipairs(givers) do
			if not g.Generic then
				local minimum=g.MinLevel
				local matchesRoute=false
				for _,row in ipairs(recommended) do
					if QuestMetadata.sameName(g.Target,row.enemy) then matchesRoute=true;minimum=minimum or row.level;break end
				end
				if (#recommended==0 or matchesRoute) and minimum and level>=minimum and (not g.MaxLevel or level<=g.MaxLevel) and (not g.Sea or g.Sea==sea) then
					local distance=(g.Position-origin).Magnitude
					if minimum>bestLevel or (minimum==bestLevel and distance<bestDist) then best,bestLevel,bestDist=g,minimum,distance end
				end
			end
		end
	end
	if best then return best end
	-- Fallback: chọn NPC giao nhiệm vụ gần nhất đủ điều kiện cấp (hoặc không ghi giới hạn cấp)
	local fallback,fallbackDist=nil,math.huge
	for _,g in ipairs(givers) do
		local okLevel=(not level) or ((not g.MinLevel or level>=g.MinLevel) and (not g.MaxLevel or level<=g.MaxLevel))
		local okSea=(not sea) or (not g.Sea or g.Sea==sea)
		if okLevel and okSea then
			local distance=(g.Position-origin).Magnitude
			if distance<fallbackDist then fallback,fallbackDist=g,distance end
		end
	end
	return fallback
end
function FarmRuntime.routeText(sea,level,route)
	local names={};for _,row in ipairs(route) do table.insert(names,row.enemy) end
	local prefix=string.format("Sea %s | Lv.%s",tostring(sea or "?"),tostring(level or "?"))
	return prefix..(#names>0 and (" | Đề xuất: "..table.concat(names," / ")) or " | Chưa có tuyến xác nhận")
end
function FarmRuntime.requestQuest(char,hum,root,level,sea,route)
	local now=os.clock()
	if now-lastQuestTryTime<FARM_CONFIG.QUEST_RETRY_COOLDOWN then return false end
	lastQuestTryTime=now
	local offers=QuestMetadata.collectGivers()
	local giver=QuestMetadata.selectGiver(offers,level,sea,root.Position,route)
	if not giver then
		return false
	end
	Activity.reserveFarm(1)
	FarmRuntime.pending={giver=giver,character=char,started=now,stage="approach"}
	return true
end
function FarmRuntime.stepPending(char,hum,root,snapshot)
	local pending=FarmRuntime.pending
	if not pending then return false end
	if pending.character~=char then FarmRuntime.pending=nil;return false end
	if snapshot.active and snapshot.target then
		local same=pending.giver.Generic or QuestMetadata.sameName(snapshot.target,pending.giver.Target)
		FarmRuntime.pending=nil
		if not same then
			FarmRuntime.blockedQuest=QuestMetadata.normalizeName(snapshot.target)
			FarmRuntime.status("NPC trả quest khác: "..snapshot.target.."; không đánh sai")
			return true
		end
		FarmRuntime.status("Đã nhận nhiệm vụ: "..snapshot.target)
		return false
	end
	local now=os.clock();local giver=pending.giver;local prompt=giver.Prompt
	if pending.stage=="confirm" then
		if now - pending.confirmAt >= 6 then
			FarmRuntime.pending=nil
			lastQuestTryTime=now
			FarmRuntime.status("Chưa thấy quest "..giver.Target.." sau tương tác. Kiểm tra hộp thoại NPC.")
		else
			Activity.reserveFarm(0.65)
			FarmRuntime.status("Chờ game xác nhận: "..giver.Target)
		end
		return true
	end
	if not prompt:IsDescendantOf(workspace) or not prompt.Enabled or now-pending.started>12 then
		FarmRuntime.pending=nil;lastQuestTryTime=now
		FarmRuntime.status("Không tiếp cận được NPC hoặc prompt đã đóng");return true
	end
	Activity.reserveFarm(0.65)
	local p=QuestMetadata.promptPosition(prompt)
	if not p then FarmRuntime.pending=nil;return true end
	local distToNpc=(p-root.Position).Magnitude
	if distToNpc>prompt.MaxActivationDistance then
		if distToNpc>10 then
			moveCharacterTo(char,root,CFrame.lookAt(p+Vector3.new(0,2,3),p))
		elseif not pending.moveAt or now-pending.moveAt>0.6 then
			hum:MoveTo(p);pending.moveAt=now
		end
		FarmRuntime.status("Di chuyển tới NPC nhiệm vụ: "..giver.Target);return true
	end
	if prompt.HoldDuration>10 then FarmRuntime.pending=nil;FarmRuntime.status("Prompt yêu cầu giữ quá lâu; chưa nhận");return true end
	local duration=math.max(prompt.HoldDuration,0)+0.05
	Activity.reserveFarm(duration+0.65)
	pending.holding=true
	local began,why=pcall(function() prompt:InputHoldBegin() end)
	if not began then
		pending.holding=false
		FarmRuntime.pending=nil
		FarmRuntime.status("Lỗi tương tác NPC: "..tostring(why))
		return true
	end
	task.wait(duration)
	if not pending.holding then return true end
	pending.holding=false
	pcall(function() prompt:InputHoldEnd() end)
	if pending~=FarmRuntime.pending then return true end
	pending.stage="confirm"
	pending.confirmAt=os.clock()
	QuestMetadata.lastGuiScan=-math.huge
	if isAlive and state.autoFarmEnabled and FarmRuntime.pending==pending then FarmRuntime.status("Đã thử tương tác; chờ game ghi nhận nhiệm vụ") end
	return true
end

local function stepAutoFarm()
	if not isAlive or not state.autoFarmEnabled then return end
	local char,hum,root=getCharacterParts()
	if not char or not hum or not root or hum.Health<=0 then FarmRuntime.reset();FarmRuntime.status("Chờ nhân vật...");return end
	if hum.Sit then hum.Sit=false end
	if Activity.bountyBusy then FarmRuntime.status("Chờ Auto Bounty");return end
	if ChestTracker.pending then FarmRuntime.status("Đang kiểm tra kết quả nhặt rương");return end
	if state.flyEnabled or Activity.fruitBusy() then FarmRuntime.status("Auto Farm đang chờ Fly hoặc TP trái kết thúc");return end
	local level,sea=QuestMetadata.level(),QuestMetadata.sea()
	local route=QuestMetadata.recommend(sea,level)
	if uiRefs.farmQuestLabel then uiRefs.farmQuestLabel.Text=FarmRuntime.routeText(sea,level,route) end
	local wanted=nil
	local hasStrictQuest=false
	if state.autoQuestEnabled then
		local snapshot=QuestMetadata.snapshot()
		if FarmRuntime.stepPending(char,hum,root,snapshot) then return end
		if snapshot.ambiguous then FarmRuntime.target=nil;FarmRuntime.status("Có nhiều mục tiêu nhiệm vụ. Chờ một mục tiêu rõ ràng.");return end
		if snapshot.complete then
			FarmRuntime.target=nil;FarmRuntime.blockedQuest=nil;FarmRuntime.questKey=nil
			lastQuestTryTime=-math.huge
			FarmRuntime.status("Xong nhiệm vụ; đang nhận nhiệm vụ tiếp theo...")
			return
		end
		if not snapshot.active or not snapshot.target then
			if not snapshot.active then
				FarmRuntime.blockedQuest=nil
				FarmRuntime.questKey=nil
				if FarmRuntime.requestQuest(char,hum,root,level,sea,route) then
					FarmRuntime.target=nil
					FarmRuntime.status("Đang đi nhận nhiệm vụ phù hợp...")
					return
				end
			end
			if #route>0 then wanted=route[1].enemy end
		else
			hasStrictQuest=true
			wanted=snapshot.target
			local key=QuestMetadata.normalizeName(wanted)
			if FarmRuntime.blockedQuest==key then FarmRuntime.status("Quest do NPC trả không đúng đề xuất; kiểm tra quest thủ công");return end
			FarmRuntime.blockedQuest=nil
			if key~=FarmRuntime.questKey then FarmRuntime.target=nil;FarmRuntime.questKey=key end
			if uiRefs.farmQuestLabel then
				uiRefs.farmQuestLabel.Text=string.format("Sea %s | Lv.%s | Quest: %s%s",tostring(sea or "?"),tostring(level or "?"),wanted,snapshot.progress and (" "..snapshot.progress.."/"..snapshot.total) or "")
			end
		end
	end
	-- Khi đang có nhiệm vụ, CHỈ đánh đúng quái của nhiệm vụ (không đánh nhầm quái khác).
	local target=FarmRuntime.pickEnemy(root,wanted)
	if not target and not hasStrictQuest and wanted then
		target=FarmRuntime.pickEnemy(root,nil)
	end
	if not target then FarmRuntime.status(wanted and ("Đang chờ quái đúng nhiệm vụ: "..wanted) or "Không thấy quái");return end
	if not FarmRuntime.validEnemy(target) then FarmRuntime.target=nil;FarmRuntime.status("Mục tiêu không phải quái xác nhận");return end
	local tool,modeLabel=FarmRuntime.equip(char,hum,target)
	if not tool then FarmRuntime.status(modeLabel or "Chọn vũ khí trong mục Auto Farm; chưa có Tool phù hợp");return end
	local now=os.clock()
	if FarmRuntime.lastHp and target.Humanoid.Health<FarmRuntime.lastHp then FarmRuntime.progressAt=now end
	FarmRuntime.lastHp=target.Humanoid.Health
	if now-FarmRuntime.progressAt>10 then
		FarmRuntime.retry[target.Model]=now+12;FarmRuntime.target=nil
		FarmRuntime.status("Không thấy máu quái giảm; tạm bỏ qua và thử mục tiêu khác")
		return
	end
	-- Gom quái quanh mục tiêu chính, giữ tầm an toàn và tự động đánh.
	Activity.reserveFarm(0.65)
	FarmRuntime.bringMobs(target, wanted, now)
	local targetPos=target.Root.Position
	local range=QuestMetadata.number(tool,{"AttackRange","Range"}) or 14
	range=math.clamp(range,5,30)
	local side=math.max(1.5,math.min(3,range*0.35))
	local maxSafeHeight=math.max(1.5,math.sqrt(math.max(1,(range-0.75)^2-side^2)))
	local height=math.min(state.farmHeight,maxSafeHeight)
	local standPos=targetPos+Vector3.new(0,height,side)
	local toward=Vector3.new(targetPos.X,standPos.Y,targetPos.Z)
	local lookDelta=toward-standPos
	local lookDir=lookDelta.Magnitude>0.01 and lookDelta.Unit or Vector3.new(0,0,-1)
	if (root.Position-standPos).Magnitude>1.2 or root.CFrame.LookVector:Dot(lookDir)<0.85 then
		moveCharacterTo(char,root,CFrame.lookAt(standPos,standPos+lookDir))
	end
	if not FarmRuntime.validEnemy(target) then
		FarmRuntime.target=nil;FarmRuntime.status("Mục tiêu đã bị hạ hoặc không hợp lệ");return
	end
	if (root.Position-target.Root.Position).Magnitude>range+1.5 then FarmRuntime.status("Đang áp sát giữ tầm đánh...");return end
	if tool.Parent~=char then FarmRuntime.status("Tool chưa equip được: "..tool.Name);return end
	if not tool.Enabled then FarmRuntime.status("Tool chưa sẵn sàng: "..tool.Name);return end
	if now-lastFarmAttackTime>=FARM_CONFIG.ATTACK_COOLDOWN then
		lastFarmAttackTime=now
		local ok=pcall(function() tool:Activate() end)
		FarmRuntime.lastActivate=ok and "Đã gọi Activate" or "Activate lỗi"
	end
	FarmRuntime.status(string.format("%s | %s | HP %.0f/%.0f",modeLabel or FarmRuntime.lastActivate or "Chờ đánh",target.Model.Name,target.Humanoid.Health,target.Humanoid.MaxHealth))
end

-- Auto Bounty: vòng PvP tách khỏi bộ chọn quái, chỉ dùng di chuyển và Tool thông thường.
local Bounty = {
	range=150, nearestFirst=false, target=nil, lastSearch=-math.huge,
	excluded=setmetatable({}, {__mode="k"}), nextSwing=0, moveAt=0,
	weaponName=nil, startScore=nil, scoreKey=nil, lastScoreAt=-math.huge
}
function Bounty.status(text)
	if uiRefs.bountyStatus then uiRefs.bountyStatus.Text=text end
end
function Bounty.score(plr)
	local stats=plr:FindFirstChild("leaderstats")
	local data=plr:FindFirstChild("Data")
	local marine=plr.Team and plr.Team.Name=="Marines"
	for _,key in ipairs({"Bounty/Honor","Bounty / Honor",marine and "Honor" or "Bounty",marine and "Bounty" or "Honor"}) do
		for _,container in pairs({stats,data,plr}) do
			local amount=QuestMetadata.value(container,key)
			if typeof(amount)=="number" and amount>=0 and amount<math.huge then return amount,key end
		end
	end
	return nil,nil
end
function Bounty.scoreLabel(now)
	if now-Bounty.lastScoreAt<1 then return end
	Bounty.lastScoreAt=now
	local score,key=Bounty.score(player)
	if not uiRefs.bountyPoints then return end
	if not score then
		uiRefs.bountyPoints.Text="Chưa đọc được Bounty / Honor"
		return
	end
	if Bounty.startScore==nil or Bounty.scoreKey~=key or Bounty.team~=player.Team then
		Bounty.startScore=score
		Bounty.scoreKey=key
		Bounty.team=player.Team
	end
	uiRefs.bountyPoints.Text=string.format("%s %.0f  •  Phiên %+.0f",key,score,score-Bounty.startScore)
end
function Bounty.blocked(plr,char)
	if char:FindFirstChildOfClass("ForceField") then return true end
	for _,obj in ipairs({plr,char}) do
		for _,name in ipairs({"SafeZone","InSafeZone","PvPDisabled","PvpDisabled","Invulnerable"}) do
			if QuestMetadata.value(obj,name)==true then return true end
		end
		for _,name in ipairs({"PvPEnabled","PvpEnabled","CanPvP"}) do
			if QuestMetadata.value(obj,name)==false then return true end
		end
	end
	return false
end
function Bounty.inspect(plr,origin,now)
	if not plr or plr==player or plr.Parent~=Players or (Bounty.excluded[plr] or 0)>now then return nil end
	if player.Team and plr.Team==player.Team and not player.Neutral and not plr.Neutral then return nil end
	local char=plr.Character
	if not char or not char:IsDescendantOf(workspace) or Players:GetPlayerFromCharacter(char)~=plr then return nil end
	local root=char:FindFirstChild("HumanoidRootPart")
	local hum=char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health<=0 then return nil end
	local dist=(root.Position-origin).Magnitude
	if dist>Bounty.range or Bounty.blocked(plr,char) then return nil end
	return {player=plr,char=char,hum=hum,root=root,dist=dist,score=Bounty.score(plr)}
end
function Bounty.choose(origin,now)
	local best
	local count,allies=0,0
	for _,plr in ipairs(Players:GetPlayers()) do
		if plr~=player then
			count=count+1
			if player.Team and plr.Team==player.Team and not player.Neutral and not plr.Neutral then allies=allies+1 end
		end
		local entry=Bounty.inspect(plr,origin,now)
		if entry then
			local priority=Bounty.nearestFirst and 0 or (entry.score or -1)
			entry.priority=priority
			if not best or priority>best.priority or (priority==best.priority and entry.dist<best.dist) then best=entry end
		end
	end
	return best,count,allies
end
function Bounty.stopMove()
	local mover=Bounty.mover
	Bounty.mover=nil
	if mover and mover.Parent and mover.Parent==player.Character and mover.Health>0 then
		pcall(function() mover:Move(Vector3.zero,false) end)
	end
end
function Bounty.release(seconds)
	local target=Bounty.target
	if target and seconds and seconds>0 then Bounty.excluded[target.player]=os.clock()+seconds end
	Bounty.stopMove()
	Bounty.target=nil
	Bounty.moveAt=0
	Bounty.lastSearch=-math.huge
	Activity.bountyBusy=false
end
function Bounty.setEnabled(enabled)
	state.autoBountyEnabled=enabled
	Bounty.release()
	if enabled then
		table.clear(Bounty.excluded)
		Bounty.startScore=nil
		Bounty.lastScoreAt=-math.huge
		Bounty.status("Đang tìm đối thủ khác đội...")
	else
		Bounty.status("Auto Bounty đã tắt")
	end
	if uiRefs.bountyCheck then uiRefs.bountyCheck.Set(enabled) end
	syncMiniIndicator()
end
function Bounty.pickTool(char,hum)
	local current=char:FindFirstChildOfClass("Tool")
	local function matches(tool)
		if not tool or not tool:IsA("Tool") then return false end
		if Bounty.weaponName then return tool.Name==Bounty.weaponName end
		return FarmRuntime.isWeapon(tool)
	end
	if matches(current) then return current end
	local pack=player:FindFirstChildOfClass("Backpack")
	if pack then
		for _,tool in ipairs(pack:GetChildren()) do
			if matches(tool) then
				hum:EquipTool(tool)
				return tool
			end
		end
		if not Bounty.weaponName and not current then
			for _,tool in ipairs(pack:GetChildren()) do
				if tool:IsA("Tool") and not FruitTracker.nameMatches(tool) then
					hum:EquipTool(tool)
					return tool
				end
			end
		end
	end
	if not Bounty.weaponName and current and current:IsA("Tool") then return current end
	return nil
end
function Bounty.step()
	if not state.autoBountyEnabled or not isAlive then return end
	local now=os.clock()
	Bounty.scoreLabel(now)
	local char,hum,root=getCharacterParts()
	if not char or not hum or hum.Health<=0 or not root then
		Bounty.release()
		Bounty.status("Chờ hồi sinh")
		return
	end
	if hum.Sit then hum.Sit=false end
	if Bounty.blocked(player,char) then
		Bounty.release()
		Bounty.status("Đang được bảo vệ hoặc PvP đã tắt")
		return
	end
	if state.flyEnabled or Activity.fruitBusy() or ChestTracker.pending or FarmRuntime.pending then
		Bounty.release()
		Bounty.status("Chờ Fly, TP trái, rương hoặc nhận nhiệm vụ")
		return
	end
	local target=Bounty.target
	local entry
	if target then
		entry=Bounty.inspect(target.player,root.Position,now)
		if not entry or entry.char~=target.char then
			Bounty.release(30)
			Bounty.status("Đã mất mục tiêu, đang tìm đối thủ khác")
			return
		end
	else
		if now-Bounty.lastSearch<0.65 then return end
		Bounty.lastSearch=now
		local count,allies
		entry,count,allies=Bounty.choose(root.Position,now)
		if not entry then
			if count==0 then
				Bounty.status("Chưa có người chơi khác trên máy chủ")
			elseif count==allies then
				Bounty.status("Tất cả người chơi khác đều cùng đội")
			else
				Bounty.status(string.format("Có %d người khác đội, chưa ai đủ điều kiện trong %d studs",count-allies,Bounty.range))
			end
			return
		end
		target={player=entry.player,char=entry.char,hp=entry.hum.Health,best=entry.dist,progress=now}
		Bounty.target=target
	end
	local tool=Bounty.pickTool(char,hum)
	if not tool then
		Bounty.release()
		Bounty.lastSearch=now
		Bounty.status("Chọn vũ khí PvP có trong túi đồ")
		return
	end
	if not state.autoBountyEnabled or Bounty.target~=target or player.Character~=char then return end
	if not Activity.bountyBusy then
		FarmRuntime.target=nil
		FarmRuntime.lastHp=nil
		FarmRuntime.lastActivate=nil
		Activity.farmUntil=0
	end
	Activity.bountyBusy=true
	if entry.dist<target.best-1 or entry.hum.Health<target.hp then
		target.progress=now
		target.best=math.min(target.best,entry.dist)
	end
	target.hp=entry.hum.Health
	if now-target.progress>10 then
		Bounty.release(25)
		Bounty.status("Không tiến gần hoặc HP không giảm. Bỏ qua 25 giây.")
		return
	end
	local attackRange=math.clamp(QuestMetadata.number(tool,{"AttackRange","Range"}) or 10,5,20)
	local label=string.format("%s • %.0f studs • HP %.0f",entry.player.DisplayName or entry.player.Name,entry.dist,entry.hum.Health)
	if entry.dist>attackRange then
		if fruitRemote and now>=Bounty.moveAt then
			local offset=math.max(3,math.min(6,attackRange*0.6))
			local approachPos=entry.root.Position+Vector3.new(0,2,offset)
			local lookTarget=Vector3.new(entry.root.Position.X,approachPos.Y,entry.root.Position.Z)
			moveCharacterTo(char,root,CFrame.lookAt(approachPos,lookTarget))
			Bounty.moveAt=now+0.25
		elseif now>=Bounty.moveAt then
			Bounty.mover=hum
			hum:MoveTo(entry.root.Position)
			Bounty.moveAt=now+0.4
		end
		Bounty.status("Đang tiếp cận "..label)
		return
	end
	Bounty.stopMove()
	local facePos=Vector3.new(entry.root.Position.X,root.Position.Y,entry.root.Position.Z)
	if (facePos-root.Position).Magnitude>0.1 then
		local faceCF=CFrame.lookAt(root.Position,facePos)
		if root.CFrame.LookVector:Dot(faceCF.LookVector)<0.85 then
			moveCharacterTo(char,root,faceCF)
		end
	end
	if now<Bounty.nextSwing then return end
	if not tool.Enabled or tool.Parent~=char or (tool.RequiresHandle and not tool:FindFirstChild("Handle")) then
		Bounty.status("Vũ khí chưa sẵn sàng • "..label)
		return
	end
	local fresh=Bounty.inspect(target.player,root.Position,os.clock())
	if not fresh or fresh.char~=target.char or Bounty.blocked(player,char) then
		Bounty.release()
		return
	end
	if fresh.dist>attackRange then
		Bounty.mover=hum
		hum:MoveTo(fresh.root.Position)
		Bounty.moveAt=now+0.4
		Bounty.status("Đang tiếp cận "..label)
		return
	end
	Bounty.nextSwing=now+0.45
	tool:Activate()
	Bounty.status("Đang đánh bằng "..tool.Name.." • "..label)
end
-- END AUTO BOUNTY

-- CHẨN ĐOÁN CỤC BỘ: chỉ quét trạng thái hiển thị, đối tượng lân cận; không ghi dữ liệu ra ngoài.
local Diagnostic = {}
function Diagnostic.dist(part,root)
	if not part or not root then return math.huge end
	return (part.Position-root.Position).Magnitude
end
function Diagnostic.appendNear(list,entry,limit)
	table.insert(list,entry)
	table.sort(list,function(a,b) return a.distance<b.distance end)
	if #list>limit then table.remove(list) end
end
function Diagnostic.safeQuestLabel(obj)
	local node=obj
	while node and node~=playerGui do
		local name=string.lower(node.Name)
		if name:find("chat",1,true) or name:find("playerlist",1,true) or name:find("leaderboard",1,true) then return false end
		node=node.Parent
	end
	return true
end
function Diagnostic.quest()
	QuestMetadata.lastGuiScan=-math.huge
	local q=QuestMetadata.snapshot()
	local sea,level=QuestMetadata.sea(),QuestMetadata.level()
	local route=QuestMetadata.recommend(sea,level)
	local lines={"QUEST", FarmRuntime.routeText(sea,level,route), "Nguồn: "..tostring(q.source), "Active: "..tostring(q.active).." | Target: "..tostring(q.target), "Tiến độ: "..tostring(q.progress or "?").."/"..tostring(q.total or "?"), "Farm: "..tostring(FarmRuntime.lastStatus or "chưa chạy")}
	local visibleCount=0
	for _,obj in ipairs(playerGui:GetDescendants()) do
		if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and QuestMetadata.visibleGui(obj) and Diagnostic.safeQuestLabel(obj) then
			local t=string.lower(obj.Text or "")
			-- Chỉ giữ dòng mục tiêu/progress, không đọc chat hoặc thông tin người chơi.
			if t:match("^%s*defeat%s+%d+") or t:match("^%s*kill%s+%d+") or t:match("^%s*%d+%s*/%s*%d+%s*$") or t:match("^%s*đánh bại%s+%d+") then
				visibleCount=visibleCount+1
				if visibleCount<=4 then table.insert(lines,"UI: "..string.sub(obj.Text,1,100).." | Panel: "..tostring(QuestMetadata.questPanel(obj) and QuestMetadata.questPanel(obj).Name or "chưa nhận diện")) end
			end
		end
	end
	if visibleCount==0 then table.insert(lines,"Không có dòng nhiệm vụ/progress hiển thị.") end
	local _,_,root=getCharacterParts()
	if root then
		local nearPrompt,nearClick=0,0
		for _,obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("ProximityPrompt") or obj:IsA("ClickDetector") then
				local parent=obj.Parent
				local pos=obj:IsA("ProximityPrompt") and QuestMetadata.promptPosition(obj) or getItemPosition(parent)
				if pos and (pos-root.Position).Magnitude<=35 then
					if obj:IsA("ProximityPrompt") then nearPrompt=nearPrompt+1 else nearClick=nearClick+1 end
				end
			end
		end
		table.insert(lines,string.format("Trong 35 studs: %d Prompt / %d ClickDetector",nearPrompt,nearClick))
	end
	local givers=QuestMetadata.collectGivers()
	table.insert(lines,"Prompt có mục tiêu xác nhận: "..#givers)
	return table.concat(lines,"\n")
end
function Diagnostic.enemies()
	local _,_,root=getCharacterParts()
	if not root then return "Nhân vật chưa sẵn sàng" end
	local q=QuestMetadata.snapshot()
	local list,seen={},{}
	local excluded=0
	local function add(obj)
		if not obj or seen[obj] or not obj:IsA("Model") then return end
		seen[obj]=true
		local humanoid=obj:FindFirstChildOfClass("Humanoid")
		local part=obj:FindFirstChild("HumanoidRootPart") or obj.PrimaryPart
		if not humanoid or not part or not part:IsA("BasePart") then return end
		local dist=Diagnostic.dist(part,root)
		if dist>120 then return end
		if FarmRuntime.playerLinked(obj) then excluded=excluded+1;return end
		local ok,reason=FarmRuntime.enemyIdentity(obj)
		local matched=q.target and QuestMetadata.enemyMatches(obj,q.target)
		Diagnostic.appendNear(list,{distance=dist,name=obj.Name,reason=ok and "Quái" or reason,matched=matched,hp=humanoid.Health},6)
	end
	for _,name in ipairs({"Enemies","NPCs","Monsters","Mobs"}) do
		local f=workspace:FindFirstChild(name)
		if f then for _,obj in ipairs(f:GetDescendants()) do if obj:IsA("Model") then add(obj) end end end
	end
	for _,obj in ipairs(CollectionService:GetTagged(FARM_CONFIG.ENEMY_TAG)) do add(obj) end
	local lines={"QUÁI TRONG 120 STUDS", "Quest target: "..tostring(q.target),"Player đã loại: "..excluded,"Farm: "..tostring(FarmRuntime.lastStatus or "chưa chạy")}
	for _,item in ipairs(list) do
		table.insert(lines,string.format("%s %.0f studs HP %.0f | %s %s",item.name,item.distance,item.hp,item.reason,item.matched and "[khớp]" or "[không khớp]"))
	end
	if #list==0 then table.insert(lines,"Không có model quái/NPC quan sát được trong vùng.") end
	return table.concat(lines,"\n")
end
function Diagnostic.chests()
	local _,_,root=getCharacterParts()
	if not root then return "Nhân vật chưa sẵn sàng" end
	local approved,rejected=ChestTracker.collect()
	local near,seen={},{}
	local function add(item)
		if not item or seen[item] or not item:IsDescendantOf(workspace) or FarmRuntime.playerLinked(item) then return end
		if not (item:IsA("Model") or item:IsA("BasePart")) then return end
		local part=ChestTracker.touchPart(item) or getWorldPart(item)
		local dist=Diagnostic.dist(part,root)
		if dist>40 then return end
		seen[item]=true
		local verified,reason=ChestTracker.moneyEvidence(item)
		Diagnostic.appendNear(near,{distance=dist,name=item.Name,kind=ChestTracker.kind(item),touch=ChestTracker.touchPart(item)~=nil,reason=verified and ("Đủ: "..verified) or reason,parent=item.Parent and item.Parent.Name or "?"},6)
	end
	for item in pairs(ChestTracker.pool) do add(item) end
	for _,entry in ipairs(approved) do add(entry.Item) end
	-- Nếu tên khác Chest, chỉ báo vài vật chạm được sát nhân vật; KHÔNG ESP hoặc dịch chuyển chúng.
	if #near<4 then
		local ok,parts=pcall(function()
			local params=OverlapParams.new();params.MaxParts=80;params.FilterType=Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances=player.Character and {player.Character} or {}
			return workspace:GetPartBoundsInRadius(root.Position,12,params)
		end)
		if ok then for _,part in ipairs(parts) do if part.CanTouch and part:FindFirstChildOfClass("TouchTransmitter") then add(part) end end end
	end
	local lines={"RƯƠNG GẦN (40 STUDS)","Đủ dữ liệu trên client: "..#approved.." | Bỏ qua: "..rejected,"Auto Chest: "..tostring(ChestTracker.lastStatus or "chưa chạy")}
	for _,c in ipairs(near) do
		table.insert(lines,string.format("%s [%.0f studs] | cha: %s\nLoại: %s; touch: %s; %s",c.name,c.distance,c.parent,c.kind~="" and c.kind or "?",tostring(c.touch),c.reason or "Chưa xác nhận"))
	end
	if #near==0 then table.insert(lines,"Không thấy ứng viên; đứng sát rương tiền thật rồi quét lại.") end
	return table.concat(lines,"\n")
end

-- ==========================================
-- ĐỒNG BỘ KHI HỒI SINH
-- ==========================================
if player.Character then
	local _, humanoid = getCharacterParts(player.Character)
	bindHumanoid(humanoid)
end

trackConn(player.CharacterAdded:Connect(function(char)
	if not isAlive then
		return
	end
	stopFly()
	Bounty.release()
	if not state.keepOnRespawn then Bounty.setEnabled(false) end
	FarmRuntime.reset()
	table.clear(noclipCachedParts)

	local humanoid = char:WaitForChild("Humanoid", 10)
	char:WaitForChild("HumanoidRootPart", 10)

	if not humanoid then
		return
	end

	if state.keepOnRespawn then
		bindHumanoid(humanoid)
		applyGravity()
		if state.flyEnabled then
			task.defer(startFly)
		end
		if state.noclipEnabled then
			startNoclip()
		end
	else
		state.speedEnabled = false
		state.jumpEnabled = false
		state.infJumpEnabled = false
		state.flyEnabled = false
		state.noclipEnabled = false
		state.dashEnabled = false
		state.noEnergyEnabled = false
		state.autoFarmEnabled = false
		state.autoChestEnabled = false
		ChestTracker.cancelPending()
		if uiRefs.autoChestCheckbox then uiRefs.autoChestCheckbox.Set(false) end
		state.gravityEnabled = false
		syncDashButton()
		applyNoEnergy()

		stopFly()
		stopNoclip()
		applyGravity()
		if walkSpeedConn then walkSpeedConn:Disconnect(); walkSpeedConn = nil end
		if jumpPowerConn then jumpPowerConn:Disconnect(); jumpPowerConn = nil end

		if uiRefs.speedCheckbox then uiRefs.speedCheckbox.Set(false) end
		if uiRefs.jumpCheckbox then uiRefs.jumpCheckbox.Set(false) end
		if uiRefs.infJumpCheckbox then uiRefs.infJumpCheckbox.Set(false) end
		if uiRefs.flyCheckbox then uiRefs.flyCheckbox.Set(false) end
		if uiRefs.noclipCheckbox then uiRefs.noclipCheckbox.Set(false) end
		if uiRefs.dashCheckbox then uiRefs.dashCheckbox.Set(false) end
		if uiRefs.noEnergyCheckbox then uiRefs.noEnergyCheckbox.Set(false) end
		if uiRefs.autoFarmCheckbox then uiRefs.autoFarmCheckbox.Set(false) end
		if uiRefs.farmStatusLabel then uiRefs.farmStatusLabel.Text = "Cày Level: Đang tắt" end
		if uiRefs.gravityCheckbox then uiRefs.gravityCheckbox.Set(false) end
		syncMiniIndicator()
	end
end))

-- ==========================================
-- BẢNG MÀU TỐI GIẢN
-- ==========================================
local THEME = {
	Bg = Color3.fromRGB(20, 22, 26),
	Header = Color3.fromRGB(25, 28, 34),
	Surface = Color3.fromRGB(32, 36, 44),
	SurfaceHover = Color3.fromRGB(40, 45, 55),
	Line = Color3.fromRGB(46, 51, 62),
	Accent = Color3.fromRGB(72, 132, 244),
	Danger = Color3.fromRGB(214, 84, 84),
	Text = Color3.fromRGB(236, 239, 244),
	TextMuted = Color3.fromRGB(142, 150, 166),
}

uiRefs.accentColor = THEME.Accent
uiRefs.mutedColor = THEME.TextMuted

local MENU_WIDTH = 286
local MENU_HEIGHT = 292

-- ==========================================
-- HÀM DỰNG COMPONENT UI
-- ==========================================
local function addCorner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent, color, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function createCheckbox(parent, labelText, initialValue, layoutOrder, onChanged)
	local checked = initialValue == true

	local row = Instance.new("TextButton")
	row.Name = "CheckboxRow"
	row.Size = UDim2.new(1, 0, 0, 28)
	row.BackgroundColor3 = THEME.Surface
	row.BackgroundTransparency = 1
	row.BorderSizePixel = 0
	row.Text = ""
	row.AutoButtonColor = false
	row.LayoutOrder = layoutOrder or 1
	row.Parent = parent
	addCorner(row, 6)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -28, 1, 0)
	label.Position = UDim2.new(0, 6, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = THEME.Text
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local box = Instance.new("Frame")
	box.Size = UDim2.new(0, 16, 0, 16)
	box.Position = UDim2.new(1, -22, 0.5, -8)
	box.BackgroundColor3 = checked and THEME.Accent or THEME.Surface
	box.BorderSizePixel = 0
	box.Parent = row
	addCorner(box, 4)
	local boxStroke = addStroke(box, checked and THEME.Accent or THEME.Line, 1)

	local checkMark = Instance.new("TextLabel")
	checkMark.Size = UDim2.new(1, 0, 1, 0)
	checkMark.BackgroundTransparency = 1
	checkMark.Text = "✓"
	checkMark.TextColor3 = Color3.fromRGB(255, 255, 255)
	checkMark.Font = Enum.Font.GothamBold
	checkMark.TextSize = 11
	checkMark.Visible = checked
	checkMark.Parent = box

	local function setChecked(val, fireCallback)
		checked = val == true
		box.BackgroundColor3 = checked and THEME.Accent or THEME.Surface
		boxStroke.Color = checked and THEME.Accent or THEME.Line
		checkMark.Visible = checked
		if fireCallback and onChanged then
			onChanged(checked)
		end
	end

	row.MouseEnter:Connect(function()
		row.BackgroundTransparency = 0.5
	end)
	row.MouseLeave:Connect(function()
		row.BackgroundTransparency = 1
	end)
	row.Activated:Connect(function()
		setChecked(not checked, true)
	end)

	return {
		Row = row,
		Set = function(val)
			setChecked(val, false)
		end,
		Get = function()
			return checked
		end,
	}
end

local function createNumberRow(parent, labelText, initialValue, minVal, maxVal, step, layoutOrder, onChanged)
	local currentVal = initialValue

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 28)
	row.BackgroundTransparency = 1
	row.LayoutOrder = layoutOrder or 1
	row.Parent = parent

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -122, 1, 0)
	label.Position = UDim2.new(0, 6, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = THEME.TextMuted
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 26, 0, 24)
	minusBtn.Position = UDim2.new(1, -114, 0.5, -12)
	minusBtn.BackgroundColor3 = THEME.Surface
	minusBtn.BorderSizePixel = 0
	minusBtn.Text = "−"
	minusBtn.TextColor3 = THEME.Text
	minusBtn.Font = Enum.Font.GothamMedium
	minusBtn.TextSize = 14
	minusBtn.Parent = row
	addCorner(minusBtn, 5)
	addStroke(minusBtn, THEME.Line, 1)

	local inputBox = Instance.new("TextBox")
	inputBox.Size = UDim2.new(0, 48, 0, 24)
	inputBox.Position = UDim2.new(1, -82, 0.5, -12)
	inputBox.BackgroundColor3 = THEME.Surface
	inputBox.BorderSizePixel = 0
	inputBox.Text = tostring(math.floor(currentVal + 0.5))
	inputBox.TextColor3 = THEME.Text
	inputBox.Font = Enum.Font.GothamMedium
	inputBox.TextSize = 12
	inputBox.ClearTextOnFocus = false
	inputBox.Parent = row
	addCorner(inputBox, 5)
	addStroke(inputBox, THEME.Line, 1)

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 26, 0, 24)
	plusBtn.Position = UDim2.new(1, -28, 0.5, -12)
	plusBtn.BackgroundColor3 = THEME.Surface
	plusBtn.BorderSizePixel = 0
	plusBtn.Text = "+"
	plusBtn.TextColor3 = THEME.Text
	plusBtn.Font = Enum.Font.GothamMedium
	plusBtn.TextSize = 14
	plusBtn.Parent = row
	addCorner(plusBtn, 5)
	addStroke(plusBtn, THEME.Line, 1)

	local function setValue(val, fireCallback)
		currentVal = math.clamp(math.floor(val + 0.5), minVal, maxVal)
		inputBox.Text = tostring(currentVal)
		if fireCallback and onChanged then
			onChanged(currentVal)
		end
	end

	minusBtn.Activated:Connect(function()
		setValue(currentVal - step, true)
	end)

	plusBtn.Activated:Connect(function()
		setValue(currentVal + step, true)
	end)

	inputBox.FocusLost:Connect(function()
		local num = tonumber(inputBox.Text)
		if num then
			setValue(num, true)
		else
			inputBox.Text = tostring(currentVal)
		end
	end)

	return {
		Row = row,
		Set = function(val)
			setValue(val, false)
		end,
		Get = function()
			return currentVal
		end,
	}
end

local function createFlatButton(parent, text, layoutOrder, onClick, isDanger)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 26)
	btn.BackgroundColor3 = THEME.Surface
	btn.BorderSizePixel = 0
	btn.Text = text
	btn.TextColor3 = isDanger and THEME.Danger or THEME.TextMuted
	btn.Font = Enum.Font.GothamMedium
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.LayoutOrder = layoutOrder or 1
	btn.Parent = parent
	addCorner(btn, 6)
	addStroke(btn, isDanger and THEME.Danger or THEME.Line, 1)

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = THEME.SurfaceHover
		btn.TextColor3 = isDanger and Color3.fromRGB(255, 130, 130) or THEME.Text
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = THEME.Surface
		btn.TextColor3 = isDanger and THEME.Danger or THEME.TextMuted
	end)
	if onClick then
		btn.Activated:Connect(onClick)
	end
	return btn
end

local function createSectionDivider(parent, layoutOrder)
	local div = Instance.new("Frame")
	div.Size = UDim2.new(1, 0, 0, 1)
	div.BackgroundColor3 = THEME.Line
	div.BackgroundTransparency = 0.35
	div.BorderSizePixel = 0
	div.LayoutOrder = layoutOrder
	div.Parent = parent
	return div
end

local function createInfoLabel(parent, text, layoutOrder, height)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -6, 0, height or 18)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextColor3 = THEME.TextMuted
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 11
	lbl.TextWrapped = (height or 18) > 20
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.LayoutOrder = layoutOrder or 1
	lbl.Parent = parent
	return lbl
end

-- ==========================================
-- KHUNG GIAO DIỆN CHÍNH
-- ==========================================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CustomMenuUI"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT)
mainFrame.Position = UDim2.new(0.5, -MENU_WIDTH / 2, 0.5, -MENU_HEIGHT / 2)
mainFrame.BackgroundColor3 = THEME.Bg
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.ClipsDescendants = true
mainFrame.Parent = screenGui
addCorner(mainFrame, 8)
addStroke(mainFrame, THEME.Line, 1)

local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 32)
header.BackgroundColor3 = THEME.Header
header.BorderSizePixel = 0
header.Active = true
header.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -72, 1, 0)
titleLabel.Position = UDim2.new(0, 10, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Menu"
titleLabel.TextColor3 = THEME.Text
titleLabel.Font = Enum.Font.GothamMedium
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = header

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Name = "MinimizeButton"
minimizeBtn.Size = UDim2.new(0, 24, 0, 20)
minimizeBtn.Position = UDim2.new(1, -58, 0.5, -10)
minimizeBtn.BackgroundColor3 = THEME.Surface
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Text = "—"
minimizeBtn.TextColor3 = THEME.TextMuted
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 10
minimizeBtn.AutoButtonColor = false
minimizeBtn.Parent = header
addCorner(minimizeBtn, 5)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.Size = UDim2.new(0, 24, 0, 20)
closeBtn.Position = UDim2.new(1, -30, 0.5, -10)
closeBtn.BackgroundColor3 = THEME.Surface
closeBtn.BorderSizePixel = 0
closeBtn.Text = "×"
closeBtn.TextColor3 = THEME.TextMuted
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 13
closeBtn.AutoButtonColor = false
closeBtn.Parent = header
addCorner(closeBtn, 5)

minimizeBtn.MouseEnter:Connect(function()
	minimizeBtn.BackgroundColor3 = THEME.SurfaceHover
	minimizeBtn.TextColor3 = THEME.Text
end)
minimizeBtn.MouseLeave:Connect(function()
	minimizeBtn.BackgroundColor3 = THEME.Surface
	minimizeBtn.TextColor3 = THEME.TextMuted
end)

closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundColor3 = THEME.Danger
	closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
end)
closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundColor3 = THEME.Surface
	closeBtn.TextColor3 = THEME.TextMuted
end)

local topDivider = Instance.new("Frame")
topDivider.Size = UDim2.new(1, 0, 0, 1)
topDivider.Position = UDim2.new(0, 0, 0, 32)
topDivider.BackgroundColor3 = THEME.Line
topDivider.BorderSizePixel = 0
topDivider.Parent = mainFrame

local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Size = UDim2.new(1, 0, 0, 28)
tabBar.Position = UDim2.new(0, 0, 0, 33)
tabBar.BackgroundColor3 = THEME.Header
tabBar.BorderSizePixel = 0
tabBar.Parent = mainFrame

local tabBarLayout = Instance.new("UIListLayout")
tabBarLayout.FillDirection = Enum.FillDirection.Horizontal
tabBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabBarLayout.Parent = tabBar

local tabDivider = Instance.new("Frame")
tabDivider.Size = UDim2.new(1, 0, 0, 1)
tabDivider.Position = UDim2.new(0, 0, 0, 61)
tabDivider.BackgroundColor3 = THEME.Line
tabDivider.BorderSizePixel = 0
tabDivider.Parent = mainFrame

local pagesContainer = Instance.new("Frame")
pagesContainer.Name = "Pages"
pagesContainer.Size = UDim2.new(1, 0, 1, -62)
pagesContainer.Position = UDim2.new(0, 0, 0, 62)
pagesContainer.BackgroundTransparency = 1
pagesContainer.Parent = mainFrame

local tabs = {}

local function selectTab(tabId)
	state.activeTab = tabId
	for id, tab in pairs(tabs) do
		local isActive = (id == tabId)
		tab.Page.Visible = isActive
		tab.Button.TextColor3 = isActive and THEME.Text or THEME.TextMuted
		tab.Indicator.Visible = isActive
	end
end

local function createTab(id, title, order, totalTabs)
	local btn = Instance.new("TextButton")
	btn.Name = "Tab_" .. id
	btn.Size = UDim2.new(1 / totalTabs, 0, 1, 0)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Text = title
	btn.TextColor3 = THEME.TextMuted
	btn.Font = Enum.Font.GothamMedium
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.LayoutOrder = order
	btn.Parent = tabBar

	local indicator = Instance.new("Frame")
	indicator.Size = UDim2.new(0.7, 0, 0, 2)
	indicator.Position = UDim2.new(0.15, 0, 1, -2)
	indicator.BackgroundColor3 = THEME.Accent
	indicator.BorderSizePixel = 0
	indicator.Visible = false
	indicator.Parent = btn

	local page = Instance.new("ScrollingFrame")
	page.Name = "Page_" .. id
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.ScrollBarThickness = 3
	page.ScrollBarImageColor3 = THEME.Line
	page.ScrollingDirection = Enum.ScrollingDirection.Y
	page.Visible = false
	page.Parent = pagesContainer

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = page

	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 6)
	list.Parent = page

	tabs[id] = { Button = btn, Indicator = indicator, Page = page }
	btn.Activated:Connect(function()
		selectTab(id)
	end)

	return page
end

local movementPage = createTab("movement", "Di chuyển", 1, 5)
local itemsPage = createTab("items", "Vật phẩm", 2, 5)
local utilityPage = createTab("utility", "Tiện ích", 3, 5)
local settingsPage = createTab("settings", "Cài đặt", 4, 5)
local diagnosticsPage = createTab("diagnostics", "Chẩn đoán", 5, 5)

uiRefs.diagReport=createInfoLabel(diagnosticsPage,"Đứng gần NPC hoặc rương. Chọn nút quét, chụp ảnh kết quả.",5,250)
uiRefs.diagReport.TextYAlignment=Enum.TextYAlignment.Top
uiRefs.diagReport.TextTruncate=Enum.TextTruncate.None
uiRefs.diagReport.AutomaticSize=Enum.AutomaticSize.Y
uiRefs.diagReport.Size=UDim2.new(1,-6,0,0)
function Diagnostic.run(scanner)
	uiRefs.diagReport.Text="Đang quét dữ liệu client..."
	task.defer(function()
		if not isAlive then return end
		local ok,result=pcall(scanner)
		if isAlive then uiRefs.diagReport.Text=ok and result or ("Quét lỗi: "..tostring(result)) end
	end)
end
createFlatButton(diagnosticsPage,"Quét nhiệm vụ / NPC",1,function() Diagnostic.run(Diagnostic.quest) end)
createFlatButton(diagnosticsPage,"Quét quái lân cận",2,function() Diagnostic.run(Diagnostic.enemies) end)
createFlatButton(diagnosticsPage,"Quét rương gần nhân vật",3,function() Diagnostic.run(Diagnostic.chests) end)
createSectionDivider(diagnosticsPage,4)
createFlatButton(diagnosticsPage,"Tóm tắt cả hai lỗi",0,function()
	Diagnostic.run(function()
		local q=QuestMetadata.snapshot()
		local offers=QuestMetadata.collectGivers()
		local chests,rejected=ChestTracker.collect()
		local eligible=0
		for _,mob in ipairs(FarmRuntime.collectEnemies()) do
			if q.target and FarmRuntime.validEnemy(mob) and QuestMetadata.enemyMatches(mob.Model,q.target) then eligible=eligible+1 end
		end
		return table.concat({
			"Sea "..tostring(QuestMetadata.sea() or "?").." • Lv "..tostring(QuestMetadata.level() or "?"),
			"Quest: "..tostring(q.target or "chưa thấy").." | Prompt: "..#offers.." | Quái khớp: "..eligible,
			"Farm: "..tostring(FarmRuntime.lastStatus or "chưa chạy"),
			"Rương tiền: "..#chests.." | Bỏ qua: "..rejected.." | Đã ghi nhớ: "..#ChestTracker.samples,
			"Rương: "..tostring(ChestTracker.lastStatus or "chưa chạy"),
			"Lỗi Lua gần nhất: "..tostring(Activity.errors.bounty or Activity.errors.farm or Activity.errors.chest or "không có")
		},"\n")
	end)
end)

-- ==========================================
-- TAB 1: DI CHUYỂN
-- ==========================================
uiRefs.speedCheckbox = createCheckbox(movementPage, "Bật tăng tốc chạy", state.speedEnabled, 1, function(isOn)
	state.speedEnabled = isOn
	applySpeed()
	syncMiniIndicator()
end)

local speedNumberRow = createNumberRow(movementPage, "Tốc độ chạy", state.targetSpeed, MIN_SPEED, MAX_SPEED, STEP_SPEED, 2, function(val)
	state.targetSpeed = val
	if state.speedEnabled then
		applySpeed()
	end
end)

createSectionDivider(movementPage, 3)

uiRefs.jumpCheckbox = createCheckbox(movementPage, "Bật nhảy cao", state.jumpEnabled, 4, function(isOn)
	state.jumpEnabled = isOn
	applyJump()
	syncMiniIndicator()
end)

local jumpNumberRow = createNumberRow(movementPage, "Lực nhảy", state.targetJump, MIN_JUMP, MAX_JUMP, STEP_JUMP, 5, function(val)
	state.targetJump = val
	if state.jumpEnabled then
		applyJump()
	end
end)

uiRefs.infJumpCheckbox = createCheckbox(movementPage, "Nhảy vô hạn", state.infJumpEnabled, 6, function(isOn)
	state.infJumpEnabled = isOn
	syncMiniIndicator()
end)

createSectionDivider(movementPage, 7)

uiRefs.flyCheckbox = createCheckbox(movementPage, "Chế độ bay (Fly)", state.flyEnabled, 8, function(isOn)
	state.flyEnabled = isOn
	applyFly()
	syncMiniIndicator()
end)

local flySpeedRow = createNumberRow(movementPage, "Tốc độ bay", state.flySpeed, MIN_FLY_SPEED, MAX_FLY_SPEED, STEP_FLY_SPEED, 9, function(val)
	state.flySpeed = val
end)

uiRefs.noclipCheckbox = createCheckbox(movementPage, "Đi xuyên tường (Noclip)", state.noclipEnabled, 10, function(isOn)
	state.noclipEnabled = isOn
	applyNoclip()
	syncMiniIndicator()
end)

createSectionDivider(movementPage, 11)

uiRefs.dashCheckbox = createCheckbox(movementPage, "Lướt không tốn năng lượng", state.dashEnabled, 12, function(isOn)
	state.dashEnabled = isOn
	syncDashButton()
	syncMiniIndicator()
end)

local dashSpeedRow = createNumberRow(movementPage, "Tốc độ lướt", state.dashSpeed, MIN_DASH_SPEED, MAX_DASH_SPEED, STEP_DASH_SPEED, 13, function(val)
	state.dashSpeed = val
end)

uiRefs.noEnergyCheckbox = createCheckbox(movementPage, "Giữ đầy Năng lượng (Stamina)", state.noEnergyEnabled, 14, function(isOn)
	state.noEnergyEnabled = isOn
	applyNoEnergy()
	syncMiniIndicator()
end)

createSectionDivider(movementPage, 15)

uiRefs.gravityCheckbox = createCheckbox(movementPage, "Tùy chỉnh trọng lực", state.gravityEnabled, 16, function(isOn)
	state.gravityEnabled = isOn
	applyGravity()
	syncMiniIndicator()
end)

local gravityRow = createNumberRow(movementPage, "Trọng lực", state.targetGravity, MIN_GRAVITY, MAX_GRAVITY, STEP_GRAVITY, 17, function(val)
	state.targetGravity = val
	if state.gravityEnabled then
		applyGravity()
	end
end)

createSectionDivider(movementPage, 18)

createFlatButton(movementPage, "Đặt lại tất cả di chuyển", 19, function()
	state.speedEnabled = false
	state.targetSpeed = 50
	state.jumpEnabled = false
	state.targetJump = 100
	state.infJumpEnabled = false
	state.flyEnabled = false
	state.flySpeed = DEFAULT_FLY_SPEED
	state.noclipEnabled = false
	state.dashEnabled = false
	state.dashSpeed = DEFAULT_DASH_SPEED
	state.noEnergyEnabled = false
	state.gravityEnabled = false
	state.targetGravity = 75

	uiRefs.speedCheckbox.Set(false)
	speedNumberRow.Set(state.targetSpeed)
	uiRefs.jumpCheckbox.Set(false)
	jumpNumberRow.Set(state.targetJump)
	uiRefs.infJumpCheckbox.Set(false)
	uiRefs.flyCheckbox.Set(false)
	flySpeedRow.Set(state.flySpeed)
	uiRefs.noclipCheckbox.Set(false)
	uiRefs.dashCheckbox.Set(false)
	dashSpeedRow.Set(state.dashSpeed)
	uiRefs.noEnergyCheckbox.Set(false)
	uiRefs.gravityCheckbox.Set(false)
	gravityRow.Set(state.targetGravity)

	applySpeed()
	applyJump()
	applyFly()
	applyNoclip()
	syncDashButton()
	applyNoEnergy()
	applyGravity()
	syncMiniIndicator()
end)

-- ==========================================
-- TAB 2: VẬT PHẨM (TỰ ĐỘNG CHỌN SERVER HOẶC CLIENT)
-- ==========================================
local fruitStatusLabel = createInfoLabel(
	itemsPage,
	fruitRemote and "Trạng thái: Có remote của script" or "Client: không có remote của script",
	5,
	34
)
local fruitCountLabel = createInfoLabel(itemsPage, "Trái client thấy: 0", 6, 18)

local function teleportLocalToNearestFruit(isAuto)
	local char, humanoid, rootPart = getCharacterParts()
	if not char or not humanoid or not rootPart or humanoid.Health <= 0 then
		if not isAuto then
			fruitStatusLabel.Text = "Nhân vật chưa sẵn sàng"
		end
		return
	end

	local now = os.clock()
	if (now - localLastTeleport) < FRUIT_CONFIG.TELEPORT_COOLDOWN then
		if not isAuto then
			fruitStatusLabel.Text = "Vui lòng chờ giây lát..."
		end
		return
	end

	local fruit, pos, dist = findNearestFruit(rootPart)
	if not fruit or not pos then
		if not isAuto then
			fruitStatusLabel.Text = "Không tìm thấy trái nào trên bản đồ"
		end
		return
	end

	if isAuto and dist <= FRUIT_CONFIG.MIN_TELEPORT_DISTANCE then
		return
	end

	if isAuto and (Activity.bountyBusy or Activity.farmBusy() or ChestTracker.pending or state.flyEnabled) then return end
	localLastTeleport = now
	Activity.fruitUntil = now + 1.15
	MovementDiagnostics.move(char, rootPart, CFrame.new(pos + FRUIT_CONFIG.TELEPORT_OFFSET), fruitStatusLabel, FruitTracker.name(fruit))
end

local autoFruitCheckbox
autoFruitCheckbox = createCheckbox(itemsPage, "Tự dịch chuyển tới trái", state.autoFruitEnabled, 1, function(isOn)
	state.autoFruitEnabled = isOn
	if fruitRemote then
		fruitRemote:FireServer("toggle", isOn)
	else
		if isOn then
			fruitStatusLabel.Text = "Đang bật tự tìm trái; TP chưa xác nhận server"
			teleportLocalToNearestFruit(true)
		else
			fruitStatusLabel.Text = "Trạng thái: Đã tắt tự tìm"
		end
	end
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Tự nhặt khi đứng gần trái", state.autoCollectEnabled, 2, function(isOn)
	state.autoCollectEnabled = isOn
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Định vị trái (Fruit ESP)", state.fruitEspEnabled, 3, function(isOn)
	state.fruitEspEnabled = isOn
	if not isOn then
		clearFruitEsp()
	end
	syncMiniIndicator()
end)

createFlatButton(itemsPage, "Dịch chuyển tới trái gần nhất", 4, function()
	if fruitRemote then
		fruitRemote:FireServer("teleport_now")
	else
		teleportLocalToNearestFruit(false)
	end
end)

createSectionDivider(itemsPage, 7)

local farmStatusLabel = createInfoLabel(itemsPage, "Bật Auto Farm để bắt đầu. Auto Quest chỉ chọn chế độ.", 12, 54)
uiRefs.farmStatusLabel = farmStatusLabel

uiRefs.autoFarmCheckbox = createCheckbox(itemsPage, "Tự cày Level (Auto Farm)", state.autoFarmEnabled, 8, function(isOn)
	state.autoFarmEnabled = isOn
	FarmRuntime.reset()
	if isOn then
		farmStatusLabel.Text = "Đang kiểm tra Sea, cấp độ và nhiệm vụ..."
	else
		farmStatusLabel.Text = "Cày Level: Đang tắt"
	end
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Theo nhiệm vụ (Auto Quest)", state.autoQuestEnabled, 9, function(isOn)
	state.autoQuestEnabled = isOn
	FarmRuntime.reset()
	if isOn and not state.autoFarmEnabled then
		FarmRuntime.status("Đã chọn Auto Quest. Bật Auto Farm để chạy.")
	elseif not isOn then
		FarmRuntime.status("Chế độ tự do: chọn quái gần nhất khi Auto Farm bật.")
	end
end)

createCheckbox(itemsPage, "Tự cầm vũ khí (Auto Equip)", state.autoEquipEnabled, 10, function(isOn)
	state.autoEquipEnabled = isOn
end)

createNumberRow(itemsPage, "Độ cao né đòn", state.farmHeight, MIN_FARM_HEIGHT, MAX_FARM_HEIGHT, STEP_FARM_HEIGHT, 11, function(val)
	state.farmHeight = val
end)

createCheckbox(itemsPage, "Tự gom quái (Bring Mobs)", state.bringMobsEnabled, 11, function(isOn)
	state.bringMobsEnabled = isOn
end)

createCheckbox(itemsPage, "Melee cấu máu -> Kết liễu Súng/Trái", state.farmFinishModeEnabled, 12, function(isOn)
	state.farmFinishModeEnabled = isOn
end)

createNumberRow(itemsPage, "Ngưỡng % HP kết liễu", state.finishHpPercent, 10, 60, 5, 12, function(val)
	state.finishHpPercent = val
end)

uiRefs.farmQuestLabel = createInfoLabel(itemsPage, "Sea / Lv. / Quest: Chưa quét", 13, 48)
uiRefs.farmWeaponButton = createFlatButton(itemsPage, "Vũ khí: Tự chọn (bấm đổi)", 14, function()
	local names=FarmRuntime.weaponList()
	local index=0
	for i,name in ipairs(names) do if name==state.farmWeaponName then index=i;break end end
	state.farmWeaponName=names[index+1]
	uiRefs.farmWeaponButton.Text=state.farmWeaponName and ("Vũ khí: "..state.farmWeaponName.." (đổi)") or "Vũ khí: Tự chọn (bấm đổi)"
end)
createSectionDivider(itemsPage, 15)
uiRefs.fruitNotificationLabel = createInfoLabel(itemsPage, "Chưa có trái mới được client phát hiện", 17, 38)
createCheckbox(itemsPage, "Thông báo trái mới phát hiện", state.fruitNotifyEnabled, 16, function(isOn)
	state.fruitNotifyEnabled = isOn
	FruitTracker.baselineReady = false
	table.clear(FruitTracker.notified)
	if isOn then
		-- Snapshot ngay khi bật để không thông báo lại toàn bộ trái có sẵn.
		FruitTracker.updateNotifications(collectFruits())
		uiRefs.fruitNotificationLabel.Text = "Đang theo dõi trái client nhìn thấy"
	else
		uiRefs.fruitNotificationLabel.Text = "Thông báo đã tắt"
	end
end)
createInfoLabel(itemsPage, "Chỉ thấy trái đã replicate; Streaming có thể ẩn trái ở xa.", 18, 34)
createInfoLabel(itemsPage, "Tuyến Sea/Level là gợi ý. Tự nhận quest cần prompt mục tiêu rõ ràng. Nếu chưa có, nhận thủ công rồi theo dõi bảng quest.", 19, 54)

createSectionDivider(itemsPage, 20)
createCheckbox(itemsPage, "ESP rương tiền (chỉ rương đủ dữ liệu)", state.chestEspEnabled, 21, function(isOn)
	state.chestEspEnabled = isOn
	if not isOn then ChestTracker.clearEsp() end
	syncMiniIndicator()
end)
uiRefs.autoChestCheckbox = createCheckbox(itemsPage, "Auto Chest tiền (TP)", state.autoChestEnabled, 22, function(isOn)
	state.autoChestEnabled = isOn
	if isOn then
		table.clear(ChestTracker.retryAfter)
		ChestTracker.nextAttempt = 0
	else
		ChestTracker.cancelPending()
		ChestTracker.status("Auto Chest: Đã tắt")
	end
	syncMiniIndicator()
end)
uiRefs.chestCountLabel = createInfoLabel(itemsPage, "Rương tiền đủ dữ liệu: 0", 23, 20)
uiRefs.chestStatusLabel = createInfoLabel(itemsPage, "Auto Chest: Đã tắt", 24, 40)
createNumberRow(itemsPage, "Phạm vi Auto Chest (0 = toàn map)", ChestTracker.maxRange, 0, 50000, 500, 25, function(value)
	ChestTracker.maxRange = value
	ChestTracker.unlimitedRange = (value <= 0)
	ChestTracker.cancelPending()
end)
uiRefs.sampleButton=createFlatButton(itemsPage,"Ghi nhớ rương tiền gần đây",26,ChestTracker.confirmNear)
createFlatButton(itemsPage,"Xóa điểm rương đã ghi nhớ",27,function()
	table.clear(ChestTracker.samples);ChestTracker.preview=nil;ChestTracker.previewUntil=0
	uiRefs.sampleButton.Text="Ghi nhớ rương tiền gần đây"
	ChestTracker.status("Đã xóa các điểm trong phiên.")
end)
createInfoLabel(itemsPage, "Rương thiếu dữ liệu tiền: đứng trong 12 studs và bấm Ghi nhớ hai lần. Chỉ áp dụng tại điểm đó trong phiên.", 28, 54)

if fruitRemote then
	trackConn(fruitRemote.OnClientEvent:Connect(function(message)
		if typeof(message) == "string" then
			fruitStatusLabel.Text = message
			if message == "Không có quyền sử dụng" then
				state.autoFruitEnabled = false
				autoFruitCheckbox.Set(false)
				syncMiniIndicator()
			end
		end
	end))
end

-- ==========================================
-- TAB 3: TIỆN ÍCH (ESP, TELEPORT, VỊ TRÍ, ÁNH SÁNG)
-- ==========================================
createCheckbox(utilityPage, "Định vị người chơi (Player ESP)", state.playerEspEnabled, 1, function(isOn)
	state.playerEspEnabled = isOn
	if not isOn then
		clearPlayerEsp()
	end
	syncMiniIndicator()
end)

createCheckbox(utilityPage, "Chế độ sáng toàn map (Fullbright)", state.fullbrightEnabled, 2, function(isOn)
	state.fullbrightEnabled = isOn
	applyFullbright()
	syncMiniIndicator()
end)

createCheckbox(utilityPage, "Chống văng AFK (Anti-AFK)", state.antiAfkEnabled, 3, function(isOn)
	state.antiAfkEnabled = isOn
	applyAntiAfk()
	syncMiniIndicator()
end)

local fovRow = createNumberRow(utilityPage, "Góc nhìn (FOV)", state.fovValue, MIN_FOV, MAX_FOV, STEP_FOV, 4, function(val)
	state.fovValue = val
	applyFov()
end)

createSectionDivider(utilityPage, 5)

local targetBtn = nil
local function getOtherPlayers()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			table.insert(list, plr)
		end
	end
	return list
end

local function refreshTargetLabel()
	if not targetBtn then
		return
	end
	if state.selectedTargetPlayer and state.selectedTargetPlayer.Parent == Players then
		targetBtn.Text = "Mục tiêu: " .. state.selectedTargetPlayer.DisplayName .. " (Đổi)"
	else
		state.selectedTargetPlayer = nil
		targetBtn.Text = "Mục tiêu: Chưa chọn (Bấm chọn)"
	end
end

targetBtn = createFlatButton(utilityPage, "Mục tiêu: Chưa chọn (Bấm chọn)", 6, function()
	local others = getOtherPlayers()
	if #others == 0 then
		state.selectedTargetPlayer = nil
		refreshTargetLabel()
		return
	end
	local currentIdx = 0
	for i, plr in ipairs(others) do
		if plr == state.selectedTargetPlayer then
			currentIdx = i
			break
		end
	end
	local nextIdx = (currentIdx % #others) + 1
	state.selectedTargetPlayer = others[nextIdx]
	refreshTargetLabel()
end)

local utilityStatusLabel = createInfoLabel(utilityPage, "Sẵn sàng", 10, 38)

createFlatButton(utilityPage, "Dịch chuyển tới mục tiêu", 7, function()
	local target = state.selectedTargetPlayer
	if not target or target.Parent ~= Players then
		utilityStatusLabel.Text = "Chưa có người chơi hợp lệ"
		refreshTargetLabel()
		return
	end
	local _, _, myRoot = getCharacterParts()
	local targetRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
	if not myRoot or not targetRoot then
		utilityStatusLabel.Text = "Không tìm thấy nhân vật"
		return
	end
	MovementDiagnostics.move(player.Character, myRoot, targetRoot.CFrame * CFrame.new(0, 3, -3), utilityStatusLabel, target.DisplayName)
end)

createSectionDivider(utilityPage, 8)

local savedPosRow = Instance.new("Frame")
savedPosRow.Size = UDim2.new(1, 0, 0, 26)
savedPosRow.BackgroundTransparency = 1
savedPosRow.LayoutOrder = 9
savedPosRow.Parent = utilityPage

local savePosBtn = Instance.new("TextButton")
savePosBtn.Size = UDim2.new(0.49, 0, 1, 0)
savePosBtn.BackgroundColor3 = THEME.Surface
savePosBtn.BorderSizePixel = 0
savePosBtn.Text = "Lưu vị trí"
savePosBtn.TextColor3 = THEME.TextMuted
savePosBtn.Font = Enum.Font.GothamMedium
savePosBtn.TextSize = 11
savePosBtn.AutoButtonColor = false
savePosBtn.Parent = savedPosRow
addCorner(savePosBtn, 6)
addStroke(savePosBtn, THEME.Line, 1)

local loadPosBtn = Instance.new("TextButton")
loadPosBtn.Size = UDim2.new(0.49, 0, 1, 0)
loadPosBtn.Position = UDim2.new(0.51, 0, 0, 0)
loadPosBtn.BackgroundColor3 = THEME.Surface
loadPosBtn.BorderSizePixel = 0
loadPosBtn.Text = "Về vị trí lưu"
loadPosBtn.TextColor3 = THEME.TextMuted
loadPosBtn.Font = Enum.Font.GothamMedium
loadPosBtn.TextSize = 11
loadPosBtn.AutoButtonColor = false
loadPosBtn.Parent = savedPosRow
addCorner(loadPosBtn, 6)
addStroke(loadPosBtn, THEME.Line, 1)

savePosBtn.Activated:Connect(function()
	local _, _, myRoot = getCharacterParts()
	if myRoot then
		state.savedCFrame = myRoot.CFrame
		utilityStatusLabel.Text = string.format(
			"Đã lưu: %.0f, %.0f, %.0f",
			myRoot.Position.X,
			myRoot.Position.Y,
			myRoot.Position.Z
		)
	end
end)

loadPosBtn.Activated:Connect(function()
	local char, _, myRoot = getCharacterParts()
	if char and myRoot and state.savedCFrame then
		MovementDiagnostics.move(char, myRoot, state.savedCFrame * (char:GetPivot():ToObjectSpace(myRoot.CFrame)):Inverse(), utilityStatusLabel, "Vị trí lưu")
	else
		utilityStatusLabel.Text = "Bạn chưa lưu vị trí nào"
	end
end)

createSectionDivider(utilityPage,11)
uiRefs.bountyCheck=createCheckbox(utilityPage,"Auto Bounty (PvP)",false,12,Bounty.setEnabled)
uiRefs.bountyStatus=createInfoLabel(utilityPage,"Auto Bounty đã tắt",13,42)
uiRefs.bountyPoints=createInfoLabel(utilityPage,"Bounty / Honor sẽ hiện khi bật",14,32)
uiRefs.bountySort=createFlatButton(utilityPage,"Ưu tiên: Điểm cao (bấm đổi)",15,function()
	Bounty.nearestFirst=not Bounty.nearestFirst
	uiRefs.bountySort.Text=Bounty.nearestFirst and "Ưu tiên: Gần nhất (bấm đổi)" or "Ưu tiên: Điểm cao (bấm đổi)"
	Bounty.release()
end)
createNumberRow(utilityPage,"Phạm vi PvP (studs)",Bounty.range,20,500,10,16,function(value)
	Bounty.range=value
	Bounty.release()
end)
uiRefs.bountyTool=createFlatButton(utilityPage,"Vũ khí PvP: Tự chọn",17,function()
	local names=FarmRuntime.weaponList()
	local idx=0
	for i,name in ipairs(names) do if name==Bounty.weaponName then idx=i;break end end
	Bounty.weaponName=names[idx+1]
	uiRefs.bountyTool.Text="Vũ khí PvP: "..(Bounty.weaponName or "Tự chọn")
	Bounty.release()
end)
createFlatButton(utilityPage,"Bỏ qua đối thủ trong 30 giây",18,function()
	if Bounty.target then
		Bounty.release(30)
		Bounty.status("Đã bỏ qua đối thủ hiện tại")
	else
		Bounty.status(state.autoBountyEnabled and "Chưa có đối thủ để bỏ qua" or "Auto Bounty đã tắt")
	end
end)
createInfoLabel(utilityPage,"Chỉ tìm người khác đội. Dùng vũ khí cận chiến. Khi có đối thủ, Auto Farm và Auto Chest tạm chờ.",19,55)

createSectionDivider(utilityPage, 20)

uiRefs.godModeCheckbox = createCheckbox(utilityPage, "Tự hồi đầy máu / Bất tử (Admin)", state.godModeEnabled, 21, function(isOn)
	state.godModeEnabled = isOn
	if fruitRemote then
		fruitRemote:FireServer("admin_godmode", isOn)
	end
	if isOn then
		local _, hum = getCharacterParts()
		if hum and hum.Health > 0 then hum.Health = hum.MaxHealth end
	end
	syncMiniIndicator()
end)

createFlatButton(utilityPage, "Gỡ kẹt nhân vật (Reset vật lý)", 22, function()
	local char, hum, root = getCharacterParts()
	if not char or not hum or not root then return end
	hum.Sit = false
	moveCharacterTo(char, root, CFrame.new(root.Position + Vector3.new(0, 6, 0)))
	utilityStatusLabel.Text = "Đã gỡ kẹt và nâng nhân vật lên +6 studs"
end)

trackConn(Players.PlayerRemoving:Connect(function(plr)
	if Bounty.target and Bounty.target.player==plr then Bounty.release() end
	if plr == state.selectedTargetPlayer then
		state.selectedTargetPlayer = nil
		refreshTargetLabel()
	end
end))

-- ==========================================
-- TAB 4: CÀI ĐẶT
-- ==========================================
createCheckbox(settingsPage, "Giữ cấu hình khi hồi sinh", state.keepOnRespawn, 1, function(isOn)
	state.keepOnRespawn = isOn
end)

createCheckbox(settingsPage, "Giới hạn kéo trong màn hình", state.clampToScreen, 2, function(isOn)
	state.clampToScreen = isOn
end)

createCheckbox(settingsPage, "Tối ưu FPS (tắt bóng & hiệu ứng)", state.fpsBoostEnabled, 3, function(isOn)
	state.fpsBoostEnabled = isOn
	applyFpsBoost()
	syncMiniIndicator()
end)

createSectionDivider(settingsPage, 4)

createInfoLabel(
	settingsPage,
	"Phím tắt PC: RightShift ẩn/hiện menu, F để Lướt.\nBay: WASD/cần gạt + xoay camera. Space/E lên, Ctrl/Q xuống.",
	5,
	44
)

local destroyMenu -- forward declaration

createFlatButton(settingsPage, "Đóng & hủy menu hoàn toàn", 6, function()
	destroyMenu()
end, true)

-- ==========================================
-- NÚT THU GỌN
-- ==========================================
local miniBtn = Instance.new("TextButton")
miniBtn.Name = "MiniButton"
miniBtn.Size = UDim2.new(0, 72, 0, 28)
miniBtn.Position = UDim2.new(0, 14, 0.5, -14)
miniBtn.BackgroundColor3 = THEME.Bg
miniBtn.BorderSizePixel = 0
miniBtn.Text = ""
miniBtn.Visible = false
miniBtn.Active = true
miniBtn.AutoButtonColor = false
miniBtn.Parent = screenGui
addCorner(miniBtn, 6)
addStroke(miniBtn, THEME.Line, 1)

local miniDot = Instance.new("Frame")
miniDot.Size = UDim2.new(0, 6, 0, 6)
miniDot.Position = UDim2.new(0, 10, 0.5, -3)
miniDot.BackgroundColor3 = THEME.TextMuted
miniDot.BorderSizePixel = 0
miniDot.Parent = miniBtn
addCorner(miniDot, 99)
uiRefs.miniDot = miniDot

local miniLabel = Instance.new("TextLabel")
miniLabel.Size = UDim2.new(1, -22, 1, 0)
miniLabel.Position = UDim2.new(0, 20, 0, 0)
miniLabel.BackgroundTransparency = 1
miniLabel.Text = "Menu"
miniLabel.TextColor3 = THEME.Text
miniLabel.Font = Enum.Font.GothamMedium
miniLabel.TextSize = 12
miniLabel.TextXAlignment = Enum.TextXAlignment.Left
miniLabel.Parent = miniBtn

-- ==========================================
-- NÚT LƯỚT NỔI (CHO MOBILE & KÉO THẢ ĐƯỢC)
-- ==========================================
local dashFloatBtn = Instance.new("TextButton")
dashFloatBtn.Name = "DashFloatButton"
dashFloatBtn.Size = UDim2.new(0, 68, 0, 34)
dashFloatBtn.Position = UDim2.new(1, -110, 1, -150)
dashFloatBtn.BackgroundColor3 = THEME.Bg
dashFloatBtn.BorderSizePixel = 0
dashFloatBtn.Text = "Lướt"
dashFloatBtn.TextColor3 = THEME.Text
dashFloatBtn.Font = Enum.Font.GothamBold
dashFloatBtn.TextSize = 12
dashFloatBtn.Visible = false
dashFloatBtn.Active = true
dashFloatBtn.AutoButtonColor = false
dashFloatBtn.Parent = screenGui
addCorner(dashFloatBtn, 17)
addStroke(dashFloatBtn, THEME.Accent, 1.5)
uiRefs.dashFloatBtn = dashFloatBtn

-- ==========================================
-- KÉO THẢ MƯỢT (MOBILE + PC, KHÔNG LỆCH TOPBAR)
-- ==========================================
local function makeDraggable(dragHandle, targetGui, onDragStateChanged)
	local dragging = false
	local dragInput = nil
	local dragStart = nil
	local startPos = nil

	local function getInsetOffset()
		local inset = GuiService:GetGuiInset()
		return screenGui.IgnoreGuiInset and Vector2.zero or inset
	end

	local function updatePosition(input)
		local delta = input.Position - dragStart
		if delta.Magnitude > 6 and onDragStateChanged then
			onDragStateChanged(true)
		end

		local newX = startPos.X.Offset + delta.X
		local newY = startPos.Y.Offset + delta.Y

		if state.clampToScreen then
			local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
			local absSize = targetGui.AbsoluteSize
			local inset = getInsetOffset()
			newX = math.clamp(newX, 0, math.max(0, viewport.X - absSize.X))
			newY = math.clamp(newY, 0, math.max(0, viewport.Y - inset.Y - absSize.Y))
		end

		targetGui.Position = UDim2.fromOffset(newX, newY)
	end

	dragHandle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			local inset = getInsetOffset()
			startPos = UDim2.fromOffset(targetGui.AbsolutePosition.X, targetGui.AbsolutePosition.Y + inset.Y - inset.Y)
			-- Chuyển vị trí tương đối về offset chuẩn theo khung cha (ScreenGui)
			if targetGui.Position.X.Scale ~= 0 or targetGui.Position.Y.Scale ~= 0 then
				startPos = UDim2.fromOffset(
					targetGui.AbsolutePosition.X - screenGui.AbsolutePosition.X,
					targetGui.AbsolutePosition.Y - screenGui.AbsolutePosition.Y
				)
				targetGui.Position = startPos
			else
				startPos = targetGui.Position
			end

			if onDragStateChanged then
				onDragStateChanged(false)
			end

			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end)
		end
	end)

	dragHandle.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			dragInput = input
		end
	end)

	trackConn(UserInputService.InputChanged:Connect(function(input)
		if dragging and input == dragInput then
			updatePosition(input)
		end
	end))
end

makeDraggable(header, mainFrame)

local miniWasDragged = false
makeDraggable(miniBtn, miniBtn, function(didMove)
	miniWasDragged = didMove
end)

local dashWasDragged = false
makeDraggable(dashFloatBtn, dashFloatBtn, function(didMove)
	dashWasDragged = didMove
end)

dashFloatBtn.Activated:Connect(function()
	if dashWasDragged then
		dashWasDragged = false
		return
	end
	performDash()
end)

-- ==========================================
-- THU NHỎ / MỞ RỘNG / PHÍM TẮT & DỌN DẸP
-- ==========================================
local tweenInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function setMinimized(shouldMinimize)
	if shouldMinimize == state.minimized then
		return
	end
	if shouldMinimize then
		state.minimized = true
		miniBtn.Position = UDim2.fromOffset(
			mainFrame.AbsolutePosition.X - screenGui.AbsolutePosition.X,
			mainFrame.AbsolutePosition.Y - screenGui.AbsolutePosition.Y
		)

		local shrink = TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, 0) })
		shrink:Play()
		shrink.Completed:Connect(function()
			if state.minimized and isAlive then
				mainFrame.Visible = false
				miniBtn.Visible = true
			end
		end)
	else
		state.minimized = false
		local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
		local inset = screenGui.IgnoreGuiInset and Vector2.zero or GuiService:GetGuiInset()
		local openX = math.clamp(miniBtn.AbsolutePosition.X - screenGui.AbsolutePosition.X, 0, math.max(0, viewport.X - MENU_WIDTH))
		local openY = math.clamp(miniBtn.AbsolutePosition.Y - screenGui.AbsolutePosition.Y, 0, math.max(0, viewport.Y - inset.Y - MENU_HEIGHT))

		miniBtn.Visible = false
		mainFrame.Position = UDim2.fromOffset(openX, openY)
		mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, 0)
		mainFrame.Visible = true

		TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT) }):Play()
	end
end

minimizeBtn.Activated:Connect(function()
	setMinimized(true)
end)

miniBtn.Activated:Connect(function()
	if miniWasDragged then
		miniWasDragged = false
		return
	end
	setMinimized(false)
end)

trackConn(UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not isAlive then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		setMinimized(not state.minimized)
	elseif input.KeyCode == Enum.KeyCode.F and state.dashEnabled and not UserInputService:GetFocusedTextBox() then
		performDash()
	end
end))

destroyMenu = function()
	if not isAlive then
		return
	end
	isAlive = false
	state.autoBountyEnabled=false
	Bounty.release()

	state.speedEnabled = false
	state.jumpEnabled = false
	state.infJumpEnabled = false
	state.flyEnabled = false
	state.noclipEnabled = false
	state.dashEnabled = false
	state.noEnergyEnabled = false
	state.gravityEnabled = false
	state.autoFruitEnabled = false
	state.autoCollectEnabled = false
	state.autoFarmEnabled = false
	state.fruitEspEnabled = false
	state.fruitNotifyEnabled = false
	state.chestEspEnabled = false
	state.autoChestEnabled = false
	if fruitRemote then fruitRemote:FireServer("toggle", false) end
	state.playerEspEnabled = false
	state.fullbrightEnabled = false
	state.antiAfkEnabled = false
	state.fpsBoostEnabled = false
	state.fovValue = DEFAULT_FOV

	stopFly()
	stopNoclip()
	syncDashButton()
	applyNoEnergy()
	applySpeed()
	applyJump()
	applyGravity()
	applyFullbright()
	applyAntiAfk()
	applyFpsBoost()
	applyFov()
	clearFruitEsp()
	clearPlayerEsp()
	FruitTracker.stop()
	ChestTracker.stop()
	QuestMetadata.stopPrompts()
	FarmRuntime.reset()
	espFolder:Destroy()
	highlightFolder:Destroy()

	if walkSpeedConn then walkSpeedConn:Disconnect(); walkSpeedConn = nil end
	if jumpPowerConn then jumpPowerConn:Disconnect(); jumpPowerConn = nil end
	for _, conn in ipairs(connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(connections)

	if screenGui then
		screenGui:Destroy()
	end
end

closeBtn.Activated:Connect(destroyMenu)

task.spawn(function()
	while isAlive and screenGui.Parent do
		task.wait(0.2)
		if not isAlive or not screenGui.Parent then break end
		if state.autoBountyEnabled then
			local ok,err=pcall(Bounty.step)
			if not ok then
				Bounty.release()
				Activity.errors.bounty=tostring(err)
				Bounty.status("Lỗi Auto Bounty: "..tostring(err))
				task.wait(2)
			end
		end
	end
	Bounty.release()
end)

-- ==========================================
-- VÒNG LẶP RIÊNG CHO TỰ CÀY LEVEL (NHANH & MƯỢT)
-- ==========================================
task.spawn(function()
	while isAlive and screenGui.Parent do
		task.wait(FARM_CONFIG.SCAN_INTERVAL)
		if isAlive and screenGui.Parent and state.autoFarmEnabled then
			local ok,why=pcall(stepAutoFarm)
			if not ok then
				Activity.errors.farm=tostring(why)
				FarmRuntime.reset()
				FarmRuntime.status("Lỗi Auto Farm: "..tostring(why))
				task.wait(2)
			end
		end
	end
end)

-- ==========================================
-- Rương chạy riêng để lỗi ESP trái hoặc player không dừng xử lý rương.
function ChestTracker.tick()
	local _,_,root=getCharacterParts()
	local list,rejected=ChestTracker.collect()
	uiRefs.chestCountLabel.Text=string.format("Rương tiền: %d | Bỏ qua: %d",#list,rejected)
	ChestTracker.step(list,rejected)
	ChestTracker.updateEsp(list,root)
end
task.spawn(function()
	while isAlive and screenGui.Parent do
		task.wait(0.35)
		if not isAlive or not screenGui.Parent then break end
		if state.chestEspEnabled or state.autoChestEnabled then
			local ok,why=pcall(ChestTracker.tick)
			if not ok then
				Activity.errors.chest=tostring(why)
				ChestTracker.status("Lỗi rương: "..tostring(why))
				task.wait(2)
			end
		else
			uiRefs.chestCountLabel.Text="Rương tiền: chưa quét"
		end
	end
end)

-- VÒNG LẶP CẬP NHẬT NỀN (ESP, AUTO FRUIT, AUTO COLLECT)
-- ==========================================
task.spawn(function()
	local autoScanTimer = 0
	while isAlive and screenGui.Parent do
		local dt = task.wait(0.35)
		autoScanTimer += dt

		local _, _, rootPart = getCharacterParts()

		-- Cập nhật số lượng trái + Fruit ESP + Player ESP
		if not isAlive or not screenGui.Parent then break end
		local fruits = collectFruits()
		local fruitCount = updateFruitEsp(rootPart, fruits)
		FruitTracker.updateNotifications(fruits)
		fruitCountLabel.Text = "Trái client thấy: " .. tostring(fruitCount)

		updatePlayerEsp(rootPart)


		-- Giữ đầy Năng lượng (Stamina) & Máu (Admin God Mode) phía Client
		if state.noEnergyEnabled then
			refillEnergyClient()
		end
		if state.godModeEnabled then
			local _, hum = getCharacterParts()
			if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
				hum.Health = hum.MaxHealth
			end
		end

		-- Tự nhặt trái khi đứng gần
		if state.autoCollectEnabled then
			tryAutoCollectFruits(rootPart)
		end
		if not fruitRemote and state.autoFruitEnabled and autoScanTimer >= FRUIT_CONFIG.AUTO_SCAN_INTERVAL then
			autoScanTimer = 0
			teleportLocalToNearestFruit(true)
		end
	end
end)

selectTab("movement")
syncMiniIndicator()
