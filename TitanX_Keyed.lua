local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local REQUIRED_KEY = "TitanX2025x2026"
local SESSION_CLAIMED_KEYS: { [string]: number } = {}
local SETTINGS_ATTR = "TitanXSavedConfig_" .. tostring(player.UserId)
local settingsRemote = ReplicatedStorage:FindFirstChild("TitanXSettings")

local DEFAULT_WALKSPEED = 16
local MIN_WALKSPEED = 1
local MAX_WALKSPEED = 100
local WALKSPEED_STEP = 2

local MIN_SMOOTH = 1
local MAX_SMOOTH = 200
local SMOOTH_STEP = 5

local MIN_LIMB_SIZE = 1
local MAX_LIMB_SIZE = 20.5
local MIN_LIMB_TRANSPARENCY = 0.5
local MAX_LIMB_TRANSPARENCY = 1.0
local LIMB_APPLY_INTERVAL = 0.25

local MAX_RAY_DISTANCE = 500
local TRACER_COLOR = Color3.fromRGB(60, 220, 110)

local LIMB_TARGETS = { "Head", "HumanoidRootPart", "UpperTorso", "LowerTorso" }

local EXPANDED_SIZE = UDim2.fromOffset(264, 736)
local MINIMIZED_SIZE = UDim2.fromOffset(264, 46)
local KEY_BOX_SIZE = UDim2.fromOffset(276, 174)
local INITIAL_POS = UDim2.fromOffset(20, 80)

local THEME = {
	PanelBg = Color3.fromRGB(17, 19, 24),
	PanelStroke = Color3.fromRGB(46, 52, 66),
	HeaderBg = Color3.fromRGB(24, 27, 34),
	ControlBg = Color3.fromRGB(26, 30, 38),
	ToggleOff = Color3.fromRGB(33, 37, 47),
	ToggleOn = Color3.fromRGB(28, 118, 178),
	SaveBg = Color3.fromRGB(32, 128, 86),
	StepBtnBg = Color3.fromRGB(44, 50, 64),
	AccentCyan = Color3.fromRGB(0, 205, 255),
	TextPrimary = Color3.fromRGB(244, 247, 252),
	TextMuted = Color3.fromRGB(148, 158, 176),
	ErrorText = Color3.fromRGB(240, 95, 102),
	UnloadBg = Color3.fromRGB(148, 40, 46),
}

type HiddenPartState = {
	CanCollide: boolean,
	Transparency: number,
	LocalTransparencyModifier: number,
}

type SavedLimbState = {
	Size: Vector3,
	Transparency: number,
	CanCollide: boolean,
	CanTouch: boolean,
}

type SavedConfigSnapshot = {
	TracersEnabled: boolean,
	FovCircleEnabled: boolean,
	SmoothFollowEnabled: boolean,
	VelocityLeadEnabled: boolean,
	NoclipEnabled: boolean,
	AltDeleteEnabled: boolean,
	LimbModEnabled: boolean,
	LimbTarget: string,
	LimbSize: number,
	LimbTransparency: number,
	LimbCanTouch: boolean,
	LimbCanCollide: boolean,
	ProjectileSpeed: number,
	WalkSpeed: number,
	Minimized: boolean,
	RadiusPixels: number,
	SmoothSpeed: number,
	PanelX: number?,
	PanelY: number?,
}

local config = {
	TracersEnabled = true,
	FovCircleEnabled = true,
	SmoothFollowEnabled = false,
	VelocityLeadEnabled = true,
	NoclipEnabled = false,
	AltDeleteEnabled = true,
	LimbModEnabled = false,
	LimbTarget = "Head",
	LimbSize = 4.0,
	LimbTransparency = 0.75,
	LimbCanTouch = false,
	LimbCanCollide = false,
	ProjectileSpeed = 400,
	WalkSpeed = DEFAULT_WALKSPEED,
	Minimized = false,
	RadiusPixels = 140,
	SmoothSpeed = 10,
	PanelX = INITIAL_POS.X.Offset,
	PanelY = INITIAL_POS.Y.Offset,
}

local savedSettingsPreset: SavedConfigSnapshot? = nil
local toggleSyncCallbacks: { () -> () } = {}
local limbSyncCallbacks: { () -> () } = {}

local isUnloaded = false
local isUnlocked = false
local isUpdatingSpeed = false
local activeSlider: (() -> ())? = nil
local lastLimbApplyClock = 0

local connections: { RBXScriptConnection } = {}
local speedLockConnections: { RBXScriptConnection } = {}
local tracerLines: { [Player]: Frame } = {}
local bodyElements: { GuiObject } = {}
local noclipParts: { BasePart } = {}
local savedCollideStates: { [BasePart]: boolean } = {}
local hiddenParts: { [BasePart]: HiddenPartState } = {}
local modifiedLimbs: { [BasePart]: SavedLimbState } = {}

local function trackConnection(conn: RBXScriptConnection)
	table.insert(connections, conn)
	return conn
end

local function registerBodyElement(obj: GuiObject)
	table.insert(bodyElements, obj)
	return obj
end

local function clearSpeedLockConnections()
	for _, conn in ipairs(speedLockConnections) do
		conn:Disconnect()
	end
	table.clear(speedLockConnections)
end

local function enforceWalkSpeed(humanoid: Humanoid, targetSpeed: number)
	if isUpdatingSpeed or humanoid.WalkSpeed == targetSpeed then
		return
	end
	isUpdatingSpeed = true
	humanoid.WalkSpeed = targetSpeed
	isUpdatingSpeed = false
end

local function attachSpeedLock(character: Model)
	clearSpeedLockConnections()
	if isUnloaded then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

	enforceWalkSpeed(humanoid, config.WalkSpeed)

	local propConn = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if isUnloaded or isUpdatingSpeed then
			return
		end
		enforceWalkSpeed(humanoid, config.WalkSpeed)
	end)
	table.insert(speedLockConnections, propConn)
end

