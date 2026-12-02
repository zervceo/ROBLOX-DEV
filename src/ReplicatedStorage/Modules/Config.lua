--[[
	Config  (ModuleScript)
	Location: ReplicatedStorage/Modules/Config

	Single source of truth for every tunable number, name, flavor line and
	asset ID in Mogging Simulator. Both the server and the client require it,
	so NEVER put secrets or server-only logic here.

	Everything a designer or the Phase-2 visual pass will want to tweak lives
	in this file: stat definitions, cost curve, diversification bonus, Halo
	thresholds, title tiers, monetization IDs, visual tier tables.

	Sections:
	  1. Data / persistence
	  2. Economy (Clout income, stations)
	  3. Stats + cost curve + Diversification Bonus
	  4. Halo Effect / titles / prestige
	  5. Monetization (Game Passes, Developer Products)
	  6. Visual tier tables (placeholder asset IDs — VISUAL POLISH TODO)
	  7. NPC reactions
]]

local Config = {}

---------------------------------------------------------------------------
-- 1. DATA / PERSISTENCE
---------------------------------------------------------------------------
Config.DATA_VERSION = 1                              -- bump when the profile schema changes
Config.DATASTORE_NAME = "MoggingSim_PlayerData_v1"   -- DataStoreService key
Config.LEADERBOARD_STORE_NAME = "MoggingSim_MogScore_v1" -- OrderedDataStore key
Config.AUTOSAVE_INTERVAL = 60                        -- seconds between autosaves
Config.DATASTORE_MAX_RETRIES = 5                     -- attempts before giving up
Config.DATASTORE_RETRY_BASE_DELAY = 1                -- seconds; doubles each retry (1,2,4,8,16)
Config.KICK_ON_LOAD_FAILURE = true                   -- safer than letting an unsaved session overwrite data
Config.LEADERBOARD_REFRESH_INTERVAL = 60             -- seconds between leaderboard pulls
Config.LEADERBOARD_TOP_N = 10
Config.LEADERBOARD_RANK_SCAN_DEPTH = 100             -- how deep we scan to find the player's own rank
Config.MAX_STORED_RECEIPTS = 200                     -- processed PurchaseIds kept for idempotency

---------------------------------------------------------------------------
-- 2. ECONOMY
-- Tuned with tools/economy_sim.py (keep both in sync). Target: a hyper-active
-- tapper needs ~21 h to max all five tracks once; an engaged player ~35 h;
-- a pure idler ~62 h. 2x pass + boosts roughly halve that. Prestige loops
-- extend the game well past the first max.
---------------------------------------------------------------------------
Config.STARTING_CLOUT = 50
Config.BASE_CLOUT_PER_SECOND = 1                     -- passive income at total level 0, before multipliers
Config.INCOME_GROWTH_PER_LEVEL = 1.010               -- every stat level compounds income by +1%
Config.INCOME_TICK = 1                               -- seconds between passive income grants
Config.SNAPSHOT_PUSH_INTERVAL = 1                    -- seconds between server->client data pushes

-- Stations ("mirror", "library", "ring light"...). One tap pays TAP_WORTH_SECONDS of your
-- current passive income, so tapping stays worthwhile at every stage of the game.
Config.TAP_WORTH_SECONDS = 3
Config.STATION_TAP_COOLDOWN = 1.0                    -- seconds, per player per station
Config.STATION_PROMPT_HOLD_DURATION = 0              -- 0 = instant tap
Config.AUTO_CREATE_PLACEHOLDER_STATIONS = true       -- server spawns plain Parts if Workspace.Stations is missing them
Config.AUTO_CREATE_PLACEHOLDER_SHOPS = true          -- same for Workspace.Shops kiosks

---------------------------------------------------------------------------
-- 3. STATS
---------------------------------------------------------------------------
Config.MAX_STAT_LEVEL = 100                          -- per track
Config.COST_GROWTH = 1.112                           -- cost = BaseCost * COST_GROWTH ^ level  (see tools/economy_sim.py)
Config.MAX_COST_DISCOUNT = 0.50                      -- perks + boosts can never discount more than this
Config.DIVERSIFICATION_LEVEL_THRESHOLD = 10          -- a stat counts once its level is ABOVE this
Config.DIVERSIFICATION_BONUS_PER_STAT = 0.10         -- multiplier = 1 + 0.1 * statsAboveThreshold (caps 1.5x with 5 stats)

