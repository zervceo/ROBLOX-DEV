--[[
	UIController  (LocalScript)
	Location: StarterGui/MoggingUI (ScreenGui, ResetOnSpawn = false) / UIController

	Builds the ENTIRE placeholder UI programmatically into script.Parent so
	nothing has to be hand-placed in Studio. Phase 2 can either restyle the
	instances this creates (everything is named) or replace the builder
	functions with real GUI templates — the data flow stays the same.

	Panels:
	  HUD        top bar: Clout, income/s, multipliers, title, halo status, menu buttons
	  StatShop   tabbed by stat: level, next cost, Buy / Buy x10 / Robux +10
	  RobuxShop  game passes + Clout bundles + Rebirth Skip
	  BoostShop  Clout -> timed multipliers (opened from the vending kiosk or menu)
	  CosmeticShop Clout -> permanent flex items (wardrobe kiosk)
	  PrestigeShop Prestige Points -> permanent perks (altar kiosk)
	  Daily      streak claim button in the HUD
	  Leaderboard top 10 + own rank
	  Toasts     bottom-right notification stack
	  HaloFlash  full-screen placeholder for the Halo unlock moment

	Data in:  DataUpdated (snapshot), LeaderboardUpdated, Notify, HaloUnlocked,
	          StationFeedback, LevelUpFeedback
	Data out: RequestLevelUp(statKey), RequestPrestige(), RequestSetHaloColor(key),
	          MarketplaceService prompts (client-side is allowed for prompts; the
	          server owns granting via ProcessReceipt)

	VISUAL POLISH TODO (global): all colors/fonts/sizes are placeholders.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Remotes = require(Modules.Remotes)

local player = Players.LocalPlayer
local gui = script.Parent

local toast                   -- forward-declared; defined in the Toasts section below
local snapshot = nil          -- latest DataUpdated payload
local leaderboard = nil       -- latest LeaderboardUpdated payload
local selectedStat = Config.STAT_ORDER[1]

---------------------------------------------------------------------------
-- Tiny UI helpers
---------------------------------------------------------------------------

local function make(className, props, parent)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function label(parent, name, text, size, pos, extra)
	local l = make("TextLabel", {
		Name = name,
		Text = text,
		Size = size,
		Position = pos or UDim2.new(),
		BackgroundTransparency = 1,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.Gotham,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	}, parent)
	for k, v in pairs(extra or {}) do
		l[k] = v
	end
	return l
end

local function button(parent, name, text, size, pos, onClick, extra)
	local b = make("TextButton", {
		Name = name,
		Text = text,
		Size = size,
		Position = pos or UDim2.new(),
		BackgroundColor3 = Color3.fromRGB(60, 60, 70),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = true,
		BorderSizePixel = 0,
	}, parent)
	for k, v in pairs(extra or {}) do
		b[k] = v
	end
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
	if onClick then
		b.MouseButton1Click:Connect(onClick)
	end
	return b
end

local function panel(name, size, pos)
	local f = make("Frame", {
		Name = name,
		Size = size,
		Position = pos,
		BackgroundColor3 = Color3.fromRGB(30, 30, 36),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, f)
	return f
end

--- 1234567 -> "1.23M"
local function fmt(n)
	n = math.floor(n or 0)
	if n >= 1e9 then
		return ("%.2fB"):format(n / 1e9)
	elseif n >= 1e6 then
		return ("%.2fM"):format(n / 1e6)
	elseif n >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	end
	return tostring(n)
end

local function fmtMult(m)
	return ("x%.2f"):format(m or 1)
end

---------------------------------------------------------------------------
-- HUD (top bar)
---------------------------------------------------------------------------

local hud = make("Frame", {
	Name = "HUD",
	Size = UDim2.new(1, 0, 0, 64),
	Position = UDim2.new(0, 0, 0, 0),
	BackgroundColor3 = Color3.fromRGB(20, 20, 24),
	BackgroundTransparency = 0.2,
	BorderSizePixel = 0,
}, gui)

local cloutLabel = label(hud, "Clout", "💸 Clout: 0", UDim2.new(0, 240, 0, 28), UDim2.new(0, 12, 0, 4), { Font = Enum.Font.GothamBlack, TextSize = 22 })
local incomeLabel = label(hud, "Income", "+0/s", UDim2.new(0, 240, 0, 20), UDim2.new(0, 12, 0, 36), { TextSize = 14, TextColor3 = Color3.fromRGB(170, 255, 170) })
local multLabel = label(hud, "Multipliers", "", UDim2.new(0, 420, 0, 28), UDim2.new(0, 260, 0, 4), { TextSize = 14 })
local divLabel = label(hud, "Diversification", "", UDim2.new(0, 420, 0, 20), UDim2.new(0, 260, 0, 36), { TextSize = 13, TextColor3 = Color3.fromRGB(255, 220, 150) })
local titleLabel = label(hud, "Title", "", UDim2.new(0, 260, 0, 28), UDim2.new(0, 690, 0, 4), { Font = Enum.Font.GothamBold, TextSize = 16 })
local haloLabel = label(hud, "HaloStatus", "", UDim2.new(0, 260, 0, 20), UDim2.new(0, 690, 0, 36), { TextSize = 13 })
local boostLabel = label(hud, "Boosts", "", UDim2.new(0, 420, 0, 18), UDim2.new(0, 260, 0, 48), { TextSize = 12, TextColor3 = Color3.fromRGB(255, 170, 120) })
hud.Size = UDim2.new(1, 0, 0, 70)
-- VISUAL POLISH TODO: Clout counter tween, multiplier icons, animated halo status glow, boost timers as icons.

-- Menu buttons (right side)
local menuRow = make("Frame", {
	Name = "Menu",
	Size = UDim2.new(0, 420, 0, 36),
	Position = UDim2.new(1, -432, 0, 14),
	BackgroundTransparency = 1,
}, hud)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), HorizontalAlignment = Enum.HorizontalAlignment.Right }, menuRow)

