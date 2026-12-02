--[[
	StatManager  (ModuleScript)
	Location: ReplicatedStorage/Modules/StatManager

	PURE LOGIC for the progression economy. No Instances, no DataStores, no
	remotes — just functions over a "profile" table (see DataService template).
	Shared by server (authoritative mutations) and client (price previews).

	RULE: only the server may call mutating functions (Apply*/Add*). The client
	uses the read-only helpers and the snapshot.

	Economy model (tuned with tools/economy_sim.py):
	  cost(stat, level)   = BaseCost * COST_GROWTH ^ level * (1 - discount)
	  income/s            = BASE * INCOME_GROWTH ^ totalLevel * totalMultiplier
	  tap reward          = income/s * (TAP_WORTH_SECONDS + TapMastery) * tapBoost
	  totalMultiplier     = diversification * prestige * gamepass * perks * boosts

	Profile fields used (reconciled by DataService.GetTemplate):
	  Clout, Stats{}, Prestige, PrestigePoints, OwnedPasses{}, HaloUnlocked, HaloColor,
	  Perks{key=rank}, Boosts{key=expiresAtUnix}, Cosmetics{Owned{}, Equipped{slot=key}},
	  Daily{LastClaim, Streak}

	Time: functions that depend on boosts/daily take `now` (os.time()). Pass it
	explicitly from the server so a whole tick uses one timestamp.
]]

local Config = require(script.Parent.Config)

local StatManager = {}

local function now_(now)
	return now or os.time()
end

---------------------------------------------------------------------------
-- Basic accessors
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

function StatManager.GetPerkRank(profile, perkKey)
	return (profile.Perks and profile.Perks[perkKey]) or 0
end

---------------------------------------------------------------------------
-- Boosts (timed)
---------------------------------------------------------------------------

--- Returns { [boostKey] = secondsRemaining } for active boosts. Prunes expired.
function StatManager.GetActiveBoosts(profile, now)
	now = now_(now)
	local active = {}
	if profile.Boosts then
		for key, expiresAt in pairs(profile.Boosts) do
			if type(expiresAt) == "number" and expiresAt > now and Config.Boosts[key] then
				active[key] = expiresAt - now
			else
				profile.Boosts[key] = nil
			end
		end
	end
	return active
end

local function boostField(profile, now, field, combine, identity)
	local value = identity
	for key in pairs(StatManager.GetActiveBoosts(profile, now)) do
		local def = Config.Boosts[key]
		if def[field] then
			value = combine(value, def[field])
		end
	end
	return value
end

function StatManager.GetBoostIncomeMultiplier(profile, now)
	return boostField(profile, now, "IncomeMultiplier", function(a, b) return a * b end, 1)
end

function StatManager.GetBoostTapMultiplier(profile, now)
	return boostField(profile, now, "TapMultiplier", function(a, b) return a * b end, 1)
end

function StatManager.GetBoostDiscount(profile, now)
	return boostField(profile, now, "CostDiscount", function(a, b) return a + b end, 0)
end

---------------------------------------------------------------------------
-- Discounts + cost curve
---------------------------------------------------------------------------

--- Combined stat-cost discount (perk + boost), capped by MAX_COST_DISCOUNT.
function StatManager.GetCostDiscount(profile, now)
	local perk = Config.Perks.BulkDiscount
	local d = StatManager.GetPerkRank(profile, "BulkDiscount") * perk.DiscountPerRank
	d += StatManager.GetBoostDiscount(profile, now)
	return math.min(Config.MAX_COST_DISCOUNT, d)
end

--- Clout cost to go from `currentLevel` to `currentLevel + 1`.
--  cost = BaseCost * COST_GROWTH ^ currentLevel * (1 - discount)
function StatManager.GetCost(statKey, currentLevel, discount)
	local def = Config.Stats[statKey]
	assert(def, ("Unknown stat '%s'"):format(tostring(statKey)))
	currentLevel = math.max(0, math.floor(currentLevel or 0))
	local raw = def.BaseCost * (Config.COST_GROWTH ^ currentLevel)
	return math.max(1, math.floor(raw * (1 - (discount or 0)) + 0.5))
end

