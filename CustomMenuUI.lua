-- CustomMenuUI.lua — VIP Edition (Developer : HieuDzhehe)
-- All-in-One: gộp Client UI + Server FruitTeleport trong 1 file duy nhất
-- Cách dùng:
--   • Cách 1 (1 file duy nhất - nhanh gọn): Đặt làm LocalScript trong StarterPlayer > StarterPlayerScripts.
--     Menu sẽ tự chạy ở chế độ Client (đầy đủ tất cả tính năng).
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

	-- Từ khóa tên vật phẩm dự phòng nếu không nằm trong thư mục hoặc chưa gắn Tag
	NAME_KEYWORDS = { "fruit", "trai", "trái" },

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
	local current = instance.Parent
	while current and current ~= workspace do
		if Players:GetPlayerFromCharacter(current) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function getItemPosition(item)
	if not item or not item:IsDescendantOf(workspace) then
		return nil
	end
	if isInsidePlayerCharacter(item) then
		return nil
	end

	if item:IsA("BasePart") then
		return item.Position
	elseif item:IsA("Tool") then
		local handle = item:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			return handle.Position
		end
		local part = item:FindFirstChildWhichIsA("BasePart", true)
		return part and part.Position or nil
	elseif item:IsA("Model") then
		if item.PrimaryPart then
			return item.PrimaryPart.Position
		end
		local ok, pivot = pcall(function()
			return item:GetPivot().Position
		end)
		if ok then
			return pivot
		end
		local part = item:FindFirstChildWhichIsA("BasePart", true)
		return part and part.Position or nil
	end
	return nil
end

local function matchesKeyword(name)
	local lower = string.lower(name)
	for _, keyword in ipairs(FRUIT_CONFIG.NAME_KEYWORDS) do
		if string.find(lower, keyword, 1, true) then
			return true
		end
	end
	return false
end

local function collectFruits()
	local seen = {}
	local candidates = {}

	local function addCandidate(obj)
		if obj and not seen[obj] and obj:IsDescendantOf(workspace) and not isInsidePlayerCharacter(obj) then
			seen[obj] = true
			table.insert(candidates, obj)
		end
	end

	if FRUIT_CONFIG.FRUIT_TAG and FRUIT_CONFIG.FRUIT_TAG ~= "" then
		for _, tagged in ipairs(CollectionService:GetTagged(FRUIT_CONFIG.FRUIT_TAG)) do
			addCandidate(tagged)
		end
	end

	for _, folderName in ipairs(FRUIT_CONFIG.FRUIT_FOLDERS) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				addCandidate(child)
			end
		end
	end

	if #candidates == 0 then
		for _, child in ipairs(workspace:GetChildren()) do
			if (child:IsA("Tool") or child:IsA("Model") or child:IsA("BasePart"))
				and not Players:GetPlayerFromCharacter(child)
				and matchesKeyword(child.Name)
			then
				addCandidate(child)
			end
		end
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
local MENU_BRAND_TITLE = "Developer : HieuDzhehe"
local MENU_MINI_TITLE = "HieuDzhehe"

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
local lastQuestTryTime = 0
local clientEnergyMaxCache = {}
local fruitRemote = ReplicatedStorage:WaitForChild("FruitTeleportEvent", 2)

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

local function countActiveFeatures()
	local count = 0
	local flags = {
		state.speedEnabled,
		state.jumpEnabled,
		state.infJumpEnabled,
		state.flyEnabled,
		state.noclipEnabled,
		state.dashEnabled,
		state.noEnergyEnabled,
		state.gravityEnabled,
		state.autoFruitEnabled,
		state.autoCollectEnabled,
		state.autoFarmEnabled,
		state.fruitEspEnabled,
		state.playerEspEnabled,
		state.fullbrightEnabled,
		state.antiAfkEnabled,
		state.fpsBoostEnabled,
	}
	for _, flag in ipairs(flags) do
		if flag then
			count += 1
		end
	end
	return count
end

local function syncMiniIndicator()
	local activeCount = countActiveFeatures()
	local isActive = activeCount > 0

	if uiRefs.miniDot then
		uiRefs.miniDot.BackgroundColor3 = isActive and uiRefs.goldColor or uiRefs.mutedColor
	end
	if uiRefs.miniCountLabel then
		uiRefs.miniCountLabel.Text = isActive and tostring(activeCount) or "VIP"
		uiRefs.miniCountLabel.TextColor3 = isActive and uiRefs.goldColor or uiRefs.mutedColor
	end
	if uiRefs.subtitleLabel then
		uiRefs.subtitleLabel.Text = string.format("VIP EDITION  •  %d tính năng đang bật", activeCount)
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
local espFolder = Instance.new("Folder")
espFolder.Name = "CustomMenuESP"
espFolder.Parent = playerGui

local function makeBillboard(adornee, textColor)
	local bb = Instance.new("BillboardGui")
	bb.AlwaysOnTop = true
	bb.Size = UDim2.new(0, 150, 0, 26)
	bb.StudsOffset = Vector3.new(0, 2.8, 0)
	bb.Adornee = adornee
	bb.Parent = espFolder

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = textColor
	lbl.TextStrokeTransparency = 0.2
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
	hl.Parent = espFolder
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

