local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RbxAnalyticsService = game:GetService("RbxAnalyticsService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local VALID_KEYS: { [string]: boolean } = {
	["TitanX2025x2026"] = true,
	["TX-ALPHA-9041"] = true,
	["TX-BRAVO-3817"] = true,
	["TX-CHARLIE-6250"] = true,
	["TX-DELTA-7729"] = true,
	["TX-ECHO-1584"] = true,
	["TX-FOXTROT-4902"] = true,
	["TX-GOLF-8361"] = true,
	["TX-HOTEL-2195"] = true,
	["TX-INDIA-5478"] = true,
	["TX-JULIET-9603"] = true,
	["TX-KILO-3046"] = true,
	["TX-LIMA-6812"] = true,
	["TX-MIKE-1279"] = true,
}

local SERVER_LOCK = {
	ValidKeys = VALID_KEYS,
	RequiredKey = "TitanX2025x2026",
	RemoteName = "TitanXSettings",
	OnlineEnabled = false, -- Set to true once OnlineEndpoint is configured
	OnlineEndpoint = "", -- e.g. "https://your-serverlock-api.example.com/keys"
	OnlineAuthHeader = "", -- optional Bearer/API key header value
	AllowFirstClaim = true,
	SingleDeviceOnly = true,
	PurchasePromptText = "This key is locked to the first device that claimed it.\nPurchase a key to access TITANX.",
}

local CONSOLE_SERVER_CONFIG = {
	MaxPages = 5,
	PreferLowPing = true,
	FallbackAnyOpenServer = true,
}

local LOCK_GLOBAL_ATTR = "TitanXUsedKeysGlobal"
local SESSION_CLAIMED_KEYS: { [string]: string } = {}
local KEY_LOCKS_ATTR = "TitanXKeyLocksGlobal"
local USED_KEYS_ATTR = "TitanXUsedKeysMap"
local SETTINGS_ATTR = "TitanXSavedConfig_" .. tostring(player.UserId)
local settingsRemote = ReplicatedStorage:FindFirstChild(SERVER_LOCK.RemoteName)

local DEFAULT_WALKSPEED = 16
local MIN_WALKSPEED = 1
local MAX_WALKSPEED = 100
local WALKSPEED_STEP = 2

local MIN_SMOOTH = 5
local MAX_SMOOTH = 200
local SMOOTH_STEP = 5

local MIN_FOV_RADIUS = 50
local MAX_FOV_RADIUS = 400
local FOV_RADIUS_STEP = 10

local MIN_PROJ_SPEED = 50
local MAX_PROJ_SPEED = 1200
local PROJ_SPEED_STEP = 50

local MIN_LIMB_SIZE = 1
local MAX_LIMB_SIZE = 20.5
local MIN_LIMB_TRANSPARENCY = 0.5
local MAX_LIMB_TRANSPARENCY = 1.0
local LIMB_APPLY_INTERVAL = 0.25

local MAX_RAY_DISTANCE = 500
local TRACER_COLOR = Color3.fromRGB(245, 196, 81)

local LIMB_TARGETS = { "Head", "HumanoidRootPart", "UpperTorso", "LowerTorso" }

local SIDEBAR_WIDTH = 136
local EXPANDED_SIZE = UDim2.fromOffset(500, 560)
local MINIMIZED_SIZE = UDim2.fromOffset(500, 48)
local KEY_BOX_SIZE = UDim2.fromOffset(330, 214)
local PURCHASE_BOX_SIZE = UDim2.fromOffset(360, 210)
local INITIAL_POS = UDim2.fromOffset(20, 80)

-- Gold & Purple palette
local THEME = {
	PanelBg = Color3.fromRGB(18, 11, 33),
	PanelBgBottom = Color3.fromRGB(11, 7, 22),
	PanelStroke = Color3.fromRGB(212, 155, 39),
	HeaderBg = Color3.fromRGB(32, 18, 61),
	SidebarBg = Color3.fromRGB(23, 13, 45),
	ControlBg = Color3.fromRGB(27, 16, 51),
	ToggleOff = Color3.fromRGB(36, 22, 66),
	ToggleOn = Color3.fromRGB(108, 42, 196),
	SaveBg = Color3.fromRGB(184, 128, 22),
	StepBtnBg = Color3.fromRGB(54, 32, 96),
	AccentGold = Color3.fromRGB(245, 196, 81),
	AccentPurple = Color3.fromRGB(168, 92, 255),
	TextPrimary = Color3.fromRGB(250, 245, 255),
	TextMuted = Color3.fromRGB(194, 174, 224),
	ErrorText = Color3.fromRGB(245, 96, 122),
	ValidText = Color3.fromRGB(118, 232, 165),
	UnloadBg = Color3.fromRGB(132, 28, 62),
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
	SingleDeviceOnly: boolean,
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
	SmoothSpeed = 15,
	PanelX = INITIAL_POS.X.Offset,
	PanelY = INITIAL_POS.Y.Offset,
}

local savedSettingsPreset: SavedConfigSnapshot? = nil
local toggleSyncCallbacks: { () -> () } = {}
local limbSyncCallbacks: { () -> () } = {}
local settingsSyncCallbacks: { () -> () } = {}
local usedKeyRegistry: { [string]: string } = {}

local isUnloaded = false
local isUnlocked = false
local isUpdatingSpeed = false
local isPurchaseBlocked = false
local isJoiningConsoleServer = false
local activeSlider: (() -> ())? = nil
local lastLimbApplyClock = 0
local detectToken = 0

local connections: { RBXScriptConnection } = {}
local speedLockConnections: { RBXScriptConnection } = {}
local aimLockConnections: { RBXScriptConnection } = {}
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

local function isValidKey(key: string): boolean
	return SERVER_LOCK.ValidKeys[key] == true
end

local function computeCameraAlpha(smoothSpeed: number, dt: number): number
	local clamped = math.clamp(smoothSpeed, MIN_SMOOTH, MAX_SMOOTH)
	local rate = clamped * 0.12
	return math.clamp(1 - math.exp(-rate * math.max(dt, 0)), 0, 1)
end

local function getDeviceId(): string
	local ok, clientId = pcall(function()
		return RbxAnalyticsService:GetClientId()
	end)
	if ok and type(clientId) == "string" and #clientId >= 6 then
		return clientId
	end
	local platform = tostring(UserInputService:GetPlatform())
	return "DEV_" .. platform .. "_" .. tostring(player.UserId)
end

local function readJsonMapFrom(inst: Instance?, attrName: string): { [string]: string }
	if not inst then
		return {}
	end
	local raw = inst:GetAttribute(attrName)
	if type(raw) ~= "string" or raw == "" then
		return {}
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		return decoded
	end
	return {}
end

local function writeJsonMapTo(inst: Instance?, attrName: string, map: { [string]: string })
	if not inst then
		return
	end
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(map)
	end)
	if ok and type(encoded) == "string" then
		pcall(function()
			inst:SetAttribute(attrName, encoded)
		end)
	end
end

local function lockKeyToDevice(key: string, ownerDeviceId: string)
	SESSION_CLAIMED_KEYS[key] = ownerDeviceId
	usedKeyRegistry[key] = ownerDeviceId

	for _, target in ipairs({ ReplicatedStorage, player }) do
		for _, attrName in ipairs({ LOCK_GLOBAL_ATTR, KEY_LOCKS_ATTR, USED_KEYS_ATTR }) do
			local map = readJsonMapFrom(target, attrName)
			if not map[key] then
				map[key] = ownerDeviceId
				writeJsonMapTo(target, attrName, map)
			end
		end
	end
end

local function getKeyOwner(key: string): string?
	if SESSION_CLAIMED_KEYS[key] then
		return SESSION_CLAIMED_KEYS[key]
	end
	if usedKeyRegistry[key] then
		return usedKeyRegistry[key]
	end
	for _, target in ipairs({ ReplicatedStorage, player }) do
		for _, attrName in ipairs({ LOCK_GLOBAL_ATTR, USED_KEYS_ATTR, KEY_LOCKS_ATTR }) do
			local map = readJsonMapFrom(target, attrName)
			local owner = map[key]
			if type(owner) == "string" and owner ~= "" then
				usedKeyRegistry[key] = owner
				return owner
			end
		end
	end
	return nil