local function applyWalkSpeed(speed: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		enforceWalkSpeed(humanoid, speed)
	end
end

local function restoreCharacterCollisions()
	for part, wasCollidable in pairs(savedCollideStates) do
		if part and part.Parent then
			part.CanCollide = wasCollidable
		end
		savedCollideStates[part] = nil
	end
	table.clear(noclipParts)
end

local function rebuildNoclipCache(character: Model?)
	table.clear(noclipParts)
	if not character then
		return
	end
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("BasePart") then
			table.insert(noclipParts, desc)
			if savedCollideStates[desc] == nil then
				savedCollideStates[desc] = desc.CanCollide
			end
		end
	end
end

local function stepCharacterNoclip()
	for i = #noclipParts, 1, -1 do
		local part = noclipParts[i]
		if not part or not part.Parent then
			table.remove(noclipParts, i)
		elseif part.CanCollide then
			part.CanCollide = false
		end
	end
end

local function isCharacterPart(part: BasePart): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character and part:IsDescendantOf(plr.Character) then
			return true
		end
	end
	return false
end

local function hidePartLocally(part: BasePart)
	if hiddenParts[part] or isCharacterPart(part) then
		return
	end
	hiddenParts[part] = {
		CanCollide = part.CanCollide,
		Transparency = part.Transparency,
		LocalTransparencyModifier = part.LocalTransparencyModifier,
	}
	part.CanCollide = false
	part.Transparency = 1
	part.LocalTransparencyModifier = 1
end

local function restoreHiddenParts()
	for part, state in pairs(hiddenParts) do
		if part and part.Parent then
			part.CanCollide = state.CanCollide
			part.Transparency = state.Transparency
			part.LocalTransparencyModifier = state.LocalTransparencyModifier
		end
		hiddenParts[part] = nil
	end
end

local function resolveTargetPart(character: Model?): BasePart?
	if not character then
		return nil
	end
	local preferred = character:FindFirstChild(config.LimbTarget)
	if preferred and preferred:IsA("BasePart") then
		return preferred
	end
	if config.LimbTarget == "UpperTorso" or config.LimbTarget == "LowerTorso" then
		local r6Torso = character:FindFirstChild("Torso")
		if r6Torso and r6Torso:IsA("BasePart") then
			return r6Torso
		end
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return root and root:IsA("BasePart") and root or nil
end

local function restoreModifiedLimbs()
	for part, orig in pairs(modifiedLimbs) do
		if part and part.Parent then
			pcall(function()
				part.Size = orig.Size
				part.Transparency = orig.Transparency
				part.CanCollide = orig.CanCollide
				part.CanTouch = orig.CanTouch
			end)
		end
		modifiedLimbs[part] = nil
	end
end

-- Throttled non-blocking limb pass so RenderStepped never stalls on large lobbies.
local function stepLimbModifications()
	if isUnloaded or not isUnlocked then
		return
	end

	if not config.LimbModEnabled then
		if next(modifiedLimbs) ~= nil then
			restoreModifiedLimbs()
		end
		return
	end

	local clampedSize = math.clamp(config.LimbSize, MIN_LIMB_SIZE, MAX_LIMB_SIZE)
	local targetSize = Vector3.new(clampedSize, clampedSize, clampedSize)
	local targetTransparency = math.clamp(config.LimbTransparency, MIN_LIMB_TRANSPARENCY, MAX_LIMB_TRANSPARENCY)
	local activeParts: { [BasePart]: boolean } = {}

	local players = Players:GetPlayers()
	for i = 1, #players do
		local plr = players[i]
		if plr ~= player then
			local alive = isPlayerAlive(plr.Character)
			if alive then
				local targetPart = resolveTargetPart(plr.Character)
				if targetPart then
					activeParts[targetPart] = true
					if not modifiedLimbs[targetPart] then
						modifiedLimbs[targetPart] = {
							Size = targetPart.Size,
							Transparency = targetPart.Transparency,
							CanCollide = targetPart.CanCollide,
							CanTouch = targetPart.CanTouch,
						}
					end
					if targetPart.Size ~= targetSize then
						targetPart.Size = targetSize
					end
					if math.abs(targetPart.Transparency - targetTransparency) > 0.005 then
						targetPart.Transparency = targetTransparency
					end
					if targetPart.CanCollide ~= config.LimbCanCollide then
						targetPart.CanCollide = config.LimbCanCollide
					end
					if targetPart.CanTouch ~= config.LimbCanTouch then
						targetPart.CanTouch = config.LimbCanTouch
					end
				end
			end
		end
	end

	for part, orig in pairs(modifiedLimbs) do
		if not activeParts[part] then
			if part and part.Parent then
				pcall(function()
					part.Size = orig.Size
					part.Transparency = orig.Transparency
					part.CanCollide = orig.CanCollide
					part.CanTouch = orig.CanTouch
				end)
			end
			modifiedLimbs[part] = nil
		end
	end
end

local function deleteAimedWallLocally()
	if isUnloaded or not isUnlocked or not config.AltDeleteEnabled then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local mouseLocation = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLocation.X, mouseLocation.Y)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local excludeList: { Instance } = {}
	if player.Character then
		table.insert(excludeList, player.Character)
	end
	rayParams.FilterDescendantsInstances = excludeList

	local result = workspace:Raycast(unitRay.Origin, unitRay.Direction * MAX_RAY_DISTANCE, rayParams)
	if result and result.Instance and result.Instance:IsA("BasePart") then
		hidePartLocally(result.Instance)
	end
end

function isPlayerAlive(character: Model?): (boolean, Humanoid?, BasePart?)
	if not character or not character.Parent then
		return false, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false, nil, nil
	end
	if humanoid:GetState() == Enum.HumanoidStateType.Dead then
		return false, nil, nil
	end
	local head = character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") or not head.Parent then
		return false, nil, nil
	end
	return true, humanoid, head
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TitanXGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.Parent = playerGui

local tracerContainer = Instance.new("Folder")
tracerContainer.Name = "TracerLines"
tracerContainer.Parent = screenGui

local fovRing = Instance.new("Frame")
fovRing.Name = "FovCircle"
fovRing.AnchorPoint = Vector2.new(0.5, 0.5)
fovRing.Position = UDim2.fromScale(0.5, 0.5)
fovRing.Size = UDim2.fromOffset(config.RadiusPixels * 2, config.RadiusPixels * 2)
fovRing.BackgroundTransparency = 1
fovRing.Visible = false
fovRing.Parent = screenGui

local fovCorner = Instance.new("UICorner")
fovCorner.CornerRadius = UDim.new(0.5, 0)
fovCorner.Parent = fovRing

local fovStroke = Instance.new("UIStroke")
fovStroke.Color = THEME.AccentCyan
fovStroke.Thickness = 1.5
fovStroke.Transparency = 0.25
fovStroke.Parent = fovRing

local panel = Instance.new("Frame")
panel.Name = "TitanXPanel"
panel.Size = EXPANDED_SIZE
panel.Position = INITIAL_POS
panel.BackgroundColor3 = THEME.PanelBg
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 10)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = THEME.PanelStroke
panelStroke.Thickness = 1
panelStroke.Transparency = 0.2
panelStroke.Parent = panel

