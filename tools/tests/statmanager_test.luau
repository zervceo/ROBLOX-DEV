local Config = require("./Config")
local SM = require("./StatManager")
local function expect(cond, msg) if not cond then error("FAIL: " .. msg) end print("ok  " .. msg) end
local function newProfile()
	local stats = {}
	for _, k in ipairs(Config.STAT_ORDER) do stats[k] = 0 end
	return { Clout = 0, Stats = stats, Prestige = 0, PrestigePoints = 0, Perks = {}, Boosts = {},
		Cosmetics = { Owned = {}, Equipped = {} }, Daily = { LastClaim = 0, Streak = 0 },
		OwnedPasses = {}, HaloUnlocked = false, HaloColor = "Default", Badges = {} }
end
local NOW = 1700000000

-- Phase 1 regression
expect(SM.GetCost("Physique", 0) == 10, "base cost")
expect(SM.GetCost("Physique", 50) > SM.GetCost("Physique", 49), "cost increases")
local c10, n10 = SM.GetCumulativeCost("IQ", 95, 10)
expect(n10 == 5 and c10 > 0, "cumulative caps at max")
local p = newProfile()
local ok, msg = SM.ApplyLevelUp(p, "Aura", NOW)
expect(not ok and msg:find("Need"), "cannot level with 0 Clout")
p.Clout = 15; ok = SM.ApplyLevelUp(p, "Aura", NOW)
expect(ok and p.Stats.Aura == 1 and p.Clout == 0, "level up spends cost")
p = newProfile()
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 10 end
expect(SM.GetDiversificationMultiplier(p) == 1, "level 10 not above threshold")
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 11 end
local m, cnt = SM.GetDiversificationMultiplier(p)
expect(math.abs(m - 1.5) < 1e-9 and cnt == 5, "x1.5 cap")
p.Prestige = 2; p.OwnedPasses.DoubleClout = true
local total, br = SM.GetTotalMultiplier(p, NOW)
expect(math.abs(total - (1.5 * 1.2 * 2)) < 1e-9 and br.Perks == 1 and br.Boost == 1, "multiplier stack incl. perks/boost identity")
p = newProfile(); for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 40 end
expect(SM.MeetsHaloThreshold(p) and SM.GetTitle(p) == "Sigma" and SM.GetMogScore(p) == 200, "halo/title/score at 200")
expect(not SM.ApplyPrestige(newProfile(), false), "no prestige below threshold")
local p3 = newProfile(); p3.Stats.Drip = 1
expect(SM.ApplyPrestige(p3, true) and p3.Prestige == 1, "rebirth skip")
local p4 = newProfile(); p4.Stats.Physique = 95
expect(SM.AddLevels(p4, "Physique", 10) == 5, "AddLevels capped")
expect(SM.GetTitleForScore(400) == "Final Boss", "title by score")

-- Economy v2
p = newProfile()
expect(SM.GetCost("Physique", 1) == math.floor(10 * 1.112 + 0.5), "growth 1.112")
expect(SM.GetCost("Physique", 10, 0.5) == math.floor(10 * 1.112^10 * 0.5 + 0.5), "discount applied")
expect(math.abs(SM.GetIncomePerSecond(p, NOW) - 1) < 1e-9, "income 1/s at level 0")
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 20 end
expect(math.abs(SM.GetIncomePerSecond(p, NOW) - (1.01^100 * 1.5)) < 1e-6, "income compounds and diversifies")
expect(SM.GetStationReward(p, "IQ", NOW) == math.floor(SM.GetIncomePerSecond(p, NOW) * 3 + 0.5), "tap = 3s of income")

