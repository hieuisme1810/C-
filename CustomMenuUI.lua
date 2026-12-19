-- CustomMenuUI.lua (LocalScript - đặt trong StarterPlayer > StarterPlayerScripts hoặc StarterGui)

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer
if not player then
	warn("[CustomMenuUI] Script này phải chạy dưới dạng LocalScript (Client)!")
	return
end

local playerGui = player:WaitForChild("PlayerGui")

-- Xóa bản UI cũ nếu đã tồn tại để tránh trùng lặp
local existingGui = playerGui:FindFirstChild("CustomMenuUI")
if existingGui then
	existingGui:Destroy()
end

-- ==========================================
-- CẤU HÌNH CHUNG
-- ==========================================
local DEFAULT_SPEED = 16
local MIN_SPEED = 16
local MAX_SPEED = 200
local STEP_SPEED = 5

-- Cấu hình tự động tìm & nhặt rương
local CHEST_TAG = "Chest" -- Tag CollectionService (nếu game của bạn có gắn tag)
local CHEST_KEYWORDS = { "chest", "ruong", "rương", "treasure" } -- Từ khóa nhận diện tên rương trong Workspace
local TELEPORT_DELAY = 0.45 -- Thời gian dừng ở mỗi rương (giây) để kịp kích hoạt chạm/nhặt
local CHEST_COOLDOWN = 10 -- Bỏ qua rương vừa tới trong 10 giây để tránh lặp lại rương đã mở
local CHEST_OFFSET = Vector3.new(0, 2.5, 0) -- Độ lệch vị trí khi dịch chuyển tới rương

-- Trạng thái hoạt động
local targetSpeed = 50
local isSpeedEnabled = false
local isAutoChestEnabled = false
local isMinimized = false
local chestStatusText = "Rương: Sẵn sàng"

local walkSpeedConn = nil
local visitedChests = {} -- [Instance] = os.clock()

-- ==========================================
-- LOGIC TỐC ĐỘ (WALKSPEED)
-- ==========================================
local function getCharacterAndHumanoid(character)
	local char = character or player.Character
	if not char then
		return nil, nil
	end
	return char, char:FindFirstChildOfClass("Humanoid")
end

local function bindHumanoid(humanoid)
	if walkSpeedConn then
		walkSpeedConn:Disconnect()
		walkSpeedConn = nil
	end
	if not humanoid then
		return
	end

	if isSpeedEnabled then
		humanoid.WalkSpeed = targetSpeed
	end

	walkSpeedConn = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if isSpeedEnabled and humanoid.Parent and humanoid.WalkSpeed ~= targetSpeed then
			humanoid.WalkSpeed = targetSpeed
		end
	end)
end

local function applySpeed()
	local _, humanoid = getCharacterAndHumanoid()
	if not humanoid then
		local char = player.Character or player.CharacterAdded:Wait()
		humanoid = char:WaitForChild("Humanoid", 5)
	end
	if not humanoid then
		return
	end

	if isSpeedEnabled then
		humanoid.WalkSpeed = targetSpeed
		bindHumanoid(humanoid)
	else
		if walkSpeedConn then
			walkSpeedConn:Disconnect()
			walkSpeedConn = nil
		end
		humanoid.WalkSpeed = DEFAULT_SPEED
	end
end

if player.Character then
	local _, hum = getCharacterAndHumanoid(player.Character)
	bindHumanoid(hum)
end

player.CharacterAdded:Connect(function(char)
	local humanoid = char:WaitForChild("Humanoid", 10)
	if humanoid then
		bindHumanoid(humanoid)
	end
end)

-- ==========================================
-- LOGIC TÌM RƯƠNG, DỊCH CHUYỂN & NHẶT
-- ==========================================
local function matchesChestName(name)
	local lower = string.lower(name)
	for _, keyword in ipairs(CHEST_KEYWORDS) do
		if string.find(lower, keyword, 1, true) then
			return true
		end
	end
	return false
end

local function isInsidePlayerOrAccessory(obj)
	local current = obj
	while current and current ~= workspace do
		if current:IsA("Accessory") or current:IsA("Tool") then
			return true
		end
		if current:IsA("Model") and Players:GetPlayerFromCharacter(current) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function getChestPosition(obj)
	if not obj or not obj.Parent then
		return nil
	end
	if obj:IsA("BasePart") then
		if obj.Transparency >= 1 and not obj:FindFirstChildOfClass("TouchTransmitter") then
			return nil
		end
		return obj.Position
	elseif obj:IsA("Model") then
		local primary = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
		if not primary then
			return nil
		end
		return obj:GetPivot().Position
	end
	return nil