local function centerPanelOnScreen()
	local camera = workspace.CurrentCamera
	local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
	panel.AnchorPoint = Vector2.new(0, 0)
	local centerX = math.round((viewport.X - panel.AbsoluteSize.X) * 0.5)
	local centerY = math.round((viewport.Y - panel.AbsoluteSize.Y) * 0.5)
	panel.Position = UDim2.fromOffset(centerX, centerY)
	config.PanelX = centerX
	config.PanelY = centerY
end

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, -12, 0, 34)
topBar.Position = UDim2.fromOffset(6, 6)
topBar.BackgroundColor3 = THEME.HeaderBg
topBar.BorderSizePixel = 0
topBar.Parent = panel

local topBarCorner = Instance.new("UICorner")
topBarCorner.CornerRadius = UDim.new(0, 7)
topBarCorner.Parent = topBar

local dragHandle = Instance.new("Frame")
dragHandle.Name = "DragHandle"
dragHandle.Size = UDim2.new(1, -40, 1, 0)
dragHandle.Position = UDim2.fromOffset(0, 0)
dragHandle.BackgroundTransparency = 1
dragHandle.Parent = topBar

local header = Instance.new("TextLabel")
header.Size = UDim2.new(1, -86, 1, 0)
header.Position = UDim2.fromOffset(10, 0)
header.BackgroundTransparency = 1
header.Text = "TITANX"
header.TextColor3 = THEME.TextPrimary
header.TextXAlignment = Enum.TextXAlignment.Left
header.Font = Enum.Font.GothamBlack
header.TextSize = 15
header.Parent = dragHandle

local keyBadge = Instance.new("TextLabel")
keyBadge.Size = UDim2.fromOffset(68, 20)
keyBadge.Position = UDim2.new(1, -72, 0.5, -10)
keyBadge.BackgroundColor3 = THEME.ControlBg
keyBadge.Text = "[P] MENU"
keyBadge.TextColor3 = THEME.TextMuted
keyBadge.Font = Enum.Font.GothamBold
keyBadge.TextSize = 10
keyBadge.Parent = dragHandle

local keyBadgeCorner = Instance.new("UICorner")
keyBadgeCorner.CornerRadius = UDim.new(0, 4)
keyBadgeCorner.Parent = keyBadge

local dragging = false
local dragInput: InputObject? = nil
local dragStartPos = Vector2.zero
local panelStartPos = INITIAL_POS

trackConnection(dragHandle.InputBegan:Connect(function(input: InputObject)
	if isUnloaded or not isUnlocked then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragInput = input
		dragStartPos = Vector2.new(input.Position.X, input.Position.Y)
		panelStartPos = panel.Position
	end
end))

trackConnection(dragHandle.InputChanged:Connect(function(input: InputObject)
	if isUnloaded or not isUnlocked then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		dragInput = input
	end
end))

trackConnection(UserInputService.InputChanged:Connect(function(input: InputObject)
	if isUnloaded or not isUnlocked then
		return
	end
	if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		activeSlider()
		return
	end
	if not dragging then
		return
	end
	if input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStartPos
		local newX = panelStartPos.X.Offset + delta.X
		local newY = panelStartPos.Y.Offset + delta.Y
		panel.Position = UDim2.fromOffset(newX, newY)
		config.PanelX = newX
		config.PanelY = newY
	end
end))

trackConnection(UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		activeSlider = nil
		if input == dragInput or dragging then
			dragging = false
			dragInput = nil
		end
	end
end))

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Name = "MinimizeButton"
minimizeBtn.Size = UDim2.fromOffset(28, 24)
minimizeBtn.Position = UDim2.new(1, -33, 0.5, -12)
minimizeBtn.BackgroundColor3 = THEME.StepBtnBg
minimizeBtn.TextColor3 = THEME.TextPrimary
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 15
minimizeBtn.Text = "-"
minimizeBtn.Parent = topBar

local minimizeCorner = Instance.new("UICorner")
minimizeCorner.CornerRadius = UDim.new(0, 5)
minimizeCorner.Parent = minimizeBtn

local function createToggle(
	labelText: string,
	yPos: number,
	getState: () -> boolean,
	onToggle: (boolean) -> ()
)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -20, 0, 34)
	btn.Position = UDim2.fromOffset(10, yPos)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 13
	btn.Parent = panel
	registerBodyElement(btn)

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 7)
	btnCorner.Parent = btn

	local btnStroke = Instance.new("UIStroke")
	btnStroke.Thickness = 1
	btnStroke.Parent = btn

	local function refreshVisual()
		local enabled = getState()
		btn.Text = string.format("%s  •  %s", labelText, enabled and "ON" or "OFF")
		btn.BackgroundColor3 = enabled and THEME.ToggleOn or THEME.ToggleOff
		btnStroke.Color = enabled and THEME.AccentCyan or THEME.PanelStroke
		btnStroke.Transparency = enabled and 0.45 or 0.7
	end

	refreshVisual()
	table.insert(toggleSyncCallbacks, refreshVisual)

	trackConnection(btn.MouseButton1Click:Connect(function()
		if isUnloaded or not isUnlocked then
			return
		end
		local nextState = not getState()
		onToggle(nextState)
		refreshVisual()
	end))
end

local function syncAllTogglesUI()
	for _, syncFn in ipairs(toggleSyncCallbacks) do
		syncFn()
	end
	for _, syncFn in ipairs(limbSyncCallbacks) do
		syncFn()
	end
end

local speedRow = Instance.new("Frame")
speedRow.Name = "WalkSpeedControl"
speedRow.Size = UDim2.new(1, -20, 0, 36)
speedRow.Position = UDim2.fromOffset(10, 308)
speedRow.BackgroundColor3 = THEME.ControlBg
speedRow.BorderSizePixel = 0
speedRow.Parent = panel
registerBodyElement(speedRow)

local speedRowCorner = Instance.new("UICorner")
speedRowCorner.CornerRadius = UDim.new(0, 7)
speedRowCorner.Parent = speedRow

local speedMinusBtn = Instance.new("TextButton")
speedMinusBtn.Name = "SpeedDown"
speedMinusBtn.Size = UDim2.fromOffset(36, 28)
speedMinusBtn.Position = UDim2.fromOffset(4, 4)
speedMinusBtn.BackgroundColor3 = THEME.StepBtnBg
speedMinusBtn.TextColor3 = THEME.TextPrimary
speedMinusBtn.Font = Enum.Font.GothamBold
speedMinusBtn.TextSize = 16
speedMinusBtn.Text = "-"
speedMinusBtn.Parent = speedRow

local speedMinusCorner = Instance.new("UICorner")
speedMinusCorner.CornerRadius = UDim.new(0, 5)
speedMinusCorner.Parent = speedMinusBtn