---------------------------------------------------------------------------
-- STAT SHOP (tabbed by category)
---------------------------------------------------------------------------

local shop = panel("StatShop", UDim2.new(0, 520, 0, 340), UDim2.new(0.5, -260, 0.5, -170))
label(shop, "Header", "🛒 STAT SHOP — spend Clout, become Him", UDim2.new(1, -20, 0, 30), UDim2.new(0, 12, 0, 6), { Font = Enum.Font.GothamBlack, TextSize = 18 })
button(shop, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -38, 0, 6), function()
	shop.Visible = false
end)

local tabRow = make("Frame", { Name = "Tabs", Size = UDim2.new(1, -24, 0, 34), Position = UDim2.new(0, 12, 0, 42), BackgroundTransparency = 1 }, shop)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4) }, tabRow)

local tabButtons = {}
local content = make("Frame", { Name = "Content", Size = UDim2.new(1, -24, 1, -92), Position = UDim2.new(0, 12, 0, 84), BackgroundColor3 = Color3.fromRGB(40, 40, 48), BorderSizePixel = 0 }, shop)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, content)

local cName = label(content, "StatName", "", UDim2.new(1, -20, 0, 30), UDim2.new(0, 10, 0, 8), { Font = Enum.Font.GothamBlack, TextSize = 20 })
local cFlavor = label(content, "Flavor", "", UDim2.new(1, -20, 0, 40), UDim2.new(0, 10, 0, 40), { TextSize = 13, TextColor3 = Color3.fromRGB(190, 190, 200) })
local cLevel = label(content, "Level", "", UDim2.new(0.5, -10, 0, 26), UDim2.new(0, 10, 0, 86), { Font = Enum.Font.GothamBold, TextSize = 18 })
local cCost = label(content, "NextCost", "", UDim2.new(0.5, -10, 0, 26), UDim2.new(0.5, 0, 0, 86), { Font = Enum.Font.GothamBold, TextSize = 18 })
local cTier = label(content, "VisualTier", "", UDim2.new(1, -20, 0, 20), UDim2.new(0, 10, 0, 114), { TextSize = 13, TextColor3 = Color3.fromRGB(170, 220, 255) })

local buyBtn, buy10Btn, robuxBtn

local function requestLevelUp(times)
	if not snapshot then
		return
	end
	task.spawn(function()
		for _ = 1, times do
			local ok, msg = Remotes.Get("RequestLevelUp"):InvokeServer(selectedStat)
			if not ok then
				toast("error", msg or "Couldn't level up.", 2)
				break
			end
		end
	end)
end

buyBtn = button(content, "Buy", "Level Up", UDim2.new(0.32, 0, 0, 40), UDim2.new(0, 10, 1, -50), function()
	requestLevelUp(1)
end, { BackgroundColor3 = Color3.fromRGB(70, 160, 90) })
buy10Btn = button(content, "Buy10", "Level Up x10", UDim2.new(0.32, 0, 0, 40), UDim2.new(0.34, 0, 1, -50), function()
	requestLevelUp(10)
end, { BackgroundColor3 = Color3.fromRGB(60, 120, 170) })
robuxBtn = button(content, "RobuxLevels", "+10 Levels (Robux)", UDim2.new(0.32, 0, 0, 40), UDim2.new(0.68, 0, 1, -50), function()
	local product = Config.DeveloperProductsByKey["Levels_" .. selectedStat]
	if product and product.Id ~= 0 then
		MarketplaceService:PromptProductPurchase(player, product.Id)
	end
end, { BackgroundColor3 = Color3.fromRGB(150, 90, 170) })
-- VISUAL POLISH TODO: buy button press animation, cost-affordability color states, level-up particle burst in-panel.