end

local function parseRemoteKeyResult(res1: any, res2: any): (boolean?, string?, boolean, string?)
	if type(res1) == "table" then
		local allowed = res1.allowed == true
		local markedUsed = res1.used == true or res1.alreadyUsed == true or res1.locked == true
		local reason = type(res1.reason) == "string" and res1.reason or nil
		local ownerId = type(res1.ownerDeviceId) == "string" and res1.ownerDeviceId or nil
		return allowed, reason, markedUsed, ownerId
	end
	if type(res1) == "boolean" then
		local reason = type(res2) == "string" and res2 or nil
		local lower = reason and string.lower(reason) or ""
		local markedUsed = (not res1) and (
			string.find(lower, "used") ~= nil
			or string.find(lower, "locked") ~= nil
			or string.find(lower, "another device") ~= nil
		)
		return res1, reason, markedUsed, nil
	end
	return nil, nil, false, nil
end

local function queryOnlineServerLock(action: string, key: string, deviceId: string): (boolean, boolean?, string?, boolean)
	local endpoint = SERVER_LOCK.OnlineEndpoint
	if not SERVER_LOCK.OnlineEnabled or type(endpoint) ~= "string" or endpoint == "" then
		return false, nil, nil, false
	end

	local headers: { [string]: string } = {
		["Content-Type"] = "application/json",
	}
	if SERVER_LOCK.OnlineAuthHeader ~= "" then
		headers["Authorization"] = SERVER_LOCK.OnlineAuthHeader
	end

	local payload = HttpService:JSONEncode({
		action = action,
		key = key,
		deviceId = deviceId,
		userId = player.UserId,
		placeId = game.PlaceId,
	})

	local requestFn: any = (syn and syn.request) or (http and http.request) or http_request or request
	local ok, response = pcall(function()
		if type(requestFn) == "function" then
			return requestFn({
				Url = endpoint,
				Method = "POST",
				Headers = headers,
				Body = payload,
			})
		end
		return HttpService:RequestAsync({
			Url = endpoint,
			Method = "POST",
			Headers = headers,
			Body = payload,
		})
	end)

	if not ok or type(response) ~= "table" then
		return false, nil, "Online ServerLock unreachable.", true
	end
	local statusCode = tonumber(response.StatusCode) or 0
	if statusCode < 200 or statusCode >= 300 or type(response.Body) ~= "string" then
		return false, nil, "Online ServerLock HTTP error.", true
	end

	local decodeOk, decoded = pcall(function()
		return HttpService:JSONDecode(response.Body)
	end)
	if not decodeOk or type(decoded) ~= "table" then
		return false, nil, "Online ServerLock invalid payload.", true
	end

	local allowed, reason, markedUsed, ownerId = parseRemoteKeyResult(decoded, nil)
	if ownerId and ownerId ~= "" then
		lockKeyToDevice(key, ownerId)
	end
	return true, allowed, reason, markedUsed
end

local function queryRemoteKey(action: string, key: string, deviceId: string): (boolean, boolean?, string?, boolean)
	local onlineOk, onlineAllowed, onlineReason, onlineUsed = queryOnlineServerLock(action, key, deviceId)
	if onlineOk then
		return true, onlineAllowed, onlineReason, onlineUsed
	end

	local remote = ReplicatedStorage:FindFirstChild(SERVER_LOCK.RemoteName) or settingsRemote
	if not (remote and remote:IsA("RemoteFunction")) then
		return false, nil, "ServerLock remote not configured; using local lock.", true
	end
	local ok, r1, r2 = pcall(function()
		return remote:InvokeServer(action, key, deviceId)
	end)
	if not ok then
		return false, nil, "ServerLock check failed.", true
	end
	local allowed, reason, markedUsed, ownerId = parseRemoteKeyResult(r1, r2)
	if ownerId and ownerId ~= "" then
		lockKeyToDevice(key, ownerId)
	end
	return true, allowed, reason, markedUsed
end

-- state: "empty" | "invalid" | "unused" | "owned" | "used_other"
local function detectKeyState(enteredKey: string): (string, string)
	local trimmed = string.match(enteredKey, "^%s*(.-)%s*$") or ""
	if trimmed == "" then
		return "empty", "Key Detector: Waiting for key..."
	end
	if not isValidKey(trimmed) then
		return "invalid", "Key Detector: Invalid key."
	end

	local deviceId = getDeviceId()
	local owner = getKeyOwner(trimmed)
	if SERVER_LOCK.SingleDeviceOnly and owner and owner ~= deviceId then
		return "used_other", "Key Detector: USED (locked to another device)."
	end

	local queried, allowed, reason, markedUsed = queryRemoteKey("CheckKey", trimmed, deviceId)
	if queried then
		local refreshedOwner = getKeyOwner(trimmed)
		if SERVER_LOCK.SingleDeviceOnly and refreshedOwner and refreshedOwner ~= deviceId then
			return "used_other", "Key Detector: USED (locked to another device)."
		end
		if markedUsed then
			if allowed == true and refreshedOwner == deviceId then
				return "owned", "Key Detector: USED by this device (locked)."
			end
			return "used_other", reason or "Key Detector: USED (locked to another device)."
		end
		if allowed == true then
			return "owned", "Key Detector: USED by this device (locked)."
		end
		return "unused", "Key Detector: UNUSED (locks to this device on use)."
	end

	if owner == deviceId then
		return "owned", "Key Detector: USED by this device (locked)."
	end
	return "unused", "Key Detector: UNUSED (locks to this device on use)."
end

local function verifyOrClaimKey(enteredKey: string, allowClaim: boolean): (boolean, string, boolean)
	local trimmed = string.match(enteredKey, "^%s*(.-)%s*$") or ""
	if trimmed == "" then
		return false, "Invalid key - enter a valid TITANX key.", false
	end
	if not isValidKey(trimmed) then
		return false, "Invalid key.", false
	end

	local deviceId = getDeviceId()

	local existingOwner = getKeyOwner(trimmed)
	if SERVER_LOCK.SingleDeviceOnly and existingOwner and existingOwner ~= deviceId then
		return false, SERVER_LOCK.PurchasePromptText, true
	end

	local action = (allowClaim and SERVER_LOCK.AllowFirstClaim) and "ClaimKey" or "CheckKey"
	local queried, allowed, reason, markedUsed = queryRemoteKey(action, trimmed, deviceId)
	if queried then
		local refreshedOwner = getKeyOwner(trimmed)
		if SERVER_LOCK.SingleDeviceOnly and refreshedOwner and refreshedOwner ~= deviceId then
			return false, SERVER_LOCK.PurchasePromptText, true
		end
		if allowed == true then
			lockKeyToDevice(trimmed, deviceId)
			return true, reason or "Key locked to this device.", false
		elseif allowed == false then
			local usedByOther = markedUsed or (allowClaim and true or false)
			return false, reason or SERVER_LOCK.PurchasePromptText, usedByOther
		end
		return false, SERVER_LOCK.PurchasePromptText, true
	end

	if existingOwner == deviceId then
		return true, "Verified on locked device.", false
	end
	if not allowClaim then
		return false, "Key is unused. Click Unlock & Lock Device to claim.", false
	end

	lockKeyToDevice(trimmed, deviceId)
	return true, "Unlocked and locked to this device.", false
end