end

local function findNearestChests(originPos)
	local now = os.clock()
	local foundSet = {}
	local results = {}

	local function tryAdd(obj)
		if foundSet[obj] or not obj.Parent then
			return
		end
		if visitedChests[obj] and (now - visitedChests[obj]) < CHEST_COOLDOWN then
			return
		end
		if isInsidePlayerOrAccessory(obj) then
			return
		end
		local pos = getChestPosition(obj)
		if not pos then
			return
		end
		foundSet[obj] = true
		table.insert(results, {
			instance = obj,
			position = pos,
			distance = (pos - originPos).Magnitude,
		})
	end

	-- 1. Ưu tiên rương có gắn Tag CollectionService
	for _, tagged in ipairs(CollectionService:GetTagged(CHEST_TAG)) do
		if tagged:IsDescendantOf(workspace) then
			tryAdd(tagged)
		end
	end

	-- 2. Quét thêm trong Workspace theo từ khóa tên rương
	for _, obj in ipairs(workspace:GetDescendants()) do
		if (obj:IsA("Model") or obj:IsA("BasePart")) and matchesChestName(obj.Name) then
			-- Nếu là Part con bên trong một Model rương đã có tên khớp thì bỏ qua để tránh trùng
			local parentModel = obj:FindFirstAncestorOfClass("Model")
			if not (obj:IsA("BasePart") and parentModel and matchesChestName(parentModel.Name)) then
				tryAdd(obj)
			end
		end
	end

	-- Sắp xếp theo khoảng cách gần nhất trước
	table.sort(results, function(a, b)
		return a.distance < b.distance
	end)

	return results
end

-- Khai báo trước hàm cập nhật UI để vòng lặp Auto Rương có thể gọi
local refreshUI

local function startAutoChestLoop()
	task.spawn(function()
		while isAutoChestEnabled do
			local char, humanoid = getCharacterAndHumanoid()
			local rootPart = char and char:FindFirstChild("HumanoidRootPart")

			if not (char and humanoid and rootPart and humanoid.Health > 0) then
				chestStatusText = "Rương: Đang đợi nhân vật..."
				if refreshUI then
					refreshUI()
				end
				task.wait(0.8)
				continue
			end

			local chests = findNearestChests(rootPart.Position)
			if #chests == 0 then
				chestStatusText = "Rương: Đang tìm..."
				if refreshUI then
					refreshUI()
				end
				task.wait(1)
				continue
			end

			for index, item in ipairs(chests) do
				if not isAutoChestEnabled then
					break
				end

				local targetObj = item.instance
				local pos = getChestPosition(targetObj)
				if pos and char.Parent and humanoid.Health > 0 then
					local remaining = #chests - index + 1
					chestStatusText = "Đang nhặt: " .. targetObj.Name .. " (còn " .. remaining .. ")"
					if refreshUI then
						refreshUI()
					end

					-- Dịch chuyển nhân vật ngay sát rương để kích hoạt chạm (Touched) / nhặt
					char:PivotTo(CFrame.new(pos + CHEST_OFFSET))
					visitedChests[targetObj] = os.clock()

					-- Chờ ngắn để server/game kịp nhận va chạm và xử lý phần thưởng
					task.wait(TELEPORT_DELAY)
				end
			end

			task.wait(0.3)
		end

		chestStatusText = "Rương: Sẵn sàng"
		if refreshUI then
			refreshUI()
		end
	end)
end

-- ==========================================
-- TẠO GIAO DIỆN (UI)
-- ==========================================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CustomMenuUI"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local function addCorner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

local function addStroke(parent, color, thickness, transparency)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness or 1
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local COLORS = {
	Bg = Color3.fromRGB(22, 24, 30),
	Header = Color3.fromRGB(30, 33, 42),
	Surface = Color3.fromRGB(38, 42, 54),
	Border = Color3.fromRGB(64, 72, 92),
	Accent = Color3.fromRGB(0, 184, 148),
	ChestAccent = Color3.fromRGB(230, 162, 46),
	Danger = Color3.fromRGB(214, 69, 69),
	Text = Color3.fromRGB(245, 247, 250),
	Muted = Color3.fromRGB(165, 174, 192),
}

local MENU_WIDTH = 238
local MENU_HEIGHT = 204

-- Khung menu chính
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT)
mainFrame.Position = UDim2.new(0.5, -MENU_WIDTH / 2, 0.5, -MENU_HEIGHT / 2)
mainFrame.BackgroundColor3 = COLORS.Bg
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.ClipsDescendants = true
mainFrame.Parent = screenGui
addCorner(mainFrame, 12)
local mainStroke = addStroke(mainFrame, COLORS.Border, 1.2, 0.2)

