--[[
	PlayerService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/PlayerService

	The orchestrator. Everything player-facing that isn't persistence,
	payments or world objects lives here:
	  * Passive Clout income loop (Heartbeat-driven, INCOME_TICK granularity)
	  * Snapshot pushes to the client (DataUpdated) every SNAPSHOT_PUSH_INTERVAL
	  * RemoteFunction handlers: RequestLevelUp / RequestPrestige / RequestSetHaloColor
	  * Roblox leaderstats (Mog Score + Title) for the default player list
	  * Re-applying avatar visuals on respawn and after any stat change
	  * Player attributes consumed by client scripts: Title, Prestige, HasHalo, IsVIP

	Depends on every other service; nothing depends on it (no require cycles).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Remotes = require(Modules.Remotes)
local Theme = require(Modules.Theme)

local DataService = require(script.Parent.DataService)
local AvatarVisuals = require(script.Parent.AvatarVisuals)
local HaloService = require(script.Parent.HaloService)
local MonetizationService = require(script.Parent.MonetizationService)
local StationService = require(script.Parent.StationService)
local LeaderboardService = require(script.Parent.LeaderboardService)
local ShopService = require(script.Parent.ShopService)

local PlayerService = {}

local LEVELUP_RATE_LIMIT = 15 -- max RequestLevelUp calls per second per player (anti-spam)
local requestCounts = {}      -- [player] = { Count = n, WindowStart = clock }
local dirty = {}              -- [player] = true when a snapshot should be pushed ASAP

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function notify(player, kind, text)
	Remotes.Get("Notify"):FireClient(player, kind, text)
end

local function rateLimited(player)
	local now = os.clock()
	local entry = requestCounts[player]
	if not entry or now - entry.WindowStart >= 1 then
		requestCounts[player] = { Count = 1, WindowStart = now }
		return false
	end
	entry.Count += 1
	return entry.Count > LEVELUP_RATE_LIMIT
end

--- Push the full snapshot to one player's client.
function PlayerService.PushSnapshot(player)
	local profile = DataService.Get(player)
	if not profile or player.Parent ~= Players then
		return
	end
	Remotes.Get("DataUpdated"):FireClient(player, StatManager.BuildSnapshot(profile, os.time()))
	dirty[player] = nil
end

--- Roblox default leaderboard (player list) values + player attributes.
local function updateLeaderstats(player, profile)
	local stats = player:FindFirstChild("leaderstats")
	if not stats then
		stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		stats.Parent = player
		local score = Instance.new("IntValue")
		score.Name = "Mog Score"
		score.Parent = stats
		local title = Instance.new("StringValue")
		title.Name = "Title"
		title.Parent = stats
	end
	stats["Mog Score"].Value = StatManager.GetMogScore(profile)
	local title = StatManager.GetTitle(profile)
	stats.Title.Value = title

	player:SetAttribute("Title", title)
	player:SetAttribute("Prestige", profile.Prestige or 0)
	player:SetAttribute("HasHalo", profile.HaloUnlocked == true)
	player:SetAttribute("IsVIP", profile.OwnedPasses.VIP == true)
end

--- Everything that must happen after any stat/prestige/purchase change.
local function refreshPlayer(player, profile, changedStat)
	updateLeaderstats(player, profile)
	if changedStat then
		AvatarVisuals.ApplyStat(player, profile, changedStat)
		AvatarVisuals.ApplyTitleBillboard(player, StatManager.GetTitle(profile), profile.OwnedPasses.VIP)
	else
		AvatarVisuals.ApplyAll(player, profile)
	end
	HaloService.CheckUnlock(player, profile)
	dirty[player] = true
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------

local function onRequestLevelUp(player, statKey)
	if type(statKey) ~= "string" or not Config.Stats[statKey] then
		return false, "Invalid stat."
	end
	if rateLimited(player) then
		return false, "Slow down, you're mogging too fast."
	end
	local profile = DataService.Get(player)
	if not profile then
		return false, "Data still loading."
	end

	local ok, message, newLevel = StatManager.ApplyLevelUp(profile, statKey, os.time())
	if not ok then
		return false, message
	end

	refreshPlayer(player, profile, statKey)
	local milestone = table.find(Config.MILESTONE_LEVELS, newLevel) ~= nil
	AvatarVisuals.PlayLevelUpBurst(player, Theme.StatColors[statKey], milestone)
	Remotes.Get("LevelUpFeedback"):FireClient(player, statKey, newLevel, milestone)
	if milestone then
		notify(player, "milestone", ("🏆 %s hit Lv.%d! %s"):format(Config.Stats[statKey].DisplayName, newLevel, message))
	else
		notify(player, "levelup", ("%s %s → Lv.%d: %s"):format(Config.Stats[statKey].Emoji, Config.Stats[statKey].DisplayName, newLevel, message))
	end
	return true, message
end

local function onRequestPrestige(player)
	local profile = DataService.Get(player)
	if not profile then
		return false, "Data still loading."
	end
	local ok, message = HaloService.TryPrestige(player, profile, false)
	if ok then
		refreshPlayer(player, profile, nil)
	end
	return ok, message
end

local function onRequestSetHaloColor(player, colorKey)
	local profile = DataService.Get(player)
	if not profile then
		return false, "Data still loading."
	end
	local ok, message = HaloService.TrySetHaloColor(player, profile, colorKey)
	if ok then
		dirty[player] = true
	end
	return ok, message
end

---------------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------------

local function onCharacterAdded(player, character)
	-- Wait for the appearance (accessories, Animate script) so our changes aren't overwritten.
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	if not player:HasAppearanceLoaded() then
		player.CharacterAppearanceLoaded:Wait()
	end
	task.wait(0.1) -- let the Animate script finish populating
	local profile = DataService.Get(player)
	if profile and player.Character == character then
		AvatarVisuals.ApplyAll(player, profile)
	end
end

local function onProfileLoaded(player, profile)
	updateLeaderstats(player, profile)

	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end

	PlayerService.PushSnapshot(player)
	-- Send a leaderboard payload immediately so the panel isn't empty until the next refresh.
	Remotes.Get("LeaderboardUpdated"):FireClient(player, LeaderboardService.GetPayload(player))
	notify(player, "info", "Welcome to Mogging Simulator. Tap stations, buy levels, become Him.")
end

---------------------------------------------------------------------------
-- Income + snapshot loop
---------------------------------------------------------------------------

local function startLoops()
	local incomeAcc = 0
	local pushAcc = 0
	RunService.Heartbeat:Connect(function(dt)
		incomeAcc += dt
		pushAcc += dt

		if incomeAcc >= Config.INCOME_TICK then
			local ticks = math.floor(incomeAcc / Config.INCOME_TICK)
			incomeAcc -= ticks * Config.INCOME_TICK
			local now = os.time()
			for player, profile in pairs(DataService.GetAllProfiles()) do
				if player.Parent == Players then
					local income = StatManager.GetIncomePerSecond(profile, now) * Config.INCOME_TICK * ticks
					StatManager.AddClout(profile, income)
					profile.LifetimeClout = (profile.LifetimeClout or 0) + income
				end
			end
		end

		if pushAcc >= Config.SNAPSHOT_PUSH_INTERVAL then
			pushAcc = 0
			for player in pairs(DataService.GetAllProfiles()) do
				PlayerService.PushSnapshot(player)
			end
		else
			-- Immediate pushes for players flagged dirty (purchases, level-ups) so the UI feels instant.
			for player in pairs(dirty) do
				PlayerService.PushSnapshot(player)
			end
		end
	end)
end

---------------------------------------------------------------------------
-- Init
---------------------------------------------------------------------------

function PlayerService.Init()
	Remotes.Get("RequestLevelUp").OnServerInvoke = onRequestLevelUp
	Remotes.Get("RequestPrestige").OnServerInvoke = onRequestPrestige
	Remotes.Get("RequestSetHaloColor").OnServerInvoke = onRequestSetHaloColor
	ShopService.Init()

	DataService.ProfileLoaded:Connect(onProfileLoaded)

	-- Cross-service reactions
	MonetizationService.ProductGranted:Connect(function(player, product, profile)
		refreshPlayer(player, profile, product.Kind == "StatLevels" and product.Stat or nil)
	end)
	MonetizationService.GamePassGranted:Connect(function(player, _key, profile)
		refreshPlayer(player, profile, nil)
	end)
	StationService.CloutEarned:Connect(function(player)
		dirty[player] = true
	end)
	HaloService.Prestiged:Connect(function(player, profile)
		updateLeaderstats(player, profile)
		dirty[player] = true
	end)
	ShopService.Purchased:Connect(function(player, profile, kind)
		-- Cosmetics change the avatar; boosts/perks/daily only change numbers.
		if kind == "Cosmetic" then
			AvatarVisuals.ApplyCosmetics(player, profile)
		end
		dirty[player] = true
	end)
	HaloService.HaloUnlocked:Connect(function(player, profile)
		updateLeaderstats(player, profile)
		dirty[player] = true
	end)

	Players.PlayerRemoving:Connect(function(player)
		requestCounts[player] = nil
		dirty[player] = nil
	end)

	startLoops()
	print("[PlayerService] ready")
end

return PlayerService