local function fetchPublicServers(placeId: number, cursor: string?): (boolean, { any }?, string?)
	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s",
		placeId,
		cursor and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
	)

	local requestFn: any = (syn and syn.request) or (http and http.request) or http_request or request
	local ok, response = pcall(function()
		if type(requestFn) == "function" then
			return requestFn({
				Url = url,
				Method = "GET",
				Headers = { ["Accept"] = "application/json" },
			})
		end
		return HttpService:RequestAsync({
			Url = url,
			Method = "GET",
			Headers = { ["Accept"] = "application/json" },
		})
	end)

	if not ok or type(response) ~= "table" then
		return false, nil, nil
	end
	local statusCode = tonumber(response.StatusCode) or 0
	if statusCode < 200 or statusCode >= 300 or type(response.Body) ~= "string" then
		return false, nil, nil
	end

	local decodeOk, decoded = pcall(function()
		return HttpService:JSONDecode(response.Body)
	end)
	if not decodeOk or type(decoded) ~= "table" or type(decoded.data) ~= "table" then
		return false, nil, nil
	end

	local nextCursor = type(decoded.nextPageCursor) == "string" and decoded.nextPageCursor or nil
	return true, decoded.data, nextCursor
end

local function pickConsoleServerCandidate(servers: { any }): (string?, boolean)
	local currentJobId = game.JobId
	local consoleCandidate: string? = nil
	local fallbackCandidate: string? = nil

	for _, srv in ipairs(servers) do
		if type(srv) == "table" and type(srv.id) == "string" and srv.id ~= "" and srv.id ~= currentJobId then
			local playing = tonumber(srv.playing) or 0
			local maxPlayers = tonumber(srv.maxPlayers) or 0
			if maxPlayers == 0 or playing < maxPlayers then
				if not fallbackCandidate then
					fallbackCandidate = srv.id
				end
				-- Check optional fields if present; Roblox API does not guarantee console-only flags
				local ping = tonumber(srv.ping) or 9999
				if playing > 0 and playing <= 12 and (not CONSOLE_SERVER_CONFIG.PreferLowPing or ping <= 250) then
					consoleCandidate = srv.id
					break
				end
			end
		end
	end

	if consoleCandidate then
		return consoleCandidate, true
	end
	return fallbackCandidate, false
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

local function findBestHeadTarget(camera: Camera): Vector3?
	local viewport = camera.ViewportSize
	local screenCenter = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
	local bestDist = config.RadiusPixels
	local bestPos: Vector3? = nil

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local alive, _, head = isPlayerAlive(plr.Character)
			if alive and head then
				local aimPos = head.Position
				if config.VelocityLeadEnabled then
					local speed = math.max(config.ProjectileSpeed, 1)
					local travelTime = (aimPos - camera.CFrame.Position).Magnitude / speed
					aimPos += head.AssemblyLinearVelocity * math.clamp(travelTime, 0, 0.5)
				end

				local screenPos, onScreen = camera:WorldToViewportPoint(aimPos)
				if onScreen and screenPos.Z > 0 then
					local dist = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
					if dist <= bestDist then
						bestDist = dist
						bestPos = aimPos
					end
				end
			end
		end
	end

	return bestPos
end

local function stepTitanXAim(dt: number)
	if isUnloaded or not isUnlocked or isPurchaseBlocked or not config.SmoothFollowEnabled then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local targetHeadPos = findBestHeadTarget(camera)
	if not targetHeadPos then
		return
	end

	local currentCF = camera.CFrame
	local desiredCF = CFrame.lookAt(currentCF.Position, targetHeadPos)
	local alpha = computeCameraAlpha(config.SmoothSpeed, dt)
	camera.CFrame = currentCF:Lerp(desiredCF, alpha)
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
	if not config.NoclipEnabled then
		return
	end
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

local function stepLimbModifications()
	if isUnloaded or not isUnlocked or isPurchaseBlocked then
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
	if isUnloaded or not isUnlocked or isPurchaseBlocked or not config.AltDeleteEnabled then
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

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TitanXGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 999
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
fovStroke.Color = THEME.AccentGold
fovStroke.Thickness = 1.6
fovStroke.Transparency = 0.2
fovStroke.Parent = fovRing

-- Key Gate card (gold & purple)
local keyGate = Instance.new("Frame")
keyGate.Name = "KeyGateFrame"
keyGate.Size = KEY_BOX_SIZE
keyGate.AnchorPoint = Vector2.new(0.5, 0.5)
keyGate.Position = UDim2.fromScale(0.5, 0.5)
keyGate.BackgroundColor3 = THEME.PanelBg
keyGate.BorderSizePixel = 0
keyGate.ZIndex = 20
keyGate.Visible = true
keyGate.Parent = screenGui

local keyGateCorner = Instance.new("UICorner")
keyGateCorner.CornerRadius = UDim.new(0, 8)
keyGateCorner.Parent = keyGate

local keyGateStroke = Instance.new("UIStroke")
keyGateStroke.Color = THEME.PanelStroke
keyGateStroke.Thickness = 1.25
keyGateStroke.Parent = keyGate

local keyTitle = Instance.new("TextLabel")
keyTitle.Size = UDim2.new(1, -20, 0, 26)
keyTitle.Position = UDim2.fromOffset(10, 10)
keyTitle.BackgroundTransparency = 1
keyTitle.Text = "TITANX  •  KEY GATE"
keyTitle.TextColor3 = THEME.AccentGold
keyTitle.Font = Enum.Font.GothamBlack
keyTitle.TextSize = 14
keyTitle.ZIndex = 21
keyTitle.Parent = keyGate

local keyDetectorLabel = Instance.new("TextLabel")
keyDetectorLabel.Size = UDim2.new(1, -24, 0, 20)
keyDetectorLabel.Position = UDim2.fromOffset(12, 36)
keyDetectorLabel.BackgroundColor3 = THEME.ControlBg
keyDetectorLabel.Text = "Key Detector: Waiting for key..."
keyDetectorLabel.TextColor3 = THEME.TextMuted
keyDetectorLabel.Font = Enum.Font.GothamSemibold
keyDetectorLabel.TextSize = 10
keyDetectorLabel.ZIndex = 21
keyDetectorLabel.Parent = keyGate

local keyDetectorCorner = Instance.new("UICorner")
keyDetectorCorner.CornerRadius = UDim.new(0, 4)
keyDetectorCorner.Parent = keyDetectorLabel

local keyInput = Instance.new("TextBox")
keyInput.Name = "KeyInput"
keyInput.Size = UDim2.new(1, -24, 0, 36)
keyInput.Position = UDim2.fromOffset(12, 64)
keyInput.BackgroundColor3 = THEME.ControlBg
keyInput.TextColor3 = THEME.TextPrimary
keyInput.PlaceholderText = "Enter license key..."
keyInput.PlaceholderColor3 = THEME.TextMuted
keyInput.ClearTextOnFocus = false
keyInput.Font = Enum.Font.GothamSemibold
keyInput.TextSize = 12
keyInput.Text = ""
keyInput.ZIndex = 21
keyInput.Parent = keyGate

local keyInputCorner = Instance.new("UICorner")
keyInputCorner.CornerRadius = UDim.new(0, 6)
keyInputCorner.Parent = keyInput

local keySubmitBtn = Instance.new("TextButton")
keySubmitBtn.Name = "UnlockButton"
keySubmitBtn.Size = UDim2.new(1, -24, 0, 36)
keySubmitBtn.Position = UDim2.fromOffset(12, 108)
keySubmitBtn.BackgroundColor3 = THEME.ToggleOn
keySubmitBtn.TextColor3 = THEME.AccentGold
keySubmitBtn.Font = Enum.Font.GothamBold
keySubmitBtn.TextSize = 13
keySubmitBtn.Text = "Unlock & Lock Device"
keySubmitBtn.ZIndex = 21
keySubmitBtn.Parent = keyGate

local keySubmitCorner = Instance.new("UICorner")
keySubmitCorner.CornerRadius = UDim.new(0, 6)
keySubmitCorner.Parent = keySubmitBtn

local keyStatus = Instance.new("TextLabel")
keyStatus.Size = UDim2.new(1, -24, 0, 52)
keyStatus.Position = UDim2.fromOffset(12, 150)
keyStatus.BackgroundTransparency = 1
keyStatus.TextColor3 = THEME.TextMuted
keyStatus.TextWrapped = true
keyStatus.Font = Enum.Font.Gotham
keyStatus.TextSize = 11
keyStatus.Text = "Single-device lock active. First device claims the key."
keyStatus.ZIndex = 21
keyStatus.Parent = keyGate

