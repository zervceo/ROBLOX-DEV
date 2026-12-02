--[[
	HaloService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/HaloService

	Endgame "Halo Effect" prestige system:
	  * Detects the first time a player's combined level crosses
	    Config.HALO_TOTAL_LEVEL_THRESHOLD and flips profile.HaloUnlocked
	    (persisted so the unlock moment only ever fires once).
	  * Applies the halo accessory + sets the character attribute "HasHalo"
	    (read by NPCReactionService and the client chat tag script).
	  * Prestige: reset stats for a permanent multiplier + cosmetic badge.
	  * Halo color variants (HaloColors game pass).

	Everything here is status/cosmetic — no effect on other players' gameplay.

	Signals:
	  HaloService.HaloUnlocked:Fire(player, profile)
	  HaloService.Prestiged:Fire(player, profile)
]]

local BadgeService = game:GetService("BadgeService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Signal = require(Modules.Signal)
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)
local AvatarVisuals = require(script.Parent.AvatarVisuals)

local HaloService = {}
HaloService.HaloUnlocked = Signal.new()
HaloService.Prestiged = Signal.new()

local function notify(player, kind, text)
	Remotes.Get("Notify"):FireClient(player, kind, text)
end

--- Call after any stat change. Returns true if the Halo was newly unlocked.
function HaloService.CheckUnlock(player, profile)
	if profile.HaloUnlocked then
		return false
	end
	if not StatManager.MeetsHaloThreshold(profile) then
		return false
	end

	profile.HaloUnlocked = true
	player:SetAttribute("HasHalo", true)
	AvatarVisuals.ApplyHaloVisual(player, true, profile.HaloColor)

	Remotes.Get("HaloUnlocked"):FireClient(player)
	notify(player, "success", "✨ HALO EFFECT UNLOCKED ✨ You are now certifiably Sigma. NPCs will react accordingly.")
	-- Client: UIController shows the full-screen flash, EffectsController adds sound, camera shake,
	-- screen pulse and floating text. VISUAL POLISH TODO (optional): global chat announcement.

	HaloService.HaloUnlocked:Fire(player, profile)
	DataService.Save(player, "halo-unlock")
	return true
end

--- Award the prestige badge (pcall; silently skipped when PRESTIGE_BADGE_ID == 0).
local function awardPrestigeBadge(player, profile)
	local badgeKey = "Prestige" .. tostring(profile.Prestige)
	profile.Badges[badgeKey] = true
	if Config.PRESTIGE_BADGE_ID == 0 then
		return
	end
	task.spawn(function()
		local ok, err = pcall(BadgeService.AwardBadge, BadgeService, player.UserId, Config.PRESTIGE_BADGE_ID)
		if not ok then
			warn("[HaloService] AwardBadge failed: " .. tostring(err))
		end
	end)
end

--- Perform a prestige. `force` = Rebirth Skip product (bypasses the threshold).
--  Returns ok:boolean, message:string
function HaloService.TryPrestige(player, profile, force)
	local ok, message = StatManager.ApplyPrestige(profile, force)
	if not ok then
		return false, message
	end

	awardPrestigeBadge(player, profile)
	player:SetAttribute("Prestige", profile.Prestige)
	AvatarVisuals.ApplyAll(player, profile) -- shrink back down, strip tiers, keep halo
	notify(player, "success", message)
	-- Client EffectsController reacts to the Prestige attribute change (SFX, shake, pulse).
	-- VISUAL POLISH TODO (optional): dissolve + reform character animation.

	HaloService.Prestiged:Fire(player, profile)
	DataService.Save(player, "prestige")
	return true, message
end

--- Change halo color. Exclusive variants require the HaloColors pass.
function HaloService.TrySetHaloColor(player, profile, colorKey)
	if type(colorKey) ~= "string" or not Config.Visuals.Halo.Colors[colorKey] then
		return false, "Unknown halo color."
	end
	if not profile.HaloUnlocked then
		return false, "Unlock the Halo first."
	end
	if table.find(Config.Visuals.Halo.ExclusiveColorKeys, colorKey) and not (profile.OwnedPasses and profile.OwnedPasses.HaloColors) then
		return false, "That color needs the Exclusive Halo Colors pass."
	end
	profile.HaloColor = colorKey
	AvatarVisuals.ApplyHaloVisual(player, true, colorKey)
	return true, "Halo color set to " .. colorKey .. "."
end

return HaloService