local speedLabel = Instance.new("TextLabel")
speedLabel.Name = "SpeedValue"
speedLabel.Size = UDim2.new(1, -88, 1, 0)
speedLabel.Position = UDim2.fromOffset(44, 0)
speedLabel.BackgroundTransparency = 1
speedLabel.TextColor3 = THEME.TextPrimary
speedLabel.Font = Enum.Font.GothamSemibold
speedLabel.TextSize = 12
speedLabel.Text = string.format("WalkSpeed: %d", config.WalkSpeed)
speedLabel.Parent = speedRow

local speedPlusBtn = Instance.new("TextButton")
speedPlusBtn.Name = "SpeedUp"
speedPlusBtn.Size = UDim2.fromOffset(36, 28)
speedPlusBtn.Position = UDim2.new(1, -40, 0, 4)
speedPlusBtn.BackgroundColor3 = THEME.StepBtnBg
speedPlusBtn.TextColor3 = THEME.TextPrimary
speedPlusBtn.Font = Enum.Font.GothamBold
speedPlusBtn.TextSize = 16
speedPlusBtn.Text = "+"
speedPlusBtn.Parent = speedRow

local speedPlusCorner = Instance.new("UICorner")
speedPlusCorner.CornerRadius = UDim.new(0, 5)
speedPlusCorner.Parent = speedPlusBtn

local function setWalkSpeed(newSpeed: number)
	config.WalkSpeed = math.clamp(newSpeed, MIN_WALKSPEED, MAX_WALKSPEED)
	speedLabel.Text = string.format("WalkSpeed: %d", config.WalkSpeed)
	applyWalkSpeed(config.WalkSpeed)
end

trackConnection(speedMinusBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		setWalkSpeed(config.WalkSpeed - WALKSPEED_STEP)
	end
end))

trackConnection(speedPlusBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		setWalkSpeed(config.WalkSpeed + WALKSPEED_STEP)
	end
end))

local smoothRow = Instance.new("Frame")
smoothRow.Name = "SmoothingControl"
smoothRow.Size = UDim2.new(1, -20, 0, 36)
smoothRow.Position = UDim2.fromOffset(10, 350)
smoothRow.BackgroundColor3 = THEME.ControlBg
smoothRow.BorderSizePixel = 0
smoothRow.Parent = panel
registerBodyElement(smoothRow)

local smoothRowCorner = Instance.new("UICorner")
smoothRowCorner.CornerRadius = UDim.new(0, 7)
smoothRowCorner.Parent = smoothRow

local minusBtn = Instance.new("TextButton")
minusBtn.Name = "SmoothDown"
minusBtn.Size = UDim2.fromOffset(36, 28)
minusBtn.Position = UDim2.fromOffset(4, 4)
minusBtn.BackgroundColor3 = THEME.StepBtnBg
minusBtn.TextColor3 = THEME.TextPrimary
minusBtn.Font = Enum.Font.GothamBold
minusBtn.TextSize = 16
minusBtn.Text = "-"
minusBtn.Parent = smoothRow

local minusCorner = Instance.new("UICorner")
minusCorner.CornerRadius = UDim.new(0, 5)
minusCorner.Parent = minusBtn

local smoothLabel = Instance.new("TextLabel")
smoothLabel.Name = "SmoothValue"
smoothLabel.Size = UDim2.new(1, -88, 1, 0)
smoothLabel.Position = UDim2.fromOffset(44, 0)
smoothLabel.BackgroundTransparency = 1
smoothLabel.TextColor3 = THEME.TextPrimary
smoothLabel.Font = Enum.Font.GothamSemibold
smoothLabel.TextSize = 12
smoothLabel.Text = string.format("Smooth: %d / %d", config.SmoothSpeed, MAX_SMOOTH)
smoothLabel.Parent = smoothRow

local plusBtn = Instance.new("TextButton")
plusBtn.Name = "SmoothUp"
plusBtn.Size = UDim2.fromOffset(36, 28)
plusBtn.Position = UDim2.new(1, -40, 0, 4)
plusBtn.BackgroundColor3 = THEME.StepBtnBg
plusBtn.TextColor3 = THEME.TextPrimary
plusBtn.Font = Enum.Font.GothamBold
plusBtn.TextSize = 16
plusBtn.Text = "+"
plusBtn.Parent = smoothRow

local plusCorner = Instance.new("UICorner")
plusCorner.CornerRadius = UDim.new(0, 5)
plusCorner.Parent = plusBtn

local function setSmoothSpeed(newValue: number)
	config.SmoothSpeed = math.clamp(newValue, MIN_SMOOTH, MAX_SMOOTH)
	smoothLabel.Text = string.format("Smooth: %d / %d", config.SmoothSpeed, MAX_SMOOTH)
end

trackConnection(minusBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		setSmoothSpeed(config.SmoothSpeed - SMOOTH_STEP)
	end
end))

trackConnection(plusBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		setSmoothSpeed(config.SmoothSpeed + SMOOTH_STEP)
	end
end))

-- Limb Target selector row (cycles Head, HumanoidRootPart, UpperTorso, LowerTorso)
local limbTargetBtn = Instance.new("TextButton")
limbTargetBtn.Name = "LimbTargetButton"
limbTargetBtn.Size = UDim2.new(1, -20, 0, 32)
limbTargetBtn.Position = UDim2.fromOffset(10, 392)
limbTargetBtn.BackgroundColor3 = THEME.ControlBg
limbTargetBtn.TextColor3 = THEME.TextPrimary
limbTargetBtn.Font = Enum.Font.GothamSemibold
limbTargetBtn.TextSize = 12
limbTargetBtn.Parent = panel
registerBodyElement(limbTargetBtn)

local limbTargetCorner = Instance.new("UICorner")
limbTargetCorner.CornerRadius = UDim.new(0, 7)
limbTargetCorner.Parent = limbTargetBtn

local limbTargetStroke = Instance.new("UIStroke")
limbTargetStroke.Color = THEME.PanelStroke
limbTargetStroke.Thickness = 1
limbTargetStroke.Transparency = 0.65
limbTargetStroke.Parent = limbTargetBtn

local function refreshLimbTargetLabel()
	limbTargetBtn.Text = string.format("Limb Target: %s  [Click]", config.LimbTarget)
end
refreshLimbTargetLabel()
table.insert(limbSyncCallbacks, refreshLimbTargetLabel)