-- Purchase Key screen (shown when another device tries to use a claimed key)
local purchaseScreen = Instance.new("Frame")
purchaseScreen.Name = "PurchaseKeyScreen"
purchaseScreen.Size = PURCHASE_BOX_SIZE
purchaseScreen.AnchorPoint = Vector2.new(0.5, 0.5)
purchaseScreen.Position = UDim2.fromScale(0.5, 0.5)
purchaseScreen.BackgroundColor3 = THEME.PanelBg
purchaseScreen.BorderSizePixel = 0
purchaseScreen.ZIndex = 30
purchaseScreen.Visible = false
purchaseScreen.Parent = screenGui

local purchaseCorner = Instance.new("UICorner")
purchaseCorner.CornerRadius = UDim.new(0, 8)
purchaseCorner.Parent = purchaseScreen

local purchaseStroke = Instance.new("UIStroke")
purchaseStroke.Color = THEME.ErrorText
purchaseStroke.Thickness = 1.5
purchaseStroke.Parent = purchaseScreen

local purchaseTitle = Instance.new("TextLabel")
purchaseTitle.Size = UDim2.new(1, -24, 0, 32)
purchaseTitle.Position = UDim2.fromOffset(12, 14)
purchaseTitle.BackgroundTransparency = 1
purchaseTitle.Text = "PURCHASE A KEY"
purchaseTitle.TextColor3 = THEME.AccentGold
purchaseTitle.Font = Enum.Font.GothamBlack
purchaseTitle.TextSize = 17
purchaseTitle.ZIndex = 31
purchaseTitle.Parent = purchaseScreen

local purchaseBody = Instance.new("TextLabel")
purchaseBody.Size = UDim2.new(1, -28, 0, 76)
purchaseBody.Position = UDim2.fromOffset(14, 54)
purchaseBody.BackgroundTransparency = 1
purchaseBody.Text = SERVER_LOCK.PurchasePromptText
purchaseBody.TextColor3 = THEME.TextPrimary
purchaseBody.TextWrapped = true
purchaseBody.Font = Enum.Font.GothamSemibold
purchaseBody.TextSize = 12
purchaseBody.ZIndex = 31
purchaseBody.Parent = purchaseScreen

local purchaseBackBtn = Instance.new("TextButton")
purchaseBackBtn.Name = "BackToKeyGateButton"
purchaseBackBtn.Size = UDim2.new(1, -28, 0, 36)
purchaseBackBtn.Position = UDim2.fromOffset(14, 152)
purchaseBackBtn.BackgroundColor3 = THEME.UnloadBg
purchaseBackBtn.TextColor3 = THEME.TextPrimary
purchaseBackBtn.Font = Enum.Font.GothamBold
purchaseBackBtn.TextSize = 12
purchaseBackBtn.Text = "Back to Key Gate"
purchaseBackBtn.ZIndex = 31
purchaseBackBtn.Parent = purchaseScreen

local purchaseBackCorner = Instance.new("UICorner")
purchaseBackCorner.CornerRadius = UDim.new(0, 6)
purchaseBackCorner.Parent = purchaseBackBtn

-- Main expanded GUI
local panel = Instance.new("Frame")
panel.Name = "TitanXPanel"
panel.Size = EXPANDED_SIZE
panel.Position = INITIAL_POS
panel.BackgroundColor3 = THEME.PanelBg
panel.BorderSizePixel = 0
panel.ZIndex = 10
panel.Visible = false
panel.Parent = screenGui

local panelGradient = Instance.new("UIGradient")
panelGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, THEME.PanelBg),
	ColorSequenceKeypoint.new(1, THEME.PanelBgBottom),
})
panelGradient.Rotation = 90
panelGradient.Parent = panel

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = THEME.PanelStroke
panelStroke.Thickness = 1.25
panelStroke.Transparency = 0.1
panelStroke.Parent = panel

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, -12, 0, 36)
topBar.Position = UDim2.fromOffset(6, 6)
topBar.BackgroundColor3 = THEME.HeaderBg
topBar.BorderSizePixel = 0
topBar.Parent = panel

local topBarCorner = Instance.new("UICorner")
topBarCorner.CornerRadius = UDim.new(0, 6)
topBarCorner.Parent = topBar

local topBarAccent = Instance.new("Frame")
topBarAccent.Name = "GoldAccentBar"
topBarAccent.Size = UDim2.new(1, 0, 0, 2)
topBarAccent.Position = UDim2.fromOffset(0, 0)
topBarAccent.BackgroundColor3 = THEME.AccentGold
topBarAccent.BorderSizePixel = 0
topBarAccent.Parent = topBar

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
header.TextColor3 = THEME.AccentGold
header.TextXAlignment = Enum.TextXAlignment.Left
header.Font = Enum.Font.GothamBlack
header.TextSize = 15
header.Parent = dragHandle

local keyBadge = Instance.new("TextLabel")
keyBadge.Size = UDim2.fromOffset(68, 20)
keyBadge.Position = UDim2.new(1, -72, 0.5, -10)
keyBadge.BackgroundColor3 = THEME.ControlBg
keyBadge.Text = "[P] MENU"
keyBadge.TextColor3 = THEME.AccentGold
keyBadge.Font = Enum.Font.GothamBold
keyBadge.TextSize = 10
keyBadge.Parent = dragHandle

local keyBadgeCorner = Instance.new("UICorner")
keyBadgeCorner.CornerRadius = UDim.new(0, 4)
keyBadgeCorner.Parent = keyBadge

local keyBadgeStroke = Instance.new("UIStroke")
keyBadgeStroke.Color = THEME.PanelStroke
keyBadgeStroke.Thickness = 1
keyBadgeStroke.Transparency = 0.45
keyBadgeStroke.Parent = keyBadge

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
minimizeBtn.TextColor3 = THEME.AccentGold
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 15
minimizeBtn.Text = "-"
minimizeBtn.Parent = topBar

local minimizeCorner = Instance.new("UICorner")
minimizeCorner.CornerRadius = UDim.new(0, 5)
minimizeCorner.Parent = minimizeBtn

-- Left sidebar + right content area
local sidebar = Instance.new("Frame")
sidebar.Name = "Sidebar"
sidebar.Size = UDim2.new(0, SIDEBAR_WIDTH, 1, -54)
sidebar.Position = UDim2.fromOffset(8, 48)
sidebar.BackgroundColor3 = THEME.SidebarBg
sidebar.BorderSizePixel = 0
sidebar.Parent = panel
registerBodyElement(sidebar)

local sidebarCorner = Instance.new("UICorner")
sidebarCorner.CornerRadius = UDim.new(0, 6)
sidebarCorner.Parent = sidebar

local sidebarStroke = Instance.new("UIStroke")
sidebarStroke.Color = THEME.PanelStroke
sidebarStroke.Thickness = 1
sidebarStroke.Transparency = 0.65
sidebarStroke.Parent = sidebar

local contentArea = Instance.new("Frame")
contentArea.Name = "ContentArea"
contentArea.Size = UDim2.new(1, -(SIDEBAR_WIDTH + 22), 1, -54)
contentArea.Position = UDim2.fromOffset(SIDEBAR_WIDTH + 14, 48)
contentArea.BackgroundTransparency = 1
contentArea.Parent = panel
registerBodyElement(contentArea)

local sections: { [string]: Frame } = {}
local navButtons: { [string]: TextButton } = {}
local activeSectionName = "Visuals"

local function createSection(name: string): Frame
	local frame = Instance.new("Frame")
	frame.Name = name .. "Section"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = contentArea
	sections[name] = frame
	return frame
end

local visualsSection = createSection("Visuals")
local movementSection = createSection("Movement")
local limbsSection = createSection("Limbs")
local configSection = createSection("Config")