-- Fixed display order for tabs, HUD, leaderboard breakdowns.
Config.STAT_ORDER = { "Physique", "IQ", "Aura", "Drip", "Confidence" }

Config.Stats = {
	Physique = {
		DisplayName = "Physique",
		Emoji = "💪",
		Theme = "Gym / gains",
		BaseCost = 10,
		StationName = "PhysiqueStation",       -- Workspace/Stations/<StationName>
		StationLabel = "Mirror",
		StationPrompt = "Flex in the mirror",
		Flavor = "Lift. Mew. Repeat. The mirror is your only friend.",
		-- Shown as a toast on level-up. Picked by level % #lines.
		LevelUpLines = {
			"you're literally built different now",
			"gains acquired. NPCs are shaking",
			"the mirror just said 'wow'",
			"mewing streak: unbroken",
		},
		PlaceholderStationPosition = Vector3.new(-30, 2, 0),
	},
	IQ = {
		DisplayName = "IQ (Brainmaxxing)",
		Emoji = "🧠",
		Theme = "Nerd-to-genius",
		BaseCost = 12,
		StationName = "IQStation",
		StationLabel = "Library",
		StationPrompt = "Read a whole book (speedrun)",
		Flavor = "You read one Wikipedia article and now you're insufferable.",
		LevelUpLines = {
			"your brain is now wrinkly (positive)",
			"you understood a meme from 2014",
			"IQ up. ratio'd a professor",
			"big brain moment detected",
		},
		PlaceholderStationPosition = Vector3.new(-15, 2, 0),
	},
	Aura = {
		DisplayName = "Aura / Rizz",
		Emoji = "✨",
		Theme = "Charisma / drip",
		BaseCost = 15,
		StationName = "AuraStation",
		StationLabel = "Ring Light",
		StationPrompt = "Pose for the ring light",
		Flavor = "Unspoken rizz. +1000 aura every time you don't say anything.",
		LevelUpLines = {
			"+1000 aura",
			"you walked into the room and the room noticed",
			"unspoken rizz intensifies",
			"someone just said 'who IS that'",
		},
		PlaceholderStationPosition = Vector3.new(0, 2, 0),
	},
	Drip = {
		DisplayName = "Drip / Style",
		Emoji = "🧥",
		Theme = "Fashion",
		BaseCost = 15,
		StationName = "DripStation",
		StationLabel = "Fit Check",
		StationPrompt = "Do a fit check",
		Flavor = "Your outfit costs more than your rent. You don't pay rent.",
		LevelUpLines = {
			"fit check: passed",
			"your shoes just got their own fan account",
			"drip too hard, puddles forming",
			"the fit is fitting",
		},
		PlaceholderStationPosition = Vector3.new(15, 2, 0),
	},
	Confidence = {
		DisplayName = "Confidence",
		Emoji = "😎",
		Theme = "Social dominance (cosmetic only)",
		BaseCost = 20,
		StationName = "ConfidenceStation",
		StationLabel = "Podium",
		StationPrompt = "Give an unprompted TED talk",
		Flavor = "You maintain eye contact for 11 seconds. Legally too long.",
		LevelUpLines = {
			"you just said 'no' to someone. growth.",
			"walked in like you owned the place (you don't)",
			"main character energy rising",
			"sigma grindset confirmed",
		},
		PlaceholderStationPosition = Vector3.new(30, 2, 0),
	},
}

---------------------------------------------------------------------------
-- 4. HALO EFFECT / TITLES / PRESTIGE
---------------------------------------------------------------------------
Config.HALO_TOTAL_LEVEL_THRESHOLD = 200              -- combined level across all tracks
Config.PRESTIGE_MULTIPLIER_PER_LEVEL = 0.10          -- permanent +10% Clout income per prestige
Config.PRESTIGE_POINTS_PER_PRESTIGE = 1              -- Prestige Shop currency earned per prestige
Config.PRESTIGE_BONUS_POINT_EVERY = 3                -- +1 extra point on every 3rd prestige
Config.MAX_PRESTIGE = 100
Config.PRESTIGE_BADGE_ID = 0                         -- TODO: set a real BadgeService ID (0 = disabled)
Config.PRESTIGE_MOG_SCORE_BONUS = Config.HALO_TOTAL_LEVEL_THRESHOLD -- score kept per prestige so resets never drop rank

