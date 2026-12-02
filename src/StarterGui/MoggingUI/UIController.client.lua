--[[
	UIController  (LocalScript)
	Location: StarterGui/MoggingUI (ScreenGui, ResetOnSpawn = false) / UIController

	Builds the whole UI programmatically using ReplicatedStorage/Modules/Theme,
	so the look is defined in one place and no GUI has to be hand-placed.

	Panels:
	  HUD          top bar: Clout (count-up), income, multipliers, title, halo, boosts, menu
	  StatShop     tabbed by stat: level bar, next cost, Buy / x10 / Robux +10
	  RobuxShop    passes + Clout bundles + Rebirth Skip
	  BoostShop    timed multipliers (vending kiosk or menu)
	  CosmeticShop level-gated cosmetics grouped by slot (wardrobe kiosk)
	  PrestigeShop Prestige Points -> perks (altar kiosk)
	  HaloPanel    prestige + halo colour picker
	  Leaderboard  podium top 3, rows 4-10, own rank
	  Toasts       slide-in stack, colour-coded by kind
	  Halo flash   full-screen unlock moment (EffectsController adds sound/shake)

	Data in:  DataUpdated, LeaderboardUpdated, Notify, HaloUnlocked, LevelUpFeedback
	Data out: RequestLevelUp, RequestPrestige, RequestSetHaloColor, RequestBuyBoost,
	          RequestBuyCosmetic, RequestEquipCosmetic, RequestBuyPerk, RequestClaimDaily,
	          MarketplaceService prompts (server grants via ProcessReceipt)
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
local Theme = require(Modules.Theme)

local player = Players.LocalPlayer
local gui = script.Parent
local C = Theme.Colors

local toast                   -- forward-declared; defined in the Toasts section
local snapshot = nil          -- latest DataUpdated payload
local leaderboard = nil       -- latest LeaderboardUpdated payload
local selectedStat = Config.STAT_ORDER[1]

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function sfx(key, jitter)
	local bridge = ReplicatedStorage:FindFirstChild("Mog_PlaySound")
	if bridge then
		bridge:Fire(key, jitter)
	end
end

local function make(className, props, parent)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function label(parent, name, text, size, pos, opts)
	opts = opts or {}
	local l = make("TextLabel", { Name = name, Text = text, Size = size, Position = pos or UDim2.new() }, parent)
	Theme.text(l, opts.TextSize or 14, opts.TextColor3, opts.Font)
	for k, v in pairs(opts) do
		if k ~= "TextSize" and k ~= "TextColor3" and k ~= "Font" then
			l[k] = v
		end
	end
	return l
end

local function button(parent, name, text, size, pos, onClick, opts)
	opts = opts or {}
	local b = make("TextButton", { Name = name, Text = text, Size = size, Position = pos or UDim2.new(), TextSize = opts.TextSize or 14, TextWrapped = true }, parent)
	Theme.button(b, opts.Color)
	if opts.Visible ~= nil then
		b.Visible = opts.Visible
	end
	if opts.TextColor3 then
		b.TextColor3 = opts.TextColor3
	end
	b.MouseButton1Click:Connect(function()
		if not b.Active then
			sfx("Error")
			return
		end
		sfx("Click", 0.2)
		if onClick then
			onClick()
		end
	end)
	return b
end

local function panel(name, size, pos)
	local f = make("Frame", { Name = name, Size = size, Position = pos, Visible = false }, gui)
	Theme.panel(f)
	return f
end

local function header(p, text, subtext)
	label(p, "Header", text, UDim2.new(1, -60, 0, 30), UDim2.new(0, 14, 0, 8), { Font = Theme.FontBlack, TextSize = 18 })
	local sub = label(p, "Sub", subtext or "", UDim2.new(1, -60, 0, 18), UDim2.new(0, 14, 0, 36), { TextSize = 12, TextColor3 = C.TextDim })
	button(p, "Close", "✕", UDim2.new(0, 30, 0, 30), UDim2.new(1, -40, 0, 8), function()
		Theme.close(p)
	end, { Color = C.Red, TextSize = 14 })
	return sub
end

local function openPanel(p, refresh)
	sfx("Open")
	Theme.open(p)
	if refresh then
		refresh()
	end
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

local function fmtTime(sec)
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then
		return ("%dh %dm"):format(sec // 3600, (sec % 3600) // 60)
	end
	return ("%dm %02ds"):format(sec // 60, sec % 60)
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

--- Horizontal progress bar; returns (frame, fill).
local function progressBar(parent, name, size, pos, color)
	local bg = make("Frame", { Name = name, Size = size, Position = pos, BackgroundColor3 = Color3.fromRGB(10, 8, 18), BorderSizePixel = 0 }, parent)
	Theme.corner(bg, 6)
	local fill = make("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = color, BorderSizePixel = 0 }, bg)
	Theme.corner(fill, 6)
	Theme.gradient(fill, Color3.new(1, 1, 1), Color3.fromRGB(170, 170, 170), 0)
	return bg, fill
end

local function setBar(fill, alpha)
	TweenService:Create(fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1) }):Play()
end

---------------------------------------------------------------------------
-- HUD
---------------------------------------------------------------------------

local hud = make("Frame", { Name = "HUD", Size = UDim2.new(1, 0, 0, 76), BackgroundColor3 = C.BgHud, BackgroundTransparency = 0.15, BorderSizePixel = 0 }, gui)
Theme.gradient(hud, Color3.fromRGB(40, 20, 70), C.BgHud, 90)
make("Frame", { Name = "Underline", Size = UDim2.new(1, 0, 0, 2), Position = UDim2.new(0, 0, 1, 0), BackgroundColor3 = C.Accent, BorderSizePixel = 0 }, hud)

local cloutLabel = label(hud, "Clout", "💸 0", UDim2.new(0, 250, 0, 32), UDim2.new(0, 14, 0, 6), { Font = Theme.FontBlack, TextSize = 26, TextColor3 = C.Gold })
local incomeLabel = label(hud, "Income", "+0/s", UDim2.new(0, 250, 0, 18), UDim2.new(0, 16, 0, 40), { TextSize = 13, TextColor3 = C.Green, Font = Theme.Font })
local tapLabel = label(hud, "Tap", "", UDim2.new(0, 250, 0, 16), UDim2.new(0, 16, 0, 58), { TextSize = 11, TextColor3 = C.TextDim })
local multLabel = label(hud, "Multipliers", "", UDim2.new(0, 460, 0, 20), UDim2.new(0, 270, 0, 8), { TextSize = 13, Font = Theme.Font })
local divLabel = label(hud, "Diversification", "", UDim2.new(0, 460, 0, 16), UDim2.new(0, 270, 0, 30), { TextSize = 12, TextColor3 = C.Gold })
local divBar, divFill = progressBar(hud, "DivBar", UDim2.new(0, 200, 0, 6), UDim2.new(0, 270, 0, 48), C.Gold)
local boostLabel = label(hud, "Boosts", "", UDim2.new(0, 460, 0, 16), UDim2.new(0, 270, 0, 56), { TextSize = 11, TextColor3 = Color3.fromRGB(255, 170, 120) })
local titleLabel = label(hud, "Title", "", UDim2.new(0, 300, 0, 22), UDim2.new(0, 740, 0, 8), { Font = Theme.FontBlack, TextSize = 15, TextColor3 = C.Accent2 })
local haloLabel = label(hud, "HaloStatus", "", UDim2.new(0, 300, 0, 16), UDim2.new(0, 740, 0, 32), { TextSize = 12, TextColor3 = C.TextDim })
local haloBar, haloFill = progressBar(hud, "HaloBar", UDim2.new(0, 220, 0, 6), UDim2.new(0, 740, 0, 50), C.Gold)
divBar.Visible = true
haloBar.Visible = true

-- Menu buttons (bottom-left dock so they don't fight the top bar on small screens)
local dock = make("Frame", { Name = "Dock", Size = UDim2.new(0, 640, 0, 44), Position = UDim2.new(0, 12, 1, -56), BackgroundTransparency = 1 }, gui)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center }, dock)

---------------------------------------------------------------------------
-- STAT SHOP
---------------------------------------------------------------------------

local shop = panel("StatShop", UDim2.new(0, 560, 0, 380), UDim2.new(0.5, -280, 0.5, -190))
header(shop, "🛒 STAT SHOP", "spend Clout, become Him")

local tabRow = make("Frame", { Name = "Tabs", Size = UDim2.new(1, -28, 0, 40), Position = UDim2.new(0, 14, 0, 58), BackgroundTransparency = 1 }, shop)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, tabRow)
local tabButtons = {}

local content = make("Frame", { Name = "Content", Size = UDim2.new(1, -28, 1, -116), Position = UDim2.new(0, 14, 0, 104) }, shop)
Theme.well(content)
local cName = label(content, "StatName", "", UDim2.new(1, -24, 0, 30), UDim2.new(0, 12, 0, 10), { Font = Theme.FontBlack, TextSize = 22 })
local cFlavor = label(content, "Flavor", "", UDim2.new(1, -24, 0, 36), UDim2.new(0, 12, 0, 42), { TextSize = 13, TextColor3 = C.TextDim })
local cLevel = label(content, "Level", "", UDim2.new(0.5, -12, 0, 24), UDim2.new(0, 12, 0, 84), { Font = Theme.Font, TextSize = 17 })
local cCost = label(content, "NextCost", "", UDim2.new(0.5, -12, 0, 24), UDim2.new(0.5, 0, 0, 84), { Font = Theme.Font, TextSize = 17, TextColor3 = C.Gold, TextXAlignment = Enum.TextXAlignment.Right })
local _, levelFill = progressBar(content, "LevelBar", UDim2.new(1, -24, 0, 10), UDim2.new(0, 12, 0, 112), C.Accent)
local cTier = label(content, "VisualTier", "", UDim2.new(1, -24, 0, 18), UDim2.new(0, 12, 0, 126), { TextSize = 12, TextColor3 = C.Accent2 })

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

local buyBtn = button(content, "Buy", "Level Up", UDim2.new(0.32, 0, 0, 46), UDim2.new(0, 12, 1, -58), function() requestLevelUp(1) end, { Color = C.Green, TextSize = 13 })
local buy10Btn = button(content, "Buy10", "Level Up x10", UDim2.new(0.32, 0, 0, 46), UDim2.new(0.34, 0, 1, -58), function() requestLevelUp(10) end, { Color = C.Accent2, TextSize = 13 })
local robuxBtn = button(content, "RobuxLevels", "+10 Levels (Robux)", UDim2.new(0.32, 0, 0, 46), UDim2.new(0.68, -12, 1, -58), function()
	local product = Config.DeveloperProductsByKey["Levels_" .. selectedStat]
	if product and product.Id ~= 0 then
		MarketplaceService:PromptProductPurchase(player, product.Id)
	end
end, { Color = C.Purple, TextSize = 13 })

local function pickTierLabel(tiers, level)
	local chosen = tiers[1]
	for _, row in ipairs(tiers) do
		if level >= row.MinLevel then chosen = row else break end
	end
	return chosen and chosen.Label or ""
end

local function visualTierLabel(statKey, level)
	local v = Config.Visuals[statKey]
	if statKey == "Physique" then
		return ("Avatar scale x%.2f"):format(math.min(v.MaxScale, 1 + v.ScalePerLevel * level))
	elseif statKey == "IQ" then
		local t = pickTierLabel(v.AccessoryTiers, level)
		return "Accessory: " .. (t ~= "" and t or "none yet")
	elseif statKey == "Aura" then
		return "Aura: " .. pickTierLabel(v.ColorTiers, level)
	elseif statKey == "Drip" then
		return "Fit: " .. pickTierLabel(v.OutfitTiers, level)
	elseif statKey == "Confidence" then
		return "Walk: " .. pickTierLabel(v.WalkAnimTiers, level)
	end
	return ""
end

local function refreshShop()
	if not snapshot or not shop.Visible then
		return
	end
	local def = Config.Stats[selectedStat]
	local s = snapshot.Stats[selectedStat]
	local color = Theme.StatColors[selectedStat]
	cName.Text = ("%s %s"):format(def.Emoji, def.DisplayName)
	cName.TextColor3 = color
	cFlavor.Text = def.Flavor
	cLevel.Text = ("Level %d / %d"):format(s.Level, Config.MAX_STAT_LEVEL)
	levelFill.BackgroundColor3 = color
	setBar(levelFill, s.Level / Config.MAX_STAT_LEVEL)
	if s.Maxed then
		cCost.Text = "MAXED 🏆"
		buyBtn.Text = "Maxed"
		buy10Btn.Text = "Maxed"
		Theme.setButtonColor(buyBtn, C.Green, false)
		Theme.setButtonColor(buy10Btn, C.Accent2, false)
	else
		cCost.Text = ("Next: %s"):format(fmt(s.NextCost))
		local total10, count10 = StatManager.GetCumulativeCost(selectedStat, s.Level, 10, snapshot.CostDiscount)
		buyBtn.Text = ("Level Up\n%s Clout"):format(fmt(s.NextCost))
		buy10Btn.Text = ("Up x%d\n%s Clout"):format(count10, fmt(total10))
		Theme.setButtonColor(buyBtn, C.Green, snapshot.Clout >= s.NextCost)
		Theme.setButtonColor(buy10Btn, C.Accent2, snapshot.Clout >= total10)
	end
	cTier.Text = visualTierLabel(selectedStat, s.Level)
	local product = Config.DeveloperProductsByKey["Levels_" .. selectedStat]
	robuxBtn.Visible = product ~= nil and product.Id ~= 0

	for key, tb in pairs(tabButtons) do
		local lvl = snapshot.Stats[key].Level
		tb.Text = ("%s %d"):format(Config.Stats[key].Emoji, lvl)
		Theme.setButtonColor(tb, key == selectedStat and Theme.StatColors[key] or C.BgLight, true)
		tb:FindFirstChildOfClass("UIStroke").Transparency = key == selectedStat and 0 or 0.7
	end
end

for _, key in ipairs(Config.STAT_ORDER) do
	tabButtons[key] = button(tabRow, "Tab_" .. key, Config.Stats[key].Emoji, UDim2.new(0.2, -5, 1, 0), nil, function()
		selectedStat = key
		refreshShop()
	end, { Color = C.BgLight, TextSize = 14 })
end

---------------------------------------------------------------------------
-- Generic list panel (Robux / Boost / Cosmetic / Prestige shops)
---------------------------------------------------------------------------

local function listPanel(name, headerText, subtext, size)
	local p = panel(name, size or UDim2.new(0, 480, 0, 460), UDim2.new(0.5, -240, 0.5, -230))
	local sub = header(p, headerText, subtext)
	local list = make("ScrollingFrame", {
		Name = "List", Size = UDim2.new(1, -28, 1, -70), Position = UDim2.new(0, 14, 0, 60),
		BackgroundTransparency = 1, ScrollBarThickness = 4, ScrollBarImageColor3 = C.Accent,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, BorderSizePixel = 0,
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

local function sectionLabel(list, order, text)
	local l = label(list, "Section", text, UDim2.new(1, -8, 0, 22), nil, { Font = Theme.FontBlack, TextSize = 13, TextColor3 = C.Accent })
	l.LayoutOrder = order
	return l
end

--- One row: title, description, right-hand button. Returns the button.
local function listRow(list, order, title, desc, btnText, btnColor, enabled, onClick, accent)
	local row = make("Frame", { Size = UDim2.new(1, -8, 0, 60), LayoutOrder = order }, list)
	Theme.well(row)
	if accent then
		make("Frame", { Name = "Accent", Size = UDim2.new(0, 4, 1, -12), Position = UDim2.new(0, 0, 0, 6), BackgroundColor3 = accent, BorderSizePixel = 0 }, row)
	end
	label(row, "Name", title, UDim2.new(1, -160, 0, 24), UDim2.new(0, 12, 0, 6), { Font = Theme.Font, TextSize = 14 })
	label(row, "Desc", desc, UDim2.new(1, -160, 0, 30), UDim2.new(0, 12, 0, 28), { TextSize = 11, TextColor3 = C.TextDim })
	local b = button(row, "Action", btnText, UDim2.new(0, 136, 0, 44), UDim2.new(1, -146, 0, 8), onClick, { Color = btnColor, TextSize = 12 })
	Theme.setButtonColor(b, btnColor, enabled)
	return b
end

---------------------------------------------------------------------------
-- ROBUX SHOP
---------------------------------------------------------------------------
local robuxShop, robuxList = listPanel("RobuxShop", "💎 ROBUX SHOP", "pay to mog faster — everything here is optional")
local passButtons = {}
do
	local order = 0
	order += 1
	sectionLabel(robuxList, order, "GAME PASSES")
	for _, key in ipairs(Config.GAMEPASS_ORDER) do
		local pass = Config.GamePasses[key]
		order += 1
		passButtons[key] = listRow(robuxList, order, "🎟️ " .. pass.DisplayName, pass.Description, pass.Id ~= 0 and "Buy" or "Not configured", C.Green, pass.Id ~= 0, function()
			if pass.Id ~= 0 then
				MarketplaceService:PromptGamePassPurchase(player, pass.Id)
			end
		end, C.Gold)
	end
	order += 1
	sectionLabel(robuxList, order, "CLOUT & REBIRTH")
	for _, product in ipairs(Config.DeveloperProducts) do
		if product.Kind ~= "StatLevels" then
			order += 1
			listRow(robuxList, order, "💸 " .. product.DisplayName,
				product.Kind == "RebirthSkip" and "Instant prestige (permanent multiplier). Resets stats." or "Repeatable Clout top-up.",
				product.Id ~= 0 and "Buy" or "Not configured", C.Green, product.Id ~= 0, function()
				if product.Id ~= 0 then
					MarketplaceService:PromptProductPurchase(player, product.Id)
				end
			end, C.Purple)
		end
	end
end

---------------------------------------------------------------------------
-- BOOST SHOP
---------------------------------------------------------------------------
local boostShop, boostList, boostSub = listPanel("BoostShop", "🧃 BOOST VENDING", "")
local function refreshBoostShop()
	if not snapshot or not boostShop.Visible then
		return
	end
	clearList(boostList)
	boostSub.Text = ("Prices scale with your income · one boost per slot · Clout: %s"):format(fmt(snapshot.Clout))
	for i, key in ipairs(Config.BOOST_ORDER) do
		local def = Config.Boosts[key]
		local price = snapshot.BoostPrices[key] or 0
		local active = snapshot.Boosts[key]
		local title = ("%s %s  ·  %s slot"):format(def.Emoji, def.DisplayName, def.Slot)
		local btnText = active and ("Extend · %s left\n%s Clout"):format(fmtTime(active.Remaining), fmt(price)) or ("Buy\n%s Clout"):format(fmt(price))
		listRow(boostList, i, title, def.Description, btnText, C.Red, snapshot.Clout >= price, function()
			invoke("RequestBuyBoost", key)
		end, active and C.Green or C.Red)
	end
end

---------------------------------------------------------------------------
-- COSMETIC SHOP
---------------------------------------------------------------------------
local cosmeticShop, cosmeticList, cosmeticSub = listPanel("CosmeticShop", "🧥 WARDROBE", "")
local SLOT_NAMES = { Trail = "TRAILS", NameColor = "NAME COLOURS", AuraShape = "AURA SHAPES", Emote = "EMOTES" }
local function refreshCosmeticShop()
	if not snapshot or not cosmeticShop.Visible then
		return
	end
	clearList(cosmeticList)
	for _, c in ipairs(cosmeticList:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	cosmeticSub.Text = ("Total Lv.%d · Clout: %s · one equipped per slot"):format(snapshot.TotalLevel, fmt(snapshot.Clout))
	local order = 0
	for _, slot in ipairs(Config.COSMETIC_SLOTS) do
		order += 1
		sectionLabel(cosmeticList, order, SLOT_NAMES[slot] or slot)
		for _, item in ipairs(Config.Cosmetics) do
			if item.Slot == slot then
				order += 1
				local owned = snapshot.Cosmetics.Owned[item.Key]
				local equipped = snapshot.Cosmetics.Equipped[slot] == item.Key
				local price = snapshot.Cosmetics.Prices[item.Key] or 0
				local locked = snapshot.TotalLevel < item.MinTotalLevel
				local title = ("%s %s"):format(item.Emoji, item.DisplayName)
				local swatch = item.Data and (item.Data.Color or (item.Data.Colors and item.Data.Colors[1])) or C.Purple
				if equipped then
					listRow(cosmeticList, order, title, "Equipped ✓", "Unequip", C.Disabled, true, function()
						invoke("RequestEquipCosmetic", slot, nil)
					end, swatch)
				elseif owned then
					listRow(cosmeticList, order, title, "Owned", "Equip", C.Green, true, function()
						invoke("RequestEquipCosmetic", slot, item.Key)
					end, swatch)
				else
					local desc = locked and ("🔒 Unlocks at total level %d"):format(item.MinTotalLevel) or ("Price: %s Clout"):format(fmt(price))
					listRow(cosmeticList, order, title, desc, locked and "Locked" or ("Buy\n%s"):format(fmt(price)), C.Purple,
						(not locked) and snapshot.Clout >= price, function()
						invoke("RequestBuyCosmetic", item.Key)
					end, swatch)
				end
			end
		end
	end
	-- VISUAL POLISH TODO (optional): ViewportFrame previews of each cosmetic on the player's avatar.
end

---------------------------------------------------------------------------
-- PRESTIGE SHOP
---------------------------------------------------------------------------
local prestigeShop, prestigeList, prestigeSub = listPanel("PrestigeShop", "⭐ PRESTIGE ALTAR", "")
local function refreshPrestigeShop()
	if not snapshot or not prestigeShop.Visible then
		return
	end
	clearList(prestigeList)
	prestigeSub.Text = ("Prestige Points: %d  ·  earn %d per prestige, +1 every %d"):format(snapshot.PrestigePoints, Config.PRESTIGE_POINTS_PER_PRESTIGE, Config.PRESTIGE_BONUS_POINT_EVERY)
	for i, key in ipairs(Config.PERK_ORDER) do
		local def = Config.Perks[key]
		local info = snapshot.Perks[key]
		local pips = string.rep("●", info.Rank) .. string.rep("○", def.MaxRank - info.Rank)
		local title = ("%s %s  %s"):format(def.Emoji, def.DisplayName, pips)
		local btnText = info.NextCost and ("Rank up\n%d PP"):format(info.NextCost) or "MAXED"
		listRow(prestigeList, i, title, def.Description, btnText, C.Gold, info.NextCost ~= nil and snapshot.PrestigePoints >= info.NextCost, function()
			invoke("RequestBuyPerk", key)
		end, C.Gold)
	end
end

---------------------------------------------------------------------------
-- HALO panel
---------------------------------------------------------------------------
local haloPanel = panel("HaloPanel", UDim2.new(0, 400, 0, 250), UDim2.new(0.5, -200, 0.5, -125))
header(haloPanel, "😇 HALO EFFECT", "you are Him")
local haloInfo = label(haloPanel, "Info", "", UDim2.new(1, -28, 0, 56), UDim2.new(0, 14, 0, 60), { TextSize = 13 })
local prestigeBtn = button(haloPanel, "Prestige", "PRESTIGE — reset stats for +10% forever", UDim2.new(1, -28, 0, 44), UDim2.new(0, 14, 0, 120), function()
	task.spawn(function()
		local ok, msg = Remotes.Get("RequestPrestige"):InvokeServer()
		if not ok then
			haloInfo.Text = msg
		end
	end)
end, { Color = C.Accent, TextSize = 13 })
local colorRow = make("Frame", { Name = "Colors", Size = UDim2.new(1, -28, 0, 36), Position = UDim2.new(0, 14, 0, 176), BackgroundTransparency = 1 }, haloPanel)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, colorRow)
for _, key in ipairs({ "Default", table.unpack(Config.Visuals.Halo.ExclusiveColorKeys) }) do
	local color = Config.Visuals.Halo.Colors[key]
	button(colorRow, "Color_" .. key, key, UDim2.new(0, 68, 1, 0), nil, function()
		task.spawn(function()
			local _ok, msg = Remotes.Get("RequestSetHaloColor"):InvokeServer(key)
			haloInfo.Text = msg
		end)
	end, { Color = color, TextColor3 = Color3.new(0, 0, 0), TextSize = 11 })
end

---------------------------------------------------------------------------
-- LEADERBOARD (podium top 3 + rows)
---------------------------------------------------------------------------
local lb = panel("Leaderboard", UDim2.new(0, 380, 0, 470), UDim2.new(1, -392, 0, 88))
header(lb, "🏆 TOP MOGGERS", "global · refreshes every minute")
local podium = make("Frame", { Name = "Podium", Size = UDim2.new(1, -28, 0, 110), Position = UDim2.new(0, 14, 0, 60), BackgroundTransparency = 1 }, lb)
local podiumSlots = {}
local podiumSpec = { { 2, 0, 0.3, Color3.fromRGB(200, 200, 215), 70 }, { 1, 0.33, 0.34, C.Gold, 95 }, { 3, 0.67, 0.33, Color3.fromRGB(205, 127, 50), 60 } }
for _, spec in ipairs(podiumSpec) do
	local rank, x, w, color, h = spec[1], spec[2], spec[3], spec[4], spec[5]
	local slot = make("Frame", { Name = "P" .. rank, Size = UDim2.new(w, -4, 0, h), Position = UDim2.new(x, 2, 1, -h) }, podium)
	Theme.well(slot)
	Theme.stroke(slot, color, 2, 0.1)
	label(slot, "Rank", "#" .. rank, UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 0, 4), { Font = Theme.FontBlack, TextSize = 16, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center })
	local nameL = label(slot, "Name", "—", UDim2.new(1, -8, 0, 18), UDim2.new(0, 4, 0, 26), { Font = Theme.Font, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd })
	local scoreL = label(slot, "Score", "", UDim2.new(1, -8, 0, 16), UDim2.new(0, 4, 0, 46), { TextSize = 11, TextColor3 = C.TextDim, TextXAlignment = Enum.TextXAlignment.Center })
	podiumSlots[rank] = { Name = nameL, Score = scoreL }
end
local lbRows = {}
for i = 4, Config.LEADERBOARD_TOP_N do
	lbRows[i] = label(lb, "Row" .. i, ("%d. —"):format(i), UDim2.new(1, -28, 0, 26), UDim2.new(0, 14, 0, 176 + (i - 4) * 28), { TextSize = 13 })
end
local lbSelf = make("Frame", { Name = "Self", Size = UDim2.new(1, -28, 0, 40), Position = UDim2.new(0, 14, 1, -52) }, lb)
Theme.well(lbSelf)
Theme.stroke(lbSelf, C.Accent2, 1.5, 0.2)
local lbSelfLabel = label(lbSelf, "Text", "Your rank: —", UDim2.new(1, -16, 1, 0), UDim2.new(0, 8, 0, 0), { Font = Theme.Font, TextSize = 13, TextColor3 = C.Accent2 })

local function refreshLeaderboard()
	if not leaderboard then
		return
	end
	for rank = 1, 3 do
		local e = leaderboard.Top[rank]
		local slot = podiumSlots[rank]
		slot.Name.Text = e and e.Name or "—"
		slot.Name.TextColor3 = (e and e.UserId == player.UserId) and C.Gold or C.Text
		slot.Score.Text = e and ("%s · %s"):format(fmt(e.Score), e.Title) or ""
	end
	for i = 4, Config.LEADERBOARD_TOP_N do
		local e = leaderboard.Top[i]
		if e then
			lbRows[i].Text = ("%d.  %s  —  %s  [%s]"):format(e.Rank, e.Name, fmt(e.Score), e.Title)
			lbRows[i].TextColor3 = e.UserId == player.UserId and C.Gold or C.Text
		else
			lbRows[i].Text = ("%d.  —"):format(i)
			lbRows[i].TextColor3 = C.TextDim
		end
	end
	if leaderboard.SelfRank then
		lbSelfLabel.Text = ("Your rank: #%d   ·   Mog Score %s"):format(leaderboard.SelfRank, fmt(leaderboard.SelfScore))
	else
		lbSelfLabel.Text = ("Your rank: %d+   ·   Mog Score %s"):format(leaderboard.ScanDepth or 100, fmt(leaderboard.SelfScore))
	end
end

---------------------------------------------------------------------------
-- Daily button + dock
---------------------------------------------------------------------------
local dailyBtn
local function refreshDaily()
	if not snapshot or not dailyBtn then
		return
	end
	local d = snapshot.Daily
	if d.CanClaim then
		dailyBtn.Text = ("🎁 Day %d: +%s"):format(d.Streak, fmt(d.Amount))
		Theme.setButtonColor(dailyBtn, C.Green, true)
	else
		dailyBtn.Text = ("🎁 %s"):format(fmtTime(d.SecondsUntilNext))
		Theme.setButtonColor(dailyBtn, C.BgLight, true)
	end
end

button(dock, "ShopBtn", "🛒 Stats", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(shop); refreshShop() end, { Color = C.Accent })
button(dock, "BoostBtn", "🧃 Boosts", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(boostShop); refreshBoostShop() end, { Color = C.Red })
button(dock, "CosmeticBtn", "🧥 Drip", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(cosmeticShop); refreshCosmeticShop() end, { Color = C.Purple })
button(dock, "PerkBtn", "⭐ Perks", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(prestigeShop); refreshPrestigeShop() end, { Color = C.Gold, TextColor3 = Color3.new(0, 0, 0) })
button(dock, "RobuxBtn", "💎 Robux", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(robuxShop) end, { Color = C.Accent2, TextColor3 = Color3.new(0, 0, 0) })
button(dock, "LBBtn", "🏆 Board", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(lb) end, { Color = C.BgLight })
local haloBtn = button(dock, "HaloBtn", "😇 Halo", UDim2.new(0, 92, 1, 0), nil, function() Theme.toggle(haloPanel) end, { Color = C.Gold, TextColor3 = Color3.new(0, 0, 0), Visible = false })
dailyBtn = button(dock, "DailyBtn", "🎁 Daily", UDim2.new(0, 130, 1, 0), nil, function() invoke("RequestClaimDaily") end, { Color = C.BgLight })

---------------------------------------------------------------------------
-- Kiosk prompts open the matching panel
---------------------------------------------------------------------------
local panelsByName = {
	BoostShop = { boostShop, refreshBoostShop },
	CosmeticShop = { cosmeticShop, refreshCosmeticShop },
	PrestigeShop = { prestigeShop, refreshPrestigeShop },
}
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player then
		return
	end
	local entry = prompt:GetAttribute("ShopPanel") and panelsByName[prompt:GetAttribute("ShopPanel")]
	if entry and not entry[1].Visible then
		openPanel(entry[1], entry[2])
	end
end)

---------------------------------------------------------------------------
-- Toasts (slide in from the right, colour-coded)
---------------------------------------------------------------------------
local toastHolder = make("Frame", { Name = "Toasts", Size = UDim2.new(0, 360, 0, 320), Position = UDim2.new(1, -372, 1, -392), BackgroundTransparency = 1 }, gui)
make("UIListLayout", { VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, toastHolder)
local toastColors = {
	info = C.BgLight, success = C.Green, error = C.Red, levelup = C.Accent2, purchase = C.Purple, milestone = C.Gold,
}
local toastIcons = { info = "💬", success = "✅", error = "❌", levelup = "⬆️", purchase = "🛍️", milestone = "🏆" }
local toastCounter = 0
function toast(kind, text, duration)
	toastCounter += 1
	local t = make("TextLabel", {
		Name = "Toast", Text = ("%s  %s"):format(toastIcons[kind] or "💬", text), Size = UDim2.new(1, 0, 0, 46),
		LayoutOrder = toastCounter, TextSize = 13, TextWrapped = true, BackgroundColor3 = C.Bg, BackgroundTransparency = 0.1,
		TextColor3 = C.Text, Font = Theme.Font, TextXAlignment = Enum.TextXAlignment.Left, BorderSizePixel = 0,
	}, toastHolder)
	Theme.corner(t, 10)
	Theme.stroke(t, toastColors[kind] or C.Stroke, 2, 0)
	Theme.padding(t, 10)
	make("Frame", { Name = "Bar", Size = UDim2.new(0, 4, 1, -10), Position = UDim2.new(0, -6, 0, 5), BackgroundColor3 = toastColors[kind] or C.Stroke, BorderSizePixel = 0 }, t)
	local scale = Instance.new("UIScale")
	scale.Scale = 0.6
	scale.Parent = t
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	if kind == "milestone" then
		t.TextColor3 = C.Gold
		t.Font = Theme.FontBlack
	end
	task.delay(duration or 4, function()
		local tw = TweenService:Create(t, TweenInfo.new(0.4), { BackgroundTransparency = 1, TextTransparency = 1 })
		tw:Play()
		for _, c in ipairs(t:GetChildren()) do
			if c:IsA("UIStroke") then TweenService:Create(c, TweenInfo.new(0.4), { Transparency = 1 }):Play() end
			if c:IsA("Frame") then TweenService:Create(c, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play() end
		end
		tw.Completed:Wait()
		t:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Halo unlock flash
---------------------------------------------------------------------------
local function haloFlash()
	local flash = make("Frame", { Name = "HaloFlash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.Gold, BackgroundTransparency = 0.15, ZIndex = 50, BorderSizePixel = 0 }, gui)
	Theme.gradient(flash, Color3.new(1, 1, 1), C.Gold, 90)
	local txt = label(flash, "Text", "✨ HALO EFFECT UNLOCKED ✨\nYou are Him.", UDim2.fromScale(1, 1), nil,
		{ TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.FontBlack, TextSize = 52, TextColor3 = Color3.fromRGB(60, 30, 0), ZIndex = 51 })
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = txt
	TweenService:Create(scale, TweenInfo.new(0.6, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(2.6, function()
		TweenService:Create(flash, TweenInfo.new(1), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(txt, TweenInfo.new(1), { TextTransparency = 1 }):Play()
		task.wait(1)
		flash:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Snapshot -> HUD
---------------------------------------------------------------------------
local lastClout = nil
local function refreshHUD()
	if not snapshot then
		return
	end
	Theme.countTo(cloutLabel, snapshot.Clout, function(n) return "💸 " .. fmt(n) end, 0.5)
	if lastClout and snapshot.Clout > lastClout + math.max(50, snapshot.IncomePerSecond * 3) then
		Theme.punch(cloutLabel, 1.15, 0.3)
	end
	lastClout = snapshot.Clout
	incomeLabel.Text = ("+%s/s passive"):format(fmt(snapshot.IncomePerSecond))
	tapLabel.Text = ("tap pays %s  ·  discount %d%%"):format(fmt(snapshot.TapReward), math.floor(snapshot.CostDiscount * 100 + 0.5))
	local m = snapshot.Multipliers
	multLabel.Text = ("Total %s   ·   Div %s  Prestige %s  Pass %s  Perks %s  Boost %s"):format(
		fmtMult(snapshot.TotalMultiplier), fmtMult(m.Diversification), fmtMult(m.Prestige), fmtMult(m.GamePass), fmtMult(m.Perks), fmtMult(m.Boost))
	divLabel.Text = ("Diversification %d/5 stats above Lv.%d"):format(snapshot.DiversifiedStats, Config.DIVERSIFICATION_LEVEL_THRESHOLD)
	setBar(divFill, snapshot.DiversifiedStats / #Config.STAT_ORDER)
	local parts = {}
	for key, b in pairs(snapshot.Boosts) do
		table.insert(parts, ("%s %s"):format(Config.Boosts[key].Emoji, fmtTime(b.Remaining)))
	end
	table.sort(parts)
	boostLabel.Text = #parts > 0 and ("Boosts: " .. table.concat(parts, "   ")) or "Boosts: none active"
	titleLabel.Text = ("%s  ·  Lv.%d  ·  %d PP"):format(snapshot.Title, snapshot.TotalLevel, snapshot.PrestigePoints)
	if snapshot.HaloUnlocked then
		haloLabel.Text = ("😇 Halo ACTIVE · %s  ·  Score %s"):format(snapshot.HaloColor, fmt(snapshot.MogScore))
		haloLabel.TextColor3 = C.Gold
		setBar(haloFill, 1)
	else
		haloLabel.Text = ("Halo in %d levels  ·  Score %s"):format(math.max(0, snapshot.HaloThreshold - snapshot.TotalLevel), fmt(snapshot.MogScore))
		haloLabel.TextColor3 = C.TextDim
		setBar(haloFill, snapshot.TotalLevel / snapshot.HaloThreshold)
	end
	haloBtn.Visible = snapshot.HaloUnlocked
	prestigeBtn.Visible = snapshot.CanPrestige
	haloInfo.Text = snapshot.CanPrestige
		and ("Prestige %d. Resetting grants +%d%% Clout forever, Prestige Points for the Altar, and a badge. Your Halo stays."):format(snapshot.Prestige, math.floor(Config.PRESTIGE_MULTIPLIER_PER_LEVEL * 100 + 0.5))
		or ("Prestige %d. Reach total level %d again to prestige."):format(snapshot.Prestige, snapshot.HaloThreshold)
	for key, b in pairs(passButtons) do
		if snapshot.OwnedPasses[key] then
			b.Text = "Owned ✓"
			Theme.setButtonColor(b, C.Disabled, false)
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
	toast(kind, text, kind == "milestone" and 6 or nil)
end)

Remotes.Get("HaloUnlocked").OnClientEvent:Connect(haloFlash)

Remotes.Get("LevelUpFeedback").OnClientEvent:Connect(function(statKey, _level, milestone)
	local tb = tabButtons[statKey]
	if tb then
		Theme.punch(tb, milestone and 1.4 or 1.15, 0.3)
	end
	Theme.punch(cLevel, 1.2, 0.25)
end)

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