local function selectSection(name: string)
	activeSectionName = name
	for secName, frame in pairs(sections) do
		frame.Visible = (secName == name)
	end
	for btnName, btn in pairs(navButtons) do
		local selected = (btnName == name)
		btn.BackgroundColor3 = selected and THEME.ToggleOn or THEME.ControlBg
		btn.TextColor3 = selected and THEME.AccentGold or THEME.TextMuted
		local stroke = btn:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = selected and THEME.AccentGold or THEME.PanelStroke
			stroke.Transparency = selected and 0.25 or 0.75
		end
	end
end

for idx, secName in ipairs({ "Visuals", "Movement", "Limbs", "Config" }) do
	local navBtn = Instance.new("TextButton")
	navBtn.Name = secName .. "Nav"
	navBtn.Size = UDim2.new(1, -12, 0, 36)
	navBtn.Position = UDim2.fromOffset(6, 8 + (idx - 1) * 44)
	navBtn.BackgroundColor3 = THEME.ControlBg
	navBtn.TextColor3 = THEME.TextMuted
	navBtn.Font = Enum.Font.GothamBold
	navBtn.TextSize = 12
	navBtn.Text = secName
	navBtn.Parent = sidebar

	local navCorner = Instance.new("UICorner")
	navCorner.CornerRadius = UDim.new(0, 6)
	navCorner.Parent = navBtn

	local navStroke = Instance.new("UIStroke")
	navStroke.Thickness = 1
	navStroke.Parent = navBtn

	navButtons[secName] = navBtn
	trackConnection(navBtn.MouseButton1Click:Connect(function()
		if not isUnloaded and isUnlocked then
			selectSection(secName)
		end
	end))
end

local function createToggle(
	parent: GuiObject,
	labelText: string,
	yPos: number,
	getState: () -> boolean,
	onToggle: (boolean) -> (),
	syncBucket: { () -> () }?
)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 36)
	btn.Position = UDim2.fromOffset(0, yPos)
	btn.Font = Enum.Font.GothamSemibold
	btn.TextSize = 12
	btn.Parent = parent

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent = btn

	local btnStroke = Instance.new("UIStroke")
	btnStroke.Thickness = 1
	btnStroke.Parent = btn

	local function refreshVisual()
		local enabled = getState()
		btn.Text = string.format("%s  •  %s", labelText, enabled and "ON" or "OFF")
		btn.BackgroundColor3 = enabled and THEME.ToggleOn or THEME.ToggleOff
		btn.TextColor3 = enabled and THEME.AccentGold or THEME.TextMuted
		btnStroke.Color = enabled and THEME.AccentGold or THEME.PanelStroke
		btnStroke.Transparency = enabled and 0.25 or 0.7
	end

	refreshVisual()
	table.insert(toggleSyncCallbacks, refreshVisual)
	if syncBucket then
		table.insert(syncBucket, refreshVisual)
	end

	trackConnection(btn.MouseButton1Click:Connect(function()
		if isUnloaded or not isUnlocked then
			return
		end
		local nextState = not getState()
		onToggle(nextState)
		refreshVisual()
	end))
end

local function createStepper(
	parent: GuiObject,
	name: string,
	yPos: number,
	step: number,
	formatText: (number) -> string,
	getVal: () -> number,
	setVal: (number) -> (),
	syncBucket: { () -> () }?
)
	local row = Instance.new("Frame")
	row.Name = name
	row.Size = UDim2.new(1, 0, 0, 38)
	row.Position = UDim2.fromOffset(0, yPos)
	row.BackgroundColor3 = THEME.ControlBg
	row.BorderSizePixel = 0
	row.Parent = parent

	local rowCorner = Instance.new("UICorner")
	rowCorner.CornerRadius = UDim.new(0, 6)
	rowCorner.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Name = "Down"
	minusBtn.Size = UDim2.fromOffset(36, 28)
	minusBtn.Position = UDim2.fromOffset(5, 5)
	minusBtn.BackgroundColor3 = THEME.StepBtnBg
	minusBtn.TextColor3 = THEME.AccentGold
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 15
	minusBtn.Text = "-"
	minusBtn.Parent = row

	local minusCorner = Instance.new("UICorner")
	minusCorner.CornerRadius = UDim.new(0, 5)
	minusCorner.Parent = minusBtn

	local label = Instance.new("TextLabel")
	label.Name = "Value"
	label.Size = UDim2.new(1, -90, 1, 0)
	label.Position = UDim2.fromOffset(45, 0)
	label.BackgroundTransparency = 1
	label.TextColor3 = THEME.TextPrimary
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 11
	label.Text = formatText(getVal())
	label.Parent = row

	local plusBtn = Instance.new("TextButton")
	plusBtn.Name = "Up"
	plusBtn.Size = UDim2.fromOffset(36, 28)
	plusBtn.Position = UDim2.new(1, -41, 0, 5)
	plusBtn.BackgroundColor3 = THEME.StepBtnBg
	plusBtn.TextColor3 = THEME.AccentGold
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 15
	plusBtn.Text = "+"
	plusBtn.Parent = row

	local plusCorner = Instance.new("UICorner")
	plusCorner.CornerRadius = UDim.new(0, 5)
	plusCorner.Parent = plusBtn

	local function refresh()
		label.Text = formatText(getVal())
	end
	if syncBucket then
		table.insert(syncBucket, refresh)
	end

	trackConnection(minusBtn.MouseButton1Click:Connect(function()
		if not isUnloaded and isUnlocked then
			setVal(getVal() - step)
			refresh()
		end
	end))
	trackConnection(plusBtn.MouseButton1Click:Connect(function()
		if not isUnloaded and isUnlocked then
			setVal(getVal() + step)
			refresh()
		end
	end))
end

local function syncAllTogglesUI()
	for _, syncFn in ipairs(toggleSyncCallbacks) do
		syncFn()
	end
	for _, syncFn in ipairs(limbSyncCallbacks) do
		syncFn()
	end
	for _, syncFn in ipairs(settingsSyncCallbacks) do
		syncFn()
	end
end

-- Visuals section
createToggle(visualsSection, "Tracers", 0, function() return config.TracersEnabled end, function(v) config.TracersEnabled = v end, nil)
createToggle(visualsSection, "FOV Circle", 44, function() return config.FovCircleEnabled end, function(v) config.FovCircleEnabled = v end, nil)
createToggle(visualsSection, "TitanX Aim", 88, function() return config.SmoothFollowEnabled end, function(v) config.SmoothFollowEnabled = v end, nil)
createToggle(visualsSection, "Velocity Lead", 132, function() return config.VelocityLeadEnabled end, function(v) config.VelocityLeadEnabled = v end, nil)
createToggle(visualsSection, "Alt Delete", 176, function() return config.AltDeleteEnabled end, function(v) config.AltDeleteEnabled = v end, nil)

-- Movement section
createToggle(movementSection, "Noclip", 0, function() return config.NoclipEnabled end, function(v)
	config.NoclipEnabled = v
	if v then
		rebuildNoclipCache(player.Character)
	else
		restoreCharacterCollisions()
	end
end, nil)

local speedRow = Instance.new("Frame")
speedRow.Name = "WalkSpeedControl"
speedRow.Size = UDim2.new(1, 0, 0, 40)
speedRow.Position = UDim2.fromOffset(0, 44)
speedRow.BackgroundColor3 = THEME.ControlBg
speedRow.BorderSizePixel = 0
speedRow.Parent = movementSection

local speedRowCorner = Instance.new("UICorner")
speedRowCorner.CornerRadius = UDim.new(0, 6)
speedRowCorner.Parent = speedRow

local speedMinusBtn = Instance.new("TextButton")
speedMinusBtn.Name = "SpeedDown"
speedMinusBtn.Size = UDim2.fromOffset(38, 30)
speedMinusBtn.Position = UDim2.fromOffset(5, 5)
speedMinusBtn.BackgroundColor3 = THEME.StepBtnBg
speedMinusBtn.TextColor3 = THEME.AccentGold
speedMinusBtn.Font = Enum.Font.GothamBold
speedMinusBtn.TextSize = 16
speedMinusBtn.Text = "-"
speedMinusBtn.Parent = speedRow

