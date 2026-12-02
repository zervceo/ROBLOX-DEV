--[[
	ShopService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/ShopService

	Server side of the three Clout/Prestige shops and the daily streak:
	  * Boost Shop     (Clout -> timed multipliers)         RequestBuyBoost
	  * Cosmetic Shop  (Clout -> permanent flex items)      RequestBuyCosmetic / RequestEquipCosmetic
	  * Prestige Shop  (Prestige Points -> permanent perks) RequestBuyPerk
	  * Daily streak   (free Clout once per UTC day)        RequestClaimDaily

	All pricing/validation lives in StatManager; this module only wires remotes,
	rate-limits, notifies, saves and spawns the physical kiosks
	(Workspace/Shops/<ShopKey>) that open the client panels.

	Signals:
	  ShopService.Purchased:Fire(player, profile, kind, key)   kind = "Boost"|"Cosmetic"|"Equip"|"Perk"|"Daily"
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Signal = require(Modules.Signal)
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)
local PropBuilder = require(script.Parent.PropBuilder)

local ShopService = {}
ShopService.Purchased = Signal.new()

local SHOPS_FOLDER = "Shops"
local REQUEST_LIMIT = 8 -- shop requests per second per player
local counters = {}

local function notify(player, kind, text)
	Remotes.Get("Notify"):FireClient(player, kind, text)
end

local function rateLimited(player)
	local now = os.clock()
	local c = counters[player]
	if not c or now - c.Start >= 1 then
		counters[player] = { Start = now, Count = 1 }
		return false
	end
	c.Count += 1
	return c.Count > REQUEST_LIMIT
end

--- Shared wrapper: validates session + rate limit, runs fn(profile) -> ok, message, then saves on success.
local function handle(kind, player, fn)
	if rateLimited(player) then
		return false, "Slow down."
	end
	local profile = DataService.Get(player)
	if not profile then
		return false, "Data still loading."
	end
	local ok, message, extra = fn(profile)
	if ok then
		notify(player, "purchase", message)
		ShopService.Purchased:Fire(player, profile, kind, extra)
		-- Client EffectsController plays purchase SFX + confetti from the Notify("purchase") event.
		if kind ~= "Equip" then
			task.spawn(DataService.Save, player, "shop-" .. kind)
		end
	end
	return ok, message
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------

local function onBuyBoost(player, boostKey)
	if type(boostKey) ~= "string" then
		return false, "Invalid boost."
	end
	return handle("Boost", player, function(profile)
		local ok, msg = StatManager.ApplyBuyBoost(profile, boostKey, os.time())
		return ok, msg, boostKey
	end)
end

local function onBuyCosmetic(player, key)
	if type(key) ~= "string" then
		return false, "Invalid item."
	end
	return handle("Cosmetic", player, function(profile)
		local ok, msg = StatManager.ApplyBuyCosmetic(profile, key)
		return ok, msg, key
	end)
end

local function onEquipCosmetic(player, slot, key)
	if type(slot) ~= "string" or (key ~= nil and type(key) ~= "string") then
		return false, "Invalid request."
	end
	return handle("Cosmetic", player, function(profile)
		local ok, msg = StatManager.ApplyEquipCosmetic(profile, slot, key)
		return ok, msg, key
	end)
end

local function onBuyPerk(player, perkKey)
	if type(perkKey) ~= "string" then
		return false, "Invalid perk."
	end
	return handle("Perk", player, function(profile)
		local ok, msg = StatManager.ApplyBuyPerk(profile, perkKey)
		return ok, msg, perkKey
	end)
end

local function onClaimDaily(player)
	return handle("Daily", player, function(profile)
		local ok, msg, amount = StatManager.ApplyClaimDaily(profile, os.time())
		if ok then
			profile.LifetimeClout = (profile.LifetimeClout or 0) + amount
		end
		return ok, msg, amount
	end)
end

---------------------------------------------------------------------------
-- Physical kiosks (Workspace/Shops/<ShopKey>) — the client opens the panel
-- on ProximityPrompt trigger; nothing is purchased by touching the kiosk.
-- Procedural kiosks come from PropBuilder; drop assets/models/Shop_*.fbx into
-- Workspace/Shops with the same names to use the Blender meshes instead.
---------------------------------------------------------------------------

local function createPlaceholderKiosk(folder, shopKey, def)
	local model = PropBuilder.BuildShop(shopKey, def.PlaceholderPosition)
	PropBuilder.AddLabel(model, "🏪 " .. def.Label, Color3.fromRGB(255, 220, 120))
	model.Parent = folder
	return model
end

local function wireKiosk(kiosk, shopKey, def)
	local named = kiosk:GetAttribute("PromptPart")
	local promptParent = kiosk:IsA("BasePart") and kiosk or ((named and kiosk:FindFirstChild(named)) or kiosk.PrimaryPart or kiosk:FindFirstChildWhichIsA("BasePart", true))
	if not promptParent then
		return
	end
	local prompt = promptParent:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "OpenPrompt"
		prompt.ActionText = def.Prompt
		prompt.ObjectText = def.Label
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = promptParent
	end
	-- The client reads this attribute from ProximityPromptService.PromptTriggered to open the right panel.
	prompt:SetAttribute("ShopPanel", def.Panel)
	kiosk:SetAttribute("ShopKey", shopKey)
end

function ShopService.Init()
	Remotes.Get("RequestBuyBoost").OnServerInvoke = onBuyBoost
	Remotes.Get("RequestBuyCosmetic").OnServerInvoke = onBuyCosmetic
	Remotes.Get("RequestEquipCosmetic").OnServerInvoke = onEquipCosmetic
	Remotes.Get("RequestBuyPerk").OnServerInvoke = onBuyPerk
	Remotes.Get("RequestClaimDaily").OnServerInvoke = onClaimDaily

	local folder = Workspace:FindFirstChild(SHOPS_FOLDER)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = SHOPS_FOLDER
		folder.Parent = Workspace
	end
	for _, shopKey in ipairs(Config.SHOP_ORDER) do
		local def = Config.Shops[shopKey]
		local kiosk = folder:FindFirstChild(shopKey)
		if not kiosk and Config.AUTO_CREATE_PLACEHOLDER_SHOPS then
			kiosk = createPlaceholderKiosk(folder, shopKey, def)
		end
		if kiosk then
			wireKiosk(kiosk, shopKey, def)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		counters[player] = nil
	end)
	print("[ShopService] ready")
end

return ShopService