local function getAdorneePart(item)
	if item:IsA("BasePart") then
		return item
	elseif item:IsA("Tool") then
		return item:FindFirstChild("Handle") or item:FindFirstChildWhichIsA("BasePart", true)
	elseif item:IsA("Model") then
		return item.PrimaryPart or item:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function updateFruitEsp(rootPart)
	if not state.fruitEspEnabled then
		if next(fruitEspObjects) ~= nil then
			clearFruitEsp()
		end
		return 0
	end

	local fruits = collectFruits()
	local activeSet = {}

	for _, item in ipairs(fruits) do
		local adornee = getAdorneePart(item)
		local pos = getItemPosition(item)
		if adornee and pos then
			activeSet[item] = true
			local data = fruitEspObjects[item]
			if not data then
				local hl = makeHighlight(item, Color3.fromRGB(250, 204, 82), Color3.fromRGB(255, 238, 150))
				local bb, lbl = makeBillboard(adornee, Color3.fromRGB(255, 219, 102))
				data = { Highlight = hl, Billboard = bb, Label = lbl }
				fruitEspObjects[item] = data
			else
				data.Billboard.Adornee = adornee
			end

			local distText = ""
			if rootPart then
				distText = string.format(" [%.0fm]", (pos - rootPart.Position).Magnitude)
			end
			data.Label.Text = item.Name .. distText
		end
	end

	for obj, data in pairs(fruitEspObjects) do
		if not activeSet[obj] or not obj:IsDescendantOf(workspace) then
			if data.Highlight then data.Highlight:Destroy() end
			if data.Billboard then data.Billboard:Destroy() end
			fruitEspObjects[obj] = nil
		end
	end

	return #fruits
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
					local hl = makeHighlight(plr.Character, Color3.fromRGB(56, 189, 248), Color3.fromRGB(186, 230, 253))
					local bb, lbl = makeBillboard(otherRoot, Color3.fromRGB(186, 230, 253))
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
	local attrNames = { "ActiveQuest", "CurrentQuest", "QuestName", "HasQuest" }
	for _, attr in ipairs(attrNames) do
		local val = player:GetAttribute(attr)
		if val == true or (typeof(val) == "string" and val ~= "") then
			return true
		end
	end

	local containers = { player, player:FindFirstChild("Data"), player:FindFirstChild("QuestData") }
	for _, container in ipairs(containers) do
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

	local givers = collectQuestGivers()
	if #givers == 0 then
		return false
	end

	local nearest = nil
	local nearestDist = math.huge
	for _, g in ipairs(givers) do
		local dist = (g.Position - rootPart.Position).Magnitude
		if dist < nearestDist then
			nearestDist = dist
			nearest = g
		end
	end

	if not nearest then
		return false
	end

	lastQuestTryTime = now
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

	if state.autoQuestEnabled and tryAcceptNearestQuest(char, rootPart) then
		return
	end

	local target = findNearestEnemy(rootPart)
	if not target then
		if uiRefs.farmStatusLabel then
			uiRefs.farmStatusLabel.Text = "Cày Level: Không thấy quái"
		end
		return
	end

	local targetPos = target.Root.Position
	local standPos = targetPos + Vector3.new(0, state.farmHeight, 0)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(CFrame.lookAt(standPos, targetPos))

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
			"Đang đánh: %s (%.0f/%.0f)",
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
-- BẢNG MÀU VIP LUXURY (OBSIDIAN & ROYAL GOLD)
-- ==========================================
local THEME = {
	Bg = Color3.fromRGB(12, 14, 21),
	BgBottom = Color3.fromRGB(17, 20, 30),
	Header = Color3.fromRGB(18, 21, 32),
	Card = Color3.fromRGB(23, 27, 40),
	CardHover = Color3.fromRGB(30, 36, 54),
	CardActive = Color3.fromRGB(32, 33, 44),
	Surface = Color3.fromRGB(28, 33, 48),
	SurfaceHover = Color3.fromRGB(39, 46, 66),
	Line = Color3.fromRGB(48, 56, 80),
	Gold = Color3.fromRGB(250, 204, 82),
	GoldBright = Color3.fromRGB(255, 232, 145),
	GoldDeep = Color3.fromRGB(217, 145, 28),
	Accent = Color3.fromRGB(56, 189, 248),
	Success = Color3.fromRGB(52, 211, 153),
	Danger = Color3.fromRGB(244, 63, 94),
	DangerBg = Color3.fromRGB(52, 20, 30),
	Text = Color3.fromRGB(244, 246, 252),
	TextMuted = Color3.fromRGB(148, 160, 184),
	DarkText = Color3.fromRGB(18, 14, 6),
}

uiRefs.goldColor = THEME.Gold
uiRefs.mutedColor = THEME.TextMuted

local MENU_WIDTH = 344
local MENU_HEIGHT = 368

local TWEEN_FAST = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_SMOOTH = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

-- ==========================================
-- HÀM DỰNG COMPONENT UI VIP
-- ==========================================
local function addCorner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function addGoldGradient(parent, rotation)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, THEME.GoldBright),
		ColorSequenceKeypoint.new(0.5, THEME.Gold),
		ColorSequenceKeypoint.new(1, THEME.GoldDeep),
	})
	g.Rotation = rotation or 0
	g.Parent = parent
	return g
end