local function visualTierLabel(statKey, level)
	local v = Config.Visuals[statKey]
	local function pick(tiers)
		local chosen = tiers[1]
		for _, row in ipairs(tiers) do
			if level >= row.MinLevel then chosen = row else break end
		end
		return chosen and chosen.Label or ""
	end
	if statKey == "Physique" then
		return ("Avatar scale x%.2f"):format(math.min(v.MaxScale, 1 + v.ScalePerLevel * level))
	elseif statKey == "IQ" then
		return "Accessory: " .. (pick(v.AccessoryTiers) ~= "" and pick(v.AccessoryTiers) or "none yet")
	elseif statKey == "Aura" then
		return "Aura: " .. pick(v.ColorTiers)
	elseif statKey == "Drip" then
		return "Fit: " .. pick(v.OutfitTiers)
	elseif statKey == "Confidence" then
		return "Walk: " .. pick(v.WalkAnimTiers)
	end
	return ""
end

local function refreshShop()
	if not snapshot then
		return
	end
	local def = Config.Stats[selectedStat]
	local s = snapshot.Stats[selectedStat]
	cName.Text = ("%s %s"):format(def.Emoji, def.DisplayName)
	cFlavor.Text = def.Flavor
	cLevel.Text = ("Level %d / %d"):format(s.Level, Config.MAX_STAT_LEVEL)
	if s.Maxed then
		cCost.Text = "MAXED 🏆"
		buyBtn.Text = "Maxed"
		buy10Btn.Text = "Maxed"
	else
		cCost.Text = ("Next: %s Clout"):format(fmt(s.NextCost))
		local total10, count10 = StatManager.GetCumulativeCost(selectedStat, s.Level, 10, snapshot.CostDiscount)
		buyBtn.Text = ("Level Up (%s)"):format(fmt(s.NextCost))
		buy10Btn.Text = ("Up x%d (%s)"):format(count10, fmt(total10))
		buyBtn.BackgroundColor3 = snapshot.Clout >= s.NextCost and Color3.fromRGB(70, 160, 90) or Color3.fromRGB(90, 90, 90)
		buy10Btn.BackgroundColor3 = snapshot.Clout >= total10 and Color3.fromRGB(60, 120, 170) or Color3.fromRGB(90, 90, 90)
	end
	cTier.Text = visualTierLabel(selectedStat, s.Level)
	local product = Config.DeveloperProductsByKey["Levels_" .. selectedStat]
	robuxBtn.Visible = product ~= nil and product.Id ~= 0

	for key, tb in pairs(tabButtons) do
		local lvl = snapshot.Stats[key].Level
		tb.Text = ("%s %d"):format(Config.Stats[key].Emoji, lvl)
		tb.BackgroundColor3 = key == selectedStat and Color3.fromRGB(100, 100, 130) or Color3.fromRGB(60, 60, 70)
	end
end

for _, key in ipairs(Config.STAT_ORDER) do
	tabButtons[key] = button(tabRow, "Tab_" .. key, Config.Stats[key].Emoji, UDim2.new(0.2, -4, 1, 0), nil, function()
		selectedStat = key
		refreshShop()
	end)
end

---------------------------------------------------------------------------
-- ROBUX SHOP
---------------------------------------------------------------------------

local robuxShop = panel("RobuxShop", UDim2.new(0, 420, 0, 420), UDim2.new(0.5, -210, 0.5, -210))
label(robuxShop, "Header", "💎 ROBUX SHOP — pay to mog faster (optional!)", UDim2.new(1, -50, 0, 30), UDim2.new(0, 12, 0, 6), { Font = Enum.Font.GothamBlack, TextSize = 16 })
button(robuxShop, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -38, 0, 6), function()
	robuxShop.Visible = false
end)
local robuxList = make("ScrollingFrame", {
	Name = "List", Size = UDim2.new(1, -24, 1, -50), Position = UDim2.new(0, 12, 0, 42),
	BackgroundTransparency = 1, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, robuxShop)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, robuxList)