trackConnection(limbTargetBtn.MouseButton1Click:Connect(function()
	if isUnloaded or not isUnlocked then
		return
	end
	local currentIdx = 1
	for i, name in ipairs(LIMB_TARGETS) do
		if name == config.LimbTarget then
			currentIdx = i
			break
		end
	end
	config.LimbTarget = LIMB_TARGETS[(currentIdx % #LIMB_TARGETS) + 1]
	refreshLimbTargetLabel()
	lastLimbApplyClock = 0
end))

local function createSlider(
	name: string,
	yPos: number,
	minVal: number,
	maxVal: number,
	step: number,
	formatText: (number) -> string,
	getVal: () -> number,
	setVal: (number) -> ()
)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.new(1, -20, 0, 44)
	frame.Position = UDim2.fromOffset(10, yPos)
	frame.BackgroundColor3 = THEME.ControlBg
	frame.BorderSizePixel = 0
	frame.Parent = panel
	registerBodyElement(frame)

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = frame

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -16, 0, 18)
	label.Position = UDim2.fromOffset(8, 3)
	label.BackgroundTransparency = 1
	label.TextColor3 = THEME.TextPrimary
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 11
	label.Parent = frame

	local track = Instance.new("TextButton")
	track.Name = "Track"
	track.Size = UDim2.new(1, -16, 0, 12)
	track.Position = UDim2.fromOffset(8, 25)
	track.BackgroundColor3 = THEME.StepBtnBg
	track.Text = ""
	track.AutoButtonColor = false
	track.Parent = frame

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 6)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = THEME.AccentCyan
	fill.BorderSizePixel = 0
	fill.Parent = track

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 6)
	fillCorner.Parent = fill

	local function refreshSlider()
		local val = math.clamp(getVal(), minVal, maxVal)
		local alpha = (val - minVal) / math.max(maxVal - minVal, 1e-6)
		fill.Size = UDim2.new(math.clamp(alpha, 0, 1), 0, 1, 0)
		label.Text = formatText(val)
	end

	local function updateFromPointer()
		if isUnloaded or not isUnlocked then
			return
		end
		local mouseX = UserInputService:GetMouseLocation().X
		local absPos = track.AbsolutePosition.X
		local absSize = math.max(track.AbsoluteSize.X, 1)
		local alpha = math.clamp((mouseX - absPos) / absSize, 0, 1)
		local raw = minVal + alpha * (maxVal - minVal)
		local stepped = math.round(raw / step) * step
		local clamped = math.clamp(math.round(stepped * 100) / 100, minVal, maxVal)
		setVal(clamped)
		refreshSlider()
		lastLimbApplyClock = 0
	end

	refreshSlider()
	table.insert(limbSyncCallbacks, refreshSlider)

	trackConnection(track.InputBegan:Connect(function(input: InputObject)
		if isUnloaded or not isUnlocked then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeSlider = updateFromPointer
			updateFromPointer()
		end
	end))
end

createSlider("LimbSizeSlider", 430, MIN_LIMB_SIZE, MAX_LIMB_SIZE, 0.5, function(v)
	return string.format("Limb Size: %.1f", v)
end, function()
	return config.LimbSize
end, function(v)
	config.LimbSize = v
end)

createSlider("LimbTransparencySlider", 480, MIN_LIMB_TRANSPARENCY, MAX_LIMB_TRANSPARENCY, 0.05, function(v)
	return string.format("Limb Transparency: %.2f", v)
end, function()
	return config.LimbTransparency
end, function(v)
	config.LimbTransparency = v
end)

local saveSettingsBtn = Instance.new("TextButton")
saveSettingsBtn.Name = "SaveSettingsButton"
saveSettingsBtn.Size = UDim2.new(1, -20, 0, 34)
saveSettingsBtn.Position = UDim2.fromOffset(10, 622)
saveSettingsBtn.BackgroundColor3 = THEME.SaveBg
saveSettingsBtn.TextColor3 = THEME.TextPrimary
saveSettingsBtn.Font = Enum.Font.GothamBold
saveSettingsBtn.TextSize = 13
saveSettingsBtn.Text = "Save Settings"
saveSettingsBtn.Parent = panel
registerBodyElement(saveSettingsBtn)

local saveCorner = Instance.new("UICorner")
saveCorner.CornerRadius = UDim.new(0, 7)
saveCorner.Parent = saveSettingsBtn

local saveFeedbackToken = 0

local function buildConfigSnapshot(): SavedConfigSnapshot
	return {
		TracersEnabled = config.TracersEnabled,
		FovCircleEnabled = config.FovCircleEnabled,
		SmoothFollowEnabled = config.SmoothFollowEnabled,
		VelocityLeadEnabled = config.VelocityLeadEnabled,
		NoclipEnabled = config.NoclipEnabled,
		AltDeleteEnabled = config.AltDeleteEnabled,
		LimbModEnabled = config.LimbModEnabled,
		LimbTarget = config.LimbTarget,
		LimbSize = config.LimbSize,
		LimbTransparency = config.LimbTransparency,
		LimbCanTouch = config.LimbCanTouch,
		LimbCanCollide = config.LimbCanCollide,
		ProjectileSpeed = config.ProjectileSpeed,
		WalkSpeed = config.WalkSpeed,
		Minimized = config.Minimized,
		RadiusPixels = config.RadiusPixels,
		SmoothSpeed = config.SmoothSpeed,
		PanelX = panel.Position.X.Offset,
		PanelY = panel.Position.Y.Offset,
	}
end

local function loadSnapshotFromAttribute(): SavedConfigSnapshot?
	local raw = player:GetAttribute(SETTINGS_ATTR)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		return decoded :: SavedConfigSnapshot
	end
	return nil
end

local function persistSnapshot(snapshot: SavedConfigSnapshot): boolean
	savedSettingsPreset = snapshot

	local encodedOk, encoded = pcall(function()
		return HttpService:JSONEncode(snapshot)
	end)
	if encodedOk and type(encoded) == "string" then
		pcall(function()
			player:SetAttribute(SETTINGS_ATTR, encoded)
		end)
	end

	local persistedRemote = false
	if settingsRemote and settingsRemote:IsA("RemoteFunction") then
		local ok, result = pcall(function()
			return settingsRemote:InvokeServer("Save", snapshot)
		end)
		persistedRemote = ok and result == true
	end
	return persistedRemote
end

local function saveCurrentSettings()
	if isUnloaded or not isUnlocked then
		return
	end

	local snapshot = buildConfigSnapshot()
	local persistedRemote = persistSnapshot(snapshot)

	saveFeedbackToken += 1
	local currentToken = saveFeedbackToken
	saveSettingsBtn.Text = persistedRemote and "Saved!" or "Saved (Local)"

	task.delay(1.2, function()
		if currentToken == saveFeedbackToken and not isUnloaded and saveSettingsBtn.Parent then
			saveSettingsBtn.Text = "Save Settings"
		end
	end)
end

