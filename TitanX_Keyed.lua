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
local MAX_RAY_DISTANCE = 500
local TRACER_COLOR = Color3.fromRGB(60, 220, 110)

local EXPANDED_SIZE = UDim2.fromOffset(264, 524)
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

type SavedConfigSnapshot = {
	TracersEnabled: boolean,
	FovCircleEnabled: boolean,
	SmoothFollowEnabled: boolean,
	VelocityLeadEnabled: boolean,
	NoclipEnabled: boolean,
	AltDeleteEnabled: boolean,
	ProjectileSpeed: number,
	WalkSpeed: number,
	Minimized: boolean,
	RadiusPixels: number,
	SmoothSpeed: number,
}

local config = {
	TracersEnabled = true,
	FovCircleEnabled = true,
	SmoothFollowEnabled = false,
	VelocityLeadEnabled = true,
	NoclipEnabled = false,
	AltDeleteEnabled = true,
	ProjectileSpeed = 400,
	WalkSpeed = DEFAULT_WALKSPEED,
	Minimized = false,
	RadiusPixels = 140,
	SmoothSpeed = 10,
}

local savedSettingsPreset: SavedConfigSnapshot? = nil
local toggleSyncCallbacks: { () -> () } = {}

local isUnloaded = false
local isUnlocked = false
local isUpdatingSpeed = false
local connections: { RBXScriptConnection } = {}
local speedLockConnections: { RBXScriptConnection } = {}
local tracerLines: { [Player]: Frame } = {}
local bodyElements: { GuiObject } = {}
local noclipParts: { BasePart } = {}
local savedCollideStates: { [BasePart]: boolean } = {}
local hiddenParts: { [BasePart]: HiddenPartState } = {}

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

local function isPlayerAlive(character: Model?): (boolean, Humanoid?, BasePart?)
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
	local centerY = math.round((viewport.Y - panel.AbsoluteSize.Y) * 0.5