local passButtons = {}
local function addRobuxRow(order, text, sub, onClick, enabled)
	local row = make("Frame", { Size = UDim2.new(1, -8, 0, 54), BackgroundColor3 = Color3.fromRGB(45, 45, 55), BorderSizePixel = 0, LayoutOrder = order }, robuxList)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
	label(row, "Name", text, UDim2.new(1, -130, 0, 24), UDim2.new(0, 8, 0, 4), { Font = Enum.Font.GothamBold, TextSize = 15 })
	label(row, "Sub", sub, UDim2.new(1, -130, 0, 22), UDim2.new(0, 8, 0, 28), { TextSize = 12, TextColor3 = Color3.fromRGB(180, 180, 190) })
	local b = button(row, "Buy", enabled and "Buy" or "Not configured", UDim2.new(0, 110, 0, 36), UDim2.new(1, -118, 0, 9), onClick,
		{ BackgroundColor3 = enabled and Color3.fromRGB(0, 170, 100) or Color3.fromRGB(80, 80, 80), Active = enabled })
	return b
end

local order = 0
for _, key in ipairs(Config.GAMEPASS_ORDER) do
	local pass = Config.GamePasses[key]
	order += 1
	passButtons[key] = addRobuxRow(order, "🎟️ " .. pass.DisplayName, pass.Description, function()
		if pass.Id ~= 0 then
			MarketplaceService:PromptGamePassPurchase(player, pass.Id)
		end
	end, pass.Id ~= 0)
end
for _, product in ipairs(Config.DeveloperProducts) do
	if product.Kind ~= "StatLevels" then
		order += 1
		addRobuxRow(order, "💸 " .. product.DisplayName, product.Kind == "RebirthSkip" and "Instant prestige (permanent multiplier). Resets stats." or "Repeatable Clout top-up.", function()
			if product.Id ~= 0 then
				MarketplaceService:PromptProductPurchase(player, product.Id)
			end
		end, product.Id ~= 0)
	end
end
-- VISUAL POLISH TODO: product icons, "best value" ribbons, purchase success confetti.

---------------------------------------------------------------------------
-- Generic list panel (reused by Boost / Cosmetic / Prestige shops)
-- Rows are rebuilt from snapshot on every refresh; cheap at this scale.
---------------------------------------------------------------------------

