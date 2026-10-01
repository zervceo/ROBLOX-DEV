--[[
	StatManager  (ModuleScript)
	Location: ReplicatedStorage/Modules/StatManager

	PURE LOGIC for the progression system. No Instances, no DataStores, no
	remotes — just functions over a "profile" table (see DataService template).
	Shared by server (authoritative mutations) and client (cost previews).

	RULE: only the server may call the mutating functions
	(ApplyLevelUp, AddLevels, ApplyPrestige, AddClout). The client uses the
	read-only helpers to render costs/multipliers before asking the server.

	Profile shape used here (created/reconciled by DataService):
		profile.Clout            number
		profile.Stats            { Physique = n, IQ = n, Aura = n, Drip = n, Confidence = n }
		profile.Prestige         number (times prestiged)
		profile.OwnedPasses      { DoubleClout = true, ... }
		profile.HaloUnlocked     boolean (set once, persists so the unlock moment only fires once)
		profile.HaloColor        string key into Config.Visuals.Halo.Colors
]]

local Config = require(script.Parent.Config)

local StatManager = {}

---------------------------------------------------------------------------
-- Cost curve
---------------------------------------------------------------------------

--- Clout cost to go from `currentLevel` to `currentLevel + 1`.
--  cost = BaseCost * COST_GROWTH ^ currentLevel  (exponential, rounded)
function StatManager.GetCost(statKey, currentLevel)
	local def = Config.Stats[statKey]
	assert(def, ("Unknown stat '%s'"):format(tostring(statKey)))
	currentLevel = math.max(0, math.floor(currentLevel or 0))
	return math.floor(def.BaseCost * (Config.COST_GROWTH ^ currentLevel) + 0.5)
end

--- Total Clout to buy `count` consecutive levels starting at `fromLevel`.
--  Used by the UI to preview "buy 10" style actions; capped at MAX_STAT_LEVEL.
function StatManager.GetCumulativeCost(statKey, fromLevel, count)
	local total = 0
	local lvl = fromLevel
	for _ = 1, count do
		if lvl >= Config.MAX_STAT_LEVEL then
			break
		end
		total += StatManager.GetCost(statKey, lvl)
		lvl += 1
	end
	return total, lvl - fromLevel
end

---------------------------------------------------------------------------
-- Aggregates
---------------------------------------------------------------------------

function StatManager.GetLevel(profile, statKey)
	return (profile.Stats and profile.Stats[statKey]) or 0
end

function StatManager.GetTotalLevel(profile)
	local total = 0
	for _, key in ipairs(Config.STAT_ORDER) do
		total += StatManager.GetLevel(profile, key)
	end
	return total
end

function StatManager.IsMaxed(profile, statKey)
	return StatManager.GetLevel(profile, statKey) >= Config.MAX_STAT_LEVEL
end

---------------------------------------------------------------------------
-- Multipliers
---------------------------------------------------------------------------

--- Diversification Bonus: rewards spreading investment across tracks.
--  multiplier = 1 + 0.1 * (number of stats with level > threshold)
--  Returns (multiplier, countAboveThreshold).
function StatManager.GetDiversificationMultiplier(profile)
	local count = 0
	for _, key in ipairs(Config.STAT_ORDER) do
		if StatManager.GetLevel(profile, key) > Config.DIVERSIFICATION_LEVEL_THRESHOLD then
			count += 1
		end
	end
	return 1 + Config.DIVERSIFICATION_BONUS_PER_STAT * count, count
end

--- Permanent prestige multiplier: 1 + 0.1 * prestigeCount
function StatManager.GetPrestigeMultiplier(profile)
	return 1 + Config.PRESTIGE_MULTIPLIER_PER_LEVEL * (profile.Prestige or 0)
end

--- Game pass multiplier (2x Clout Forever).
function StatManager.GetGamePassMultiplier(profile)
	if profile.OwnedPasses and profile.OwnedPasses.DoubleClout then
		return Config.GamePasses.DoubleClout.Multiplier or 2
	end
	return 1
end