local speedMinusCorner = Instance.new("UICorner")
speedMinusCorner.CornerRadius = UDim.new(0, 5)
speedMinusBtn.Parent = speedRow

local speedLabel = Instance.new("TextLabel")
speedLabel.Name = "SpeedValue"
speedLabel.Size = UDim2.new(1, -94, 1, 0)
speedLabel.Position = UDim2.fromOffset(47, 0)
speedLabel.BackgroundTransparency = 1
speedLabel.TextColor3 = THEME.TextPrimary
speedLabel.Font = Enum.Font.GothamSemibold
speedLabel.TextSize = 12
speedLabel.Text = string.format("WalkSpeed: %d", config.WalkSpeed)
speedLabel.Parent = speedRow

local speedPlusBtn = Instance.new("TextButton")
speedPlusBtn.Name = "SpeedUp"
speedPlusBtn.Size = UDim2.fromOffset(38, 30)
speedPlusBtn.Position = UDim2.new(1, -43, 0, 5)
speedPlusBtn.BackgroundColor3 = THEME.StepBtnBg
speedPlusBtn.TextColor3 = THEME.AccentGold
speedPlusBtn.Font = Enum.Font.GothamBold
speedPlusBtn.TextSize = 16
speedPlusBtn.Text = "+"
speedPlusBtn.Parent = speedRow

local speedPlusCorner = Instance.new("UICorner")
speedPlusCorner.CornerRadius = UDim.new(0, 5)
speedPlusBtn.Parent = speedRow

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
smoothRow.Name = "TitanXAimControl"
smoothRow.Size = UDim2.new(1, 0, 0, 40)
smoothRow.Position = UDim2.fromOffset(0, 92)
smoothRow.BackgroundColor3 = THEME.ControlBg
smoothRow.BorderSizePixel = 0
smoothRow.Parent = movementSection

local smoothRowCorner = Instance.new("UICorner")
smoothRowCorner.CornerRadius = UDim.new(0, 6)
smoothRowCorner.Parent = smoothRow

local minusBtn = Instance.new("TextButton")
minusBtn.Name = "SmoothDown"
minusBtn.Size = UDim2.fromOffset(38, 30)
minusBtn.Position = UDim2.fromOffset(5, 5)
minusBtn.BackgroundColor3 = THEME.StepBtnBg
minusBtn.TextColor3 = THEME.AccentGold
minusBtn.Font = Enum.Font.GothamBold
minusBtn.TextSize = 16
minusBtn.Text = "-"
minusBtn.Parent = smoothRow

local minusCorner = Instance.new("UICorner")
minusCorner.CornerRadius = UDim.new(0, 5)
minusCorner.Parent = minusBtn

local smoothLabel = Instance.new("TextLabel")
smoothLabel.Name = "SmoothValue"
smoothLabel.Size = UDim2.new(1, -94, 1, 0)
smoothLabel.Position = UDim2.fromOffset(47, 0)
smoothLabel.BackgroundTransparency = 1
smoothLabel.TextColor3 = THEME.TextPrimary
smoothLabel.Font = Enum.Font.GothamSemibold
smoothLabel.TextSize = 12
smoothLabel.Text = string.format("TitanX Aim: %d / %d", config.SmoothSpeed, MAX_SMOOTH)
smoothLabel.Parent = smoothRow

local plusBtn = Instance.new("TextButton")
plusBtn.Name = "SmoothUp"
plusBtn.Size = UDim2.fromOffset(38, 30)
plusBtn.Position = UDim2.new(1, -43, 0, 5)
plusBtn.BackgroundColor3 = THEME.StepBtnBg
plusBtn.TextColor3 = THEME.AccentGold
plusBtn.Font = Enum.Font.GothamBold
plusBtn.TextSize = 16
plusBtn.Text = "+"
plusBtn.Parent = smoothRow

local plusCorner = Instance.new("UICorner")
plusCorner.CornerRadius = UDim.new(0, 5)
plusCorner.Parent = plusBtn

local function setSmoothSpeed(newValue: number)
	local stepped = math.round(newValue / SMOOTH_STEP) * SMOOTH_STEP
	config.SmoothSpeed = math.clamp(stepped, MIN_SMOOTH, MAX_SMOOTH)
	smoothLabel.Text = string.format("TitanX Aim: %d / %d", config.SmoothSpeed, MAX_SMOOTH)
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

-- Limbs section
createToggle(limbsSection, "Limb Mod", 0, function() return config.LimbModEnabled end, function(v)
	config.LimbModEnabled = v
	lastLimbApplyClock = 0
end, nil)

local limbTargetBtn = Instance.new("TextButton")
limbTargetBtn.Name = "LimbTargetButton"
limbTargetBtn.Size = UDim2.new(1, 0, 0, 36)
limbTargetBtn.Position = UDim2.fromOffset(0, 44)
limbTargetBtn.BackgroundColor3 = THEME.ControlBg
limbTargetBtn.TextColor3 = THEME.AccentGold
limbTargetBtn.Font = Enum.Font.GothamSemibold
limbTargetBtn.TextSize = 12
limbTargetBtn.Parent = limbsSection

local limbTargetCorner = Instance.new("UICorner")
limbTargetCorner.CornerRadius = UDim.new(0, 6)
limbTargetCorner.Parent = limbTargetBtn

local limbTargetStroke = Instance.new("UIStroke")
limbTargetStroke.Color = THEME.PanelStroke
limbTargetStroke.Thickness = 1
limbTargetStroke.Transparency = 0.55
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
	parent: GuiObject,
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
	frame.Size = UDim2.new(1, 0, 0, 48)
	frame.Position = UDim2.fromOffset(0, yPos)
	frame.BackgroundColor3 = THEME.ControlBg
	frame.BorderSizePixel = 0
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -18, 0, 18)
	label.Position = UDim2.fromOffset(9, 4)
	label.BackgroundTransparency = 1
	label.TextColor3 = THEME.TextPrimary
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.GothamSemibold
	label.TextSize = 11
	label.Parent = frame

	local track = Instance.new("TextButton")
	track.Name = "Track"
	track.Size = UDim2.new(1, -18, 0, 13)
	track.Position = UDim2.fromOffset(9, 27)
	track.BackgroundColor3 = THEME.StepBtnBg
	track.Text = ""
	track.AutoButtonColor = false
	track.Parent = frame

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 6)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = THEME.AccentGold
	fill.BorderSizePixel = 0
	fill.Parent = track

	local fillGradient = Instance.new("UIGradient")
	fillGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, THEME.AccentPurple),
		ColorSequenceKeypoint.new(1, THEME.AccentGold),
	})
	fillGradient.Parent = fill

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

createSlider(limbsSection, "LimbSizeSlider", 88, MIN_LIMB_SIZE, MAX_LIMB_SIZE, 0.5, function(v)
	return string.format("Limb Size: %.1f", v)
end, function()
	return config.LimbSize
end, function(v)
	config.LimbSize = v
end)

createSlider(limbsSection, "LimbTransparencySlider", 144, MIN_LIMB_TRANSPARENCY, MAX_LIMB_TRANSPARENCY, 0.05, function(v)
	return string.format("Limb Transparency: %.2f", v)
end, function()
	return config.LimbTransparency
end, function(v)
	config.LimbTransparency = v
end)

createToggle(limbsSection, "Limb CanTouch", 200, function() return config.LimbCanTouch end, function(v)
	config.LimbCanTouch = v
	lastLimbApplyClock = 0
end, nil)

createToggle(limbsSection, "Limb CanCollide", 244, function() return config.LimbCanCollide end, function(v)
	config.LimbCanCollide = v
	lastLimbApplyClock = 0
end, nil)

