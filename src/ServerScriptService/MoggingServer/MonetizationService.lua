--[[
	MonetizationService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/MonetizationService

	All Robux-facing server logic:
	  * ProcessReceipt for Developer Products, idempotent via
	    profile.ProcessedReceipts (PurchaseIds persisted with the player data,
	    so a server crash between grant and ack can't double-grant).
	  * Game Pass ownership refresh on join + PromptGamePassPurchaseFinished
	    for live grants.
	  * Auto-Farm pass: capped offline Clout on join.

	Policy compliance notes:
	  * Every product is accelerative; free progression reaches every unlock.
	  * No randomized paid rewards. If any are ever added, odds MUST be shown
	    in-experience before purchase (Roblox paid-random-item policy).
	  * Grants are purely personal (Clout, own stat levels, own cosmetics).

	Signals:
	  MonetizationService.ProductGranted:Fire(player, productDef, profile)
	  MonetizationService.GamePassGranted:Fire(player, passKey, profile)
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Signal = require(Modules.Signal)
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)
local HaloService = require(script.Parent.HaloService)

local MonetizationService = {}
MonetizationService.ProductGranted = Signal.new()
MonetizationService.GamePassGranted = Signal.new()

local function notify(player, kind, text)
	Remotes.Get("Notify"):FireClient(player, kind, text)
end

---------------------------------------------------------------------------
-- Game Passes
---------------------------------------------------------------------------

--- Re-check ownership of every configured pass. Yields. Returns list of newly-owned keys.
function MonetizationService.RefreshGamePasses(player, profile)
	local newlyOwned = {}
	for _, key in ipairs(Config.GAMEPASS_ORDER) do
		local pass = Config.GamePasses[key]
		if pass.Id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.Id)
			if ok then
				if owns and not profile.OwnedPasses[key] then
					table.insert(newlyOwned, key)
				end
				-- Trust the live answer when the call succeeds (handles refunds too).
				profile.OwnedPasses[key] = owns and true or nil
			elseif profile.OwnedPasses[key] then
				-- API failed: keep the cached ownership so paying players aren't punished by an outage.
				warn(("[Monetization] UserOwnsGamePassAsync failed for %s/%s: %s"):format(player.Name, key, tostring(owns)))
			end
		end
	end
	return newlyOwned
end

local function applyGamePass(player, profile, key)
	profile.OwnedPasses[key] = true
	if key == "VIP" then
		player:SetAttribute("IsVIP", true)
	end
	-- Client EffectsController plays purchase SFX + a screen pulse on Notify("purchase").
	notify(player, "purchase", ("Unlocked: %s"):format(Config.GamePasses[key].DisplayName))
	MonetizationService.GamePassGranted:Fire(player, key, profile)
	DataService.Save(player, "gamepass")
end

local function onGamePassPurchaseFinished(player, gamePassId, wasPurchased)
	if not wasPurchased then
		return
	end
	local profile = DataService.Get(player)
	if not profile then
		return
	end
	for key, pass in pairs(Config.GamePasses) do
		if pass.Id == gamePassId then
			applyGamePass(player, profile, key)
			return
		end
	end
	warn("[Monetization] Purchased unknown game pass id " .. tostring(gamePassId))
end

---------------------------------------------------------------------------
-- Auto-Farm: capped offline earnings on join
---------------------------------------------------------------------------
function MonetizationService.GrantOfflineEarnings(player, profile)
	if (profile.LastSaveTime or 0) <= 0 then
		return 0
	end
	local elapsed = os.time() - profile.LastSaveTime
	if elapsed < 60 then
		return 0 -- ignore quick rejoins
	end
	-- Auto-Farm pass and/or Offline Mogging perk; StatManager picks the better of the two.
	local earned, counted = StatManager.GetOfflineEarnings(profile, elapsed)
	if earned > 0 then
		StatManager.AddClout(profile, earned)
		profile.LifetimeClout = (profile.LifetimeClout or 0) + earned
		notify(player, "purchase", ("Welcome back: you mogged %s Clout while touching grass (%dh %dm offline)."):format(
			tostring(earned), counted // 3600, (counted % 3600) // 60))
		-- The HUD Clout counter animates the jump; VISUAL POLISH TODO (optional): dedicated welcome-back panel.
	end
	return earned
end

---------------------------------------------------------------------------
-- Developer Products
---------------------------------------------------------------------------

--- Grant handlers by Kind. Each returns ok:boolean, message:string.
local grantHandlers = {}

grantHandlers.Clout = function(player, profile, product)
	StatManager.AddClout(profile, product.Amount)
	profile.LifetimeClout = (profile.LifetimeClout or 0) + product.Amount
	return true, ("+%s Clout. Money can't buy happiness but it can buy aura."):format(tostring(product.Amount))
end

grantHandlers.StatLevels = function(player, profile, product)
	local added = StatManager.AddLevels(profile, product.Stat, product.Amount)
	if added <= 0 then
		-- Already maxed: convert to Clout so the purchase is never a dead loss.
		local refund = StatManager.GetCost(product.Stat, Config.MAX_STAT_LEVEL - 1) * product.Amount
		StatManager.AddClout(profile, refund)
		return true, ("%s is already maxed — converted to %s Clout instead."):format(product.Stat, tostring(refund))
	end
	HaloService.CheckUnlock(player, profile)
	return true, ("+%d %s levels. Instant gains, zero effort. Iconic."):format(added, Config.Stats[product.Stat].DisplayName)
end

grantHandlers.RebirthSkip = function(player, profile, product)
	local ok, message = HaloService.TryPrestige(player, profile, true)
	if not ok then
		-- Nothing to rebirth (fresh account). Not a failure we want to retry forever; grant a consolation.
		StatManager.AddClout(profile, Config.DeveloperProductsByKey.Clout_Small.Amount)
		return true, "Nothing to rebirth yet, so here's some Clout instead. Go level something first."
	end
	return true, message
end

local function recordReceipt(profile, purchaseId)
	table.insert(profile.ProcessedReceipts, purchaseId)
	while #profile.ProcessedReceipts > Config.MAX_STORED_RECEIPTS do
		table.remove(profile.ProcessedReceipts, 1)
	end
end

--- Save with a few retries if another save is in flight. Returns ok.
local function saveForReceipt(player)
	for _ = 1, 10 do
		if DataService.Save(player, "receipt") then
			return true
		end
		task.wait(0.5)
	end
	return false
end

--- MarketplaceService.ProcessReceipt callback. Must return a ProductPurchaseDecision.
function MonetizationService.ProcessReceipt(receiptInfo)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		-- Player left; Roblox will call us again next time they join.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = DataService.WaitForProfile(player, 20)
	if not profile or DataService.DidLoadFail(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- Idempotency: already granted (possibly on a previous server).
	if table.find(profile.ProcessedReceipts, receiptInfo.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local product = Config.DeveloperProductsById[receiptInfo.ProductId]
	if not product then
		warn(("[Monetization] Receipt for unknown ProductId %d — add it to Config.DeveloperProducts"):format(receiptInfo.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local handler = grantHandlers[product.Kind]
	if not handler then
		warn("[Monetization] No grant handler for Kind " .. tostring(product.Kind))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local ok, success, message = pcall(handler, player, profile, product)
	if not ok or not success then
		warn(("[Monetization] Grant failed for %s: %s"):format(product.Key, tostring(success or message)))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- Record BEFORE saving so an in-memory retry (save failed) is a no-op grant.
	recordReceipt(profile, receiptInfo.PurchaseId)

	if not saveForReceipt(player) then
		-- Keep the in-memory grant; Roblox retries, hits the ProcessedReceipts check, we try saving again.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	notify(player, "purchase", message)
	-- Client EffectsController plays purchase SFX + pulse; the HUD counter tweens the new Clout value.
	MonetizationService.ProductGranted:Fire(player, product, profile)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function MonetizationService.Init()
	MarketplaceService.ProcessReceipt = MonetizationService.ProcessReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onGamePassPurchaseFinished)

	-- On profile load: refresh passes, then offline earnings (needs pass info).
	DataService.ProfileLoaded:Connect(function(player, profile)
		local newlyOwned = MonetizationService.RefreshGamePasses(player, profile)
		if player.Parent ~= Players then
			return
		end
		player:SetAttribute("IsVIP", profile.OwnedPasses.VIP == true)
		for _, key in ipairs(newlyOwned) do
			MonetizationService.GamePassGranted:Fire(player, key, profile)
		end
		MonetizationService.GrantOfflineEarnings(player, profile)
	end)

	local unset = {}
	for key, pass in pairs(Config.GamePasses) do
		if pass.Id == 0 then
			table.insert(unset, key)
		end
	end
	if #unset > 0 then
		warn("[Monetization] Game passes with Id = 0 (disabled until configured): " .. table.concat(unset, ", "))
	end
	print("[MonetizationService] ready")
end

return MonetizationService