--- Product of every multiplier. Returns (total, breakdownTable) so the HUD can
--  show each piece: { Diversification = 1.3, Prestige = 1.1, GamePass = 2 }.
function StatManager.GetTotalMultiplier(profile)
	local div = StatManager.GetDiversificationMultiplier(profile)
	local prestige = StatManager.GetPrestigeMultiplier(profile)
	local pass = StatManager.GetGamePassMultiplier(profile)
	local total = div * prestige * pass
	return total, {
		Diversification = div,
		Prestige = prestige,
		GamePass = pass,
	}
end

---------------------------------------------------------------------------
-- Income
---------------------------------------------------------------------------

--- Passive Clout per second = base * (1 + 0.05 * totalLevel) * totalMultiplier
function StatManager.GetIncomePerSecond(profile)
	local base = Config.BASE_CLOUT_PER_SECOND
	local levelScale = 1 + Config.PASSIVE_INCOME_PER_TOTAL_LEVEL * StatManager.GetTotalLevel(profile)
	local mult = StatManager.GetTotalMultiplier(profile)
	return base * levelScale * mult
end

--- One station tap payout for the station matching `statKey`.
function StatManager.GetStationReward(profile, statKey)
	local level = StatManager.GetLevel(profile, statKey)
	local base = Config.STATION_TAP_BASE_REWARD * (1 + Config.STATION_TAP_PER_LEVEL_BONUS * level)
	local mult = StatManager.GetTotalMultiplier(profile)
	return math.floor(base * mult + 0.5)
end

---------------------------------------------------------------------------
-- Halo / titles / score
---------------------------------------------------------------------------

function StatManager.MeetsHaloThreshold(profile)
	return StatManager.GetTotalLevel(profile) >= Config.HALO_TOTAL_LEVEL_THRESHOLD
end

--- Title from the Titles table (highest MinTotalLevel <= total), prefixed with ★N when prestiged.
function StatManager.GetTitle(profile)
	local total = StatManager.GetTotalLevel(profile)
	local title = Config.Titles[1].Title
	for _, row in ipairs(Config.Titles) do
		if total >= row.MinTotalLevel then
			title = row.Title
		else
			break
		end
	end
	local prestige = profile.Prestige or 0
	if prestige > 0 then
		title = ("%s%d %s"):format(Config.PRESTIGE_TITLE_PREFIX, prestige, title)
	end
	return title
end

--- Title for a raw Mog Score (used by the leaderboard, where we only have the score).
--  Score >= total level, so this is a slight over-estimate for prestiged players — intentional flex.
function StatManager.GetTitleForScore(score)
	local title = Config.Titles[1].Title
	for _, row in ipairs(Config.Titles) do
		if score >= row.MinTotalLevel then
			title = row.Title
		else
			break
		end
	end
	return title
end

--- "Total Mog Score" used for the global leaderboard.
--  total levels + prestige * threshold, so prestiging never drops a player's rank.
function StatManager.GetMogScore(profile)
	return StatManager.GetTotalLevel(profile) + (profile.Prestige or 0) * Config.PRESTIGE_MOG_SCORE_BONUS
end

---------------------------------------------------------------------------
-- Mutations (SERVER ONLY)
---------------------------------------------------------------------------

--- Read-only check. Returns ok, reasonString, cost.
function StatManager.CanLevelUp(profile, statKey)
	if not Config.Stats[statKey] then
		return false, "Unknown stat", 0
	end
	local level = StatManager.GetLevel(profile, statKey)
	if level >= Config.MAX_STAT_LEVEL then
		return false, "Already maxed. You've peaked. Prestige?", 0
	end
	local cost = StatManager.GetCost(statKey, level)
	if (profile.Clout or 0) < cost then
		return false, ("Need %d more Clout. Keep grinding."):format(cost - (profile.Clout or 0)), cost
	end
	return true, "", cost
end