local function createSectionTitle(parent, text, layoutOrder)
	local wrap = Instance.new("Frame")
	wrap.Size = UDim2.new(1, 0, 0, 20)
	wrap.BackgroundTransparency = 1
	wrap.LayoutOrder = layoutOrder or 1
	wrap.Parent = parent

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(0, 3, 0, 11)
	bar.Position = UDim2.new(0, 2, 0.5, -5)
	bar.BackgroundColor3 = THEME.Gold
	bar.BorderSizePixel = 0
	bar.Parent = wrap
	addCorner(bar, 2)
	addGoldGradient(bar, 90)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -12, 1, 0)
	lbl.Position = UDim2.new(0, 10, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = string.upper(text)
	lbl.TextColor3 = THEME.Gold
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 10
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = wrap

	return wrap
end

-- Toggle Switch dạng Pill VIP (giữ nguyên API .Set / .Get / .Row tương thích hoàn toàn)
local function createCheckbox(parent, labelText, initialValue, layoutOrder, onChanged)
	local checked = initialValue == true

	local row = Instance.new("TextButton")
	row.Name = "ToggleCard"
	row.Size = UDim2.new(1, 0, 0, 34)
	row.BackgroundColor3 = checked and THEME.CardActive or THEME.Card
	row.BorderSizePixel = 0
	row.Text = ""
	row.AutoButtonColor = false
	row.LayoutOrder = layoutOrder or 1
	row.Parent = parent
	addCorner(row, 8)
	local rowStroke = addStroke(row, checked and THEME.Gold or THEME.Line, 1, checked and 0.45 or 0.55)

	local activeBar = Instance.new("Frame")
	activeBar.Size = UDim2.new(0, 3, 0, 18)
	activeBar.Position = UDim2.new(0, 0, 0.5, -9)
	activeBar.BackgroundColor3 = THEME.Gold
	activeBar.BackgroundTransparency = checked and 0 or 1
	activeBar.BorderSizePixel = 0
	activeBar.Parent = row
	addCorner(activeBar, 2)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -60, 1, 0)
	label.Position = UDim2.new(0, 11, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = checked and THEME.Text or Color3.fromRGB(214, 220, 234)
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 12
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local switchTrack = Instance.new("Frame")
	switchTrack.Size = UDim2.new(0, 38, 0, 20)
	switchTrack.Position = UDim2.new(1, -48, 0.5, -10)
	switchTrack.BackgroundColor3 = checked and THEME.Gold or THEME.Surface
	switchTrack.BorderSizePixel = 0
	switchTrack.Parent = row
	addCorner(switchTrack, 99)
	local trackStroke = addStroke(switchTrack, checked and THEME.GoldBright or THEME.Line, 1, checked and 0.2 or 0.35)

	local trackGrad = addGoldGradient(switchTrack, 0)
	trackGrad.Enabled = checked

	local knob = Instance.new("Frame")
	knob.Size = UDim2.new(0, 14, 0, 14)
	knob.Position = checked and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7)
	knob.BackgroundColor3 = checked and THEME.DarkText or THEME.TextMuted
	knob.BorderSizePixel = 0
	knob.Parent = switchTrack
	addCorner(knob, 99)

	local function setChecked(val, fireCallback, instant)
		checked = val == true
		trackGrad.Enabled = checked

		local targetKnobPos = checked and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7)
		local targetTrackColor = checked and THEME.Gold or THEME.Surface
		local targetKnobColor = checked and THEME.DarkText or THEME.TextMuted
		local targetRowColor = checked and THEME.CardActive or THEME.Card
		local targetStrokeColor = checked and THEME.Gold or THEME.Line
		local targetStrokeTrans = checked and 0.45 or 0.55

		if instant then
			knob.Position = targetKnobPos
			knob.BackgroundColor3 = targetKnobColor
			switchTrack.BackgroundColor3 = targetTrackColor
			trackStroke.Color = checked and THEME.GoldBright or THEME.Line
			row.BackgroundColor3 = targetRowColor
			rowStroke.Color = targetStrokeColor
			rowStroke.Transparency = targetStrokeTrans
			activeBar.BackgroundTransparency = checked and 0 or 1
			label.TextColor3 = checked and THEME.Text or Color3.fromRGB(214, 220, 234)
		else
			TweenService:Create(knob, TWEEN_FAST, { Position = targetKnobPos, BackgroundColor3 = targetKnobColor }):Play()
			TweenService:Create(switchTrack, TWEEN_FAST, { BackgroundColor3 = targetTrackColor }):Play()
			TweenService:Create(trackStroke, TWEEN_FAST, { Color = checked and THEME.GoldBright or THEME.Line, Transparency = checked and 0.2 or 0.35 }):Play()
			TweenService:Create(row, TWEEN_FAST, { BackgroundColor3 = targetRowColor }):Play()
			TweenService:Create(rowStroke, TWEEN_FAST, { Color = targetStrokeColor, Transparency = targetStrokeTrans }):Play()
			TweenService:Create(activeBar, TWEEN_FAST, { BackgroundTransparency = checked and 0 or 1 }):Play()
			label.TextColor3 = checked and THEME.Text or Color3.fromRGB(214, 220, 234)
		end

		if fireCallback and onChanged then
			onChanged(checked)
		end
	end

	row.MouseEnter:Connect(function()
		TweenService:Create(row, TWEEN_FAST, { BackgroundColor3 = THEME.CardHover }):Play()
	end)
	row.MouseLeave:Connect(function()
		TweenService:Create(row, TWEEN_FAST, { BackgroundColor3 = checked and THEME.CardActive or THEME.Card }):Play()
	end)
	row.Activated:Connect(function()
		setChecked(not checked, true, false)
	end)

	return {
		Row = row,
		Set = function(val)
			setChecked(val, false, false)
		end,
		Get = function()
			return checked
		end,
	}
end

local function createNumberRow(parent, labelText, initialValue, minVal, maxVal, step, layoutOrder, onChanged)
	local currentVal = initialValue

	local row = Instance.new("Frame")
	row.Name = "NumberCard"
	row.Size = UDim2.new(1, 0, 0, 34)
	row.BackgroundColor3 = THEME.Card
	row.BorderSizePixel = 0
	row.LayoutOrder = layoutOrder or 1
	row.Parent = parent
	addCorner(row, 8)
	addStroke(row, THEME.Line, 1, 0.55)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -132, 1, 0)
	label.Position = UDim2.new(0, 11, 0, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = THEME.TextMuted
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 12
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 26, 0, 24)
	minusBtn.Position = UDim2.new(1, -118, 0.5, -12)
	minusBtn.BackgroundColor3 = THEME.Surface
	minusBtn.BorderSizePixel = 0
	minusBtn.Text = "−"
	minusBtn.TextColor3 = THEME.Text
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 14
	minusBtn.AutoButtonColor = false
	minusBtn.Parent = row
	addCorner(minusBtn, 6)
	local minusStroke = addStroke(minusBtn, THEME.Line, 1, 0.4)

	local inputBox = Instance.new("TextBox")
	inputBox.Size = UDim2.new(0, 50, 0, 24)
	inputBox.Position = UDim2.new(1, -86, 0.5, -12)
	inputBox.BackgroundColor3 = THEME.Bg
	inputBox.BorderSizePixel = 0
	inputBox.Text = tostring(math.floor(currentVal + 0.5))
	inputBox.TextColor3 = THEME.GoldBright
	inputBox.Font = Enum.Font.GothamBold
	inputBox.TextSize = 12
	inputBox.ClearTextOnFocus = false
	inputBox.Parent = row
	addCorner(inputBox, 6)
	local inputStroke = addStroke(inputBox, THEME.Line, 1, 0.35)

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 26, 0, 24)
	plusBtn.Position = UDim2.new(1, -30, 0.5, -12)
	plusBtn.BackgroundColor3 = THEME.Surface
	plusBtn.BorderSizePixel = 0
	plusBtn.Text = "+"
	plusBtn.TextColor3 = THEME.Text
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 14
	plusBtn.AutoButtonColor = false
	plusBtn.Parent = row
	addCorner(plusBtn, 6)
	local plusStroke = addStroke(plusBtn, THEME.Line, 1, 0.4)

	local function bindStepperHover(btn, stroke)
		btn.MouseEnter:Connect(function()
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.SurfaceHover }):Play()
			stroke.Color = THEME.Gold
		end)
		btn.MouseLeave:Connect(function()
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.Surface }):Play()
			stroke.Color = THEME.Line
		end)
	end
	bindStepperHover(minusBtn, minusStroke)
	bindStepperHover(plusBtn, plusStroke)

	inputBox.Focused:Connect(function()
		inputStroke.Color = THEME.Gold
		inputStroke.Transparency = 0
	end)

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
		inputStroke.Color = THEME.Line
		inputStroke.Transparency = 0.35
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