-- Leaderboard titles by combined level. Sorted ascending; the highest row <= total wins.
-- Everything here is purely cosmetic/status (Roblox anti-harassment safe).
Config.Titles = {
	{ MinTotalLevel = 0,   Title = "NPC" },
	{ MinTotalLevel = 25,  Title = "Looksmaxxer" },
	{ MinTotalLevel = 60,  Title = "Mogger" },
	{ MinTotalLevel = 120, Title = "Certified Rizzler" },
	{ MinTotalLevel = 200, Title = "Sigma" },            -- Halo unlock tier
	{ MinTotalLevel = 300, Title = "Gigachad" },
	{ MinTotalLevel = 400, Title = "Final Boss" },
	{ MinTotalLevel = 500, Title = "Literally Him" },
}
-- Prefix stacked in front of the title once prestiged, e.g. "★3 Final Boss"
Config.PRESTIGE_TITLE_PREFIX = "★"

---------------------------------------------------------------------------
-- 5. MONETIZATION
-- Policy notes (keep these true when extending):
--  * All purchases are accelerative, never required to progress. Every stat
--    can be maxed and Halo reached with free passive income + stations.
--  * No loot boxes / randomized paid rewards exist. If one is ever added,
--    Roblox policy requires disclosing odds in-experience BEFORE purchase.
--  * No paid mechanic affects another player's gameplay (status only).
--  * Receipts are stored in the player's profile so grants are idempotent
--    across server restarts (see MonetizationService.ProcessReceipt).
---------------------------------------------------------------------------

-- Game Passes (one-time). Set Id to the real pass ID from the Creator Dashboard.
-- Key is what code refers to; Id = 0 disables the pass (never granted, never prompted).
Config.GamePasses = {
	DoubleClout = {
		Id = 0,
		DisplayName = "2x Clout Forever",
		Description = "Permanently doubles all Clout income. Mog at twice the speed.",
		Multiplier = 2,
	},
	AutoFarm = {
		Id = 0,
		DisplayName = "Auto-Farm",
		Description = "Earn capped Clout while offline (max 8 hours per login).",
	},
	HaloColors = {
		Id = 0,
		DisplayName = "Exclusive Halo Colors",
		Description = "Unlock exclusive color variants for your Halo.",
	},
	VIP = {
		Id = 0,
		DisplayName = "VIP",
		Description = "VIP badge on the leaderboard + [VIP] chat tag.",
	},
}
Config.GAMEPASS_ORDER = { "DoubleClout", "AutoFarm", "HaloColors", "VIP" }

Config.AUTOFARM_OFFLINE_CAP_SECONDS = 8 * 3600       -- capped offline earnings
Config.AUTOFARM_OFFLINE_RATE = 0.5                   -- offline income = 50% of live rate

