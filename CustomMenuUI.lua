-- CustomMenuUI - restored client features + improved Fruit ESP / diagnostics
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
	ENEMY_FOLDERS = { "Enemies", "NPCs", "Monsters", "Mobs" },

	-- Tag CollectionService gắn trên quái (tùy chọn)
	ENEMY_TAG = "Enemy",

	-- Chu kỳ cập nhật vị trí & đánh quái (giây)
	SCAN_INTERVAL = 0.18,

	-- Khoảng thời gian giữa 2 lần kích hoạt Tool:Activate() (giây)
	ATTACK_COOLDOWN = 0.2,

	-- Tên các thư mục chứa NPC giao nhiệm vụ trong Workspace
	QUEST_FOLDERS = { "QuestNPCs", "Quests", "QuestGivers" },

	-- Tag CollectionService gắn trên NPC nhiệm vụ (tùy chọn)
	QUEST_TAG = "QuestGiver",

	-- Từ khóa nhận diện ProximityPrompt nhiệm vụ dự phòng
	QUEST_KEYWORDS = { "quest", "nhiệm vụ", "nhiem vu", "mission" },

	-- Thời gian chờ tối thiểu giữa các lần tự nhận nhiệm vụ (giây)
	QUEST_RETRY_COOLDOWN = 8.0,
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
				local prompt = value:FindFirstChildWhichIsA("ProximityPrompt", true)
				if prompt then
					prompt:InputHoldBegin()
					task.wait(math.min(prompt.HoldDuration or 0, 0.2))
					prompt:InputHoldEnd()
				end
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
		end
	end)

	Players.PlayerRemoving:Connect(function(targetPlayer)
		autoEnabled[targetPlayer] = nil
		noEnergyPlayers[targetPlayer] = nil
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
	autoFarmEnabled = false,
	autoQuestEnabled = true,
	autoEquipEnabled = true,
	farmHeight = DEFAULT_FARM_HEIGHT,

	-- Tiện ích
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
-- CHEST ESP + AUTO CHEST (đi bộ tới rương đã replicate)
-- Không giả lập chạm, không gửi remote đoán, không báo nhận thưởng giả.
-- ==========================================
local ChestTracker = {
	pool = {}, connections = {}, esp = {}, started = false,
	retryAfter = setmetatable({}, { __mode = "k" }),
	maxRange = 110, target = nil, humanoid = nil, root = nil,
	lastMove = 0, progressAt = 0, bestDistance = math.huge,
}

function ChestTracker.nameMatches(name)
	local normalized = string.lower(name):gsub("[%s_%-]", "")
	if normalized == "chest" or normalized == "treasurechest" or normalized:match("^chest%d+$") then return true end
	local types = {silver=true, gold=true, golden=true, diamond=true, crystal=true, cursed=true, mythical=true, rare=true, wooden=true, common=true}
	local kind = normalized:match("^([a-z]+)chest%d*$") or normalized:match("^chest([a-z]+)%d*$")
	return kind ~= nil and types[kind] == true
end

function ChestTracker.matches(item)
	if not item or not (item:IsA("Model") or item:IsA("BasePart")) then return false end
	if not item:IsDescendantOf(workspace) or FruitTracker.inCharacterOrStorage(item) then return false end
	return ChestTracker.nameMatches(item.Name) or item:GetAttribute("IsChest") == true
		or CollectionService:HasTag(item, "Chest") or CollectionService:HasTag(item, "TreasureChest")
end

function ChestTracker.part(item)
	if not item or item:GetAttribute("Collected") == true or item:GetAttribute("IsCollected") == true then return nil end
	local part = getWorldPart(item)
	if part and part.Transparency < 0.99 and part.LocalTransparencyModifier < 0.99 then return part end
	if item:IsA("Model") then
		for _, child in ipairs(item:GetDescendants()) do
			if child:IsA("BasePart") and child.Transparency < 0.99 and child.LocalTransparencyModifier < 0.99 then return child end
		end
	end
	return nil
end

function ChestTracker.canonical(item)
	local root = nil
	local current = item
	while current and current ~= workspace do
		if ChestTracker.matches(current) then root = current end
		current = current.Parent
	end
	if root and ChestTracker.part(root) then return root end
	return nil
end

function ChestTracker.index(item)
	if ChestTracker.matches(item) then ChestTracker.pool[item] = true end
end

function ChestTracker.start()
	if ChestTracker.started then return end
	ChestTracker.started = true
	table.insert(ChestTracker.connections, workspace.DescendantAdded:Connect(ChestTracker.index))
	table.insert(ChestTracker.connections, workspace.DescendantRemoving:Connect(function(item)
		ChestTracker.pool[item] = nil
	end))
	for _, item in ipairs(workspace:GetDescendants()) do ChestTracker.index(item) end
end

function ChestTracker.collect()
	ChestTracker.start()
	local seen, list = {}, {}
	local function add(item)
		local root = ChestTracker.canonical(item)
		if root and not seen[root] then
			local part = ChestTracker.part(root)
			if part then
				seen[root] = true
				table.insert(list, {Item=root, Part=part})
			end
		end
	end
	for item in pairs(ChestTracker.pool) do
		if item:IsDescendantOf(workspace) then add(item) else ChestTracker.pool[item] = nil end
	end
	for _, tag in ipairs({"Chest", "TreasureChest"}) do
		for _, item in ipairs(CollectionService:GetTagged(tag)) do add(item) end
	end
	return list
end

function ChestTracker.status(message)
	if uiRefs.chestStatusLabel then uiRefs.chestStatusLabel.Text = message end
end

function ChestTracker.clearEsp()
	for item, entry in pairs(ChestTracker.esp) do
		entry.Billboard:Destroy()
		entry.Highlight:Destroy()
		ChestTracker.esp[item] = nil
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
		markup.Highlight.Adornee = target
		markup.Billboard.Adornee = part
		local dist = rootPart and string.format(" [%.0f studs]", (part.Position-rootPart.Position).Magnitude) or ""
		markup.Label.Text = "Rương: " .. item.Name .. dist
	end
	for item, entry in pairs(ChestTracker.esp) do
		if not active[item] then
			entry.Highlight:Destroy(); entry.Billboard:Destroy(); ChestTracker.esp[item] = nil
		end
	end
end

function ChestTracker.stopWalk()
	local hum, root = ChestTracker.humanoid, ChestTracker.root
	if hum and root and hum.Parent and root.Parent and hum.Health > 0 then
		pcall(function() hum:MoveTo(root.Position) end)
	end
	ChestTracker.target, ChestTracker.humanoid, ChestTracker.root = nil, nil, nil
	ChestTracker.lastMove = 0
end

function ChestTracker.nearest(list, origin, now, range)
	local best, bestDist = nil, range
	for _, entry in ipairs(list) do
		if (ChestTracker.retryAfter[entry.Item] or 0) <= now then
			local dist = (entry.Part.Position-origin).Magnitude
			if dist <= bestDist then best, bestDist = entry, dist end
		end
	end
	return best, bestDist
end

function ChestTracker.step(list)
	if not state.autoChestEnabled then ChestTracker.stopWalk(); return end
	if state.autoFarmEnabled or state.autoFruitEnabled or state.flyEnabled then
		ChestTracker.stopWalk()
		ChestTracker.status("Auto Chest chờ: Auto Farm / Auto Fruit / Fly đang bật")
		return
	end
	local _, hum, root = getCharacterParts()
	if not hum or not root or hum.Health <= 0 then ChestTracker.stopWalk(); return end
	local now = os.clock()
	local selected = nil
	for _, entry in ipairs(list) do
		if entry.Item == ChestTracker.target then selected = entry; break end
	end
	if ChestTracker.target and not selected then
		ChestTracker.stopWalk()
		ChestTracker.status("Rương không còn nhìn thấy; phần thưởng chưa xác nhận")
		return
	end
	if ChestTracker.humanoid and ChestTracker.humanoid ~= hum then ChestTracker.stopWalk(); selected = nil end
	if not selected then
		selected = ChestTracker.nearest(list, root.Position, now, ChestTracker.maxRange)
		if not selected then ChestTracker.status("Không thấy rương khả dụng trong " .. ChestTracker.maxRange .. " studs"); return end
		ChestTracker.target, ChestTracker.humanoid, ChestTracker.root = selected.Item, hum, root
		ChestTracker.bestDistance = math.huge
		ChestTracker.progressAt = now
		ChestTracker.lastMove = 0
	end
	local dist = (selected.Part.Position-root.Position).Magnitude
	if dist < ChestTracker.bestDistance - 1 then
		ChestTracker.bestDistance = dist
		ChestTracker.progressAt = now
	elseif now - ChestTracker.progressAt > 4 then
		ChestTracker.retryAfter[selected.Item] = now + 12
		ChestTracker.stopWalk()
		ChestTracker.status("Chưa thu được rương, có thể bị chắn; thử rương khác")
		return
	end
	if now - ChestTracker.lastMove >= 0.8 then
		ChestTracker.lastMove = now
		-- Cơ chế đi bộ thông thường; khi chạm, chính trò chơi xử lý thu rương.
		hum:MoveTo(selected.Part.Position)
	end
	ChestTracker.status(string.format("Đi tới %s [%.0f studs]", selected.Item.Name, dist))
end

function ChestTracker.stop()
	ChestTracker.stopWalk(); ChestTracker.clearEsp()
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
local function collectEnemies()
	local seen = {}
	local enemies = {}

	local function addEnemy(obj)
		if obj and not seen[obj] and obj:IsA("Model") and obj:IsDescendantOf(workspace) then
			if not Players:GetPlayerFromCharacter(obj) then
				local hum = obj:FindFirstChildOfClass("Humanoid")
				local root = obj:FindFirstChild("HumanoidRootPart") or obj.PrimaryPart
				if hum and root and hum.Health > 0 then
					seen[obj] = true
					table.insert(enemies, { Model = obj, Humanoid = hum, Root = root })
				end
			end
		end
	end

	if FARM_CONFIG.ENEMY_TAG and FARM_CONFIG.ENEMY_TAG ~= "" then
		for _, tagged in ipairs(CollectionService:GetTagged(FARM_CONFIG.ENEMY_TAG)) do
			addEnemy(tagged)
		end
	end

	for _, folderName in ipairs(FARM_CONFIG.ENEMY_FOLDERS) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				addEnemy(child)
			end
		end
	end

	return enemies
end

local function findNearestEnemy(rootPart)
	local origin = rootPart.Position
	local nearest = nil
	local nearestDist = math.huge

	for _, data in ipairs(collectEnemies()) do
		local dist = (data.Root.Position - origin).Magnitude
		if dist < nearestDist then
			nearestDist = dist
			nearest = data
		end
	end

	return nearest, nearestDist
end

local function equipFirstTool(char, humanoid)
	local currentTool = char:FindFirstChildOfClass("Tool")
	if currentTool then
		return currentTool
	end
	if not state.autoEquipEnabled then
		return nil
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return nil
	end
	local tool = backpack:FindFirstChildOfClass("Tool")
	if tool then
		humanoid:EquipTool(tool)
		return tool
	end
	return nil
end

local function matchesQuestKeyword(text)
	if not text or text == "" then
		return false
	end
	local lower = string.lower(text)
	for _, kw in ipairs(FARM_CONFIG.QUEST_KEYWORDS) do
		if string.find(lower, kw, 1, true) then
			return true
		end
	end
	return false
end

local function hasActiveQuest()
	-- Kiểm tra các Value/Attribute phổ biến báo hiệu đang có nhiệm vụ hoạt động
	local attrNames = { "ActiveQuest", "CurrentQuest", "QuestName", "HasQuest" }
	for _, attr in ipairs(attrNames) do
		local val = player:GetAttribute(attr)
		if val == true or (typeof(val) == "string" and val ~= "") then
			return true
		end
	end

	local containers = { player, player:FindFirstChild("Data"), player:FindFirstChild("QuestData") }
	for _, container in pairs(containers) do
		if container then
			for _, name in ipairs({ "ActiveQuest", "CurrentQuest", "HasQuest" }) do
				local obj = container:FindFirstChild(name)
				if obj then
					if obj:IsA("BoolValue") and obj.Value == true then
						return true
					elseif obj:IsA("StringValue") and obj.Value ~= "" then
						return true
					elseif obj:IsA("ObjectValue") and obj.Value ~= nil then
						return true
					end
				end
			end
		end
	end
	return false
end

-- Chỉ dùng metadata có sẵn, không suy đoán tên RemoteEvent / quest ID của game.
local QuestMetadata = {}
function QuestMetadata.string(container, names)
	if not container then return nil end
	for _, name in ipairs(names) do
		local attr = container:GetAttribute(name)
		if typeof(attr) == "string" and attr:match("%S") then return attr end
		local value = container:FindFirstChild(name)
		if value and value:IsA("StringValue") and value.Value:match("%S") then return value.Value end
	end
	return nil
end
function QuestMetadata.number(container, names)
	if not container then return nil end
	for _, name in ipairs(names) do
		local attr = container:GetAttribute(name)
		if typeof(attr) == "number" then return attr end
		local value = container:FindFirstChild(name)
		if value and (value:IsA("NumberValue") or value:IsA("IntValue")) then return value.Value end
	end
	return nil
end
function QuestMetadata.target()
	return QuestMetadata.string(player, {"ActiveQuestTarget", "QuestTarget"})
		or QuestMetadata.string(player:FindFirstChild("QuestData"), {"ActiveQuestTarget", "QuestTarget", "EnemyName", "TargetName"})
		or QuestMetadata.string(player:FindFirstChild("Data"), {"ActiveQuestTarget", "QuestTarget"})
end
function QuestMetadata.level()
	return QuestMetadata.number(player, {"Level"})
		or QuestMetadata.number(player:FindFirstChild("Data"), {"Level"})
		or QuestMetadata.number(player:FindFirstChild("leaderstats"), {"Level"})
end
function QuestMetadata.enemyMatches(model, wanted)
	if not wanted then return false end
	local id = QuestMetadata.string(model, {"EnemyId", "EnemyName", "MobName"}) or model.Name
	return string.lower(id) == string.lower(wanted)
end

function QuestMetadata.selectGiver(givers, level, origin)
	local nearest = nil
	local nearestDist = math.huge
	local bestMinLevel = -math.huge
	if not level then return nil end
	for _, g in ipairs(givers) do
		local minLevel = QuestMetadata.number(g.Instance, {"MinLevel", "RequiredLevel", "QuestLevel"})
		local maxLevel = QuestMetadata.number(g.Instance, {"MaxLevel"})
		local questTarget = QuestMetadata.string(g.Instance, {"QuestTarget", "EnemyName", "TargetName"})
		if minLevel and questTarget and level >= minLevel and (not maxLevel or level <= maxLevel) then
			local dist = (g.Position - origin).Magnitude
			if minLevel > bestMinLevel or (minLevel == bestMinLevel and dist < nearestDist) then
				bestMinLevel = minLevel
				nearestDist = dist
				nearest = g
			end
		end
	end
	return nearest

end

local function collectQuestGivers()
	local seen = {}
	local list = {}

	local function addGiver(obj, promptOverride)
		if not obj or seen[obj] or not obj:IsDescendantOf(workspace) then
			return
		end
		if Players:GetPlayerFromCharacter(obj) then
			return
		end
		local prompt = promptOverride or obj:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not prompt or not prompt.Enabled then
			return
		end
		local pos = getItemPosition(obj)
		if not pos then
			return
		end
		seen[obj] = true
		table.insert(list, { Instance = obj, Prompt = prompt, Position = pos })
	end

	if FARM_CONFIG.QUEST_TAG and FARM_CONFIG.QUEST_TAG ~= "" then
		for _, tagged in ipairs(CollectionService:GetTagged(FARM_CONFIG.QUEST_TAG)) do
			addGiver(tagged)
		end
	end

	for _, folderName in ipairs(FARM_CONFIG.QUEST_FOLDERS) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				addGiver(child)
			end
		end
	end

	-- Quét dự phòng các ProximityPrompt có từ khóa nhiệm vụ trong Workspace
	if #list == 0 then
		for _, desc in ipairs(workspace:GetDescendants()) do
			if desc:IsA("ProximityPrompt") and desc.Enabled then
				if matchesQuestKeyword(desc.ActionText) or matchesQuestKeyword(desc.ObjectText) then
					local model = desc:FindFirstAncestorOfClass("Model") or desc.Parent
					if model then
						addGiver(model, desc)
					end
				end
			end
		end
	end

	return list
end

local function tryAcceptNearestQuest(char, rootPart)
	local now = os.clock()
	if (now - lastQuestTryTime) < FARM_CONFIG.QUEST_RETRY_COOLDOWN then
		return false
	end
	if hasActiveQuest() then
		return false
	end

	-- Giới hạn cả lần quét không có kết quả, tránh GetDescendants mỗi 0.18 giây.
	lastQuestTryTime = now
	if not QuestMetadata.level() then return false end
	local givers = collectQuestGivers()
	if #givers == 0 then
		return false
	end

	local nearest = QuestMetadata.selectGiver(givers, QuestMetadata.level(), rootPart.Position)
	if not nearest then return false end
	rootPart.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(CFrame.new(nearest.Position + Vector3.new(0, 3, 3), nearest.Position))
	if uiRefs.farmStatusLabel then
		uiRefs.farmStatusLabel.Text = "Đang nhận nhiệm vụ: " .. nearest.Instance.Name
	end

	task.wait(0.15)
	pcall(function()
		nearest.Prompt:InputHoldBegin()
		task.wait(math.min(nearest.Prompt.HoldDuration or 0, 0.25))
		nearest.Prompt:InputHoldEnd()
	end)
	return true
end

local function stepAutoFarm()
	if not isAlive or not state.autoFarmEnabled then
		return
	end
	local char, humanoid, rootPart = getCharacterParts()
	if not char or not humanoid or not rootPart or humanoid.Health <= 0 then
		if uiRefs.farmStatusLabel then
			uiRefs.farmStatusLabel.Text = "Cày Level: Chờ nhân vật..."
		end
		return
	end

	local target
	if state.autoQuestEnabled then
		local wanted = QuestMetadata.target()
		if not hasActiveQuest() or not wanted then
			if not hasActiveQuest() and tryAcceptNearestQuest(char, rootPart) then return end
			if uiRefs.farmStatusLabel then
				uiRefs.farmStatusLabel.Text = "Chờ nhiệm vụ + mục tiêu xác nhận; không đánh quái sai"
			end
			return
		end
		local bestDistance = math.huge
		for _, enemy in ipairs(collectEnemies()) do
			if QuestMetadata.enemyMatches(enemy.Model, wanted) then
				local distance = (enemy.Root.Position - rootPart.Position).Magnitude
				if distance < bestDistance then bestDistance = distance; target = enemy end
			end
		end
	else
		-- Chế độ cũ vẫn có thể được chọn bằng cách tắt Auto Quest.
		target = findNearestEnemy(rootPart)
	end
	if not target then
		if uiRefs.farmStatusLabel then
			uiRefs.farmStatusLabel.Text = state.autoQuestEnabled and "Không thấy quái đúng nhiệm vụ" or "Cày Level: Không thấy quái"
		end
		return
	end

	local targetPos = target.Root.Position
	local standPos = targetPos + Vector3.new(0, state.farmHeight, 0)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	local look = target.Root.CFrame.LookVector
	local facing = Vector3.new(look.X, 0, look.Z)
	if facing.Magnitude < 0.001 then facing = Vector3.new(0, 0, -1) end
	char:PivotTo(CFrame.lookAt(standPos, standPos + facing.Unit))

	local tool = equipFirstTool(char, humanoid)
	local now = os.clock()
	if tool and (now - lastFarmAttackTime) >= FARM_CONFIG.ATTACK_COOLDOWN then
		lastFarmAttackTime = now
		pcall(function()
			tool:Activate()
		end)
	end

	if uiRefs.farmStatusLabel then
		uiRefs.farmStatusLabel.Text = string.format(
			"Client thử đánh: %s (%.0f/%.0f)",
			target.Model.Name,
			target.Humanoid.Health,
			target.Humanoid.MaxHealth
		)
	end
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
		ChestTracker.stopWalk()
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

local movementPage = createTab("movement", "Di chuyển", 1, 4)
local itemsPage = createTab("items", "Vật phẩm", 2, 4)
local utilityPage = createTab("utility", "Tiện ích", 3, 4)
local settingsPage = createTab("settings", "Cài đặt", 4, 4)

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

	localLastTeleport = now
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

local farmStatusLabel = createInfoLabel(itemsPage, "Cày Level: Đang tắt", 12, 34)
uiRefs.farmStatusLabel = farmStatusLabel

uiRefs.autoFarmCheckbox = createCheckbox(itemsPage, "Tự cày Level (Auto Farm)", state.autoFarmEnabled, 8, function(isOn)
	state.autoFarmEnabled = isOn
	if isOn then
		farmStatusLabel.Text = "Cày Level: logic cũ, chưa xác nhận nhiệm vụ game"
	else
		farmStatusLabel.Text = "Cày Level: Đang tắt"
	end
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Auto Quest (cần metadata nhiệm vụ)", state.autoQuestEnabled, 9, function(isOn)
	state.autoQuestEnabled = isOn
	if isOn then
		lastQuestTryTime = -math.huge
	end
end)

createCheckbox(itemsPage, "Tự cầm vũ khí (Auto Equip)", state.autoEquipEnabled, 10, function(isOn)
	state.autoEquipEnabled = isOn
end)

createNumberRow(itemsPage, "Độ cao né đòn", state.farmHeight, MIN_FARM_HEIGHT, MAX_FARM_HEIGHT, STEP_FARM_HEIGHT, 11, function(val)
	state.farmHeight = val
end)

createSectionDivider(itemsPage, 13)
uiRefs.fruitNotificationLabel = createInfoLabel(itemsPage, "Chưa có trái mới được client phát hiện", 15, 38)
createCheckbox(itemsPage, "Thông báo trái mới phát hiện", state.fruitNotifyEnabled, 14, function(isOn)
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
createInfoLabel(itemsPage, "Chỉ thấy trái đã replicate; Streaming có thể ẩn trái ở xa.", 16, 34)
createInfoLabel(itemsPage, "Auto Quest cần ID mục tiêu từ game. Tắt Auto Quest để dùng chế độ quái gần nhất cũ.", 17, 48)

createSectionDivider(itemsPage, 18)
createCheckbox(itemsPage, "Định vị rương (Chest ESP)", state.chestEspEnabled, 19, function(isOn)
	state.chestEspEnabled = isOn
	if not isOn then ChestTracker.clearEsp() end
	syncMiniIndicator()
end)
uiRefs.autoChestCheckbox = createCheckbox(itemsPage, "Tự nhặt rương (Auto Chest)", state.autoChestEnabled, 20, function(isOn)
	state.autoChestEnabled = isOn
	if not isOn then ChestTracker.stopWalk(); ChestTracker.status("Auto Chest: Đã tắt") end
	syncMiniIndicator()
end)
uiRefs.chestCountLabel = createInfoLabel(itemsPage, "Rương client thấy: 0", 21, 20)
uiRefs.chestStatusLabel = createInfoLabel(itemsPage, "Auto Chest: Đã tắt", 22, 40)
createNumberRow(itemsPage, "Phạm vi Auto Chest (studs)", ChestTracker.maxRange, 30, 500, 10, 23, function(value)
	ChestTracker.maxRange = value
	ChestTracker.stopWalk()
end)
createInfoLabel(itemsPage, "Auto Chest đi bộ tới rương trong phạm vi đặt; chờ Auto Farm/Auto Fruit/Fly khi xung đột.", 24, 48)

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

trackConn(Players.PlayerRemoving:Connect(function(plr)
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

-- ==========================================
-- VÒNG LẶP RIÊNG CHO TỰ CÀY LEVEL (NHANH & MƯỢT)
-- ==========================================
task.spawn(function()
	while isAlive and screenGui.Parent do
		task.wait(FARM_CONFIG.SCAN_INTERVAL)
		if state.autoFarmEnabled then
			stepAutoFarm()
		end
	end
end)

-- ==========================================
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

		if state.chestEspEnabled or state.autoChestEnabled then
			local chests = ChestTracker.collect()
			uiRefs.chestCountLabel.Text = "Rương client thấy: " .. tostring(#chests)
			ChestTracker.updateEsp(chests, rootPart)
			ChestTracker.step(chests)
		else
			uiRefs.chestCountLabel.Text = "Rương client thấy: chưa quét"
		end

		-- Giữ đầy Năng lượng (Stamina) phía Client
		if state.noEnergyEnabled then
			refillEnergyClient()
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