local function createFlatButton(parent, text, layoutOrder, onClick, styleType)
	local isDanger = (styleType == true or styleType == "danger")
	local isPrimary = (styleType == "primary")

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 32)
	btn.BackgroundColor3 = isPrimary and THEME.Gold or (isDanger and THEME.DangerBg or THEME.Surface)
	btn.BorderSizePixel = 0
	btn.Text = text
	btn.TextColor3 = isPrimary and THEME.DarkText or (isDanger and THEME.Danger or THEME.Text)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 12
	btn.AutoButtonColor = false
	btn.LayoutOrder = layoutOrder or 1
	btn.Parent = parent
	addCorner(btn, 8)

	if isPrimary then
		addGoldGradient(btn, 0)
		addStroke(btn, THEME.GoldBright, 1, 0.25)
	elseif isDanger then
		addStroke(btn, THEME.Danger, 1, 0.35)
	else
		addStroke(btn, THEME.Line, 1, 0.4)
	end

	btn.MouseEnter:Connect(function()
		if isPrimary then
			TweenService:Create(btn, TWEEN_FAST, { BackgroundTransparency = 0.1 }):Play()
		elseif isDanger then
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.Danger, TextColor3 = Color3.fromRGB(255, 255, 255) }):Play()
		else
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.SurfaceHover }):Play()
		end
	end)
	btn.MouseLeave:Connect(function()
		if isPrimary then
			TweenService:Create(btn, TWEEN_FAST, { BackgroundTransparency = 0 }):Play()
		elseif isDanger then
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.DangerBg, TextColor3 = THEME.Danger }):Play()
		else
			TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = THEME.Surface }):Play()
		end
	end)
	if onClick then
		btn.Activated:Connect(onClick)
	end
	return btn
end

local function createStatusCard(parent, initialText, layoutOrder, dotColor)
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, 0, 0, 28)
	card.BackgroundColor3 = THEME.Bg
	card.BorderSizePixel = 0
	card.LayoutOrder = layoutOrder or 1
	card.Parent = parent
	addCorner(card, 7)
	addStroke(card, THEME.Line, 1, 0.55)

	local dot = Instance.new("Frame")
	dot.Size = UDim2.new(0, 6, 0, 6)
	dot.Position = UDim2.new(0, 10, 0.5, -3)
	dot.BackgroundColor3 = dotColor or THEME.Accent
	dot.BorderSizePixel = 0
	dot.Parent = card
	addCorner(dot, 99)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -28, 1, 0)
	lbl.Position = UDim2.new(0, 22, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = initialText
	lbl.TextColor3 = THEME.TextMuted
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 11
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = card

	return lbl
end

local function createInfoCard(parent, text, layoutOrder, height)
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, 0, 0, height or 48)
	card.BackgroundColor3 = THEME.Bg
	card.BorderSizePixel = 0
	card.LayoutOrder = layoutOrder or 1
	card.Parent = parent
	addCorner(card, 8)
	addStroke(card, THEME.Line, 1, 0.55)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -16, 1, -10)
	lbl.Position = UDim2.new(0, 8, 0, 5)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextColor3 = THEME.TextMuted
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 11
	lbl.TextWrapped = true
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.Parent = card
	return lbl
end

-- ==========================================
-- KHUNG GIAO DIỆN CHÍNH VIP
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
addCorner(mainFrame, 12)

-- Nền chuyển sắc chiều sâu
local bgGrad = Instance.new("UIGradient")
bgGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, THEME.Bg),
	ColorSequenceKeypoint.new(1, THEME.BgBottom),
})
bgGrad.Rotation = 135
bgGrad.Parent = mainFrame

-- Viền ánh kim VIP
local mainStroke = addStroke(mainFrame, THEME.Gold, 1.5, 0.25)
local borderGrad = Instance.new("UIGradient")
borderGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, THEME.GoldBright),
	ColorSequenceKeypoint.new(0.35, THEME.GoldDeep),
	ColorSequenceKeypoint.new(0.7, THEME.Line),
	ColorSequenceKeypoint.new(1, THEME.Gold),
})
borderGrad.Rotation = 45
borderGrad.Parent = mainStroke

-- Tự thu phóng nhẹ nếu màn hình điện thoại quá nhỏ
local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = mainFrame

local function updateResponsiveScale()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.Y < 420 or vp.X < 380 then
		uiScale.Scale = math.clamp(math.min((vp.X - 24) / MENU_WIDTH, (vp.Y - 40) / MENU_HEIGHT), 0.72, 1)
	else
		uiScale.Scale = 1
	end
end
updateResponsiveScale()
if workspace.CurrentCamera then
	trackConn(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale))
end

-- Thanh ánh sáng vàng VIP trên cùng
local topAccentBar = Instance.new("Frame")
topAccentBar.Name = "TopAccentBar"
topAccentBar.Size = UDim2.new(1, 0, 0, 2)
topAccentBar.Position = UDim2.new(0, 0, 0, 0)
topAccentBar.BackgroundColor3 = THEME.Gold
topAccentBar.BorderSizePixel = 0
topAccentBar.ZIndex = 3
topAccentBar.Parent = mainFrame
addGoldGradient(topAccentBar, 0)