-- Config section (TitanX Settings + Console Server + Save + Reset + Unload)
local function setFovRadius(radius: number)
	config.RadiusPixels = math.clamp(radius, MIN_FOV_RADIUS, MAX_FOV_RADIUS)
	fovRing.Size = UDim2.fromOffset(config.RadiusPixels * 2, config.RadiusPixels * 2)
end

local function setProjectileSpeed(speed: number)
	config.ProjectileSpeed = math.clamp(speed, MIN_PROJ_SPEED, MAX_PROJ_SPEED)
end

createStepper(configSection, "FovRadiusSetting", 0, FOV_RADIUS_STEP, function(v)
	return string.format("FOV Radius: %d px", v)
end, function()
	return config.RadiusPixels
end, setFovRadius, settingsSyncCallbacks)

createStepper(configSection, "ProjSpeedSetting", 44, PROJ_SPEED_STEP, function(v)
	return string.format("Proj Speed: %d", v)
end, function()
	return config.ProjectileSpeed
end, setProjectileSpeed, settingsSyncCallbacks)

local consoleServerBtn = Instance.new("TextButton")
consoleServerBtn.Name = "JoinConsoleServerButton"
consoleServerBtn.Size = UDim2.new(1, 0, 0, 38)
consoleServerBtn.Position = UDim2.fromOffset(0, 92)
consoleServerBtn.BackgroundColor3 = THEME.ToggleOn
consoleServerBtn.TextColor3 = THEME.AccentGold
consoleServerBtn.Font = Enum.Font.GothamBold
consoleServerBtn.TextSize = 12
consoleServerBtn.Text = "Join Console Server"
consoleServerBtn.Parent = configSection

local consoleCorner = Instance.new("UICorner")
consoleCorner.CornerRadius = UDim.new(0, 6)
consoleCorner.Parent = consoleServerBtn

local consoleStroke = Instance.new("UIStroke")
consoleStroke.Color = THEME.PanelStroke
consoleStroke.Thickness = 1
consoleStroke.Transparency = 0.45
consoleStroke.Parent = consoleServerBtn

local saveSettingsBtn = Instance.new("TextButton")
saveSettingsBtn.Name = "SaveSettingsButton"
saveSettingsBtn.Size = UDim2.new(0.5, -4, 0, 38)
saveSettingsBtn.Position = UDim2.fromOffset(0, 138)
saveSettingsBtn.BackgroundColor3 = THEME.SaveBg
saveSettingsBtn.TextColor3 = THEME.TextPrimary
saveSettingsBtn.Font = Enum.Font.GothamBold
saveSettingsBtn.TextSize = 12
saveSettingsBtn.Text = "Save Settings"
saveSettingsBtn.Parent = configSection

local saveCorner = Instance.new("UICorner")
saveCorner.CornerRadius = UDim.new(0, 6)
saveCorner.Parent = saveSettingsBtn

local resetDefaultsBtn = Instance.new("TextButton")
resetDefaultsBtn.Name = "ResetDefaultsButton"
resetDefaultsBtn.Size = UDim2.new(0.5, -4, 0, 38)
resetDefaultsBtn.Position = UDim2.new(0.5, 4, 0, 138)
resetDefaultsBtn.BackgroundColor3 = THEME.StepBtnBg
resetDefaultsBtn.TextColor3 = THEME.AccentGold
resetDefaultsBtn.Font = Enum.Font.GothamBold
resetDefaultsBtn.TextSize = 12
resetDefaultsBtn.Text = "Reset Defaults"
resetDefaultsBtn.Parent = configSection

local resetCorner = Instance.new("UICorner")
resetCorner.CornerRadius = UDim.new(0, 6)
resetCorner.Parent = resetDefaultsBtn

local reLockBtn = Instance.new("TextButton")
reLockBtn.Name = "ReLockKeyGateButton"
reLockBtn.Size = UDim2.new(0.5, -4, 0, 38)
reLockBtn.Position = UDim2.fromOffset(0, 184)
reLockBtn.BackgroundColor3 = THEME.ControlBg
reLockBtn.TextColor3 = THEME.AccentGold
reLockBtn.Font = Enum.Font.GothamBold
reLockBtn.TextSize = 12
reLockBtn.Text = "Reset Key Gate"
reLockBtn.Parent = configSection

local reLockCorner = Instance.new("UICorner")
reLockCorner.CornerRadius = UDim.new(0, 6)
reLockCorner.Parent = reLockBtn

local unloadBtn = Instance.new("TextButton")
unloadBtn.Name = "UnloadButton"
unloadBtn.Size = UDim2.new(0.5, -4, 0, 38)
unloadBtn.Position = UDim2.new(0.5, 4, 0, 184)
unloadBtn.BackgroundColor3 = THEME.UnloadBg
unloadBtn.TextColor3 = THEME.TextPrimary
unloadBtn.Font = Enum.Font.GothamBold
unloadBtn.TextSize = 12
unloadBtn.Text = "Unload"
unloadBtn.Parent = configSection

local unloadCorner = Instance.new("UICorner")
unloadCorner.CornerRadius = UDim.new(0, 6)
unloadCorner.Parent = unloadBtn

local function joinConsoleServer()
	if isUnloaded or not isUnlocked or isJoiningConsoleServer then
		return
	end
	isJoiningConsoleServer = true
	consoleServerBtn.Text = "Searching Console Servers..."

	task.spawn(function()
		local cursor: string? = nil
		local chosenJobId: string? = nil
		local matchedConsole = false
		local anyFetchOk = false

		for _ = 1, CONSOLE_SERVER_CONFIG.MaxPages do
			if isUnloaded then
				break
			end
			local ok, servers, nextCursor = fetchPublicServers(game.PlaceId, cursor)
			if ok and servers then
				anyFetchOk = true
				local candidate, isConsole = pickConsoleServerCandidate(servers)
				if candidate then
					chosenJobId = candidate
					matchedConsole = isConsole
					if isConsole then
						break
					end
				end
				if not nextCursor then
					break
				end
				cursor = nextCursor
			else
				break
			end
		end

		if isUnloaded then
			return
		end

		if chosenJobId and (matchedConsole or CONSOLE_SERVER_CONFIG.FallbackAnyOpenServer) then
			consoleServerBtn.Text = matchedConsole and "Teleporting (Console)..." or "Teleporting (Open)..."
			local tpOk = pcall(function()
				TeleportService:TeleportToPlaceInstance(game.PlaceId, chosenJobId, player)
			end)
			if not tpOk then
				consoleServerBtn.Text = "Teleport Failed"
			end
		elseif not anyFetchOk then
			consoleServerBtn.Text = "HTTP Blocked / No Servers"
		else
			consoleServerBtn.Text = "No Matching Server Found"
		end

		task.delay(2.0, function()
			if not isUnloaded and consoleServerBtn.Parent then
				consoleServerBtn.Text = "Join Console Server"
			end
			isJoiningConsoleServer = false
		end)
	end)
end