local function applyMinimizedState(minimized: boolean)
	config.Minimized = minimized
	panel.Size = minimized and MINIMIZED_SIZE or EXPANDED_SIZE
	minimizeBtn.Text = minimized and "+" or "-"
	for _, obj in ipairs(bodyElements) do
		obj.Visible = not minimized
	end
end

local function applySavedSettingsIfAny()
	if not savedSettingsPreset then
		savedSettingsPreset = loadSnapshotFromAttribute()
	end
	if not savedSettingsPreset then
		return
	end

	config.TracersEnabled = savedSettingsPreset.TracersEnabled
	config.FovCircleEnabled = savedSettingsPreset.FovCircleEnabled
	config.SmoothFollowEnabled = savedSettingsPreset.SmoothFollowEnabled
	config.VelocityLeadEnabled = savedSettingsPreset.VelocityLeadEnabled
	config.NoclipEnabled = savedSettingsPreset.NoclipEnabled
	config.AltDeleteEnabled = savedSettingsPreset.AltDeleteEnabled
	config.LimbModEnabled = savedSettingsPreset.LimbModEnabled == true
	if type(savedSettingsPreset.LimbTarget) == "string" then
		config.LimbTarget = savedSettingsPreset.LimbTarget
	end
	if type(savedSettingsPreset.LimbSize) == "number" then
		config.LimbSize = math.clamp(savedSettingsPreset.LimbSize, MIN_LIMB_SIZE, MAX_LIMB_SIZE)
	end
	if type(savedSettingsPreset.LimbTransparency) == "number" then
		config.LimbTransparency = math.clamp(savedSettingsPreset.LimbTransparency, MIN_LIMB_TRANSPARENCY, MAX_LIMB_TRANSPARENCY)
	end
	config.LimbCanTouch = savedSettingsPreset.LimbCanTouch == true
	config.LimbCanCollide = savedSettingsPreset.LimbCanCollide == true
	config.ProjectileSpeed = savedSettingsPreset.ProjectileSpeed
	config.RadiusPixels = savedSettingsPreset.RadiusPixels
	config.Minimized = savedSettingsPreset.Minimized

	if type(savedSettingsPreset.PanelX) == "number" and type(savedSettingsPreset.PanelY) == "number" then
		config.PanelX = savedSettingsPreset.PanelX
		config.PanelY = savedSettingsPreset.PanelY
		panel.AnchorPoint = Vector2.new(0, 0)
		panel.Position = UDim2.fromOffset(savedSettingsPreset.PanelX, savedSettingsPreset.PanelY)
	end

	setWalkSpeed(savedSettingsPreset.WalkSpeed)
	setSmoothSpeed(savedSettingsPreset.SmoothSpeed)
	syncAllTogglesUI()

	fovRing.Visible = config.FovCircleEnabled
	fovRing.Size = UDim2.fromOffset(config.RadiusPixels * 2, config.RadiusPixels * 2)

	if not config.TracersEnabled then
		for _, line in pairs(tracerLines) do
			line.Visible = false
		end
	end

	if config.NoclipEnabled then
		rebuildNoclipCache(player.Character)
		stepCharacterNoclip()
	else
		restoreCharacterCollisions()
	end

	if not config.AltDeleteEnabled then
		restoreHiddenParts()
	end

	lastLimbApplyClock = 0
	stepLimbModifications()
end

trackConnection(saveSettingsBtn.MouseButton1Click:Connect(saveCurrentSettings))

local unloadBtn = Instance.new("TextButton")
unloadBtn.Name = "UnloadButton"
unloadBtn.Size = UDim2.new(1, -20, 0, 34)
unloadBtn.Position = UDim2.fromOffset(10, 664)
unloadBtn.BackgroundColor3 = THEME.UnloadBg
unloadBtn.TextColor3 = THEME.TextPrimary
unloadBtn.Font = Enum.Font.GothamBold
unloadBtn.TextSize = 13
unloadBtn.Text = "Unload TitanX"
unloadBtn.Parent = panel
registerBodyElement(unloadBtn)

local unloadCorner = Instance.new("UICorner")
unloadCorner.CornerRadius = UDim.new(0, 7)
unloadCorner.Parent = unloadBtn

local function clearTracerLines()
	for plr, line in pairs(tracerLines) do
		if line then
			line:Destroy()
		end
		tracerLines[plr] = nil
	end
end

local function unloadTitanX()
	if isUnloaded then
		return
	end

	if isUnlocked then
		persistSnapshot(buildConfigSnapshot())
	end

	isUnloaded = true
	isUnlocked = false
	dragging = false
	dragInput = nil
	activeSlider = nil

	config.TracersEnabled = false
	config.SmoothFollowEnabled = false
	config.FovCircleEnabled = false
	config.NoclipEnabled = false
	config.AltDeleteEnabled = false
	config.LimbModEnabled = false
	config.WalkSpeed = DEFAULT_WALKSPEED

	clearSpeedLockConnections()
	applyWalkSpeed(DEFAULT_WALKSPEED)
	restoreCharacterCollisions()
	restoreHiddenParts()
	restoreModifiedLimbs()
	clearTracerLines()

	for _, conn in ipairs(connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(connections)
	table.clear(bodyElements)
	table.clear(toggleSyncCallbacks)
	table.clear(limbSyncCallbacks)

	if screenGui then
		pcall(function()
			screenGui:Destroy()
		end)
	end

	local scriptRef = script
	if scriptRef and scriptRef:IsA("LuaSourceContainer") then
		pcall(function()
			scriptRef:Destroy()
		end)
	end
end

trackConnection(unloadBtn.MouseButton1Click:Connect(unloadTitanX))

trackConnection(minimizeBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		applyMinimizedState(not config.Minimized)
	end
end))

local keyFrame = Instance.new("Frame")
keyFrame.Name = "KeyGateFrame"
keyFrame.AnchorPoint = Vector2.new(0.5, 0.5)
keyFrame.Position = UDim2.fromScale(0.5, 0.5)
keyFrame.Size = KEY_BOX_SIZE
keyFrame.BackgroundColor3 = THEME.PanelBg
keyFrame.BorderSizePixel = 0
keyFrame.Parent = screenGui

local keyCorner = Instance.new("UICorner")
keyCorner.CornerRadius = UDim.new(0, 10)
keyCorner.Parent = keyFrame

local keyStroke = Instance.new("UIStroke")
keyStroke.Color = THEME.PanelStroke
keyStroke.Thickness = 1
keyStroke.Transparency = 0.2
keyStroke.Parent = keyFrame

