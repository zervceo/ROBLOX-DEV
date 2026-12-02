--[[
	DataService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/DataService

	Owns every player's persistent profile for the lifetime of their session.
	  * Load on join with exponential-backoff retries (pcall-wrapped)
	  * Reconcile old saves against the current template (schema migrations)
	  * Autosave loop (Config.AUTOSAVE_INTERVAL), save on leave, save on BindToClose
	  * UpdateAsync-based saving so a stale server can't clobber newer data
	  * Refuses to save a profile that failed to load (prevents data wipes)

	Other services never touch DataStoreService directly; they call
	DataService.Get(player) and mutate the returned table, then optionally
	DataService.Save(player, "reason") for critical moments (purchases).

	Signals:
	  DataService.ProfileLoaded:Fire(player, profile)
	  DataService.ProfileReleased:Fire(player, profile)

	TECH TODO (not visual): add session locking (ProfileService-style) if the
	game ever runs with teleports between places or heavy server hopping.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local Signal = require(Modules.Signal)

local DataService = {}
DataService.ProfileLoaded = Signal.new()
DataService.ProfileReleased = Signal.new()

local store = DataStoreService:GetDataStore(Config.DATASTORE_NAME)

local profiles = {}      -- [player] = profile table (session cache)
local loadFailed = {}    -- [player] = true if the load gave up; never save these
local saving = {}        -- [player] = true while a save is in flight (prevents overlap)

---------------------------------------------------------------------------
-- Template + helpers
---------------------------------------------------------------------------

--- The canonical profile. Every field is reconciled into old saves on load.
function DataService.GetTemplate()
	local stats = {}
	for _, key in ipairs(Config.STAT_ORDER) do
		stats[key] = 0
	end
	return {
		DataVersion = Config.DATA_VERSION,
		Clout = Config.STARTING_CLOUT,
		Stats = stats,
		Prestige = 0,
		PrestigePoints = 0,      -- Prestige Shop currency
		Perks = {},              -- [perkKey] = rank
		Boosts = {},             -- [boostKey] = expiresAt (os.time)
		Cosmetics = { Owned = {}, Equipped = {} }, -- Owned[key]=true ; Equipped[slot]=key
		Daily = { LastClaim = 0, Streak = 0 },
		HaloUnlocked = false,
		HaloColor = "Default",
		OwnedPasses = {},        -- [passKey] = true ; refreshed from MarketplaceService on join
		ProcessedReceipts = {},  -- array of PurchaseId strings (idempotent Dev Product grants)
		Badges = {},             -- [badgeKey] = true  (e.g. "Prestige1")
		LifetimeClout = 0,       -- stats for fun / future achievements
		LastSaveTime = 0,        -- os.time(); used by Auto-Farm offline earnings
		FirstJoinTime = 0,
		TotalPlaytime = 0,
	}
end

local function deepCopy(t)
	local out = {}
	for k, v in pairs(t) do
		out[k] = type(v) == "table" and deepCopy(v) or v
	end
	return out
end

--- Fill any missing keys in `data` from `template` (recursive). Never removes keys.
local function reconcile(data, template)
	for k, v in pairs(template) do
		if data[k] == nil then
			data[k] = type(v) == "table" and deepCopy(v) or v
		elseif type(v) == "table" and type(data[k]) == "table" then
			reconcile(data[k], v)
		end
	end
	return data
end

--- Per-version migrations. Add a block per schema bump.
local function migrate(data)
	local version = data.DataVersion or 0
	-- if version < 2 then ... end
	data.DataVersion = Config.DATA_VERSION
	return data, version
end

local function playerKey(userId)
	return "Player_" .. tostring(userId)
end

--- Run `fn` with exponential backoff. Returns ok, resultOrError.
local function withRetry(label, fn)
	local delay = Config.DATASTORE_RETRY_BASE_DELAY
	local lastErr
	for attempt = 1, Config.DATASTORE_MAX_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		warn(("[DataService] %s failed (attempt %d/%d): %s"):format(label, attempt, Config.DATASTORE_MAX_RETRIES, tostring(result)))
		if attempt < Config.DATASTORE_MAX_RETRIES then
			task.wait(delay)
			delay *= 2
		end
	end
	return false, lastErr
end

---------------------------------------------------------------------------
-- Load / Save
---------------------------------------------------------------------------

--- Load (or create) the profile for a player. Yields. Returns profile or nil.
function DataService.Load(player)
	local key = playerKey(player.UserId)
	local ok, data = withRetry("GetAsync " .. key, function()
		return store:GetAsync(key)
	end)

	if not ok then
		loadFailed[player] = true
		if Config.KICK_ON_LOAD_FAILURE then
			player:Kick("Your mog data couldn't be loaded. Rejoin in a moment so nothing gets lost. 🙏")
		end
		return nil
	end

	local template = DataService.GetTemplate()
	local profile
	if type(data) == "table" then
		profile = reconcile(data, template)
		profile = migrate(profile)
	else
		profile = template
		profile.FirstJoinTime = os.time()
	end

	-- Guard against players who left while we were yielding.
	if player.Parent ~= Players then
		return nil
	end

	profiles[player] = profile
	profile._sessionStart = os.clock()   -- underscore = runtime-only, stripped before save
	DataService.ProfileLoaded:Fire(player, profile)
	return profile
end

--- Strip runtime-only fields (prefixed "_") before persisting.
local function serialize(profile)
	local out = {}
	for k, v in pairs(profile) do
		if type(k) ~= "string" or k:sub(1, 1) ~= "_" then
			out[k] = v
		end
	end
	return out
end

--- Persist a profile. Yields. Returns ok:boolean.
--  Uses UpdateAsync so a newer save (higher LastSaveTime from another server)
--  is never overwritten by this one.
function DataService.Save(player, reason)
	local profile = profiles[player]
	if not profile or loadFailed[player] then
		return false
	end
	if saving[player] then
		-- A save is in flight; the autosave loop or Release will catch the latest state.
		return false
	end
	saving[player] = true

	profile.TotalPlaytime = (profile.TotalPlaytime or 0) + math.floor(os.clock() - (profile._sessionStart or os.clock()))
	profile._sessionStart = os.clock()
	profile.LastSaveTime = os.time()
	local payload = serialize(profile)
	local key = playerKey(player.UserId)

	local ok, err = withRetry(("UpdateAsync %s (%s)"):format(key, reason or "manual"), function()
		return store:UpdateAsync(key, function(old)
			if type(old) == "table" and (old.LastSaveTime or 0) > payload.LastSaveTime then
				-- Someone else saved newer data; abort this write.
				return nil
			end
			return payload
		end)
	end)

	saving[player] = nil
	if not ok then
		warn(("[DataService] Save FAILED for %s: %s"):format(player.Name, tostring(err)))
	end
	return ok
end

--- Save then drop the session cache (player leaving / server closing).
function DataService.Release(player)
	local profile = profiles[player]
	if not profile then
		loadFailed[player] = nil
		return
	end
	-- Wait briefly for an in-flight save to finish so we don't skip the final write.
	local deadline = os.clock() + 10
	while saving[player] and os.clock() < deadline do
		task.wait(0.1)
	end
	DataService.Save(player, "release")
	DataService.ProfileReleased:Fire(player, profile)
	profiles[player] = nil
	loadFailed[player] = nil
	saving[player] = nil
end

---------------------------------------------------------------------------
-- Accessors
---------------------------------------------------------------------------

function DataService.Get(player)
	return profiles[player]
end

--- Yield until the player's profile exists (or timeout). Returns profile or nil.
function DataService.WaitForProfile(player, timeout)
	local deadline = os.clock() + (timeout or 15)
	while not profiles[player] and player.Parent == Players and os.clock() < deadline do
		task.wait(0.1)
	end
	return profiles[player]
end

function DataService.GetAllProfiles()
	return profiles
end

function DataService.DidLoadFail(player)
	return loadFailed[player] == true
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

function DataService.Init()
	-- Player join/leave
	Players.PlayerAdded:Connect(function(player)
		DataService.Load(player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(DataService.Load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		DataService.Release(player)
	end)

	-- Autosave loop (pcall-wrapped per player so one failure never stops the loop)
	task.spawn(function()
		while true do
			task.wait(Config.AUTOSAVE_INTERVAL)
			for player in pairs(profiles) do
				if player.Parent == Players then
					local ok, err = pcall(DataService.Save, player, "autosave")
					if not ok then
						warn("[DataService] autosave error: " .. tostring(err))
					end
				end
			end
		end
	end)

	-- Flush everything when the server shuts down. Studio skips the wait so
	-- stopping play-solo doesn't hang (DataStores are often disabled there anyway).
	game:BindToClose(function()
		if RunService:IsStudio() then
			return
		end
		local pending = 0
		for player in pairs(profiles) do
			pending += 1
			task.spawn(function()
				DataService.Release(player)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)

	print("[DataService] ready")
end

return DataService
