-- CustomMenuUI (2).lua (All-in-One: gộp Client UI + Server FruitTeleport trong 1 file duy nhất)
-- Cách dùng:
--   • Cách 1 (1 file duy nhất - nhanh gọn): Đặt làm LocalScript trong StarterPlayer > StarterPlayerScripts.
--     Menu sẽ tự chạy ở chế độ Client (đầy đủ Di chuyển + Tự dịch chuyển tới trái).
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
}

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
		if obj and not seen[obj] and obj:IsDescendantOf(workspace) then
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
	local lastTeleportTime = {}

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

	Players.PlayerRemoving:Connect(function(targetPlayer)
		autoEnabled[targetPlayer] = nil
		lastTeleportTime[targetPlayer] = nil
	end)

	return
end

-- ==========================================
-- PHẦN 2: CHẠY TRÊN CLIENT (LocalScript)
-- ==========================================
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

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

local state = {
	speedEnabled = false,
	targetSpeed = 50,
	jumpEnabled = false,
	targetJump = 100,
	infJumpEnabled = false,
	flyEnabled = false,
	flySpeed = DEFAULT_FLY_SPEED,
	noclipEnabled = false,
	autoFruitEnabled = false,
	keepOnRespawn = true,
	clampToScreen = true,
	minimized = false,
	activeTab = "movement",
}

local walkSpeedConn = nil
local jumpPowerConn = nil
local flyRenderConn = nil
local noclipSteppedConn = nil
local noclipCachedParts = {}

local flyAttachment = nil
local flyLinearVel = nil
local flyAlignOri = nil

local localLastTeleport = 0
local fruitRemote = ReplicatedStorage:WaitForChild("FruitTeleportEvent", 2)

local uiRefs = {}

local function syncMiniIndicator()
	if uiRefs.miniDot then
		local active = state.speedEnabled
			or state.jumpEnabled
			or state.infJumpEnabled
			or state.flyEnabled
			or state.noclipEnabled
			or state.autoFruitEnabled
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

-- ==========================================
-- LOGIC WALKSPEED & JUMPPOWER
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
		if state.speedEnabled and humanoid.Parent and humanoid.WalkSpeed ~= state.targetSpeed then
			humanoid.WalkSpeed = state.targetSpeed
		end
	end)

	jumpPowerConn = humanoid:GetPropertyChangedSignal("JumpPower"):Connect(function()
		if state.jumpEnabled and humanoid.Parent and humanoid.JumpPower ~= state.targetJump then
			humanoid.UseJumpPower = true
			humanoid.JumpPower = state.targetJump
		end
	end)
end

local function applySpeed()
	local _, humanoid = getCharacterParts()
	if not humanoid then
		local char = player.Character or player.CharacterAdded:Wait()
		humanoid = char:WaitForChild("Humanoid", 5)
	end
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
		local char = player.Character or player.CharacterAdded:Wait()
		humanoid = char:WaitForChild("Humanoid", 5)
	end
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

-- ==========================================
-- LOGIC NHẢY VÔ HẠN (INFINITE JUMP)
-- ==========================================
UserInputService.JumpRequest:Connect(function()
	if not state.infJumpEnabled or state.flyEnabled then
		return
	end
	local _, humanoid = getCharacterParts()
	if humanoid and humanoid.Health > 0 then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end)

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
		if not state.flyEnabled then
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
		if not state.noclipEnabled then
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
-- ĐỒNG BỘ KHI HỒI SINH
-- ==========================================
if player.Character then
	local _, humanoid = getCharacterParts(player.Character)
	bindHumanoid(humanoid)
end

player.CharacterAdded:Connect(function(char)
	stopFly()
	table.clear(noclipCachedParts)

	local humanoid = char:WaitForChild("Humanoid", 10)
	char:WaitForChild("HumanoidRootPart", 10)

	if not humanoid then
		return
	end

	if state.keepOnRespawn then
		bindHumanoid(humanoid)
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

		stopFly()
		stopNoclip()
		if walkSpeedConn then
			walkSpeedConn:Disconnect()
			walkSpeedConn = nil
		end
		if jumpPowerConn then
			jumpPowerConn:Disconnect()
			jumpPowerConn = nil
		end

		if uiRefs.speedCheckbox then uiRefs.speedCheckbox.Set(false) end
		if uiRefs.jumpCheckbox then uiRefs.jumpCheckbox.Set(false) end
		if uiRefs.infJumpCheckbox then uiRefs.infJumpCheckbox.Set(false) end
		if uiRefs.flyCheckbox then uiRefs.flyCheckbox.Set(false) end
		if uiRefs.noclipCheckbox then uiRefs.noclipCheckbox.Set(false) end
		syncMiniIndicator()
	end
end)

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
	Text = Color3.fromRGB(236, 239, 244),
	TextMuted = Color3.fromRGB(142, 150, 166),
}