-- Boosts
p = newProfile(); p.Clout = 1000
expect(SM.GetBoostPrice(p, "GrindJuice") == 180, "boost price = 180s of income")
ok, msg = SM.ApplyBuyBoost(p, "GrindJuice", NOW)
expect(ok and p.Clout == 820 and p.Boosts.GrindJuice == NOW + 600, "buy boost sets expiry")
expect(math.abs(SM.GetIncomePerSecond(p, NOW) - 2) < 1e-9, "boost doubles income")
ok, msg = SM.ApplyBuyBoost(p, "CloutMagnet", NOW)
expect(not ok and msg:find("already"), "slot conflict refused")
ok = SM.ApplyBuyBoost(p, "GrindJuice", NOW + 100)
expect(ok and p.Boosts.GrindJuice == NOW + 1200, "rebuy extends")
expect(SM.GetBoostPrice(p, "GrindJuice") == 180, "boost price uses unboosted income")
expect(next(SM.GetActiveBoosts(p, NOW + 5000)) == nil and p.Boosts.GrindJuice == nil, "expired boost pruned")
ok = SM.ApplyBuyBoost(p, "SigmaFocus", NOW)
expect(ok and math.abs(SM.GetCostDiscount(p, NOW) - 0.15) < 1e-9, "discount boost")
SM.ApplyBuyBoost(p, "RizzSpray", NOW)
expect(SM.GetBoostTapMultiplier(p, NOW) == 3, "tap boost x3")

-- Cosmetics
p = newProfile(); p.Clout = 100000
ok, msg = SM.ApplyBuyCosmetic(p, "Trail_Rainbow")
expect(not ok and msg:find("total level"), "cosmetic level gate")
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 5 end
local expectedPrice = math.max(500, math.floor(SM.GetBaseIncomePerSecond(p) * 600 + 0.5))
expect(SM.GetCosmeticPrice(p, "Trail_Rainbow") == expectedPrice and expectedPrice > 500, "cosmetic price = 600s of income above floor")
expect(SM.GetCosmeticPrice(newProfile(), "Trail_Rainbow") == 600, "cosmetic price at level 0 = 600s * 1/s")
ok = SM.ApplyBuyCosmetic(p, "Trail_Rainbow")
expect(ok and p.Cosmetics.Owned.Trail_Rainbow and p.Cosmetics.Equipped.Trail == "Trail_Rainbow" and p.Clout == 100000 - expectedPrice, "buy + auto-equip")
expect(not SM.ApplyBuyCosmetic(p, "Trail_Rainbow"), "no double buy")
ok = SM.ApplyEquipCosmetic(p, "Trail", nil)
expect(ok and p.Cosmetics.Equipped.Trail == nil, "unequip")
expect(not SM.ApplyEquipCosmetic(p, "Trail", "Trail_Fire"), "cannot equip unowned")
expect(not SM.ApplyEquipCosmetic(p, "NameColor", "Trail_Rainbow"), "slot mismatch")
expect(SM.ApplyEquipCosmetic(p, "Trail", "Trail_Rainbow") and SM.GetEquippedCosmetic(p, "Trail").Key == "Trail_Rainbow", "re-equip")

-- Perks
p = newProfile(); p.PrestigePoints = 3
expect(SM.GetPerkNextCost(p, "CompoundInterest") == 1, "perk rank1 cost")
SM.ApplyBuyPerk(p, "CompoundInterest"); ok = SM.ApplyBuyPerk(p, "CompoundInterest")
expect(ok and p.Perks.CompoundInterest == 2 and p.PrestigePoints == 1, "two ranks bought")
expect(math.abs(SM.GetPerkIncomeMultiplier(p) - 1.10) < 1e-9, "perk income +10%")
expect(not SM.ApplyBuyPerk(p, "CompoundInterest"), "cannot afford rank 3")
p.PrestigePoints = 100
for _ = 1, 10 do SM.ApplyBuyPerk(p, "BulkDiscount") end
expect(p.Perks.BulkDiscount == 5 and SM.GetPerkNextCost(p, "BulkDiscount") == nil, "perk caps at MaxRank")
expect(math.abs(SM.GetCostDiscount(p, NOW) - 0.15) < 1e-9, "5 ranks = 15% discount")
p.Clout = 10000; SM.ApplyBuyBoost(p, "SigmaFocus", NOW)
expect(math.abs(SM.GetCostDiscount(p, NOW) - 0.30) < 1e-9, "perk + boost discounts stack")
for _ = 1, 5 do SM.ApplyBuyPerk(p, "TapMastery") end
expect(SM.GetStationReward(p, "IQ", NOW) == math.floor(SM.GetIncomePerSecond(p, NOW) * 8 + 0.5), "tap mastery +5s")

