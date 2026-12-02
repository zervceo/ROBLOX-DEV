--[[
	Remotes  (ModuleScript)
	Location: ReplicatedStorage/Modules/Remotes

	Central registry of every RemoteEvent / RemoteFunction so names live in
	exactly one place. The SERVER calls Remotes.Init() once at boot, which
	creates ReplicatedStorage/Remotes/<name> instances if they don't exist.
	The CLIENT just calls Remotes.Get("DataUpdated") and it WaitForChild()s.

	Server -> Client events:
	  DataUpdated(snapshot)          full profile snapshot + derived values (see StatManager.BuildSnapshot)
	  LeaderboardUpdated(payload)    { Top = {...}, SelfRank = n|nil, SelfScore = n }
	  Notify(kind, text)             toast messages; kind = "info" | "success" | "error" | "levelup" | "purchase"
	  HaloUnlocked()                 fired once when the player first crosses the Halo threshold
	  StationFeedback(statKey, amt)  fired when a station tap pays out (for client VFX/SFX)
	  LevelUpFeedback(statKey, lvl)  fired on every successful level-up (for client VFX/SFX)

	Client -> Server functions:
	  RequestLevelUp(statKey)        -> ok:boolean, message:string
	  RequestPrestige()              -> ok:boolean, message:string
	  RequestLeaderboard()           -> payload (same shape as LeaderboardUpdated)
	  RequestSetHaloColor(colorKey)  -> ok:boolean, message:string
	  RequestBuyBoost(boostKey)      -> ok, message        (Boost Shop)
	  RequestBuyCosmetic(key)        -> ok, message        (Cosmetic Shop)
	  RequestEquipCosmetic(slot,key) -> ok, message        (Cosmetic Shop)
	  RequestBuyPerk(perkKey)        -> ok, message        (Prestige Shop)
	  RequestClaimDaily()            -> ok, message        (Daily streak)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.FOLDER_NAME = "Remotes"

Remotes.Events = {
	"DataUpdated",
	"LeaderboardUpdated",
	"Notify",
	"HaloUnlocked",
	"StationFeedback",
	"LevelUpFeedback",
}

Remotes.Functions = {
	"RequestLevelUp",
	"RequestPrestige",
	"RequestLeaderboard",
	"RequestSetHaloColor",
	"RequestBuyBoost",       -- (boostKey)        -> ok, message
	"RequestBuyCosmetic",    -- (cosmeticKey)     -> ok, message
	"RequestEquipCosmetic",  -- (slot, key|nil)   -> ok, message
	"RequestBuyPerk",        -- (perkKey)         -> ok, message
	"RequestClaimDaily",     -- ()                -> ok, message
}

local folder = nil

local function getFolder()
	if folder then
		return folder
	end
	if RunService:IsServer() then
		folder = ReplicatedStorage:FindFirstChild(Remotes.FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = Remotes.FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
	else
		folder = ReplicatedStorage:WaitForChild(Remotes.FOLDER_NAME)
	end
	return folder
end

-- Server only: create every remote listed above (idempotent).
function Remotes.Init()
	assert(RunService:IsServer(), "Remotes.Init must be called on the server")
	local f = getFolder()
	for _, name in ipairs(Remotes.Events) do
		if not f:FindFirstChild(name) then
			local ev = Instance.new("RemoteEvent")
			ev.Name = name
			ev.Parent = f
		end
	end
	for _, name in ipairs(Remotes.Functions) do
		if not f:FindFirstChild(name) then
			local fn = Instance.new("RemoteFunction")
			fn.Name = name
			fn.Parent = f
		end
	end
end

-- Both sides: fetch a remote by name. Yields on the client until it replicates.
function Remotes.Get(name)
	local f = getFolder()
	if RunService:IsServer() then
		local inst = f:FindFirstChild(name)
		assert(inst, ("Remote '%s' not found — did you call Remotes.Init()?"):format(name))
		return inst
	end
	return f:WaitForChild(name, 30)
end

return Remotes