-- Developer Products (repeatable). Set Id to the real product ID.
-- Kind drives the grant handler in MonetizationService:
--   "Clout"       -> adds Amount Clout
--   "StatLevels"  -> adds Amount levels to Stat (capped at MAX_STAT_LEVEL)
--   "RebirthSkip" -> performs a prestige immediately (requires at least 1 stat level so it's not a no-op)
Config.DeveloperProducts = {
	{ Key = "Clout_Small",  Id = 0, Kind = "Clout", Amount = 1000,   DisplayName = "Clout Pouch (1,000)" },
	{ Key = "Clout_Medium", Id = 0, Kind = "Clout", Amount = 6000,   DisplayName = "Clout Stack (6,000)" },
	{ Key = "Clout_Large",  Id = 0, Kind = "Clout", Amount = 30000,  DisplayName = "Clout Vault (30,000)" },
	{ Key = "Clout_Whale",  Id = 0, Kind = "Clout", Amount = 200000, DisplayName = "Clout Ocean (200,000) 🐋" },

	{ Key = "Levels_Physique",   Id = 0, Kind = "StatLevels", Stat = "Physique",   Amount = 10, DisplayName = "+10 Physique Levels" },
	{ Key = "Levels_IQ",         Id = 0, Kind = "StatLevels", Stat = "IQ",         Amount = 10, DisplayName = "+10 IQ Levels" },
	{ Key = "Levels_Aura",       Id = 0, Kind = "StatLevels", Stat = "Aura",       Amount = 10, DisplayName = "+10 Aura Levels" },
	{ Key = "Levels_Drip",       Id = 0, Kind = "StatLevels", Stat = "Drip",       Amount = 10, DisplayName = "+10 Drip Levels" },
	{ Key = "Levels_Confidence", Id = 0, Kind = "StatLevels", Stat = "Confidence", Amount = 10, DisplayName = "+10 Confidence Levels" },

	{ Key = "RebirthSkip", Id = 0, Kind = "RebirthSkip", DisplayName = "Rebirth Skip (instant prestige)" },
}

-- Lookup helpers built once at require time.
Config.DeveloperProductsByKey = {}
Config.DeveloperProductsById = {}
for _, product in ipairs(Config.DeveloperProducts) do
	Config.DeveloperProductsByKey[product.Key] = product
	if product.Id ~= 0 then
		if Config.DeveloperProductsById[product.Id] then
			warn(("[Config] Duplicate developer product Id %d (%s)"):format(product.Id, product.Key))
		end
		Config.DeveloperProductsById[product.Id] = product
	end
end

---------------------------------------------------------------------------
-- 5b. CLOUT SHOPS (soft-currency sinks that keep the long game interesting)
--
-- Prices are expressed in SECONDS OF CURRENT INCOME ("PriceSeconds") instead
-- of flat Clout, so every shop stays relevant from level 1 to prestige 50
-- without rebalancing. Flat minimums stop early-game prices rounding to 0.
---------------------------------------------------------------------------

-- Boost Shop: timed multipliers. One active boost per Slot; re-buying the same
-- boost extends its timer, a different boost in a busy slot is refused.
Config.Boosts = {
	GrindJuice = {
		DisplayName = "Grind Juice", Emoji = "🧃", Slot = "Income",
		Description = "2x all Clout income for 10 minutes. Tastes like ambition.",
		IncomeMultiplier = 2, Duration = 600, PriceSeconds = 180, MinPrice = 100,
	},
	CloutMagnet = {
		DisplayName = "Clout Magnet", Emoji = "🧲", Slot = "Income",
		Description = "+50% Clout income for 30 minutes. Low effort, long payoff.",
		IncomeMultiplier = 1.5, Duration = 1800, PriceSeconds = 300, MinPrice = 150,
	},
	RizzSpray = {
		DisplayName = "Rizz Spray", Emoji = "💨", Slot = "Tap",
		Description = "3x station tap rewards for 5 minutes. Smells like confidence.",
		TapMultiplier = 3, Duration = 300, PriceSeconds = 120, MinPrice = 80,
	},
	SigmaFocus = {
		DisplayName = "Sigma Focus", Emoji = "🧘", Slot = "Discount",
		Description = "Stat levels cost 15% less for 10 minutes. Lock in.",
		CostDiscount = 0.15, Duration = 600, PriceSeconds = 240, MinPrice = 120,
	},
}
Config.BOOST_ORDER = { "GrindJuice", "CloutMagnet", "RizzSpray", "SigmaFocus" }

-- Cosmetic Shop: permanent flex items, gated by total level so they double as
-- progression milestones. Slot = one equipped per slot. Data is read by
-- AvatarVisuals.ApplyCosmetics — VISUAL POLISH TODO: real textures/meshes.
Config.Cosmetics = {
	{ Key = "Trail_Rainbow", Slot = "Trail", DisplayName = "Rainbow Trail", Emoji = "🌈", PriceSeconds = 600,  MinPrice = 500,   MinTotalLevel = 25,
		Data = { Colors = { Color3.fromRGB(255, 80, 80), Color3.fromRGB(255, 220, 80), Color3.fromRGB(80, 255, 120), Color3.fromRGB(80, 160, 255), Color3.fromRGB(200, 80, 255) } } },
	{ Key = "Trail_Fire",    Slot = "Trail", DisplayName = "Fire Trail",    Emoji = "🔥", PriceSeconds = 900,  MinPrice = 2000,  MinTotalLevel = 75,
		Data = { Colors = { Color3.fromRGB(255, 200, 40), Color3.fromRGB(255, 90, 20) } } },
	{ Key = "Trail_Void",    Slot = "Trail", DisplayName = "Void Trail",    Emoji = "🕳️", PriceSeconds = 1200, MinPrice = 8000,  MinTotalLevel = 150,
		Data = { Colors = { Color3.fromRGB(40, 0, 60), Color3.fromRGB(0, 0, 0) } } },
	{ Key = "Trail_Money",   Slot = "Trail", DisplayName = "Money Trail",   Emoji = "💸", PriceSeconds = 1800, MinPrice = 20000, MinTotalLevel = 250,
		Data = { Colors = { Color3.fromRGB(60, 200, 90), Color3.fromRGB(230, 255, 230) } } },

	{ Key = "Name_Gold",  Slot = "NameColor", DisplayName = "Gold Name",  Emoji = "🥇", PriceSeconds = 600,  MinPrice = 1000, MinTotalLevel = 50,  Data = { Color = Color3.fromRGB(255, 215, 0) } },
	{ Key = "Name_Pink",  Slot = "NameColor", DisplayName = "Pink Name",  Emoji = "🩷", PriceSeconds = 600,  MinPrice = 3000, MinTotalLevel = 100, Data = { Color = Color3.fromRGB(255, 120, 200) } },
	{ Key = "Name_Neon",  Slot = "NameColor", DisplayName = "Neon Name",  Emoji = "🟢", PriceSeconds = 900,  MinPrice = 9000, MinTotalLevel = 200, Data = { Color = Color3.fromRGB(80, 255, 120) } },

	{ Key = "Aura_Hearts",  Slot = "AuraShape", DisplayName = "Heart Aura",  Emoji = "💗", PriceSeconds = 900,  MinPrice = 1500,  MinTotalLevel = 60,  Data = { TextureId = 0, SizeScale = 1.5, Color = Color3.fromRGB(255, 120, 160) } },
	{ Key = "Aura_Dollar",  Slot = "AuraShape", DisplayName = "Dollar Aura", Emoji = "💵", PriceSeconds = 1200, MinPrice = 5000,  MinTotalLevel = 120, Data = { TextureId = 0, SizeScale = 1.8, Color = Color3.fromRGB(120, 220, 120) } },
	{ Key = "Aura_Skulls",  Slot = "AuraShape", DisplayName = "Skull Aura",  Emoji = "💀", PriceSeconds = 1800, MinPrice = 15000, MinTotalLevel = 220, Data = { TextureId = 0, SizeScale = 2.2, Color = Color3.fromRGB(230, 230, 230) } },

	{ Key = "Emote_Dance",  Slot = "Emote", DisplayName = "Dance Emote",  Emoji = "🕺", PriceSeconds = 300, MinPrice = 300,  MinTotalLevel = 40,  Data = { Emote = "dance2" } },
	{ Key = "Emote_Flex",   Slot = "Emote", DisplayName = "Flex Emote",   Emoji = "💪", PriceSeconds = 600, MinPrice = 2500, MinTotalLevel = 90,  Data = { Emote = "flex" } },
	{ Key = "Emote_Griddy", Slot = "Emote", DisplayName = "Griddy Emote", Emoji = "🏈", PriceSeconds = 900, MinPrice = 7000, MinTotalLevel = 180, Data = { Emote = "griddy" } },
}
Config.COSMETIC_SLOTS = { "Trail", "NameColor", "AuraShape", "Emote" }
Config.CosmeticsByKey = {}
for _, item in ipairs(Config.Cosmetics) do
	Config.CosmeticsByKey[item.Key] = item
end

-- Prestige Shop: spend Prestige Points on permanent ranked perks. CostPerRank[i]
-- is the price of rank i. These make each prestige run faster than the last,
-- which is the long-term carrot once all five stats have been maxed once.
Config.Perks = {
	CompoundInterest = {
		DisplayName = "Compound Interest", Emoji = "📈",
		Description = "+5% Clout income per rank.",
		MaxRank = 10, CostPerRank = { 1, 1, 2, 2, 3, 3, 4, 4, 5, 5 }, IncomePerRank = 0.05,
	},
	BulkDiscount = {
		DisplayName = "Bulk Discount", Emoji = "🏷️",
		Description = "Stat levels cost 3% less per rank.",
		MaxRank = 5, CostPerRank = { 1, 2, 3, 4, 5 }, DiscountPerRank = 0.03,
	},
	HeadStart = {
		DisplayName = "Head Start", Emoji = "🚀",
		Description = "Begin every prestige with +5 levels in each stat per rank.",
		MaxRank = 4, CostPerRank = { 2, 3, 4, 5 }, LevelsPerRank = 5,
	},
	OfflineMogging = {
		DisplayName = "Offline Mogging", Emoji = "😴",
		Description = "Earn 10% of your income per rank while offline (2h cap). No pass needed.",
		MaxRank = 3, CostPerRank = { 2, 3, 4 }, RatePerRank = 0.10, CapSeconds = 7200,
	},
	TapMastery = {
		DisplayName = "Tap Mastery", Emoji = "👆",
		Description = "Station taps pay +1 extra second of income per rank.",
		MaxRank = 5, CostPerRank = { 1, 2, 2, 3, 3 }, TapSecondsPerRank = 1,
	},
}
Config.PERK_ORDER = { "CompoundInterest", "BulkDiscount", "HeadStart", "OfflineMogging", "TapMastery" }

-- Daily Streak: one claim per calendar day (UTC). Reward = N minutes of current
-- income, growing with the streak. Missing a day (>48h since last claim) resets it.
Config.DailyReward = {
	StreakMinutesOfIncome = { 10, 15, 20, 30, 45, 60, 120 }, -- day 1..7; day 7 value repeats after
	MinimumClout = 100,
	StreakResetSeconds = 48 * 3600,
}

-- Physical shop kiosks in the world (Workspace/Shops/<Name>). ProximityPrompt
-- opens the matching client panel. Models: see blender/build_models.py.
Config.Shops = {
	BoostShop    = { Panel = "BoostShop",    Label = "Boost Vending", Prompt = "Buy a boost",      PlaceholderPosition = Vector3.new(-20, 3, 20) },
	CosmeticShop = { Panel = "CosmeticShop", Label = "Wardrobe",      Prompt = "Browse cosmetics", PlaceholderPosition = Vector3.new(0, 3, 20) },
	PrestigeShop = { Panel = "PrestigeShop", Label = "Prestige Altar", Prompt = "Spend Prestige Points", PlaceholderPosition = Vector3.new(20, 3, 20) },
}
Config.SHOP_ORDER = { "BoostShop", "CosmeticShop", "PrestigeShop" }

---------------------------------------------------------------------------
-- 6. VISUAL TIER TABLES
-- VISUAL POLISH TODO: every AssetId / Color / AnimationId below is a
-- placeholder. The Phase-2 pass should replace them without touching
-- any script logic — AvatarVisuals reads these tables generically.
-- Tier tables are ascending by MinLevel; the highest row <= level applies.
---------------------------------------------------------------------------
Config.Visuals = {
	Physique = {
		-- Humanoid scale = 1 + ScalePerLevel * level, clamped to MaxScale (R15 only).
		ScalePerLevel = 0.012,
		MaxScale = 2.2,
		DepthScaleFactor = 0.6, -- depth grows slower than width/height so it reads as "jacked" not "blob"
	},
	IQ = {
		BillboardFormat = "🧠 IQ %d", -- shown above the head
		AccessoryTiers = {
			-- VISUAL POLISH TODO: real glasses/monocle/brain-jar accessory asset IDs.
			{ MinLevel = 0,  AssetId = 0, Label = "" },
			{ MinLevel = 10, AssetId = 0, Label = "Reading Glasses" },
			{ MinLevel = 30, AssetId = 0, Label = "Thick Frames" },
			{ MinLevel = 60, AssetId = 0, Label = "Monocle" },
			{ MinLevel = 90, AssetId = 0, Label = "Exposed Brain" },
		},
	},
	Aura = {
		-- ParticleEmitter color/rate tiers. VISUAL POLISH TODO: custom textures.
		ColorTiers = {
			{ MinLevel = 0,  Color = Color3.fromRGB(200, 200, 200), Rate = 0,  Label = "No aura" },
			{ MinLevel = 5,  Color = Color3.fromRGB(255, 255, 255), Rate = 4,  Label = "Faint aura" },
			{ MinLevel = 15, Color = Color3.fromRGB(120, 200, 255), Rate = 8,  Label = "Blue aura" },
			{ MinLevel = 30, Color = Color3.fromRGB(190, 110, 255), Rate = 14, Label = "Purple aura" },
			{ MinLevel = 50, Color = Color3.fromRGB(255, 200, 60),  Rate = 20, Label = "Golden aura" },
			{ MinLevel = 75, Color = Color3.fromRGB(255, 60, 60),   Rate = 30, Label = "Crimson aura" },
			{ MinLevel = 95, Color = Color3.fromRGB(20, 20, 20),    Rate = 40, Label = "Void aura" },
		},
		TrailMinLevel = 40, -- adds a Trail behind the player from this level
	},
	Drip = {
		-- Outfit / accessory set swaps. VISUAL POLISH TODO: real accessory bundles.
		-- AccessoryAssetIds can list multiple IDs per tier; ShirtId/PantsId are optional.
		OutfitTiers = {
			{ MinLevel = 0,  Label = "Default fit",  AccessoryAssetIds = {}, ShirtId = 0, PantsId = 0, BadgeColor = Color3.fromRGB(120, 120, 120) },
			{ MinLevel = 10, Label = "Thrifted",     AccessoryAssetIds = {}, ShirtId = 0, PantsId = 0, BadgeColor = Color3.fromRGB(90, 160, 90) },
			{ MinLevel = 25, Label = "Streetwear",   AccessoryAssetIds = {}, ShirtId = 0, PantsId = 0, BadgeColor = Color3.fromRGB(60, 120, 220) },
			{ MinLevel = 50, Label = "Designer",     AccessoryAssetIds = {}, ShirtId = 0, PantsId = 0, BadgeColor = Color3.fromRGB(200, 60, 200) },
			{ MinLevel = 80, Label = "Runway",       AccessoryAssetIds = {}, ShirtId = 0, PantsId = 0, BadgeColor = Color3.fromRGB(255, 200, 40) },
		},
	},
	Confidence = {
		-- Walk animation swaps via the default "Animate" script. IDs are Roblox-owned catalog animations.
		-- VISUAL POLISH TODO: verify/replace with custom walk cycles.
		WalkAnimTiers = {
			{ MinLevel = 0,  WalkAnimId = nil,                     RunAnimId = nil,                     Label = "Default walk" },
			{ MinLevel = 15, WalkAnimId = "rbxassetid://616146177", RunAnimId = "rbxassetid://616140816", Label = "Stylish walk" },
			{ MinLevel = 40, WalkAnimId = "rbxassetid://656121766", RunAnimId = "rbxassetid://656118852", Label = "Ninja walk" },
			{ MinLevel = 70, WalkAnimId = "rbxassetid://616010382", RunAnimId = "rbxassetid://616013216", Label = "Levitation" },
		},
		-- Emote unlocks: exposed as a Player attribute "UnlockedEmotes" (comma list) for a future emote wheel.
		EmoteUnlocks = {
			{ MinLevel = 10, Emote = "wave" },
			{ MinLevel = 25, Emote = "point" },
			{ MinLevel = 50, Emote = "dance" },
			{ MinLevel = 80, Emote = "cheer" },
		},
		-- NPCs react to high-confidence players even before Halo (lighter reaction).
		NPCReactionMinLevel = 60,
	},
	Halo = {
		-- Default halo + gamepass-exclusive variants. VISUAL POLISH TODO (optional): mesh halo (assets/models/Halo_Ring.fbx).
		Colors = {
			Default = Color3.fromRGB(255, 230, 120),
			-- Exclusive variants (HaloColors game pass). Key is persisted as profile.HaloColor.
			Ice     = Color3.fromRGB(140, 230, 255),
			Toxic   = Color3.fromRGB(120, 255, 100),
			Void    = Color3.fromRGB(80, 0, 120),
			Rose    = Color3.fromRGB(255, 120, 200),
		},
		ExclusiveColorKeys = { "Ice", "Toxic", "Void", "Rose" },
		HeightAboveHead = 1.6,
		Radius = 1.4,
		LightBrightness = 2,
		LightRange = 12,
	},
}

---------------------------------------------------------------------------
-- 6b. POLISH: sounds, lighting, milestones
-- Sounds use Roblox's built-in rbxasset:// content so nothing needs uploading.
-- Replace any entry with "rbxassetid://<id>" once custom SFX are uploaded;
-- an empty string = silent.
---------------------------------------------------------------------------
Config.Sounds = {
	Click = { Id = "rbxasset://sounds/button.wav", Volume = 0.4 },
	Tap = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.5 },
	LevelUp = { Id = "rbxasset://sounds/action_get_up.mp3", Volume = 0.6 },
	Milestone = { Id = "rbxasset://sounds/victory.wav", Volume = 0.7 },
	Purchase = { Id = "rbxasset://sounds/HalfStep.wav", Volume = 0.6 },
	Error = { Id = "rbxasset://sounds/uuhhh.mp3", Volume = 0.5 },
	Halo = { Id = "rbxasset://sounds/victory.wav", Volume = 1.0, PlaybackSpeed = 0.7 },
	Prestige = { Id = "rbxasset://sounds/impact_water.mp3", Volume = 0.9, PlaybackSpeed = 0.6 },
	Open = { Id = "rbxasset://sounds/swoosh.wav", Volume = 0.35 },
	RankUp = { Id = "rbxasset://sounds/bass.wav", Volume = 0.6 },
}