-- Prestige points + head start
p = newProfile(); for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 40 end
local okP, msgP, pts = SM.ApplyPrestige(p, false)
expect(okP and pts == 1 and p.PrestigePoints == 1, "first prestige = 1 point")
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 40 end; SM.ApplyPrestige(p, false)
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 40 end
okP, msgP, pts = SM.ApplyPrestige(p, false)
expect(pts == 2 and p.PrestigePoints == 4, "3rd prestige bonus point")
p.PrestigePoints = 10; SM.ApplyBuyPerk(p, "HeadStart"); SM.ApplyBuyPerk(p, "HeadStart")
for _, k in ipairs(Config.STAT_ORDER) do p.Stats[k] = 40 end
SM.ApplyPrestige(p, false)
expect(p.Stats.Aura == 10 and SM.GetTotalLevel(p) == 50, "head start rank 2 = +10 each")
expect(next(p.Boosts) == nil, "prestige clears boosts")

-- Offline
p = newProfile()
expect(SM.GetOfflineEarnings(p, 3600) == 0, "no pass/perk = no offline")
p.OwnedPasses.AutoFarm = true
expect(SM.GetOfflineEarnings(p, 10 * 3600) == math.floor(0.5 * 8 * 3600), "pass: 50% capped 8h")
p.OwnedPasses.AutoFarm = nil; p.Perks.OfflineMogging = 3
expect(SM.GetOfflineEarnings(p, 10 * 3600) == math.floor(0.3 * 7200), "perk: 30% capped 2h")

-- Daily
p = newProfile()
local st = SM.GetDailyStatus(p, NOW)
expect(st.CanClaim and st.Streak == 1 and st.Amount == 600, "day 1 amount")
ok, msg = SM.ApplyClaimDaily(p, NOW)
expect(ok and p.Clout == 600 and p.Daily.Streak == 1, "claim day 1")
expect(not SM.ApplyClaimDaily(p, NOW + 60), "no second claim same day")
st = SM.GetDailyStatus(p, NOW + 86400)
expect(st.CanClaim and st.Streak == 2 and st.Minutes == 15, "next day streak 2")
st = SM.GetDailyStatus(p, NOW + 3 * 86400)
expect(st.CanClaim and st.Streak == 1, "48h gap resets streak")

-- Snapshot
p = newProfile(); p.Clout = 5000; SM.ApplyBuyBoost(p, "GrindJuice", NOW)
local snap = SM.BuildSnapshot(p, NOW)
expect(snap.Boosts.GrindJuice.Remaining == 600 and snap.BoostPrices.GrindJuice == 180, "snapshot boosts")
expect(snap.Perks.HeadStart.Rank == 0 and snap.Perks.HeadStart.NextCost == 2, "snapshot perks")
expect(snap.Daily.CanClaim == true and snap.Cosmetics.Prices.Trail_Rainbow == 600, "snapshot daily + prices")
expect(snap.TapReward == 6 and math.abs(snap.Multipliers.Boost - 2) < 1e-9, "snapshot tap reward + boost")

-- Config sanity
for _, k in ipairs(Config.PERK_ORDER) do expect(#Config.Perks[k].CostPerRank == Config.Perks[k].MaxRank, "perk " .. k .. " cost table") end
for _, item in ipairs(Config.Cosmetics) do expect(table.find(Config.COSMETIC_SLOTS, item.Slot) ~= nil, "cosmetic " .. item.Key .. " slot") end
for _, k in ipairs(Config.SHOP_ORDER) do expect(Config.Shops[k].Panel ~= nil, "shop " .. k .. " panel") end
for _, k in ipairs(Config.STAT_ORDER) do expect(Config.DeveloperProductsByKey["Levels_" .. k] ~= nil, "level bundle " .. k) end
print("\nALL TESTS PASSED")