local function listPanel(name, headerText, size)
	local p = panel(name, size or UDim2.new(0, 460, 0, 440), UDim2.new(0.5, -230, 0.5, -220))
	label(p, "Header", headerText, UDim2.new(1, -50, 0, 30), UDim2.new(0, 12, 0, 6), { Font = Enum.Font.GothamBlack, TextSize = 16 })
	local sub = label(p, "Sub", "", UDim2.new(1, -50, 0, 18), UDim2.new(0, 12, 0, 34), { TextSize = 12, TextColor3 = Color3.fromRGB(190, 190, 200) })
	button(p, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -38, 0, 6), function()
		p.Visible = false
	end)
	local list = make("ScrollingFrame", {
		Name = "List", Size = UDim2.new(1, -24, 1, -64), Position = UDim2.new(0, 12, 0, 56),
		BackgroundTransparency = 1, ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, p)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	return p, list, sub
end

local function clearList(list)
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
end

--- One row: title, description, right-hand button. Returns the button.
local function listRow(list, order, title, desc, btnText, btnColor, enabled, onClick)
	local row = make("Frame", { Size = UDim2.new(1, -8, 0, 58), BackgroundColor3 = Color3.fromRGB(45, 45, 55), BorderSizePixel = 0, LayoutOrder = order }, list)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
	label(row, "Name", title, UDim2.new(1, -150, 0, 24), UDim2.new(0, 8, 0, 4), { Font = Enum.Font.GothamBold, TextSize = 14 })
	label(row, "Desc", desc, UDim2.new(1, -150, 0, 30), UDim2.new(0, 8, 0, 26), { TextSize = 11, TextColor3 = Color3.fromRGB(180, 180, 190) })
	return button(row, "Action", btnText, UDim2.new(0, 130, 0, 40), UDim2.new(1, -138, 0, 9), enabled and onClick or nil,
		{ BackgroundColor3 = enabled and btnColor or Color3.fromRGB(80, 80, 80), TextSize = 12, Active = enabled })
end

local function invoke(remoteName, ...)
	local args = table.pack(...)
	task.spawn(function()
		local ok, msg = Remotes.Get(remoteName):InvokeServer(table.unpack(args, 1, args.n))
		if not ok and msg then
			toast("error", msg, 2.5)
		end
	end)
end

local function fmtTime(sec)
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then
		return ("%dh %dm"):format(sec // 3600, (sec % 3600) // 60)
	end
	return ("%dm %02ds"):format(sec // 60, sec % 60)
end

---------------------------------------------------------------------------
-- BOOST SHOP
---------------------------------------------------------------------------
local boostShop, boostList, boostSub = listPanel("BoostShop", "🧃 BOOST VENDING — Clout for temporary power")
local function refreshBoostShop()
	if not snapshot or not boostShop.Visible then
		return
	end
	clearList(boostList)
	boostSub.Text = ("Prices scale with your income. One boost per slot. Clout: %s"):format(fmt(snapshot.Clout))
	for i, key in ipairs(Config.BOOST_ORDER) do
		local def = Config.Boosts[key]
		local price = snapshot.BoostPrices[key] or 0
		local active = snapshot.Boosts[key]
		local title = ("%s %s  [%s slot]"):format(def.Emoji, def.DisplayName, def.Slot)
		local btnText = active and ("Extend (%s left)\n%s Clout"):format(fmtTime(active.Remaining), fmt(price)) or ("Buy %s Clout"):format(fmt(price))
		listRow(boostList, i, title, def.Description, btnText, Color3.fromRGB(200, 90, 60), snapshot.Clout >= price, function()
			invoke("RequestBuyBoost", key)
		end)
	end
	-- VISUAL POLISH TODO: can-drop animation, boost icons, countdown rings.
end

---------------------------------------------------------------------------
-- COSMETIC SHOP
---------------------------------------------------------------------------
local cosmeticShop, cosmeticList, cosmeticSub = listPanel("CosmeticShop", "🧥 WARDROBE — permanent flex, gated by total level")
local function refreshCosmeticShop()
	if not snapshot or not cosmeticShop.Visible then
		return
	end
	clearList(cosmeticList)
	cosmeticSub.Text = ("Total Lv.%d · Clout: %s · one equipped per slot"):format(snapshot.TotalLevel, fmt(snapshot.Clout))
	local order = 0
	for _, slot in ipairs(Config.COSMETIC_SLOTS) do
		for _, item in ipairs(Config.Cosmetics) do
			if item.Slot == slot then
				order += 1
				local owned = snapshot.Cosmetics.Owned[item.Key]
				local equipped = snapshot.Cosmetics.Equipped[slot] == item.Key
				local price = snapshot.Cosmetics.Prices[item.Key] or 0
				local locked = snapshot.TotalLevel < item.MinTotalLevel
				local title = ("%s %s  [%s]"):format(item.Emoji, item.DisplayName, slot)
				local desc = locked and ("Unlocks at total level %d"):format(item.MinTotalLevel) or ("Price: %s Clout"):format(fmt(price))
				if equipped then
					listRow(cosmeticList, order, title, "Equipped", "Unequip", Color3.fromRGB(90, 90, 120), true, function()
						invoke("RequestEquipCosmetic", slot, nil)
					end)
				elseif owned then
					listRow(cosmeticList, order, title, "Owned", "Equip", Color3.fromRGB(60, 140, 90), true, function()
						invoke("RequestEquipCosmetic", slot, item.Key)
					end)
				else
					listRow(cosmeticList, order, title, desc, locked and "Locked" or ("Buy %s"):format(fmt(price)), Color3.fromRGB(150, 90, 170),
						(not locked) and snapshot.Clout >= price, function()
						invoke("RequestBuyCosmetic", item.Key)
					end)
				end
			end
		end
	end
	-- VISUAL POLISH TODO: item previews (ViewportFrame), slot tabs, equip sparkle.
end

---------------------------------------------------------------------------
-- PRESTIGE SHOP
---------------------------------------------------------------------------
local prestigeShop, prestigeList, prestigeSub = listPanel("PrestigeShop", "⭐ PRESTIGE ALTAR — spend Prestige Points on permanent perks")
local function refreshPrestigeShop()
	if not snapshot or not prestigeShop.Visible then
		return
	end
	clearList(prestigeList)
	prestigeSub.Text = ("Prestige Points: %d  (earn %d per prestige, +1 every %d)"):format(snapshot.PrestigePoints, Config.PRESTIGE_POINTS_PER_PRESTIGE, Config.PRESTIGE_BONUS_POINT_EVERY)
	for i, key in ipairs(Config.PERK_ORDER) do
		local def = Config.Perks[key]
		local info = snapshot.Perks[key]
		local title = ("%s %s  (rank %d/%d)"):format(def.Emoji, def.DisplayName, info.Rank, def.MaxRank)
		local btnText = info.NextCost and ("Rank up: %d PP"):format(info.NextCost) or "MAXED"
		listRow(prestigeList, i, title, def.Description, btnText, Color3.fromRGB(200, 160, 40),
			info.NextCost ~= nil and snapshot.PrestigePoints >= info.NextCost, function()
			invoke("RequestBuyPerk", key)
		end)
	end
	-- VISUAL POLISH TODO: altar glow on purchase, rank pips, perk icons.
end

---------------------------------------------------------------------------
-- DAILY STREAK (HUD button)
---------------------------------------------------------------------------
local dailyBtn
local function refreshDaily()
	if not snapshot or not dailyBtn then
		return
	end
	local d = snapshot.Daily
	if d.CanClaim then
		dailyBtn.Text = ("🎁 Day %d: +%s"):format(d.Streak, fmt(d.Amount))
		dailyBtn.BackgroundColor3 = Color3.fromRGB(60, 170, 90)
	else
		dailyBtn.Text = ("🎁 %s"):format(fmtTime(d.SecondsUntilNext))
		dailyBtn.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	end
end

---------------------------------------------------------------------------
-- Kiosk prompts (Workspace/Shops) open the matching panel client-side.
---------------------------------------------------------------------------
local panelsByName = { BoostShop = boostShop, CosmeticShop = cosmeticShop, PrestigeShop = prestigeShop }
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player then
		return
	end
	local panelName = prompt:GetAttribute("ShopPanel")
	local target = panelName and panelsByName[panelName]
	if target then
		target.Visible = true
		if panelName == "BoostShop" then refreshBoostShop() elseif panelName == "CosmeticShop" then refreshCosmeticShop() else refreshPrestigeShop() end
	end
end)

---------------------------------------------------------------------------
-- LEADERBOARD
---------------------------------------------------------------------------

local lb = panel("Leaderboard", UDim2.new(0, 360, 0, 400), UDim2.new(1, -372, 0, 76))
label(lb, "Header", "🏆 TOP MOGGERS (global)", UDim2.new(1, -50, 0, 30), UDim2.new(0, 12, 0, 6), { Font = Enum.Font.GothamBlack, TextSize = 16 })
button(lb, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -38, 0, 6), function()
	lb.Visible = false
end)
local lbRows = {}
for i = 1, Config.LEADERBOARD_TOP_N do
	lbRows[i] = label(lb, "Row" .. i, ("%d. —"):format(i), UDim2.new(1, -24, 0, 28), UDim2.new(0, 12, 0, 40 + (i - 1) * 30), { TextSize = 15 })
end
local lbSelf = label(lb, "Self", "Your rank: —", UDim2.new(1, -24, 0, 28), UDim2.new(0, 12, 1, -36), { Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Color3.fromRGB(255, 220, 150) })
-- VISUAL POLISH TODO: avatar thumbnails, rank-up animation, podium for top 3.

local function refreshLeaderboard()
	if not leaderboard then
		return
	end
	for i = 1, Config.LEADERBOARD_TOP_N do
		local e = leaderboard.Top[i]
		if e then
			lbRows[i].Text = ("%d. %s — %s  [%s]"):format(e.Rank, e.Name, fmt(e.Score), e.Title)
			lbRows[i].TextColor3 = e.UserId == player.UserId and Color3.fromRGB(255, 240, 120) or Color3.new(1, 1, 1)
		else
			lbRows[i].Text = ("%d. —"):format(i)
		end
	end
	if leaderboard.SelfRank then
		lbSelf.Text = ("Your rank: #%d  (Mog Score %s)"):format(leaderboard.SelfRank, fmt(leaderboard.SelfScore))
	else
		lbSelf.Text = ("Your rank: %d+  (Mog Score %s)"):format(leaderboard.ScanDepth or 100, fmt(leaderboard.SelfScore))
	end
end

---------------------------------------------------------------------------
-- HALO panel (prestige + color picker), shown once unlocked
---------------------------------------------------------------------------

local haloPanel = panel("HaloPanel", UDim2.new(0, 360, 0, 220), UDim2.new(0.5, -180, 0.5, -110))
label(haloPanel, "Header", "😇 HALO EFFECT", UDim2.new(1, -50, 0, 30), UDim2.new(0, 12, 0, 6), { Font = Enum.Font.GothamBlack, TextSize = 18 })
button(haloPanel, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -38, 0, 6), function()
	haloPanel.Visible = false
end)
local haloInfo = label(haloPanel, "Info", "", UDim2.new(1, -24, 0, 60), UDim2.new(0, 12, 0, 40), { TextSize = 13 })
local prestigeBtn = button(haloPanel, "Prestige", "PRESTIGE (reset stats, +10% forever)", UDim2.new(1, -24, 0, 40), UDim2.new(0, 12, 0, 104), function()
	task.spawn(function()
		local ok, msg = Remotes.Get("RequestPrestige"):InvokeServer()
		if not ok then
			-- Server also sends Notify; this is only for a quick local response.
			haloInfo.Text = msg
		end
	end)
end, { BackgroundColor3 = Color3.fromRGB(200, 120, 40) })
local colorRow = make("Frame", { Name = "Colors", Size = UDim2.new(1, -24, 0, 36), Position = UDim2.new(0, 12, 0, 160), BackgroundTransparency = 1 }, haloPanel)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4) }, colorRow)
for key, color in pairs(Config.Visuals.Halo.Colors) do
	button(colorRow, "Color_" .. key, key, UDim2.new(0, 64, 1, 0), nil, function()
		task.spawn(function()
			local _ok, msg = Remotes.Get("RequestSetHaloColor"):InvokeServer(key)
			haloInfo.Text = msg
		end)
	end, { BackgroundColor3 = color, TextColor3 = Color3.new(0, 0, 0), TextSize = 12 })