-- Stat levels that trigger a bigger "milestone" celebration (fanfare, screen pulse, bigger burst).
Config.MILESTONE_LEVELS = { 10, 25, 50, 75, 100 }

-- Server-side Lighting preset applied by LightingSetup. Tweak freely.
Config.Lighting = {
	ClockTime = 17.5,              -- golden hour
	Brightness = 2.2,
	Ambient = Color3.fromRGB(70, 55, 95),
	OutdoorAmbient = Color3.fromRGB(110, 90, 140),
	ColorShiftTop = Color3.fromRGB(255, 200, 170),
	ColorShiftBottom = Color3.fromRGB(120, 80, 160),
	FogColor = Color3.fromRGB(200, 140, 200),
	Atmosphere = { Density = 0.35, Offset = 0.2, Color = Color3.fromRGB(220, 170, 230), Decay = Color3.fromRGB(120, 60, 160), Glare = 0.4, Haze = 1.2 },
	Bloom = { Intensity = 0.6, Size = 24, Threshold = 1.4 },
	ColorCorrection = { Saturation = 0.15, Contrast = 0.08, TintColor = Color3.fromRGB(255, 245, 255) },
	SunRays = { Intensity = 0.08, Spread = 0.6 },
}

---------------------------------------------------------------------------
-- 7. NPC REACTIONS
---------------------------------------------------------------------------
Config.NPC = {
	FolderName = "NPCs",                 -- Workspace/NPCs: drop R15 rigs with a Humanoid here
	ReactionRadius = 18,                 -- studs
	ScanInterval = 0.4,                  -- seconds between proximity scans
	ReactionCooldown = 6,                -- seconds before the same NPC reacts again
	TurnSpeed = 0.2,                     -- CFrame lerp alpha per scan (0..1)
	-- VISUAL POLISH TODO: custom "impressed" animation. Default is the Roblox R15 cheer emote.
	ImpressedAnimationId = "rbxassetid://507770677",
	ReactionLines = {
		"😳 who IS that",
		"bro is MOGGING",
		"the aura is unreal",
		"i'm so cooked compared to him",
		"certified final boss sighting",
	},
	ReactionBubbleDuration = 3,
}

return Config