-- Header sang trọng
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 48)
header.Position = UDim2.new(0, 0, 0, 2)
header.BackgroundColor3 = THEME.Header
header.BorderSizePixel = 0
header.Active = true
header.Parent = mainFrame

local vipBadge = Instance.new("Frame")
vipBadge.Size = UDim2.new(0, 38, 0, 20)
vipBadge.Position = UDim2.new(0, 12, 0.5, -10)
vipBadge.BackgroundColor3 = THEME.Gold
vipBadge.BorderSizePixel = 0
vipBadge.Parent = header
addCorner(vipBadge, 6)
addGoldGradient(vipBadge, 45)

local vipBadgeLabel = Instance.new("TextLabel")
vipBadgeLabel.Size = UDim2.new(1, 0, 1, 0)
vipBadgeLabel.BackgroundTransparency = 1
vipBadgeLabel.Text = "★ VIP"
vipBadgeLabel.TextColor3 = THEME.DarkText
vipBadgeLabel.Font = Enum.Font.GothamBlack
vipBadgeLabel.TextSize = 9
vipBadgeLabel.Parent = vipBadge

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -124, 0, 20)
titleLabel.Position = UDim2.new(0, 58, 0, 6)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = MENU_BRAND_TITLE
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBlack
titleLabel.TextSize = 13
titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = header

local titleGrad = Instance.new("UIGradient")
titleGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, THEME.GoldBright),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 255, 255)),
	ColorSequenceKeypoint.new(1, THEME.Gold),
})
titleGrad.Parent = titleLabel

local subtitleLabel = Instance.new("TextLabel")
subtitleLabel.Size = UDim2.new(1, -124, 0, 14)
subtitleLabel.Position = UDim2.new(0, 58, 0, 26)
subtitleLabel.BackgroundTransparency = 1
subtitleLabel.Text = "VIP EDITION  •  0 tính năng đang bật"
subtitleLabel.TextColor3 = THEME.TextMuted
subtitleLabel.Font = Enum.Font.GothamMedium
subtitleLabel.TextSize = 10
subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
subtitleLabel.Parent = header
uiRefs.subtitleLabel = subtitleLabel

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Name = "MinimizeButton"
minimizeBtn.Size = UDim2.new(0, 26, 0, 24)
minimizeBtn.Position = UDim2.new(1, -64, 0.5, -12)
minimizeBtn.BackgroundColor3 = THEME.Surface
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Text = "—"
minimizeBtn.TextColor3 = THEME.TextMuted
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 11
minimizeBtn.AutoButtonColor = false
minimizeBtn.Parent = header
addCorner(minimizeBtn, 6)
addStroke(minimizeBtn, THEME.Line, 1, 0.45)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.Size = UDim2.new(0, 26, 0, 24)
closeBtn.Position = UDim2.new(1, -34, 0.5, -12)
closeBtn.BackgroundColor3 = THEME.Surface
closeBtn.BorderSizePixel = 0
closeBtn.Text = "×"
closeBtn.TextColor3 = THEME.TextMuted
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 15
closeBtn.AutoButtonColor = false
closeBtn.Parent = header
addCorner(closeBtn, 6)
addStroke(closeBtn, THEME.Line, 1, 0.45)

minimizeBtn.MouseEnter:Connect(function()
	TweenService:Create(minimizeBtn, TWEEN_FAST, { BackgroundColor3 = THEME.SurfaceHover, TextColor3 = THEME.GoldBright }):Play()
end)
minimizeBtn.MouseLeave:Connect(function()
	TweenService:Create(minimizeBtn, TWEEN_FAST, { BackgroundColor3 = THEME.Surface, TextColor3 = THEME.TextMuted }):Play()
end)

closeBtn.MouseEnter:Connect(function()
	TweenService:Create(closeBtn, TWEEN_FAST, { BackgroundColor3 = THEME.Danger, TextColor3 = Color3.fromRGB(255, 255, 255) }):Play()
end)
closeBtn.MouseLeave:Connect(function()
	TweenService:Create(closeBtn, TWEEN_FAST, { BackgroundColor3 = THEME.Surface, TextColor3 = THEME.TextMuted }):Play()
end)

-- Thanh Tab dạng Capsule hiện đại
local tabShell = Instance.new("Frame")
tabShell.Name = "TabShell"
tabShell.Size = UDim2.new(1, -20, 0, 32)
tabShell.Position = UDim2.new(0, 10, 0, 56)
tabShell.BackgroundColor3 = THEME.Bg
tabShell.BorderSizePixel = 0
tabShell.Parent = mainFrame
addCorner(tabShell, 9)
addStroke(tabShell, THEME.Line, 1, 0.55)

local tabPad = Instance.new("UIPadding")
tabPad.PaddingTop = UDim.new(0, 3)
tabPad.PaddingBottom = UDim.new(0, 3)
tabPad.PaddingLeft = UDim.new(0, 3)
tabPad.PaddingRight = UDim.new(0, 3)
tabPad.Parent = tabShell

local tabBarLayout = Instance.new("UIListLayout")
tabBarLayout.FillDirection = Enum.FillDirection.Horizontal
tabBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabBarLayout.Padding = UDim.new(0, 3)
tabBarLayout.Parent = tabShell

local pagesContainer = Instance.new("Frame")
pagesContainer.Name = "Pages"
pagesContainer.Size = UDim2.new(1, 0, 1, -94)
pagesContainer.Position = UDim2.new(0, 0, 0, 94)
pagesContainer.BackgroundTransparency = 1
pagesContainer.Parent = mainFrame

local tabs = {}

local function selectTab(tabId)
	state.activeTab = tabId
	for id, tab in pairs(tabs) do
		local isActive = (id == tabId)
		tab.Page.Visible = isActive
		tab.Grad.Enabled = isActive
		if isActive then
			TweenService:Create(tab.Button, TWEEN_FAST, {
				BackgroundColor3 = THEME.Gold,
				BackgroundTransparency = 0,
				TextColor3 = THEME.DarkText,
			}):Play()
		else
			TweenService:Create(tab.Button, TWEEN_FAST, {
				BackgroundColor3 = THEME.Surface,
				BackgroundTransparency = 1,
				TextColor3 = THEME.TextMuted,
			}):Play()
		end
	end