end
-- VISUAL POLISH TODO: halo preview viewport, locked-color padlocks, prestige confirmation dialog with VFX.

---------------------------------------------------------------------------
-- Menu buttons
---------------------------------------------------------------------------

local function toggle(frame)
	frame.Visible = not frame.Visible
end
button(menuRow, "ShopBtn", "🛒 Stats", UDim2.new(0, 90, 1, 0), nil, function() toggle(shop) end)
button(menuRow, "RobuxBtn", "💎 Robux", UDim2.new(0, 90, 1, 0), nil, function() toggle(robuxShop) end)
button(menuRow, "LBBtn", "🏆 Board", UDim2.new(0, 90, 1, 0), nil, function() toggle(lb) end)
local haloBtn = button(menuRow, "HaloBtn", "😇 Halo", UDim2.new(0, 90, 1, 0), nil, function() toggle(haloPanel) end, { Visible = false, BackgroundColor3 = Color3.fromRGB(200, 170, 60) })
menuRow.Size = UDim2.new(0, 720, 0, 36)
menuRow.Position = UDim2.new(1, -732, 0, 14)
button(menuRow, "BoostBtn", "🧃 Boosts", UDim2.new(0, 90, 1, 0), nil, function() toggle(boostShop); refreshBoostShop() end)
button(menuRow, "CosmeticBtn", "🧥 Drip", UDim2.new(0, 90, 1, 0), nil, function() toggle(cosmeticShop); refreshCosmeticShop() end)
button(menuRow, "PerkBtn", "⭐ Perks", UDim2.new(0, 90, 1, 0), nil, function() toggle(prestigeShop); refreshPrestigeShop() end)
dailyBtn = button(menuRow, "DailyBtn", "🎁 Daily", UDim2.new(0, 120, 1, 0), nil, function() invoke("RequestClaimDaily") end)