local keyTitle = Instance.new("TextLabel")
keyTitle.Size = UDim2.new(1, -20, 0, 26)
keyTitle.Position = UDim2.fromOffset(10, 10)
keyTitle.BackgroundTransparency = 1
keyTitle.Text = "TITANX KEYED LOADER"
keyTitle.TextColor3 = THEME.TextPrimary
keyTitle.Font = Enum.Font.GothamBlack
keyTitle.TextSize = 14
keyTitle.Parent = keyFrame

local keyInput = Instance.new("TextBox")
keyInput.Name = "KeyInput"
keyInput.Size = UDim2.new(1, -24, 0, 34)
keyInput.Position = UDim2.fromOffset(12, 42)
keyInput.BackgroundColor3 = THEME.ControlBg
keyInput.TextColor3 = THEME.TextPrimary
keyInput.PlaceholderText = "Enter key..."
keyInput.PlaceholderColor3 = THEME.TextMuted
keyInput.Font = Enum.Font.GothamSemibold
keyInput.TextSize = 13
keyInput.ClearTextOnFocus = false
keyInput.Text = ""
keyInput.Parent = keyFrame

local keyInputCorner = Instance.new("UICorner")
keyInputCorner.CornerRadius = UDim.new(0, 6)
keyInputCorner.Parent = keyInput

local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "KeyStatus"
statusLabel.Size = UDim2.new(1, -24, 0, 18)
statusLabel.Position = UDim2.fromOffset(12, 80)
statusLabel.BackgroundTransparency = 1
statusLabel.TextColor3 = THEME.TextMuted
statusLabel.Font = Enum.Font.GothamMedium
statusLabel.TextSize = 11
statusLabel.Text = "Keyed access required • Locked per UserId"
statusLabel.Parent = keyFrame

local submitKeyBtn = Instance.new("TextButton")
submitKeyBtn.Name = "SubmitKeyButton"
submitKeyBtn.Size = UDim2.new(1, -24, 0, 34)
submitKeyBtn.Position = UDim2.fromOffset(12, 124)
submitKeyBtn.BackgroundColor3 = THEME.ToggleOn
submitKeyBtn.TextColor3 = THEME.TextPrimary
submitKeyBtn.Font = Enum.Font.GothamBold
submitKeyBtn.TextSize = 13
submitKeyBtn.Text = "Unlock TitanX"
submitKeyBtn.Parent = keyFrame

local submitCorner = Instance.new("UICorner")
submitCorner.CornerRadius = UDim.new(0, 7)
submitCorner.Parent = submitKeyBtn

local function unlockTitanX()
	if isUnlocked or isUnloaded then
		return
	end
	isUnlocked = true
	if keyFrame and keyFrame.Parent then
		keyFrame:Destroy()
	end

	fovRing.Visible = config.FovCircleEnabled
	panel.Visible = true
	applySavedSettingsIfAny()
	applyMinimizedState(config.Minimized)
	if not savedSettingsPreset or type(savedSettingsPreset.PanelX) ~= "number" or type(savedSettingsPreset.PanelY) ~= "number" then
		centerPanelOnScreen()
	end

	if settingsRemote and settingsRemote:IsA("RemoteFunction") then
		task.spawn(function()
			local ok, remoteData = pcall(function()
				return settingsRemote:InvokeServer("Load")
			end)
			if ok and type(remoteData) == "table" and not isUnloaded then
				savedSettingsPreset = remoteData :: SavedConfigSnapshot
				applySavedSettingsIfAny()
				applyMinimizedState(config.Minimized)
			end
		end)
	end

	if player.Character then
		attachSpeedLock(player.Character)
		if config.NoclipEnabled then
			rebuildNoclipCache(player.Character)
			stepCharacterNoclip()
		end
	end
end

local function validateKeyLocally(enteredKey: string): (boolean, string)
	if enteredKey ~= REQUIRED_KEY then
		return false, "Invalid key."
	end

	local claimedBy = SESSION_CLAIMED_KEYS[enteredKey]
	if claimedBy ~= nil and claimedBy ~= player.UserId then
		return false, "Key already claimed by another player."
	end

	if claimedBy == nil then
		SESSION_CLAIMED_KEYS[enteredKey] = player.UserId
	end

	return true, "Unlocked"
end

local function attemptKeyUnlock()
	if isUnloaded or isUnlocked then
		return
	end

	local allowed, message = validateKeyLocally(keyInput.Text)
	if allowed then
		unlockTitanX()
	else
		statusLabel.TextColor3 = THEME.ErrorText
		statusLabel.Text = message
	end
end

trackConnection(submitKeyBtn.MouseButton1Click:Connect(attemptKeyUnlock))
trackConnection(keyInput.FocusLost:Connect(function(enterPressed: boolean)
	if enterPressed then
		attemptKeyUnlock()
	end
end))

if player.Character and isUnlocked then
	attachSpeedLock(player.Character)
end

trackConnection(player.CharacterAdded:Connect(function(character)
	if isUnloaded or not isUnlocked then
		return
	end
	table.clear(savedCollideStates)
	table.clear(noclipParts)
	attachSpeedLock(character)
	if config.NoclipEnabled then
		rebuildNoclipCache(character)
		stepCharacterNoclip()
	end
end))

local function getOrCreateTracerLine(targetPlayer: Player): Frame
	local existing = tracerLines[targetPlayer]
	if existing then
		return existing
	end

	local line = Instance.new("Frame")
	line.Name = "Tracer_" .. targetPlayer.Name
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.BorderSizePixel = 0
	line.BackgroundColor3 = TRACER_COLOR
	line.BackgroundTransparency = 0.15
	line.Visible = false
	line.Parent = tracerContainer

	tracerLines[targetPlayer] = line
	return line
end

local function updateTracerLines(camera: Camera)
	for plr, line in pairs(tracerLines) do
		if plr.Parent ~= Players then
			line:Destroy()
			tracerLines[plr] = nil
		end
	end

	if isUnloaded or not isUnlocked or not config.TracersEnabled then
		for _, line in pairs(tracerLines) do
			line.Visible = false
		end
		return
	end

	local viewportSize = camera.ViewportSize
	local origin = Vector2.new(viewportSize.X * 0.5, viewportSize.Y)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local line = getOrCreateTracerLine(plr)
			local character = plr.Character
			local anchorPart = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")

			if anchorPart and anchorPart:IsA("BasePart") and humanoid and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead then
				local screenPos, onScreen = camera:WorldToViewportPoint(anchorPart.Position)
				if onScreen and screenPos.Z > 0 then
					local targetPoint = Vector2.new(screenPos.X, screenPos.Y)
					local delta = targetPoint - origin
					local distance = delta.Magnitude
					local midpoint = (origin + targetPoint) * 0.5
					local angleDeg = math.deg(math.atan2(delta.Y, delta.X))

					line.Size = UDim2.fromOffset(math.max(distance, 1), 2)
					line.Position = UDim2.fromOffset(midpoint.X, midpoint.Y)
					line.Rotation = angleDeg
					line.Visible = true
				else
					line.Visible = false
				end
			else
				line.Visible = false
			end
		end
	end