end

local function createTab(id, title, order, totalTabs)
	local btn = Instance.new("TextButton")
	btn.Name = "Tab_" .. id
	btn.Size = UDim2.new(1 / totalTabs, -2.5, 1, 0)
	btn.BackgroundColor3 = THEME.Surface
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Text = title
	btn.TextColor3 = THEME.TextMuted
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.LayoutOrder = order
	btn.Parent = tabShell
	addCorner(btn, 6)

	local grad = addGoldGradient(btn, 0)
	grad.Enabled = false

	local page = Instance.new("ScrollingFrame")
	page.Name = "Page_" .. id
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.ScrollBarThickness = 3
	page.ScrollBarImageColor3 = THEME.Gold
	page.ScrollBarImageTransparency = 0.45
	page.ScrollingDirection = Enum.ScrollingDirection.Y
	page.Visible = false
	page.Parent = pagesContainer

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 12)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = page

	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 6)
	list.Parent = page

	tabs[id] = { Button = btn, Grad = grad, Page = page }
	btn.Activated:Connect(function()
		selectTab(id)
	end)

	return page
end

local movementPage = createTab("movement", "⚡ Di chuyển", 1, 4)
local itemsPage = createTab("items", "★ Vật phẩm", 2, 4)
local utilityPage = createTab("utility", "✦ Tiện ích", 3, 4)
local settingsPage = createTab("settings", "⚙ Cài đặt", 4, 4)

-- ==========================================
-- TAB 1: DI CHUYỂN
-- ==========================================
createSectionTitle(movementPage, "Tốc độ & Nhảy", 1)

uiRefs.speedCheckbox = createCheckbox(movementPage, "Bật tăng tốc chạy", state.speedEnabled, 2, function(isOn)
	state.speedEnabled = isOn
	applySpeed()
	syncMiniIndicator()
end)

local speedNumberRow = createNumberRow(movementPage, "Tốc độ chạy", state.targetSpeed, MIN_SPEED, MAX_SPEED, STEP_SPEED, 3, function(val)
	state.targetSpeed = val
	if state.speedEnabled then
		applySpeed()
	end
end)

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

createSectionTitle(movementPage, "Bay & Xuyên tường", 7)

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

createSectionTitle(movementPage, "Lướt, Năng lượng & Trọng lực", 11)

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

uiRefs.gravityCheckbox = createCheckbox(movementPage, "Tùy chỉnh trọng lực", state.gravityEnabled, 15, function(isOn)
	state.gravityEnabled = isOn
	applyGravity()
	syncMiniIndicator()
end)

local gravityRow = createNumberRow(movementPage, "Trọng lực", state.targetGravity, MIN_GRAVITY, MAX_GRAVITY, STEP_GRAVITY, 16, function(val)
	state.targetGravity = val
	if state.gravityEnabled then
		applyGravity()
	end
end)

