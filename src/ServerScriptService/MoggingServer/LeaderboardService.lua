--[[
	LeaderboardService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/LeaderboardService

	Global "Total Mog Score" leaderboard backed by OrderedDataStoreService.
	  * Submits each online player's score every refresh and on leave.
	  * Pulls the top LEADERBOARD_RANK_SCAN_DEPTH entries, broadcasts the top
	    N plus each player's own rank (nil if outside the scan depth).
	  * Caches the last payload for RequestLeaderboard (instant on join).

	Payload shape (LeaderboardUpdated / RequestLeaderboard):
	  {
	    Top = { { Rank = 1, UserId = 123, Name = "x", Score = 420, Title = "Sigma" }, ... },
	    SelfRank = 37 | nil,
	    SelfScore = 180,
	    ScanDepth = 100,
	  }
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)

local LeaderboardService = {}

local orderedStore = DataStoreService:GetOrderedDataStore(Config.LEADERBOARD_STORE_NAME)
local nameCache = {}        -- [userId] = name
local lastTop = {}          -- cached top-N list
local lastRanks = {}        -- [userId] = rank within scan depth
local lastSubmitted = {}    -- [userId] = score we last wrote (skip unchanged writes)

local function resolveName(userId)
	if nameCache[userId] then
		return nameCache[userId]
	end
	local online = Players:GetPlayerByUserId(userId)
	if online then
		nameCache[userId] = online.Name
		return online.Name
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	nameCache[userId] = ok and name or ("User" .. tostring(userId))
	return nameCache[userId]
end

--- Write one player's score. Yields. Safe to call often (skips unchanged).
function LeaderboardService.SubmitScore(player, profile)
	local score = StatManager.GetMogScore(profile)
	if lastSubmitted[player.UserId] == score then
		return true
	end
	local ok, err = pcall(orderedStore.SetAsync, orderedStore, tostring(player.UserId), score)
	if ok then
		lastSubmitted[player.UserId] = score
	else
		warn("[Leaderboard] SetAsync failed: " .. tostring(err))
	end
	return ok
end

local function buildPayloadFor(player)
	local profile = DataService.Get(player)
	return {
		Top = lastTop,
		SelfRank = lastRanks[player.UserId],
		SelfScore = profile and StatManager.GetMogScore(profile) or 0,
		ScanDepth = Config.LEADERBOARD_RANK_SCAN_DEPTH,
	}
end

--- Pull the global board and broadcast to everyone. Yields.
function LeaderboardService.Refresh()
	-- Submit everyone first so the pull reflects this server.
	for player, profile in pairs(DataService.GetAllProfiles()) do
		if player.Parent == Players then
			LeaderboardService.SubmitScore(player, profile)
		end
	end

	local ok, pages = pcall(orderedStore.GetSortedAsync, orderedStore, false, Config.LEADERBOARD_RANK_SCAN_DEPTH)
	if not ok then
		warn("[Leaderboard] GetSortedAsync failed: " .. tostring(pages))
		return false
	end

	local ok2, entries = pcall(function()
		return pages:GetCurrentPage()
	end)
	if not ok2 then
		warn("[Leaderboard] GetCurrentPage failed: " .. tostring(entries))
		return false
	end

	local top = {}
	local ranks = {}
	for rank, entry in ipairs(entries) do
		local userId = tonumber(entry.key)
		if userId then
			ranks[userId] = rank
			if rank <= Config.LEADERBOARD_TOP_N then
				table.insert(top, {
					Rank = rank,
					UserId = userId,
					Name = resolveName(userId),
					Score = entry.value,
					Title = StatManager.GetTitleForScore(entry.value),
				})
			end
		end
	end
	lastTop = top
	lastRanks = ranks

	local remote = Remotes.Get("LeaderboardUpdated")
	for _, player in ipairs(Players:GetPlayers()) do
		remote:FireClient(player, buildPayloadFor(player))
	end
	-- VISUAL POLISH TODO: fire a "rank-up" celebration when a player's SelfRank improves (compare with previous).
	return true
end

function LeaderboardService.GetPayload(player)
	return buildPayloadFor(player)
end

function LeaderboardService.Init()
	Remotes.Get("RequestLeaderboard").OnServerInvoke = function(player)
		return buildPayloadFor(player)
	end

	DataService.ProfileReleased:Connect(function(player, profile)
		LeaderboardService.SubmitScore(player, profile)
	end)

	task.spawn(function()
		task.wait(5) -- let the first players load
		while true do
			local ok, err = pcall(LeaderboardService.Refresh)
			if not ok then
				warn("[Leaderboard] refresh error: " .. tostring(err))
			end
			task.wait(Config.LEADERBOARD_REFRESH_INTERVAL)
		end
	end)
	print("[LeaderboardService] ready")
end

return LeaderboardService