-- Thanh tiêu đề (khu vực kéo thả)
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 36)
header.BackgroundColor3 = COLORS.Header
header.BorderSizePixel = 0
header.Active = true
header.Parent = mainFrame
addCorner(header, 12)

local headerFix = Instance.new("Frame")
headerFix.Size = UDim2.new(1, 0, 0, 10)
headerFix.Position = UDim2.new(0, 0, 1, -10)
headerFix.BackgroundColor3 = COLORS.Header
headerFix.BorderSizePixel = 0
headerFix.Parent = header

local statusDot = Instance.new("Frame")
statusDot.Name = "StatusDot"
statusDot.Size = UDim2.new(0, 8, 0, 8)
statusDot.Position = UDim2.new(0, 12, 0.5, -4)
statusDot.BackgroundColor3 = COLORS.Muted
statusDot.BorderSizePixel = 0
statusDot.Parent = header
addCorner(statusDot, 99)

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.Size = UDim2.new(1, -68, 1, 0)
titleLabel.Position = UDim2.new(0, 26, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Menu Tiện Ích"
titleLabel.TextColor3 = COLORS.Text
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 14
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = header

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Name = "MinimizeButton"
minimizeBtn.Size = UDim2.new(0, 28, 0, 24)
minimizeBtn.Position = UDim2.new(1, -34, 0.5, -12)
minimizeBtn.BackgroundColor3 = COLORS.Surface
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Text = "−"
minimizeBtn.TextColor3 = COLORS.Text
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 16
minimizeBtn.Parent = header
addCorner(minimizeBtn, 7)

-- Nội dung bên trong
local content = Instance.new("Frame")
content.Name = "Content"
content.Size = UDim2.new(1, 0, 1, -36)
content.Position = UDim2.new(0, 0, 0, 36)
content.BackgroundTransparency = 1
content.Parent = mainFrame

local contentPadding = Instance.new("UIPadding")
contentPadding.PaddingTop = UDim.new(0, 10)
contentPadding.PaddingBottom = UDim.new(0, 10)
contentPadding.PaddingLeft = UDim.new(0, 12)
contentPadding.PaddingRight = UDim.new(0, 12)
contentPadding.Parent = content

local contentLayout = Instance.new("UIListLayout")
contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
contentLayout.Padding = UDim.new(0, 8)
contentLayout.Parent = content

-- Hàng 1: Chỉnh tốc độ (- [50] +)
local speedRow = Instance.new("Frame")
speedRow.Name = "SpeedRow"
speedRow.Size = UDim2.new(1, 0, 0, 32)
speedRow.BackgroundTransparency = 1
speedRow.LayoutOrder = 1
speedRow.Parent = content

local minusBtn = Instance.new("TextButton")
minusBtn.Size = UDim2.new(0, 34, 1, 0)
minusBtn.BackgroundColor3 = COLORS.Surface
minusBtn.BorderSizePixel = 0
minusBtn.Text = "−"
minusBtn.TextColor3 = COLORS.Text
minusBtn.Font = Enum.Font.GothamBold
minusBtn.TextSize = 16
minusBtn.Parent = speedRow
addCorner(minusBtn, 8)

local speedInput = Instance.new("TextBox")
speedInput.Size = UDim2.new(1, -80, 1, 0)
speedInput.Position = UDim2.new(0, 40, 0, 0)
speedInput.BackgroundColor3 = COLORS.Surface
speedInput.BorderSizePixel = 0
speedInput.Text = tostring(targetSpeed)
speedInput.PlaceholderText = "16 - 200"
speedInput.TextColor3 = COLORS.Text
speedInput.PlaceholderColor3 = COLORS.Muted
speedInput.Font = Enum.Font.GothamBold
speedInput.TextSize = 14
speedInput.ClearTextOnFocus = false
speedInput.Parent = speedRow
addCorner(speedInput, 8)
addStroke(speedInput, COLORS.Border, 1, 0.35)

local plusBtn = Instance.new("TextButton")
plusBtn.Size = UDim2.new(0, 34, 1, 0)
plusBtn.Position = UDim2.new(1, -34, 0, 0)
plusBtn.BackgroundColor3 = COLORS.Surface
plusBtn.BorderSizePixel = 0
plusBtn.Text = "+"
plusBtn.TextColor3 = COLORS.Text
plusBtn.Font = Enum.Font.GothamBold
plusBtn.TextSize = 16
plusBtn.Parent = speedRow
addCorner(plusBtn, 8)

-- Hàng 2: Nút Bật/Tắt tốc độ + nút Reset gọn cùng hàng
local speedActionRow = Instance.new("Frame")
speedActionRow.Name = "SpeedActionRow"
speedActionRow.Size = UDim2.new(1, 0, 0, 34)
speedActionRow.BackgroundTransparency = 1
speedActionRow.LayoutOrder = 2
speedActionRow.Parent = content

local toggleSpeedBtn = Instance.new("TextButton")
toggleSpeedBtn.Name = "ToggleSpeedButton"
toggleSpeedBtn.Size = UDim2.new(1, -42, 1, 0)
toggleSpeedBtn.BackgroundColor3 = COLORS.Surface
toggleSpeedBtn.BorderSizePixel = 0
toggleSpeedBtn.Text = "Tốc Độ: TẮT"
toggleSpeedBtn.TextColor3 = COLORS.Text
toggleSpeedBtn.Font = Enum.Font.GothamBold
toggleSpeedBtn.TextSize = 13
toggleSpeedBtn.Parent = speedActionRow
addCorner(toggleSpeedBtn, 8)

local resetBtn = Instance.new("TextButton")
resetBtn.Name = "ResetButton"
resetBtn.Size = UDim2.new(0, 36, 1, 0)
resetBtn.Position = UDim2.new(1, -36, 0, 0)
resetBtn.BackgroundColor3 = COLORS.Danger
resetBtn.BackgroundTransparency = 0.15
resetBtn.BorderSizePixel = 0
resetBtn.Text = "↺"
resetBtn.TextColor3 = COLORS.Text
resetBtn.Font = Enum.Font.GothamBold
resetBtn.TextSize = 16
resetBtn.Parent = speedActionRow
addCorner(resetBtn, 8)

-- Hàng 3: Nút Bật / Tắt Auto Rương
local autoChestBtn = Instance.new("TextButton")
autoChestBtn.Name = "AutoChestButton"
autoChestBtn.Size = UDim2.new(1, 0, 0, 36)
autoChestBtn.BackgroundColor3 = COLORS.Surface
autoChestBtn.BorderSizePixel = 0
autoChestBtn.Text = "Auto Nhặt Rương: TẮT"
autoChestBtn.TextColor3 = COLORS.Text
autoChestBtn.Font = Enum.Font.GothamBold
autoChestBtn.TextSize = 13
autoChestBtn.LayoutOrder = 3
autoChestBtn.Parent = content
addCorner(autoChestBtn, 8)

-- Hàng 4: Dòng trạng thái rương
local chestStatusLabel = Instance.new("TextLabel")
chestStatusLabel.Name = "ChestStatus"
chestStatusLabel.Size = UDim2.new(1, 0, 0, 18)
chestStatusLabel.BackgroundTransparency = 1
chestStatusLabel.Text = chestStatusText
chestStatusLabel.TextColor3 = COLORS.Muted
chestStatusLabel.Font = Enum.Font.Gotham
chestStatusLabel.TextSize = 11
chestStatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
chestStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
chestStatusLabel.LayoutOrder = 4
chestStatusLabel.Parent = content

-- Nút nổi siêu gọn khi thu nhỏ (Floating Pill)
local miniBtn = Instance.new("TextButton")
miniBtn.Name = "MiniButton"
miniBtn.Size = UDim2.new(0, 96, 0, 34)
miniBtn.Position = UDim2.new(0, 16, 0.5, -17)
miniBtn.BackgroundColor3 = COLORS.Bg
miniBtn.BorderSizePixel = 0
miniBtn.Text = "⚡ Menu"
miniBtn.TextColor3 = COLORS.Text
miniBtn.Font = Enum.Font.GothamBold
miniBtn.TextSize = 13
miniBtn.Visible = false
miniBtn.Active = true
miniBtn.Parent = screenGui
addCorner(miniBtn, 99)
local miniStroke = addStroke(miniBtn, COLORS.Border, 1.5, 0.1)

-- ==========================================
-- CẬP NHẬT TRẠNG THÁI HIỂN THỊ
-- ==========================================
refreshUI = function()
	speedInput.Text = tostring(targetSpeed)
	chestStatusLabel.Text = chestStatusText

	if isSpeedEnabled then
		toggleSpeedBtn.BackgroundColor3 = COLORS.Accent
		toggleSpeedBtn.Text = "Tốc Độ (" .. targetSpeed .. "): BẬT"
	else
		toggleSpeedBtn.BackgroundColor3 = COLORS.Surface
		toggleSpeedBtn.Text = "Tốc Độ (" .. targetSpeed .. "): TẮT"
	end

	if isAutoChestEnabled then
		autoChestBtn.BackgroundColor3 = COLORS.ChestAccent
		autoChestBtn.Text = "Auto Nhặt Rương: ĐANG CHẠY"
		chestStatusLabel.TextColor3 = COLORS.ChestAccent
	else
		autoChestBtn.BackgroundColor3 = COLORS.Surface
		autoChestBtn.Text = "Auto Nhặt Rương: TẮT"
		chestStatusLabel.TextColor3 = COLORS.Muted
	end

	-- Đổi màu chấm trạng thái, viền và viên thuốc thu nhỏ
	if isAutoChestEnabled and isSpeedEnabled then
		statusDot.BackgroundColor3 = COLORS.ChestAccent
		mainStroke.Color = COLORS.ChestAccent
		miniBtn.Text = "⚡" .. targetSpeed .. " • Rương"
		miniStroke.Color = COLORS.ChestAccent
	elseif isAutoChestEnabled then
		statusDot.BackgroundColor3 = COLORS.ChestAccent
		mainStroke.Color = COLORS.ChestAccent
		miniBtn.Text = "★ Auto Rương"
		miniStroke.Color = COLORS.ChestAccent
	elseif isSpeedEnabled then
		statusDot.BackgroundColor3 = COLORS.Accent
		mainStroke.Color = COLORS.Accent
		miniBtn.Text = "⚡ " .. targetSpeed
		miniStroke.Color = COLORS.Accent
	else
		statusDot.BackgroundColor3 = COLORS.Muted
		mainStroke.Color = COLORS.Border
		miniBtn.Text = "⚡ Menu"
		miniStroke.Color = COLORS.Border
	end
end

local function setTargetSpeed(newSpeed)
	targetSpeed = math.clamp(math.floor(newSpeed + 0.5), MIN_SPEED, MAX_SPEED)
	if isSpeedEnabled then
		applySpeed()
	end
	refreshUI()
end

-- ==========================================
-- KÉO THẢ MƯỢT TRÊN CẢ MOBILE VÀ PC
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

		local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
		local absSize = targetGui.AbsoluteSize
		local newX = math.clamp(startPos.X.Offset + delta.X, 0, math.max(0, viewport.X - absSize.X))
		local newY = math.clamp(startPos.Y.Offset + delta.Y, 0, math.max(0, viewport.Y - absSize.Y))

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
-- XỬ LÝ SỰ KIỆN NÚT BẤM
-- ==========================================
local tweenInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

minimizeBtn.Activated:Connect(function()
	if isMinimized then
		return
	end
	isMinimized = true
	miniBtn.Position = UDim2.fromOffset(mainFrame.AbsolutePosition.X, mainFrame.AbsolutePosition.Y)

	local shrink = TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, 0) })
	shrink:Play()
	shrink.Completed:Connect(function()
		if isMinimized then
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
	if not isMinimized then
		return
	end
	isMinimized = false

	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local openX = math.clamp(miniBtn.AbsolutePosition.X, 0, math.max(0, viewport.X - MENU_WIDTH))
	local openY = math.clamp(miniBtn.AbsolutePosition.Y, 0, math.max(0, viewport.Y - MENU_HEIGHT))

	miniBtn.Visible = false
	mainFrame.Position = UDim2.fromOffset(openX, openY)
	mainFrame.Size = UDim2.new(0, MENU_WIDTH, 0, 0)
	mainFrame.Visible = true

	TweenService:Create(mainFrame, tweenInfo, { Size = UDim2.new(0, MENU_WIDTH, 0, MENU_HEIGHT) }):Play()
end)

minusBtn.Activated:Connect(function()
	setTargetSpeed(targetSpeed - STEP_SPEED)
end)

plusBtn.Activated:Connect(function()
	setTargetSpeed(targetSpeed + STEP_SPEED)
end)

speedInput.FocusLost:Connect(function()
	local num = tonumber(speedInput.Text)
	if num then
		setTargetSpeed(num)
	else
		speedInput.Text = tostring(targetSpeed)
	end
end)

toggleSpeedBtn.Activated:Connect(function()
	isSpeedEnabled = not isSpeedEnabled
	applySpeed()
	refreshUI()
end)

resetBtn.Activated:Connect(function()
	isSpeedEnabled = false
	targetSpeed = 50
	applySpeed()
	refreshUI()
end)

autoChestBtn.Activated:Connect(function()
	isAutoChestEnabled = not isAutoChestEnabled
	visitedChests = {}
	refreshUI()
	if isAutoChestEnabled then
		startAutoChestLoop()
	end
end)

refreshUI()