--- Total Clout for `count` consecutive levels from `fromLevel` (capped at MAX_STAT_LEVEL).
--  Returns total, levelsCounted.
function StatManager.GetCumulativeCost(statKey, fromLevel, count, discount)
	local total = 0
	local lvl = fromLevel
	for _ = 1, count do
		if lvl >= Config.MAX_STAT_LEVEL then
			break
		end
		total += StatManager.GetCost(statKey, lvl, discount)
		lvl += 1
	end
	return total, lvl - fromLevel
end

---------------------------------------------------------------------------
-- Multipliers
---------------------------------------------------------------------------

--- Diversification Bonus: 1 + 0.1 * (stats with level > threshold). Caps at 1.5x.
function StatManager.GetDiversificationMultiplier(profile)
	local count = 0
	for _, key in ipairs(Config.STAT_ORDER) do
		if StatManager.GetLevel(profile, key) > Config.DIVERSIFICATION_LEVEL_THRESHOLD then
			count += 1
		end
	end
	return 1 + Config.DIVERSIFICATION_BONUS_PER_STAT * count, count
end

function StatManager.GetPrestigeMultiplier(profile)
	return 1 + Config.PRESTIGE_MULTIPLIER_PER_LEVEL * (profile.Prestige or 0)
end

function StatManager.GetGamePassMultiplier(profile)
	if profile.OwnedPasses and profile.OwnedPasses.DoubleClout then
		return Config.GamePasses.DoubleClout.Multiplier or 2
	end
	return 1
end

function StatManager.GetPerkIncomeMultiplier(profile)
	return 1 + StatManager.GetPerkRank(profile, "CompoundInterest") * Config.Perks.CompoundInterest.IncomePerRank
end

--- Product of every multiplier. Returns (total, breakdown) for the HUD.
function StatManager.GetTotalMultiplier(profile, now)
	local div = StatManager.GetDiversificationMultiplier(profile)
	local prestige = StatManager.GetPrestigeMultiplier(profile)
	local pass = StatManager.GetGamePassMultiplier(profile)
	local perks = StatManager.GetPerkIncomeMultiplier(profile)
	local boost = StatManager.GetBoostIncomeMultiplier(profile, now)
	local total = div * prestige * pass * perks * boost
	return total, {
		Diversification = div,
		Prestige = prestige,
		GamePass = pass,
		Perks = perks,
		Boost = boost,
	}
end

---------------------------------------------------------------------------
-- Income
---------------------------------------------------------------------------

--- Passive Clout per second = BASE * INCOME_GROWTH ^ totalLevel * totalMultiplier
function StatManager.GetIncomePerSecond(profile, now)
	local total = StatManager.GetTotalLevel(profile)
	local mult = StatManager.GetTotalMultiplier(profile, now)
	return Config.BASE_CLOUT_PER_SECOND * (Config.INCOME_GROWTH_PER_LEVEL ^ total) * mult
end

