local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")

local KEY_STORE = DataStoreService:GetDataStore("TitanXDeviceKeyLocks_v1")
local REQUIRED_KEY = "TitanX2025x2026"

local remote = ReplicatedStorage:FindFirstChild("TitanXSettings")
if not remote then
	remote = Instance.new("RemoteFunction")
	remote.Name = "TitanXSettings"
	remote.Parent = ReplicatedStorage
end

local function normalizeDeviceId(raw: any): string?
	if type(raw) ~= "string" then
		return nil
	end
	local trimmed = string.match(raw, "^%s*(.-)%s*$")
	if not trimmed or #trimmed < 6 then
		return nil
	end
	return trimmed
end

(remote :: RemoteFunction).OnServerInvoke = function(plr: Player, action: any, key: any, deviceId: any)
	if type(action) ~= "string" or type(key) ~= "string" then
		return { allowed = false, used = false, reason = "Invalid request." }
	end
	if key ~= REQUIRED_KEY then
		return { allowed = false, used = false, reason = "Invalid key." }
	end

	local devId = normalizeDeviceId(deviceId)
	if not devId then
		return { allowed = false, used = false, reason = "Missing device ID." }
	end

	if action == "CheckKey" then
		local existing: any = nil
		pcall(function()
			existing = KEY_STORE:GetAsync(key)
		end)
		if type(existing) == "table" and type(existing.ownerDeviceId) == "string" then
			if existing.ownerDeviceId == devId then
				return { allowed = true, used = true, locked = true, ownerDeviceId = existing.ownerDeviceId }
			end
			return {
				allowed = false,
				used = true,
				locked = true,
				ownerDeviceId = existing.ownerDeviceId,
				reason = "Key Detector: USED / LOCKED to another device.",
			}
		end
		return { allowed = false, used = false, locked = false, reason = "Unused key." }
	end

	if action == "ClaimKey" then
		local lockedByOther = false
		local ownerId: string? = nil

		pcall(function()
			KEY_STORE:UpdateAsync(key, function(current)
				if type(current) == "table" and type(current.ownerDeviceId) == "string" then
					ownerId = current.ownerDeviceId
					if current.ownerDeviceId ~= devId then
						lockedByOther = true
					end
					return current
				end
				ownerId = devId
				return {
					ownerDeviceId = devId,
					claimedByUserId = plr.UserId,
					claimedAt = os.time(),
				}
			end)
		end)

		if lockedByOther then
			task.defer(function()
				if plr and plr.Parent then
					plr:Kick("This key has already been used by another device. Please purchase a key.")
				end
			end)
			return {
				allowed = false,
				used = true,
				locked = true,
				ownerDeviceId = ownerId,
				reason = "Key already used on another device. Purchase a key.",
			}
		end

		return { allowed = true, used = true, locked = true, ownerDeviceId = devId }
	end

	if action == "ReportUsedKey" then
		task.defer(function()
			if plr and plr.Parent then
				plr:Kick("This key has already been used by another device. Please purchase a key.")
			end
		end)
		return { allowed = false, used = true }
	end

	return { allowed = false, used = false, reason = "Unsupported action." }
end