---------------------------------------------------------------------------
-- Toasts
---------------------------------------------------------------------------

local toastHolder = make("Frame", { Name = "Toasts", Size = UDim2.new(0, 360, 0, 300), Position = UDim2.new(1, -372, 1, -312), BackgroundTransparency = 1 }, gui)
make("UIListLayout", { VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, toastHolder)

local toastColors = {
	info = Color3.fromRGB(60, 60, 80),
	success = Color3.fromRGB(40, 140, 80),
	error = Color3.fromRGB(160, 50, 50),
	levelup = Color3.fromRGB(70, 110, 180),
	purchase = Color3.fromRGB(150, 90, 170),
}
local toastCounter = 0
function toast(kind, text, duration)
	toastCounter += 1
	local t = make("TextLabel", {
		Name = "Toast", Text = text, Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = toastColors[kind] or toastColors.info,
		TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 13, TextWrapped = true, BorderSizePixel = 0,
		LayoutOrder = toastCounter,
	}, toastHolder)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, t)
	make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, t)
	task.delay(duration or 4, function()
		local tw = TweenService:Create(t, TweenInfo.new(0.4), { BackgroundTransparency = 1, TextTransparency = 1 })
		tw:Play()
		tw.Completed:Wait()
		t:Destroy()
	end)
	-- VISUAL POLISH TODO: slide-in tween, per-kind icons, SFX.
end

---------------------------------------------------------------------------
-- Halo unlock flash (placeholder cinematic)
---------------------------------------------------------------------------