--- Unboosted income (used to price boosts so they can't pay for themselves instantly).
function StatManager.GetBaseIncomePerSecond(profile)
	local total = StatManager.GetTotalLevel(profile)
	local div = StatManager.GetDiversificationMultiplier(profile)
	local mult = div * StatManager.GetPrestigeMultiplier(profile) * StatManager.GetGamePassMultiplier(profile) * StatManager.GetPerkIncomeMultiplier(profile)
	return Config.BASE_CLOUT_PER_SECOND * (Config.INCOME_GROWTH_PER_LEVEL ^ total) * mult
end

--- One station tap payout. `statKey` is kept for feedback/VFX; the payout is
--  income-based so every station is worth tapping.
function StatManager.GetStationReward(profile, statKey, now)
	local seconds = Config.TAP_WORTH_SECONDS + StatManager.GetPerkRank(profile, "TapMastery") * Config.Perks.TapMastery.TapSecondsPerRank
	local reward = StatManager.GetIncomePerSecond(profile, now) * seconds * StatManager.GetBoostTapMultiplier(profile, now)
	return math.max(1, math.floor(reward + 0.5))
end

---------------------------------------------------------------------------
-- Halo / titles / score
---------------------------------------------------------------------------

function StatManager.MeetsHaloThreshold(profile)
	return StatManager.GetTotalLevel(profile) >= Config.HALO_TOTAL_LEVEL_THRESHOLD
end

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

function StatManager.GetTitle(profile)
	local title = StatManager.GetTitleForScore(StatManager.GetTotalLevel(profile))
	local prestige = profile.Prestige or 0
	if prestige > 0 then
		title = ("%s%d %s"):format(Config.PRESTIGE_TITLE_PREFIX, prestige, title)
	end
	return title
end

--- "Total Mog Score": total levels + prestige * threshold, so prestiging never drops rank.
function StatManager.GetMogScore(profile)
	return StatManager.GetTotalLevel(profile) + (profile.Prestige or 0) * Config.PRESTIGE_MOG_SCORE_BONUS
end

---------------------------------------------------------------------------
-- Stat mutations (SERVER ONLY)
---------------------------------------------------------------------------

function StatManager.CanLevelUp(profile, statKey, now)
	if not Config.Stats[statKey] then
		return false, "Unknown stat", 0
	end
	local level = StatManager.GetLevel(profile, statKey)
	if level >= Config.MAX_STAT_LEVEL then
		return false, "Already maxed. You've peaked. Prestige?", 0
	end
	local cost = StatManager.GetCost(statKey, level, StatManager.GetCostDiscount(profile, now))
	if (profile.Clout or 0) < cost then
		return false, ("Need %d more Clout. Keep grinding."):format(cost - math.floor(profile.Clout or 0)), cost
	end
	return true, "", cost
end

--- Spend Clout and raise `statKey` by one level. Returns ok, message, newLevel, cost.
function StatManager.ApplyLevelUp(profile, statKey, now)
	local ok, reason, cost = StatManager.CanLevelUp(profile, statKey, now)
	if not ok then
		return false, reason, StatManager.GetLevel(profile, statKey), cost
	end
	profile.Clout -= cost
	profile.Stats[statKey] = StatManager.GetLevel(profile, statKey) + 1
	local newLevel = profile.Stats[statKey]
	local lines = Config.Stats[statKey].LevelUpLines
	return true, lines[(newLevel % #lines) + 1], newLevel, cost
end

--- Grant `count` free levels (products / Head Start). Returns levels actually added.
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

---------------------------------------------------------------------------
-- Prestige (SERVER ONLY)
---------------------------------------------------------------------------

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

--- Prestige Points awarded for reaching prestige number `n`.
function StatManager.GetPrestigePointsAwarded(n)
	local pts = Config.PRESTIGE_POINTS_PER_PRESTIGE
	if Config.PRESTIGE_BONUS_POINT_EVERY > 0 and n % Config.PRESTIGE_BONUS_POINT_EVERY == 0 then
		pts += 1
	end
	return pts
end

--- Reset stats + Clout, bump Prestige, award points, apply Head Start.
--  Keeps passes, receipts, badges, perks, cosmetics, halo. Returns ok, message, pointsAwarded.
function StatManager.ApplyPrestige(profile, force)
	local ok, reason = StatManager.CanPrestige(profile, force)
	if not ok then
		return false, reason, 0
	end
	local headStart = StatManager.GetPerkRank(profile, "HeadStart") * Config.Perks.HeadStart.LevelsPerRank
	for _, key in ipairs(Config.STAT_ORDER) do
		profile.Stats[key] = math.min(Config.MAX_STAT_LEVEL, headStart)
	end
	profile.Clout = Config.STARTING_CLOUT
	profile.Boosts = {}
	profile.Prestige = (profile.Prestige or 0) + 1
	local pts = StatManager.GetPrestigePointsAwarded(profile.Prestige)
	profile.PrestigePoints = (profile.PrestigePoints or 0) + pts
	return true, ("Prestige %d! +%d%% Clout forever and %d Prestige Point%s. Reborn, still insufferable."):format(
		profile.Prestige, math.floor(Config.PRESTIGE_MULTIPLIER_PER_LEVEL * 100 + 0.5), pts, pts == 1 and "" or "s"), pts
end

---------------------------------------------------------------------------
-- Boost Shop (SERVER ONLY mutations)
---------------------------------------------------------------------------

--- Price in Clout right now (seconds of UNBOOSTED income, floored to MinPrice).
function StatManager.GetBoostPrice(profile, boostKey)
	local def = Config.Boosts[boostKey]
	if not def then
		return nil
	end
	return math.max(def.MinPrice, math.floor(StatManager.GetBaseIncomePerSecond(profile) * def.PriceSeconds + 0.5))
end

function StatManager.CanBuyBoost(profile, boostKey, now)
	local def = Config.Boosts[boostKey]
	if not def then
		return false, "Unknown boost.", 0
	end
	now = now_(now)
	local active = StatManager.GetActiveBoosts(profile, now)
	for key in pairs(active) do
		if key ~= boostKey and Config.Boosts[key].Slot == def.Slot then
			return false, ("%s is already running in that slot."):format(Config.Boosts[key].DisplayName), 0
		end
	end
	local price = StatManager.GetBoostPrice(profile, boostKey)
	if (profile.Clout or 0) < price then
		return false, ("Need %d Clout."):format(price), price
	end
	return true, "", price
end

--- Buys/extends a boost. Returns ok, message, price.
function StatManager.ApplyBuyBoost(profile, boostKey, now)
	now = now_(now)
	local ok, reason, price = StatManager.CanBuyBoost(profile, boostKey, now)
	if not ok then
		return false, reason, price
	end
	local def = Config.Boosts[boostKey]
	profile.Clout -= price
	profile.Boosts = profile.Boosts or {}
	local base = math.max(now, profile.Boosts[boostKey] or 0)
	profile.Boosts[boostKey] = base + def.Duration
	return true, ("%s %s active for %d min."):format(def.Emoji, def.DisplayName, math.floor((profile.Boosts[boostKey] - now) / 60 + 0.5)), price
end

---------------------------------------------------------------------------
-- Cosmetic Shop (SERVER ONLY mutations)
---------------------------------------------------------------------------

function StatManager.GetCosmeticPrice(profile, key)
	local def = Config.CosmeticsByKey[key]
	if not def then
		return nil
	end
	return math.max(def.MinPrice, math.floor(StatManager.GetBaseIncomePerSecond(profile) * def.PriceSeconds + 0.5))
end

function StatManager.OwnsCosmetic(profile, key)
	return profile.Cosmetics and profile.Cosmetics.Owned and profile.Cosmetics.Owned[key] == true
end

function StatManager.CanBuyCosmetic(profile, key)
	local def = Config.CosmeticsByKey[key]
	if not def then
		return false, "Unknown item.", 0
	end
	if StatManager.OwnsCosmetic(profile, key) then
		return false, "Already owned.", 0
	end
	if StatManager.GetTotalLevel(profile) < def.MinTotalLevel then
		return false, ("Unlocks at total level %d."):format(def.MinTotalLevel), 0
	end
	local price = StatManager.GetCosmeticPrice(profile, key)
	if (profile.Clout or 0) < price then
		return false, ("Need %d Clout."):format(price), price
	end
	return true, "", price
end

--- Buys and auto-equips. Returns ok, message, price.
function StatManager.ApplyBuyCosmetic(profile, key)
	local ok, reason, price = StatManager.CanBuyCosmetic(profile, key)
	if not ok then
		return false, reason, price
	end
	local def = Config.CosmeticsByKey[key]
	profile.Clout -= price
	profile.Cosmetics.Owned[key] = true
	profile.Cosmetics.Equipped[def.Slot] = key
	return true, ("%s %s acquired and equipped. Drip secured."):format(def.Emoji, def.DisplayName), price
end

--- Equip an owned cosmetic, or nil/"" to unequip the slot. Returns ok, message.
function StatManager.ApplyEquipCosmetic(profile, slot, key)
	if not table.find(Config.COSMETIC_SLOTS, slot) then
		return false, "Unknown slot."
	end
	if key == nil or key == "" then
		profile.Cosmetics.Equipped[slot] = nil
		return true, "Unequipped."
	end
	local def = Config.CosmeticsByKey[key]
	if not def or def.Slot ~= slot then
		return false, "Item doesn't fit that slot."
	end
	if not StatManager.OwnsCosmetic(profile, key) then
		return false, "You don't own that."
	end
	profile.Cosmetics.Equipped[slot] = key
	return true, ("Equipped %s."):format(def.DisplayName)
end

function StatManager.GetEquippedCosmetic(profile, slot)
	local key = profile.Cosmetics and profile.Cosmetics.Equipped and profile.Cosmetics.Equipped[slot]
	return key and Config.CosmeticsByKey[key] or nil
end

---------------------------------------------------------------------------
-- Prestige Shop (SERVER ONLY mutations)
---------------------------------------------------------------------------

--- Cost in Prestige Points of the NEXT rank, or nil if maxed.
function StatManager.GetPerkNextCost(profile, perkKey)
	local def = Config.Perks[perkKey]
	if not def then
		return nil
	end
	local rank = StatManager.GetPerkRank(profile, perkKey)
	if rank >= def.MaxRank then
		return nil
	end
	return def.CostPerRank[rank + 1]
end

function StatManager.CanBuyPerk(profile, perkKey)
	local def = Config.Perks[perkKey]
	if not def then
		return false, "Unknown perk.", 0
	end
	local cost = StatManager.GetPerkNextCost(profile, perkKey)
	if not cost then
		return false, "Max rank.", 0
	end
	if (profile.PrestigePoints or 0) < cost then
		return false, ("Need %d Prestige Point%s."):format(cost, cost == 1 and "" or "s"), cost
	end
	return true, "", cost
end

--- Returns ok, message, newRank.
function StatManager.ApplyBuyPerk(profile, perkKey)
	local ok, reason, cost = StatManager.CanBuyPerk(profile, perkKey)
	if not ok then
		return false, reason, StatManager.GetPerkRank(profile, perkKey)
	end
	local def = Config.Perks[perkKey]
	profile.PrestigePoints -= cost
	profile.Perks[perkKey] = StatManager.GetPerkRank(profile, perkKey) + 1
	return true, ("%s %s rank %d/%d."):format(def.Emoji, def.DisplayName, profile.Perks[perkKey], def.MaxRank), profile.Perks[perkKey]
end

---------------------------------------------------------------------------
-- Offline earnings (Auto-Farm pass and/or Offline Mogging perk)
---------------------------------------------------------------------------

--- Clout earned for `elapsedSeconds` offline, honouring the better of pass/perk.
function StatManager.GetOfflineEarnings(profile, elapsedSeconds)
	local rate, cap = 0, 0
	if profile.OwnedPasses and profile.OwnedPasses.AutoFarm then
		rate, cap = Config.AUTOFARM_OFFLINE_RATE, Config.AUTOFARM_OFFLINE_CAP_SECONDS
	end
	local perkRank = StatManager.GetPerkRank(profile, "OfflineMogging")
	if perkRank > 0 then
		local perk = Config.Perks.OfflineMogging
		local perkRate = perkRank * perk.RatePerRank
		if perkRate * math.min(elapsedSeconds, perk.CapSeconds) > rate * math.min(elapsedSeconds, cap) then
			rate, cap = perkRate, perk.CapSeconds
		end
	end
	if rate <= 0 then
		return 0, 0
	end
	local counted = math.clamp(elapsedSeconds, 0, cap)
	return math.floor(StatManager.GetBaseIncomePerSecond(profile) * rate * counted), counted
end

---------------------------------------------------------------------------
-- Daily streak
---------------------------------------------------------------------------

local function dayIndex(unix)
	return math.floor(unix / 86400)
end

--- Returns { CanClaim, Streak (after claiming), Amount, SecondsUntilNext }
function StatManager.GetDailyStatus(profile, now)
	now = now_(now)
	local daily = profile.Daily or { LastClaim = 0, Streak = 0 }
	local cfg = Config.DailyReward
	local canClaim = dayIndex(now) > dayIndex(daily.LastClaim or 0)
	local streak = daily.Streak or 0
	if (now - (daily.LastClaim or 0)) > cfg.StreakResetSeconds then
		streak = 0
	end
	local nextStreak = streak + 1
	local minutes = cfg.StreakMinutesOfIncome[math.min(nextStreak, #cfg.StreakMinutesOfIncome)]
	local amount = math.max(cfg.MinimumClout, math.floor(StatManager.GetBaseIncomePerSecond(profile) * minutes * 60))
	local secondsUntilNext = canClaim and 0 or ((dayIndex(now) + 1) * 86400 - now)
	return {
		CanClaim = canClaim,
		Streak = nextStreak,
		CurrentStreak = streak,
		Amount = amount,
		Minutes = minutes,
		SecondsUntilNext = secondsUntilNext,
	}
end

--- Returns ok, message, amount.
function StatManager.ApplyClaimDaily(profile, now)
	now = now_(now)
	local status = StatManager.GetDailyStatus(profile, now)
	if not status.CanClaim then
		return false, ("Come back in %dh %dm."):format(status.SecondsUntilNext // 3600, (status.SecondsUntilNext % 3600) // 60), 0
	end
	profile.Daily = profile.Daily or {}
	profile.Daily.LastClaim = now
	profile.Daily.Streak = status.Streak
	StatManager.AddClout(profile, status.Amount)
	return true, ("Day %d streak: +%d Clout (%d min of income). See you tomorrow, king."):format(status.Streak, status.Amount, status.Minutes), status.Amount
end

---------------------------------------------------------------------------
-- Snapshot for the client
---------------------------------------------------------------------------

function StatManager.BuildSnapshot(profile, now)
	now = now_(now)
	local totalMult, breakdown = StatManager.GetTotalMultiplier(profile, now)
	local _, divCount = StatManager.GetDiversificationMultiplier(profile)
	local discount = StatManager.GetCostDiscount(profile, now)

	local stats = {}
	for _, key in ipairs(Config.STAT_ORDER) do
		local level = StatManager.GetLevel(profile, key)
		stats[key] = {
			Level = level,
			NextCost = level < Config.MAX_STAT_LEVEL and StatManager.GetCost(key, level, discount) or nil,
			Maxed = level >= Config.MAX_STAT_LEVEL,
		}
	end

	local boosts = {}
	for key, remaining in pairs(StatManager.GetActiveBoosts(profile, now)) do
		boosts[key] = { Remaining = remaining }
	end
	local boostPrices = {}
	for _, key in ipairs(Config.BOOST_ORDER) do
		boostPrices[key] = StatManager.GetBoostPrice(profile, key)
	end

	local cosmeticPrices = {}
	for _, item in ipairs(Config.Cosmetics) do
		cosmeticPrices[item.Key] = StatManager.GetCosmeticPrice(profile, item.Key)
	end

	local perks = {}
	for _, key in ipairs(Config.PERK_ORDER) do
		perks[key] = { Rank = StatManager.GetPerkRank(profile, key), NextCost = StatManager.GetPerkNextCost(profile, key) }
	end

	return {
		Clout = math.floor(profile.Clout or 0),
		Stats = stats,
		TotalLevel = StatManager.GetTotalLevel(profile),
		Prestige = profile.Prestige or 0,
		PrestigePoints = profile.PrestigePoints or 0,
		IncomePerSecond = StatManager.GetIncomePerSecond(profile, now),
		TapReward = StatManager.GetStationReward(profile, nil, now),
		TotalMultiplier = totalMult,
		Multipliers = breakdown,
		DiversifiedStats = divCount,
		CostDiscount = discount,
		Title = StatManager.GetTitle(profile),
		MogScore = StatManager.GetMogScore(profile),
		HaloUnlocked = profile.HaloUnlocked == true,
		HaloThreshold = Config.HALO_TOTAL_LEVEL_THRESHOLD,
		HaloColor = profile.HaloColor or "Default",
		CanPrestige = (StatManager.CanPrestige(profile, false)),
		OwnedPasses = profile.OwnedPasses or {},
		Badges = profile.Badges or {},
		Boosts = boosts,
		BoostPrices = boostPrices,
		Cosmetics = {
			Owned = (profile.Cosmetics and profile.Cosmetics.Owned) or {},
			Equipped = (profile.Cosmetics and profile.Cosmetics.Equipped) or {},
			Prices = cosmeticPrices,
		},
		Perks = perks,
		Daily = StatManager.GetDailyStatus(profile, now),
	}
end

return StatManager