uiRefs.accentColor = THEME.Accent
uiRefs.mutedColor = THEME.TextMuted

local MENU_WIDTH = 264
local MENU_HEIGHT = 270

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
	inputBox.Text = tostring(currentVal)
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

local function createFlatButton(parent, text, layoutOrder, onClick)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 26)
	btn.BackgroundColor3 = THEME.Surface
	btn.BorderSizePixel = 0
	btn.Text = text
	btn.TextColor3 = THEME.TextMuted
	btn.Font = Enum.Font.GothamMedium
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.LayoutOrder = layoutOrder or 1
	btn.Parent = parent
	addCorner(btn, 6)
	addStroke(btn, THEME.Line, 1)

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = THEME.SurfaceHover
		btn.TextColor3 = THEME.Text
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = THEME.Surface
		btn.TextColor3 = THEME.TextMuted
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
titleLabel.Size = UDim2.new(1, -44, 1, 0)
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
minimizeBtn.Position = UDim2.new(1, -30, 0.5, -10)
minimizeBtn.BackgroundColor3 = THEME.Surface
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Text = "—"
minimizeBtn.TextColor3 = THEME.TextMuted
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 10
minimizeBtn.AutoButtonColor = false
minimizeBtn.Parent = header
addCorner(minimizeBtn, 5)