trackConnection(consoleServerBtn.MouseButton1Click:Connect(joinConsoleServer))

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
		SingleDeviceOnly = SERVER_LOCK.SingleDeviceOnly,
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
	local remote = ReplicatedStorage:FindFirstChild(SERVER_LOCK.RemoteName) or settingsRemote
	if remote and remote:IsA("RemoteFunction") then
		local ok, result = pcall(function()
			return remote:InvokeServer("Save", snapshot)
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

local function resetDefaults()
	if isUnloaded or not isUnlocked then
		return
	end
	config.TracersEnabled = true
	config.FovCircleEnabled = true
	config.SmoothFollowEnabled = false
	config.VelocityLeadEnabled = true
	config.NoclipEnabled = false
	config.AltDeleteEnabled = true
	config.LimbModEnabled = false
	config.LimbTarget = "Head"
	config.LimbSize = 4.0
	config.LimbTransparency = 0.75
	config.LimbCanTouch = false
	config.LimbCanCollide = false
	config.ProjectileSpeed = 400
	config.WalkSpeed = DEFAULT_WALKSPEED
	config.RadiusPixels = 140
	config.SmoothSpeed = 15

	SERVER_LOCK.SingleDeviceOnly = true

	restoreCharacterCollisions()
	fovRing.Size = UDim2.fromOffset(config.RadiusPixels * 2, config.RadiusPixels * 2)
	setWalkSpeed(config.WalkSpeed)
	syncAllTogglesUI()
end

local function unloadGui()
	if isUnloaded then
		return
	end
	isUnloaded = true
	activeSlider = nil
	dragging = false

	clearSpeedLockConnections()
	for _, conn in ipairs(aimLockConnections) do
		conn:Disconnect()
	end
	table.clear(aimLockConnections)

	restoreCharacterCollisions()
	restoreHiddenParts()
	restoreModifiedLimbs()

	for _, conn in ipairs(connections) do
		conn:Disconnect()
	end
	table.clear(connections)

	for plr, line in pairs(tracerLines) do
		if line then
			line:Destroy()
		end
		tracerLines[plr] = nil
	end

	if screenGui then
		screenGui:Destroy()
	end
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

	config.TracersEnabled = savedSettingsPreset.TracersEnabled == true
	config.FovCircleEnabled = savedSettingsPreset.FovCircleEnabled == true
	config.SmoothFollowEnabled = savedSettingsPreset.SmoothFollowEnabled == true
	config.VelocityLeadEnabled = savedSettingsPreset.VelocityLeadEnabled == true
	config.NoclipEnabled = savedSettingsPreset.NoclipEnabled == true
	config.AltDeleteEnabled = savedSettingsPreset.AltDeleteEnabled == true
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
	if type(savedSettingsPreset.ProjectileSpeed) == "number" then
		setProjectileSpeed(savedSettingsPreset.ProjectileSpeed)
	end
	if type(savedSettingsPreset.RadiusPixels) == "number" then
		setFovRadius(savedSettingsPreset.RadiusPixels)
	end
	if type(savedSettingsPreset.WalkSpeed) == "number" then
		config.WalkSpeed = math.clamp(savedSettingsPreset.WalkSpeed, MIN_WALKSPEED, MAX_WALKSPEED)
	end
	if type(savedSettingsPreset.SmoothSpeed) == "number" then
		config.SmoothSpeed = math.clamp(savedSettingsPreset.SmoothSpeed, MIN_SMOOTH, MAX_SMOOTH)
	end
	SERVER_LOCK.SingleDeviceOnly = true
	config.Minimized = savedSettingsPreset.Minimized == true

	if type(savedSettingsPreset.PanelX) == "number" and type(savedSettingsPreset.PanelY) == "number" then
		config.PanelX = savedSettingsPreset.PanelX
		config.PanelY = savedSettingsPreset.PanelY
		panel.Position = UDim2.fromOffset(config.PanelX, config.PanelY)
	end

	setWalkSpeed(config.WalkSpeed)
	applyMinimizedState(config.Minimized)
	syncAllTogglesUI()
end

local function showPurchaseKeyScreen(reasonText: string?)
	isUnlocked = false
	isPurchaseBlocked = true
	panel.Visible = false
	keyGate.Visible = false
	purchaseBody.Text = reasonText or SERVER_LOCK.PurchasePromptText
	purchaseScreen.Visible = true
end

local function refreshKeyDetectorUI()
	detectToken += 1
	local currentToken = detectToken
	local textSnapshot = keyInput.Text

	task.spawn(function()
		local state, labelText = detectKeyState(textSnapshot)
		if currentToken ~= detectToken or isUnloaded then
			return
		end
		keyDetectorLabel.Text = labelText
		if state == "used_other" or state == "invalid" then
			keyDetectorLabel.TextColor3 = THEME.ErrorText
		elseif state == "owned" or state == "unused" then
			keyDetectorLabel.TextColor3 = THEME.ValidText
		else
			keyDetectorLabel.TextColor3 = THEME.TextMuted
		end

		if state == "used_other" and SERVER_LOCK.SingleDeviceOnly then
			showPurchaseKeyScreen(SERVER_LOCK.PurchasePromptText)
		end
	end)
end

local function unlockPanel()
	isUnlocked = true
	isPurchaseBlocked = false
	purchaseScreen.Visible = false
	keyGate.Visible = false
	panel.Visible = true
	selectSection(activeSectionName)
	applySavedSettingsIfAny()
end

local function handleUnlockAttempt()
	if isUnloaded then
		return
	end
	local ok, message, usedByOtherDevice = verifyOrClaimKey(keyInput.Text, true)
	refreshKeyDetectorUI()

	if usedByOtherDevice then
		showPurchaseKeyScreen(SERVER_LOCK.PurchasePromptText)
		return
	end

	if not ok then
		keyStatus.TextColor3 = THEME.ErrorText
		keyStatus.Text = message
		return
	end

	keyStatus.TextColor3 = THEME.AccentGold
	keyStatus.Text = message
	unlockPanel()
end

trackConnection(purchaseBackBtn.MouseButton1Click:Connect(function()
	if isUnloaded then
		return
	end
	isPurchaseBlocked = false
	purchaseScreen.Visible = false
	keyGate.Visible = true
	keyInput.Text = ""
	keyDetectorLabel.TextColor3 = THEME.ErrorText
	keyDetectorLabel.Text = "Key Detector: Previous key USED (locked)."
	keyStatus.TextColor3 = THEME.ErrorText
	keyStatus.Text = "Purchase a key to unlock TITANX."
end))

trackConnection(keyInput:GetPropertyChangedSignal("Text"):Connect(refreshKeyDetectorUI))
trackConnection(keySubmitBtn.MouseButton1Click:Connect(handleUnlockAttempt))
trackConnection(keyInput.FocusLost:Connect(function(enterPressed: boolean)
	refreshKeyDetectorUI()
	if enterPressed then
		handleUnlockAttempt()
	end
end))

trackConnection(minimizeBtn.MouseButton1Click:Connect(function()
	if not isUnloaded and isUnlocked then
		applyMinimizedState(not config.Minimized)
	end
end))

trackConnection(saveSettingsBtn.MouseButton1Click:Connect(saveCurrentSettings))
trackConnection(resetDefaultsBtn.MouseButton1Click:Connect(resetDefaults))
trackConnection(reLockBtn.MouseButton1Click:Connect(function()
	if isUnloaded then
		return
	end
	isUnlocked = false
	isPurchaseBlocked = false
	panel.Visible = false
	purchaseScreen.Visible = false
	keyGate.Visible = true
	keyInput.Text = ""
	keyStatus.TextColor3 = THEME.TextMuted
	keyStatus.Text = "Key gate reset. Enter your key to verify."
	refreshKeyDetectorUI()
end))
trackConnection(unloadBtn.MouseButton1Click:Connect(unloadGui))

trackConnection(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if isUnloaded or gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.P and isUnlocked and not isPurchaseBlocked then
		panel.Visible = not panel.Visible
	elseif input.KeyCode == Enum.KeyCode.Delete and UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt) then
		deleteAimedWallLocally()
	end
end))

trackConnection(player.CharacterAdded:Connect(function(character: Model)
	attachSpeedLock(character)
	if config.NoclipEnabled then
		rebuildNoclipCache(character)
	end
end))

if player.Character then
	attachSpeedLock(player.Character)
	if config.NoclipEnabled then
		rebuildNoclipCache(player.Character)
	end
end

trackConnection(RunService.RenderStepped:Connect(function(dt: number)
	if isUnloaded then
		return
	end
	fovRing.Visible = isUnlocked and not isPurchaseBlocked and config.FovCircleEnabled
	stepCharacterNoclip()
	stepTitanXAim(dt)

	local now = os.clock()
	if now - lastLimbApplyClock >= LIMB_APPLY_INTERVAL then
		lastLimbApplyClock = now
		stepLimbModifications()
	end
end))

selectSection(activeSectionName)
panel.Visible = false
purchaseScreen.Visible = false
keyGate.Visible = true
refreshKeyDetectorUI()