--- Spend Clout and raise `statKey` by one level. Returns ok, message, newLevel, cost.
function StatManager.ApplyLevelUp(profile, statKey)
	local ok, reason, cost = StatManager.CanLevelUp(profile, statKey)
	if not ok then
		return false, reason, StatManager.GetLevel(profile, statKey), cost
	end
	profile.Clout -= cost
	profile.Stats[statKey] = StatManager.GetLevel(profile, statKey) + 1
	local newLevel = profile.Stats[statKey]

	local lines = Config.Stats[statKey].LevelUpLines
	local line = lines[(newLevel % #lines) + 1]
	return true, line, newLevel, cost
end

--- Grant `count` free levels (Developer Product bundles). Returns levelsActuallyAdded.
function StatManager.AddLevels(profile, statKey, count)
	if not Config.Stats[statKey] then
		return 0
	end
	local before = StatManager.GetLevel(profile, statKey)
	local after = math.min(Config.MAX_STAT_LEVEL, before + count)
	profile.Stats[statKey] = after
	return after - before
end

function StatManager.AddClout(profile, amount)
	profile.Clout = math.max(0, (profile.Clout or 0) + amount)
	return profile.Clout
end

--- Prestige eligibility. `force` is used by the Rebirth Skip product.
function StatManager.CanPrestige(profile, force)
	if (profile.Prestige or 0) >= Config.MAX_PRESTIGE then
		return false, "Max prestige reached. Touch grass."
	end
	if force then
		if StatManager.GetTotalLevel(profile) <= 0 then
			return false, "Nothing to rebirth yet."
		end
		return true, ""
	end
	if not StatManager.MeetsHaloThreshold(profile) then
		return false, ("Reach total level %d to unlock prestige."):format(Config.HALO_TOTAL_LEVEL_THRESHOLD)
	end
	return true, ""
end

--- Reset stats + Clout, bump Prestige. Keeps passes, receipts, badges, halo color.
--  Returns ok, message.
function StatManager.ApplyPrestige(profile, force)
	local ok, reason = StatManager.CanPrestige(profile, force)
	if not ok then
		return false, reason
	end
	for _, key in ipairs(Config.STAT_ORDER) do
		profile.Stats[key] = 0
	end
	profile.Clout = Config.STARTING_CLOUT
	profile.Prestige = (profile.Prestige or 0) + 1
	-- HaloUnlocked stays true: once you've seen the light you keep the accessory (status flex).
	return true, ("Prestige %d! Permanent +%d%% Clout. You are reborn, and still insufferable.")
		:format(profile.Prestige, math.floor(Config.PRESTIGE_MULTIPLIER_PER_LEVEL * 100 + 0.5))
end

---------------------------------------------------------------------------
-- Snapshot for the client
---------------------------------------------------------------------------

--- Everything the UI needs in one table (sent over DataUpdated each tick).
function StatManager.BuildSnapshot(profile)
	local totalMult, breakdown = StatManager.GetTotalMultiplier(profile)
	local _, divCount = StatManager.GetDiversificationMultiplier(profile)
	local stats = {}
	for _, key in ipairs(Config.STAT_ORDER) do
		local level = StatManager.GetLevel(profile, key)
		stats[key] = {
			Level = level,
			NextCost = level < Config.MAX_STAT_LEVEL and StatManager.GetCost(key, level) or nil,
			Maxed = level >= Config.MAX_STAT_LEVEL,
		}
	end
	return {
		Clout = math.floor(profile.Clout or 0),
		Stats = stats,
		TotalLevel = StatManager.GetTotalLevel(profile),
		Prestige = profile.Prestige or 0,
		IncomePerSecond = StatManager.GetIncomePerSecond(profile),
		TotalMultiplier = totalMult,
		Multipliers = breakdown,
		DiversifiedStats = divCount,
		Title = StatManager.GetTitle(profile),
		MogScore = StatManager.GetMogScore(profile),
		HaloUnlocked = profile.HaloUnlocked == true,
		HaloThreshold = Config.HALO_TOTAL_LEVEL_THRESHOLD,
		HaloColor = profile.HaloColor or "Default",
		CanPrestige = (StatManager.CanPrestige(profile, false)),
		OwnedPasses = profile.OwnedPasses or {},
		Badges = profile.Badges or {},
	}
end

return StatManager