minimizeBtn.MouseEnter:Connect(function()
	minimizeBtn.BackgroundColor3 = THEME.SurfaceHover
	minimizeBtn.TextColor3 = THEME.Text
end)
minimizeBtn.MouseLeave:Connect(function()
	minimizeBtn.BackgroundColor3 = THEME.Surface
	minimizeBtn.TextColor3 = THEME.TextMuted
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

local movementPage = createTab("movement", "Di chuyển", 1, 3)
local itemsPage = createTab("items", "Vật phẩm", 2, 3)
local settingsPage = createTab("settings", "Cài đặt", 3, 3)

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

createFlatButton(movementPage, "Đặt lại tất cả di chuyển", 12, function()
	state.speedEnabled = false
	state.targetSpeed = 50
	state.jumpEnabled = false
	state.targetJump = 100
	state.infJumpEnabled = false
	state.flyEnabled = false
	state.flySpeed = DEFAULT_FLY_SPEED
	state.noclipEnabled = false

	uiRefs.speedCheckbox.Set(false)
	speedNumberRow.Set(state.targetSpeed)
	uiRefs.jumpCheckbox.Set(false)
	jumpNumberRow.Set(state.targetJump)
	uiRefs.infJumpCheckbox.Set(false)
	uiRefs.flyCheckbox.Set(false)
	flySpeedRow.Set(state.flySpeed)
	uiRefs.noclipCheckbox.Set(false)

	applySpeed()
	applyJump()
	applyFly()
	applyNoclip()
	syncMiniIndicator()
end)

-- ==========================================
-- TAB 2: VẬT PHẨM (TỰ ĐỘNG CHỌN SERVER HOẶC CLIENT)
-- ==========================================
local fruitStatusLabel = Instance.new("TextLabel")
fruitStatusLabel.Size = UDim2.new(1, -8, 0, 18)
fruitStatusLabel.BackgroundTransparency = 1
fruitStatusLabel.Text = fruitRemote and "Trạng thái: Sẵn sàng (Server)" or "Trạng thái: Sẵn sàng (Client)"
fruitStatusLabel.TextColor3 = THEME.TextMuted
fruitStatusLabel.Font = Enum.Font.Gotham
fruitStatusLabel.TextSize = 11
fruitStatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
fruitStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
fruitStatusLabel.LayoutOrder = 3
fruitStatusLabel.Parent = itemsPage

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
autoFruitCheckbox = createCheckbox(itemsPage, "Tự dịch chuyển tới trái", state.autoFruitEnabled, 1, function(isOn)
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

createFlatButton(itemsPage, "Dịch chuyển tới trái gần nhất", 2, function()
	if fruitRemote then
		fruitRemote:FireServer("teleport_now")
	else
		teleportLocalToNearestFruit(false)
	end
end)

if fruitRemote then
	fruitRemote.OnClientEvent:Connect(function(message)
		if typeof(message) == "string" then
			fruitStatusLabel.Text = message
			if message == "Không có quyền sử dụng" then
				state.autoFruitEnabled = false
				autoFruitCheckbox.Set(false)
				syncMiniIndicator()
			end
		end
	end)
else
	-- Vòng lặp tự dịch chuyển nội bộ khi chạy 1 file LocalScript duy nhất
	task.spawn(function()
		while screenGui.Parent do
			task.wait(FRUIT_CONFIG.AUTO_SCAN_INTERVAL)
			if state.autoFruitEnabled then
				teleportLocalToNearestFruit(true)
			end
		end
	end)
end

-- ==========================================
-- TAB 3: CÀI ĐẶT
-- ==========================================
createCheckbox(settingsPage, "Giữ cấu hình khi hồi sinh", state.keepOnRespawn, 1, function(isOn)
	state.keepOnRespawn = isOn
end)

createCheckbox(settingsPage, "Giới hạn kéo trong màn hình", state.clampToScreen, 2, function(isOn)
	state.clampToScreen = isOn
end)

local flyHintLabel = Instance.new("TextLabel")
flyHintLabel.Size = UDim2.new(1, -4, 0, 34)
flyHintLabel.BackgroundTransparency = 1
flyHintLabel.Text = "Mẹo bay: Dùng cần gạt/WASD + xoay camera. PC nhấn Space/E để lên, Ctrl/Q để xuống."
flyHintLabel.TextColor3 = THEME.TextMuted
flyHintLabel.Font = Enum.Font.Gotham
flyHintLabel.TextSize = 10
flyHintLabel.TextWrapped = true
flyHintLabel.TextXAlignment = Enum.TextXAlignment.Left
flyHintLabel.LayoutOrder = 3
flyHintLabel.Parent = settingsPage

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
-- KÉO THẢ MƯỢT (MOBILE + PC)
-- ==========================================
local function makeDraggable(dragHandle, targetGui, onDragStateChanged)
	local dragging = false
	local dragInput = nil
	local dragStart = nil
	local startPos = nil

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
			newX = math.clamp(newX, 0, math.max(0, viewport.X - absSize.X))
			newY = math.clamp(newY, 0, math.max(0, viewport.Y - absSize.Y))
		end

		targetGui.Position = UDim2.fromOffset(newX, newY)
	end

	dragHandle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = UDim2.fromOffset(targetGui.AbsolutePosition.X, targetGui.AbsolutePosition.Y)
			targetGui.Position = startPos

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

	UserInputService.InputChanged:Connect(function(input)
		if dragging and input == dragInput then
			updatePosition(input)
		end
	end)
end

makeDraggable(header, mainFrame)

local miniWasDragged = false
makeDraggable(miniBtn, miniBtn, function(didMove)
	miniWasDragged = didMove
end)

-- ==========================================
-- THU NHỎ / MỞ RỘNG MƯỢT
-- ==========================================
local tweenInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

minimizeBtn.Activated:Connect(function()
	if state.minimized then
		return
	end
	state.minimized = true
	miniBtn.Position = UDim2.fromOffset(mainFrame.AbsolutePosition.X, mainFrame.AbsolutePosition.Y)

	local shrink = TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, 0) })
	shrink:Play()
	shrink.Completed:Connect(function()
		if state.minimized then
			mainFrame.Visible = false
			miniBtn.Visible = true
		end
	end)
end)

miniBtn.Activated:Connect(function()
	if miniWasDragged then
		miniWasDragged = false
		return
	end
	if not state.minimized then
		return
	end
	state.minimized = false

	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local openX = math.clamp(miniBtn.AbsolutePosition.X, 0, math.max(0, viewport.X - MENU_WIDTH))
	local openY = math.clamp(miniBtn.AbsolutePosition.Y, 0, math.max(0, viewport.Y - MENU_HEIGHT))

	miniBtn.Visible = false
	mainFrame.Position = UDim2.fromOffset(openX, openY)
	mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, 0)
	mainFrame.Visible = true

	TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT) }):Play()
end)

selectTab("movement")
syncMiniIndicator()