local function haloFlash()
	local flash = make("Frame", { Name = "HaloFlash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 240, 180), BackgroundTransparency = 0.2, ZIndex = 50 }, gui)
	local txt = label(flash, "Text", "✨ HALO EFFECT UNLOCKED ✨\nYou are Him.", UDim2.fromScale(1, 1), nil,
		{ TextXAlignment = Enum.TextXAlignment.Center, Font = Enum.Font.GothamBlack, TextSize = 48, TextColor3 = Color3.fromRGB(80, 50, 0), ZIndex = 51 })
	task.delay(2.5, function()
		TweenService:Create(flash, TweenInfo.new(1), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(txt, TweenInfo.new(1), { TextTransparency = 1 }):Play()
		task.wait(1)
		flash:Destroy()
	end)
	-- VISUAL POLISH TODO: real unlock cinematic — camera pull-back, god rays, choir SFX, halo descending animation.
end

---------------------------------------------------------------------------
-- Snapshot -> HUD
---------------------------------------------------------------------------

local function refreshHUD()
	if not snapshot then
		return
	end
	cloutLabel.Text = ("💸 Clout: %s"):format(fmt(snapshot.Clout))
	incomeLabel.Text = ("+%.1f/s"):format(snapshot.IncomePerSecond)
	local m = snapshot.Multipliers
	multLabel.Text = ("Total %s  ·  Div %s · Prestige %s · Pass %s · Perks %s · Boost %s"):format(
		fmtMult(snapshot.TotalMultiplier), fmtMult(m.Diversification), fmtMult(m.Prestige), fmtMult(m.GamePass), fmtMult(m.Perks), fmtMult(m.Boost))
	divLabel.Text = ("Diversification: %d/5 stats above Lv.%d (cap x1.5)"):format(snapshot.DiversifiedStats, Config.DIVERSIFICATION_LEVEL_THRESHOLD)
	titleLabel.Text = ("%s  ·  Lv.%d  ·  Score %s  ·  %d PP"):format(snapshot.Title, snapshot.TotalLevel, fmt(snapshot.MogScore), snapshot.PrestigePoints)
	if snapshot.HaloUnlocked then
		haloLabel.Text = ("😇 Halo: ACTIVE (%s)"):format(snapshot.HaloColor)
		haloLabel.TextColor3 = Color3.fromRGB(255, 230, 120)
	else
		haloLabel.Text = ("Halo: %d / %d total levels"):format(snapshot.TotalLevel, snapshot.HaloThreshold)
		haloLabel.TextColor3 = Color3.fromRGB(180, 180, 190)
	end
	local parts = {}
	for key, b in pairs(snapshot.Boosts) do
		table.insert(parts, ("%s %s %s"):format(Config.Boosts[key].Emoji, Config.Boosts[key].DisplayName, fmtTime(b.Remaining)))
	end
	table.sort(parts)
	boostLabel.Text = #parts > 0 and ("Boosts: " .. table.concat(parts, "  ·  ")) or ("Boosts: none  ·  Tap pays %s  ·  Discount %d%%"):format(fmt(snapshot.TapReward), math.floor(snapshot.CostDiscount * 100 + 0.5))
	haloBtn.Visible = snapshot.HaloUnlocked
	prestigeBtn.Visible = snapshot.CanPrestige
	haloInfo.Text = snapshot.CanPrestige
		and ("Prestige %d. Resetting grants a permanent +%d%% Clout multiplier and a badge. Your Halo stays."):format(snapshot.Prestige, math.floor(Config.PRESTIGE_MULTIPLIER_PER_LEVEL * 100 + 0.5))
		or ("Prestige %d. Reach total level %d again to prestige."):format(snapshot.Prestige, snapshot.HaloThreshold)
	for key, b in pairs(passButtons) do
		if snapshot.OwnedPasses[key] then
			b.Text = "Owned ✓"
			b.BackgroundColor3 = Color3.fromRGB(80, 80, 90)
			b.Active = false
		end
	end
end

---------------------------------------------------------------------------
-- Remote wiring
---------------------------------------------------------------------------

Remotes.Get("DataUpdated").OnClientEvent:Connect(function(data)
	snapshot = data
	refreshHUD()
	refreshShop()
	refreshBoostShop()
	refreshCosmeticShop()
	refreshPrestigeShop()
	refreshDaily()
end)

Remotes.Get("LeaderboardUpdated").OnClientEvent:Connect(function(payload)
	leaderboard = payload
	refreshLeaderboard()
end)

Remotes.Get("Notify").OnClientEvent:Connect(function(kind, text)
	toast(kind, text)
end)

Remotes.Get("HaloUnlocked").OnClientEvent:Connect(function()
	haloFlash()
end)

Remotes.Get("StationFeedback").OnClientEvent:Connect(function(statKey, amount)
	toast("success", ("%s +%s Clout"):format(Config.Stats[statKey].Emoji, fmt(amount)), 1.5)
	-- VISUAL POLISH TODO: floating "+N" text at the station, screen-edge pulse, tap SFX.
end)

Remotes.Get("LevelUpFeedback").OnClientEvent:Connect(function(statKey, level)
	local tb = tabButtons[statKey]
	if tb then
		local orig = tb.BackgroundColor3
		tb.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		task.delay(0.15, function()
			tb.BackgroundColor3 = orig
		end)
	end
	-- VISUAL POLISH TODO: level-up burst on the tab + character, milestone fanfare at 10/25/50/100.
end)

-- Ask for the leaderboard right away in case we joined between refreshes.
task.spawn(function()
	local ok, payload = pcall(function()
		return Remotes.Get("RequestLeaderboard"):InvokeServer()
	end)
	if ok and payload then
		leaderboard = payload
		refreshLeaderboard()
	end
end)

print("[MoggingUI] ready")