end

trackConnection(Players.PlayerAdded:Connect(function(plr)
	if not isUnloaded and plr ~= player then
		getOrCreateTracerLine(plr)
	end
end))

trackConnection(Players.PlayerRemoving:Connect(function(plr)
	if tracerLines[plr] then
		tracerLines[plr]:Destroy()
		tracerLines[plr] = nil
	end
end))

for _, plr in ipairs(Players:GetPlayers()) do
	if plr ~= player then
		getOrCreateTracerLine(plr)
	end
end

createToggle("Tracers", 48, function()
	return config.TracersEnabled
end, function(enabled)
	config.TracersEnabled = enabled
	if not enabled then
		for _, line in pairs(tracerLines) do
			line.Visible = false
		end
	end
end)

createToggle("FOV Circle", 90, function()
	return config.FovCircleEnabled
end, function(enabled)
	config.FovCircleEnabled = enabled
	fovRing.Visible = enabled
end)

createToggle("Camera Smooth", 132, function()
	return config.SmoothFollowEnabled
end, function(enabled)
	config.SmoothFollowEnabled = enabled
end)

createToggle("Velocity Lead", 174, function()
	return config.VelocityLeadEnabled
end, function(enabled)
	config.VelocityLeadEnabled = enabled
end)

createToggle("Noclip", 216, function()
	return config.NoclipEnabled
end, function(enabled)
	config.NoclipEnabled = enabled
	if enabled then
		rebuildNoclipCache(player.Character)
		stepCharacterNoclip()
	else
		restoreCharacterCollisions()
	end
end)

createToggle("Alt Delete", 258, function()
	return config.AltDeleteEnabled
end, function(enabled)
	config.AltDeleteEnabled = enabled
	if not enabled then
		restoreHiddenParts()
	end
end)

createToggle("Limb Mod", 530, function()
	return config.LimbModEnabled
end, function(enabled)
	config.LimbModEnabled = enabled
	lastLimbApplyClock = 0
	stepLimbModifications()
end)

createToggle("Limb CanTouch", 572, function()
	return config.LimbCanTouch
end, function(enabled)
	config.LimbCanTouch = enabled
	lastLimbApplyClock = 0
end)

createToggle("Limb CanCollide", 572, function()
	return config.LimbCanCollide
end, function(enabled)
	config.LimbCanCollide = enabled
	lastLimbApplyClock = 0
end)

-- Separate Y rows so Limb CanTouch and Limb CanCollide do not overlap
panel:FindFirstChild("SaveSettingsButton")
local canTouchBtn: GuiObject? = nil
local canCollideBtn: GuiObject? = nil
for _, obj in ipairs(bodyElements) do
	if obj:IsA("TextButton") then
		if string.find(obj.Text, "Limb CanTouch", 1, true) then
			canTouchBtn = obj
		elseif string.find(obj.Text, "Limb CanCollide", 1, true) then
			canCollideBtn = obj
		end
	end
end
if canTouchBtn then
	canTouchBtn.Position = UDim2.fromOffset(10, 572)
	canTouchBtn.Size = UDim2.new(0.5, -14, 0, 34)
end
if canCollideBtn then
	canCollideBtn.Position = UDim2.new(0.5, 4, 0, 572)
	canCollideBtn.Size = UDim2.new(0.5, -14, 0, 34)
end

trackConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if isUnloaded or not isUnlocked or gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.P then
		if not panel.Visible then
			panel.Visible = true
			applyMinimizedState(false)
			if type(config.PanelX) == "number" and type(config.PanelY) == "number" then
				panel.Position = UDim2.fromOffset(config.PanelX, config.PanelY)
			else
				centerPanelOnScreen()
			end
		else
			panel.Visible = false
		end
	elseif input.KeyCode == Enum.KeyCode.LeftAlt or input.KeyCode == Enum.KeyCode.RightAlt then
		deleteAimedWallLocally()
	end
end))

local function getPredictedPosition(part: BasePart, cameraPos: Vector3): Vector3
	if not config.VelocityLeadEnabled or config.ProjectileSpeed <= 0 then
		return part.Position
	end
	local distance = (part.Position - cameraPos).Magnitude
	local travelTime = distance / config.ProjectileSpeed
	return part.Position + (part.AssemblyLinearVelocity * travelTime)
end

local function getNearestHeadInRadius(centerScreen: Vector2, maxRadius: number): BasePart?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end

	local bestPart: BasePart? = nil
	local bestDist = maxRadius

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local alive, _, head = isPlayerAlive(plr.Character)
			if alive and head then
				local screenPos, onScreen = camera:WorldToViewportPoint(head.Position)
				if onScreen and screenPos.Z > 0 then
					local dist = (Vector2.new(screenPos.X, screenPos.Y) - centerScreen).Magnitude
					if dist <= bestDist then
						bestDist = dist
						bestPart = head
					end
				end
			end
		end
	end

	return bestPart
end

trackConnection(RunService.Stepped:Connect(function()
	if isUnloaded or not isUnlocked or not config.NoclipEnabled then
		return
	end
	stepCharacterNoclip()
end))

trackConnection(RunService.RenderStepped:Connect(function(dt: number)
	if isUnloaded or not isUnlocked then
		return
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	updateTracerLines(camera)

	local now = os.clock()
	if now - lastLimbApplyClock >= LIMB_APPLY_INTERVAL then
		lastLimbApplyClock = now
		stepLimbModifications()
	end

	local viewportSize = camera.ViewportSize
	local screenCenter = Vector2.new(viewportSize.X * 0.5, viewportSize.Y * 0.5)
	fovRing.Position = UDim2.fromOffset(screenCenter.X, screenCenter.Y)
	fovRing.Size = UDim2.fromOffset(config.RadiusPixels * 2, config.RadiusPixels * 2)
	fovRing.Visible = config.FovCircleEnabled

	if config.SmoothFollowEnabled then
		local targetHead = getNearestHeadInRadius(screenCenter, config.RadiusPixels)
		if targetHead then
			local alpha = 1 - math.exp(-config.SmoothSpeed * dt)
			local currentPos = camera.CFrame.Position
			local aimPoint = getPredictedPosition(targetHead, currentPos)
			local goalCFrame = CFrame.lookAt(currentPos, aimPoint)
			camera.CFrame = camera.CFrame:Lerp(goalCFrame, alpha)
		end
	end
end))