createFlatButton(movementPage, "Đặt lại tất cả di chuyển", 17, function()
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
createSectionTitle(itemsPage, "Săn Trái & Định vị", 1)

local fruitStatusLabel = createStatusCard(
	itemsPage,
	fruitRemote and "Trạng thái: Sẵn sàng (Server)" or "Trạng thái: Sẵn sàng (Client)",
	6,
	THEME.Success
)
local fruitCountLabel = createStatusCard(itemsPage, "Trái trên bản đồ: 0", 7, THEME.Gold)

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
	rootPart.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(CFrame.new(pos + FRUIT_CONFIG.TELEPORT_OFFSET))
	fruitStatusLabel.Text = "Đã tới: " .. fruit.Name
end

local autoFruitCheckbox
autoFruitCheckbox = createCheckbox(itemsPage, "Tự dịch chuyển tới trái", state.autoFruitEnabled, 2, function(isOn)
	state.autoFruitEnabled = isOn
	if fruitRemote then
		fruitRemote:FireServer("toggle", isOn)
	else
		if isOn then
			fruitStatusLabel.Text = "Đang bật tự tìm trái (Client)..."
			teleportLocalToNearestFruit(true)
		else
			fruitStatusLabel.Text = "Trạng thái: Đã tắt tự tìm"
		end
	end
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Tự nhặt khi đứng gần trái", state.autoCollectEnabled, 3, function(isOn)
	state.autoCollectEnabled = isOn
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Định vị trái (Fruit ESP)", state.fruitEspEnabled, 4, function(isOn)
	state.fruitEspEnabled = isOn
	if not isOn then
		clearFruitEsp()
	end
	syncMiniIndicator()
end)

createFlatButton(itemsPage, "⚡ Dịch chuyển tới trái gần nhất", 5, function()
	if fruitRemote then
		fruitRemote:FireServer("teleport_now")
	else
		teleportLocalToNearestFruit(false)
	end
end, "primary")

createSectionTitle(itemsPage, "Tự Cày Level (Auto Farm)", 8)

local farmStatusLabel = createStatusCard(itemsPage, "Cày Level: Đang tắt", 13, THEME.Accent)
uiRefs.farmStatusLabel = farmStatusLabel

uiRefs.autoFarmCheckbox = createCheckbox(itemsPage, "Tự cày Level (Auto Farm)", state.autoFarmEnabled, 9, function(isOn)
	state.autoFarmEnabled = isOn
	if isOn then
		farmStatusLabel.Text = "Cày Level: Đang tìm quái..."
	else
		farmStatusLabel.Text = "Cày Level: Đang tắt"
	end
	syncMiniIndicator()
end)

createCheckbox(itemsPage, "Tự nhận nhiệm vụ (Auto Quest)", state.autoQuestEnabled, 10, function(isOn)
	state.autoQuestEnabled = isOn
	if isOn then
		lastQuestTryTime = 0
	end
end)

createCheckbox(itemsPage, "Tự cầm vũ khí (Auto Equip)", state.autoEquipEnabled, 11, function(isOn)
	state.autoEquipEnabled = isOn
end)

createNumberRow(itemsPage, "Độ cao né đòn", state.farmHeight, MIN_FARM_HEIGHT, MAX_FARM_HEIGHT, STEP_FARM_HEIGHT, 12, function(val)
	state.farmHeight = val
end)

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
createSectionTitle(utilityPage, "Hiển thị & Hỗ trợ", 1)

createCheckbox(utilityPage, "Định vị người chơi (Player ESP)", state.playerEspEnabled, 2, function(isOn)
	state.playerEspEnabled = isOn
	if not isOn then
		clearPlayerEsp()
	end
	syncMiniIndicator()
end)

createCheckbox(utilityPage, "Chế độ sáng toàn map (Fullbright)", state.fullbrightEnabled, 3, function(isOn)
	state.fullbrightEnabled = isOn
	applyFullbright()
	syncMiniIndicator()
end)

createCheckbox(utilityPage, "Chống văng AFK (Anti-AFK)", state.antiAfkEnabled, 4, function(isOn)
	state.antiAfkEnabled = isOn
	applyAntiAfk()
	syncMiniIndicator()
end)

createNumberRow(utilityPage, "Góc nhìn (FOV)", state.fovValue, MIN_FOV, MAX_FOV, STEP_FOV, 5, function(val)
	state.fovValue = val
	applyFov()
end)

createSectionTitle(utilityPage, "Dịch chuyển & Lưu vị trí", 6)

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

targetBtn = createFlatButton(utilityPage, "Mục tiêu: Chưa chọn (Bấm chọn)", 7, function()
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

local utilityStatusLabel = createStatusCard(utilityPage, "Sẵn sàng", 10, THEME.Success)

createFlatButton(utilityPage, "⚡ Dịch chuyển tới mục tiêu", 8, function()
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
	myRoot.AssemblyLinearVelocity = Vector3.zero
	player.Character:PivotTo(targetRoot.CFrame * CFrame.new(0, 3, -3))
	utilityStatusLabel.Text = "Đã tới gần " .. target.DisplayName
end, "primary")

local savedPosRow = Instance.new("Frame")
savedPosRow.Size = UDim2.new(1, 0, 0, 32)
savedPosRow.BackgroundTransparency = 1
savedPosRow.LayoutOrder = 9
savedPosRow.Parent = utilityPage

local savePosBtn = Instance.new("TextButton")
savePosBtn.Size = UDim2.new(0.49, 0, 1, 0)
savePosBtn.BackgroundColor3 = THEME.Surface
savePosBtn.BorderSizePixel = 0
savePosBtn.Text = "Lưu vị trí"
savePosBtn.TextColor3 = THEME.Text
savePosBtn.Font = Enum.Font.GothamBold
savePosBtn.TextSize = 11
savePosBtn.AutoButtonColor = false
savePosBtn.Parent = savedPosRow
addCorner(savePosBtn, 8)
addStroke(savePosBtn, THEME.Line, 1, 0.4)

local loadPosBtn = Instance.new("TextButton")
loadPosBtn.Size = UDim2.new(0.49, 0, 1, 0)
loadPosBtn.Position = UDim2.new(0.51, 0, 0, 0)
loadPosBtn.BackgroundColor3 = THEME.Surface
loadPosBtn.BorderSizePixel = 0
loadPosBtn.Text = "Về vị trí lưu"
loadPosBtn.TextColor3 = THEME.GoldBright
loadPosBtn.Font = Enum.Font.GothamBold
loadPosBtn.TextSize = 11
loadPosBtn.AutoButtonColor = false
loadPosBtn.Parent = savedPosRow
addCorner(loadPosBtn, 8)
addStroke(loadPosBtn, THEME.Gold, 1, 0.45)

for _, b in ipairs({ savePosBtn, loadPosBtn }) do
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TWEEN_FAST, { BackgroundColor3 = THEME.SurfaceHover }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TWEEN_FAST, { BackgroundColor3 = THEME.Surface }):Play()
	end)
end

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
		myRoot.AssemblyLinearVelocity = Vector3.zero
		char:PivotTo(state.savedCFrame)
		utilityStatusLabel.Text = "Đã quay về vị trí lưu"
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
createSectionTitle(settingsPage, "Cấu hình hệ thống", 1)

createCheckbox(settingsPage, "Giữ cấu hình khi hồi sinh", state.keepOnRespawn, 2, function(isOn)
	state.keepOnRespawn = isOn
end)

createCheckbox(settingsPage, "Giới hạn kéo trong màn hình", state.clampToScreen, 3, function(isOn)
	state.clampToScreen = isOn
end)

createCheckbox(settingsPage, "Tối ưu FPS (tắt bóng & hiệu ứng)", state.fpsBoostEnabled, 4, function(isOn)
	state.fpsBoostEnabled = isOn
	applyFpsBoost()
	syncMiniIndicator()
end)

createSectionTitle(settingsPage, "Thông tin & Điều khiển", 5)

createInfoCard(
	settingsPage,
	MENU_BRAND_TITLE .. "  •  VIP UI\nPhím tắt PC: RightShift ẩn/hiện menu, F để Lướt.\nBay: WASD/cần gạt + xoay camera. Space/E lên, Ctrl/Q xuống.",
	6,
	56
)

local destroyMenu -- forward declaration

createFlatButton(settingsPage, "Đóng & hủy menu hoàn toàn", 7, function()
	destroyMenu()
end, "danger")

-- ==========================================
-- NÚT THU GỌN VIP
-- ==========================================
local miniBtn = Instance.new("TextButton")
miniBtn.Name = "MiniButton"
miniBtn.Size = UDim2.new(0, 134, 0, 34)
miniBtn.Position = UDim2.new(0, 14, 0.5, -17)
miniBtn.BackgroundColor3 = THEME.Bg
miniBtn.BorderSizePixel = 0
miniBtn.Text = ""
miniBtn.Visible = false
miniBtn.Active = true
miniBtn.AutoButtonColor = false
miniBtn.Parent = screenGui
addCorner(miniBtn, 99)
local miniStroke = addStroke(miniBtn, THEME.Gold, 1.5, 0.2)
addGoldGradient(miniStroke, 35)

local miniDot = Instance.new("Frame")
miniDot.Size = UDim2.new(0, 8, 0, 8)
miniDot.Position = UDim2.new(0, 11, 0.5, -4)
miniDot.BackgroundColor3 = THEME.TextMuted
miniDot.BorderSizePixel = 0
miniDot.Parent = miniBtn
addCorner(miniDot, 99)
uiRefs.miniDot = miniDot

local miniLabel = Instance.new("TextLabel")
miniLabel.Size = UDim2.new(1, -56, 1, 0)
miniLabel.Position = UDim2.new(0, 24, 0, 0)
miniLabel.BackgroundTransparency = 1
miniLabel.Text = MENU_MINI_TITLE
miniLabel.TextColor3 = THEME.Text
miniLabel.Font = Enum.Font.GothamBold
miniLabel.TextSize = 11
miniLabel.TextTruncate = Enum.TextTruncate.AtEnd
miniLabel.TextXAlignment = Enum.TextXAlignment.Left
miniLabel.Parent = miniBtn

local miniCountPill = Instance.new("Frame")
miniCountPill.Size = UDim2.new(0, 28, 0, 18)
miniCountPill.Position = UDim2.new(1, -34, 0.5, -9)
miniCountPill.BackgroundColor3 = THEME.Card
miniCountPill.BorderSizePixel = 0
miniCountPill.Parent = miniBtn
addCorner(miniCountPill, 99)

local miniCountLabel = Instance.new("TextLabel")
miniCountLabel.Size = UDim2.new(1, 0, 1, 0)
miniCountLabel.BackgroundTransparency = 1
miniCountLabel.Text = "VIP"
miniCountLabel.TextColor3 = THEME.TextMuted
miniCountLabel.Font = Enum.Font.GothamBlack
miniCountLabel.TextSize = 9
miniCountLabel.Parent = miniCountPill
uiRefs.miniCountLabel = miniCountLabel

-- ==========================================
-- NÚT LƯỚT NỔI VIP (CHO MOBILE & KÉO THẢ ĐƯỢC)
-- ==========================================
local dashFloatBtn = Instance.new("TextButton")
dashFloatBtn.Name = "DashFloatButton"
dashFloatBtn.Size = UDim2.new(0, 82, 0, 36)
dashFloatBtn.Position = UDim2.new(1, -118, 1, -150)
dashFloatBtn.BackgroundColor3 = THEME.Bg
dashFloatBtn.BorderSizePixel = 0
dashFloatBtn.Text = "⚡ LƯỚT"
dashFloatBtn.TextColor3 = THEME.GoldBright
dashFloatBtn.Font = Enum.Font.GothamBlack
dashFloatBtn.TextSize = 12
dashFloatBtn.Visible = false
dashFloatBtn.Active = true
dashFloatBtn.AutoButtonColor = false
dashFloatBtn.Parent = screenGui
addCorner(dashFloatBtn, 18)
local dashStroke = addStroke(dashFloatBtn, THEME.Gold, 1.5, 0.15)
addGoldGradient(dashStroke, 45)
uiRefs.dashFloatBtn = dashFloatBtn

-- ==========================================
-- THÔNG BÁO CHÀO MỪNG VIP KHI KHỞI CHẠY
-- ==========================================
local function showVipToast(message)
	local toast = Instance.new("Frame")
	toast.Size = UDim2.new(0, 260, 0, 36)
	toast.Position = UDim2.new(1, -274, 1, 20)
	toast.BackgroundColor3 = THEME.Bg
	toast.BackgroundTransparency = 0.08
	toast.BorderSizePixel = 0
	toast.Parent = screenGui
	addCorner(toast, 10)
	local toastStroke = addStroke(toast, THEME.Gold, 1.2, 0.25)
	addGoldGradient(toastStroke, 0)

	local toastText = Instance.new("TextLabel")
	toastText.Size = UDim2.new(1, -20, 1, 0)
	toastText.Position = UDim2.new(0, 10, 0, 0)
	toastText.BackgroundTransparency = 1
	toastText.Text = "★ " .. message
	toastText.TextColor3 = THEME.GoldBright
	toastText.Font = Enum.Font.GothamBold
	toastText.TextSize = 11
	toastText.TextTruncate = Enum.TextTruncate.AtEnd
	toastText.TextXAlignment = Enum.TextXAlignment.Left
	toastText.Parent = toast

	TweenService:Create(toast, TWEEN_SMOOTH, { Position = UDim2.new(1, -274, 1, -50) }):Play()
	task.delay(2.6, function()
		if toast and toast.Parent then
			local out = TweenService:Create(toast, TWEEN_SMOOTH, { Position = UDim2.new(1, -274, 1, 20) })
			out:Play()
			out.Completed:Connect(function()
				if toast and toast.Parent then
					toast:Destroy()
				end
			end)
		end
	end)
end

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

		local shrink = TweenService:Create(mainFrame, TWEEN_SMOOTH, { Size = UDim2.new(0, MENU_WIDTH, 0, 0) })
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
		local scaledW = MENU_WIDTH * uiScale.Scale
		local scaledH = MENU_HEIGHT * uiScale.Scale
		local openX = math.clamp(miniBtn.AbsolutePosition.X - screenGui.AbsolutePosition.X, 0, math.max(0, viewport.X - scaledW))
		local openY = math.clamp(miniBtn.AbsolutePosition.Y - screenGui.AbsolutePosition.Y, 0, math.max(0, viewport.Y - inset.Y - scaledH))

		miniBtn.Visible = false
		mainFrame.Position = UDim2.fromOffset(openX, openY)
		mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, 0)
		mainFrame.Visible = true

		TweenService:Create(mainFrame, TWEEN_SMOOTH, { Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT) }):Play()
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

		local fruitCount = 0
		if state.fruitEspEnabled then
			fruitCount = updateFruitEsp(rootPart)
		else
			if next(fruitEspObjects) ~= nil then
				clearFruitEsp()
			end
			fruitCount = #collectFruits()
		end
		fruitCountLabel.Text = "Trái trên bản đồ: " .. tostring(fruitCount)

		updatePlayerEsp(rootPart)

		if state.noEnergyEnabled then
			refillEnergyClient()
		end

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
showVipToast(MENU_BRAND_TITLE .. " đã sẵn sàng")
