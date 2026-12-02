--[[
	AvatarVisuals  (ModuleScript)
	Location: ServerScriptService/MoggingServer/AvatarVisuals

	Turns stat levels into visible avatar changes. Every function here is
	idempotent and safe to call on every level-up AND on every respawn:
	it removes what it previously created (all instances are named "Mog_*")
	and rebuilds from the current level.

	Public API (all take the Player, not the character, so callers never
	have to think about respawns):
		AvatarVisuals.ApplyAll(player, profile)
		AvatarVisuals.ApplyPhysiqueVisual(player, level)
		AvatarVisuals.ApplyIQVisual(player, level)
		AvatarVisuals.ApplyAuraVisual(player, level)
		AvatarVisuals.ApplyDripVisual(player, level)
		AvatarVisuals.ApplyConfidenceVisual(player, level)
		AvatarVisuals.ApplyHaloVisual(player, enabled, colorKey)
		AvatarVisuals.ApplyTitleBillboard(player, title)

	Visual pass status: all effects are built from Parts, ParticleEmitters,
	Trails, PointLights and BillboardGuis tuned to look finished without any
	asset uploads (aura glow + rotation, IQ sparks, gold chain, halo beam,
	level-up bursts). Remaining "VISUAL POLISH TODO (optional)" markers are
	the spots where uploaded meshes/textures would replace a primitive.
	Signatures are stable — PlayerService/HaloService only call the API above.
]]

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)

local AvatarVisuals = {}

local PREFIX = "Mog_" -- every instance we create is named with this prefix for cleanup

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function getCharacterParts(player)
	local character = player.Character
	if not character or not character.Parent then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	local head = character:FindFirstChild("Head")
	if not humanoid or not root or not head then
		return nil
	end
	return character, humanoid, root, head
end

--- Highest tier row with MinLevel <= level (tables are ascending).
local function pickTier(tiers, level)
	local chosen = tiers[1]
	for _, row in ipairs(tiers) do
		if level >= row.MinLevel then
			chosen = row
		else
			break
		end
	end
	return chosen
end

--- Remove any instance named `name` under `parent` (shallow).
local function clear(parent, name)
	for _, child in ipairs(parent:GetChildren()) do
		if child.Name == name then
			child:Destroy()
		end
	end
end

--- Remove every accessory we attached for a given stat (tagged via attribute).
local function clearTaggedAccessories(character, tag)
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Accessory") and child:GetAttribute("MogTag") == tag then
			child:Destroy()
		end
	end
end

local accessoryCache = {} -- [assetId] = Accessory template

--- Load a catalog accessory by asset ID (pcall + cached). Returns a clone or nil.
--  VISUAL POLISH TODO: pre-load favorite accessories into ReplicatedStorage
--  instead of hitting InsertService at runtime.
local function loadAccessory(assetId)
	if not assetId or assetId == 0 then
		return nil
	end
	if accessoryCache[assetId] then
		return accessoryCache[assetId]:Clone()
	end
	local ok, model = pcall(InsertService.LoadAsset, InsertService, assetId)
	if not ok or not model then
		warn(("[AvatarVisuals] Failed to load accessory %d: %s"):format(assetId, tostring(model)))
		return nil
	end
	local accessory = model:FindFirstChildOfClass("Accessory")
	if accessory then
		accessory.Parent = nil
		accessoryCache[assetId] = accessory
		model:Destroy()
		return accessory:Clone()
	end
	model:Destroy()
	return nil
end

local function attachAccessory(humanoid, character, assetId, tag)
	local accessory = loadAccessory(assetId)
	if not accessory then
		return nil
	end
	accessory:SetAttribute("MogTag", tag)
	humanoid:AddAccessory(accessory)
	return accessory
end

---------------------------------------------------------------------------
-- PHYSIQUE: Humanoid body scaling (R15 required)
---------------------------------------------------------------------------
function AvatarVisuals.ApplyPhysiqueVisual(player, level)
	local character, humanoid = getCharacterParts(player)
	if not character then
		return
	end
	local cfg = Config.Visuals.Physique
	local scale = math.min(cfg.MaxScale, 1 + cfg.ScalePerLevel * level)
	local depth = math.min(cfg.MaxScale, 1 + cfg.ScalePerLevel * cfg.DepthScaleFactor * level)

	-- R15 rigs expose these NumberValues under the Humanoid. R6 rigs don't; we no-op there.
	local function setScale(name, value)
		local nv = humanoid:FindFirstChild(name)
		if nv and nv:IsA("NumberValue") then
			nv.Value = value
		end
	end
	setScale("BodyWidthScale", scale)
	setScale("BodyHeightScale", scale)
	setScale("BodyDepthScale", depth)
	setScale("HeadScale", 1 + (scale - 1) * 0.5)

	-- Subtle "pump" glow on the torso that grows with level (reads as gains without custom textures).
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso then
		clear(torso, PREFIX .. "Pump")
		if level >= 10 then
			local pump = Instance.new("PointLight")
			pump.Name = PREFIX .. "Pump"
			pump.Color = Color3.fromRGB(255, 120, 90)
			pump.Brightness = math.min(1.5, level / 60)
			pump.Range = 6 + level / 20
			pump.Parent = torso
		end
	end
	-- VISUAL POLISH TODO (optional): custom muscle textures / flex animation at tier thresholds.
end

---------------------------------------------------------------------------
-- IQ: billboard text + accessory swap
---------------------------------------------------------------------------
function AvatarVisuals.ApplyIQVisual(player, level)
	local character, humanoid, _, head = getCharacterParts(player)
	if not character then
		return
	end
	local cfg = Config.Visuals.IQ

	-- Billboard
	clear(head, PREFIX .. "IQBillboard")
	if level > 0 then
		local bb = Instance.new("BillboardGui")
		bb.Name = PREFIX .. "IQBillboard"
		bb.Size = UDim2.fromOffset(120, 24)
		bb.StudsOffset = Vector3.new(0, 3.2, 0)
		bb.AlwaysOnTop = false
		bb.MaxDistance = 60
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.TextColor3 = Color3.fromRGB(180, 220, 255)
		label.TextStrokeTransparency = 0.2
		label.TextStrokeColor3 = Color3.fromRGB(10, 20, 60)
		label.Text = cfg.BillboardFormat:format(level)
		label.Parent = bb
		bb.Parent = head
		-- Floating "thought sparks" from the head once the brain gets wrinkly.
		clear(head, PREFIX .. "IQSparks")
		if level >= 20 then
			local sparks = Instance.new("ParticleEmitter")
			sparks.Name = PREFIX .. "IQSparks"
			sparks.Color = ColorSequence.new(Color3.fromRGB(150, 210, 255), Color3.fromRGB(255, 255, 255))
			sparks.Rate = math.min(12, level / 8)
			sparks.Lifetime = NumberRange.new(1, 1.6)
			sparks.Speed = NumberRange.new(1.5, 2.5)
			sparks.SpreadAngle = Vector2.new(25, 25)
			sparks.Size = NumberSequence.new(0.18, 0)
			sparks.Transparency = NumberSequence.new(0.1, 1)
			sparks.LightEmission = 1
			sparks.Acceleration = Vector3.new(0, 2, 0)
			sparks.EmissionDirection = Enum.NormalId.Top
			sparks.Parent = head
		end
		-- VISUAL POLISH TODO (optional): custom equation/lightbulb particle textures.
	end

	-- Accessory tier
	clearTaggedAccessories(character, "IQ")
	local tier = pickTier(cfg.AccessoryTiers, level)
	if tier.AssetId and tier.AssetId ~= 0 then
		attachAccessory(humanoid, character, tier.AssetId, "IQ")
	end
	character:SetAttribute("IQTier", tier.Label)
end

---------------------------------------------------------------------------
-- AURA / RIZZ: ParticleEmitter color tiers + Trail
---------------------------------------------------------------------------
function AvatarVisuals.ApplyAuraVisual(player, level)
	local character, _, root = getCharacterParts(player)
	if not character then
		return
	end
	local cfg = Config.Visuals.Aura
	local tier = pickTier(cfg.ColorTiers, level)

	clear(root, PREFIX .. "Aura")
	clear(root, PREFIX .. "AuraGlow")
	clear(root, PREFIX .. "AuraTrail")
	clear(root, PREFIX .. "TrailA0")
	clear(root, PREFIX .. "TrailA1")

	if tier.Rate > 0 then
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = PREFIX .. "Aura"
		emitter.Color = ColorSequence.new(tier.Color)
		emitter.Rate = tier.Rate
		emitter.Lifetime = NumberRange.new(0.8, 1.4)
		emitter.Speed = NumberRange.new(1, 2)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.LightEmission = 0.8
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-60, 60)
		emitter.Acceleration = Vector3.new(0, 1.5, 0)
		emitter.Drag = 1
		emitter.Parent = root
		-- Pulsing aura light so the tier colour reads at night and in the atmosphere haze.
		local glow = Instance.new("PointLight")
		glow.Name = PREFIX .. "AuraGlow"
		glow.Color = tier.Color
		glow.Brightness = 0.4 + tier.Rate / 40
		glow.Range = 8 + tier.Rate / 4
		glow.Parent = emitter
		-- VISUAL POLISH TODO (optional): custom aura particle texture per tier.
	end

	if level >= cfg.TrailMinLevel then
		local a0 = Instance.new("Attachment")
		a0.Name = PREFIX .. "TrailA0"
		a0.Position = Vector3.new(-1, 0, 0)
		a0.Parent = root
		local a1 = Instance.new("Attachment")
		a1.Name = PREFIX .. "TrailA1"
		a1.Position = Vector3.new(1, 0, 0)
		a1.Parent = root
		local trail = Instance.new("Trail")
		trail.Name = PREFIX .. "AuraTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Color = ColorSequence.new(tier.Color)
		trail.Lifetime = 0.6
		trail.Transparency = NumberSequence.new(0.3, 1)
		trail.LightEmission = 0.5
		trail.WidthScale = NumberSequence.new(1, 0.2)
		trail.Parent = root
		-- VISUAL POLISH TODO (optional): custom trail texture.
	end

	character:SetAttribute("AuraTier", tier.Label)
end

---------------------------------------------------------------------------
-- DRIP / STYLE: outfit + accessory set swap
---------------------------------------------------------------------------
function AvatarVisuals.ApplyDripVisual(player, level)
	local character, humanoid = getCharacterParts(player)
	if not character then
		return
	end
	local cfg = Config.Visuals.Drip
	local tier = pickTier(cfg.OutfitTiers, level)

	clearTaggedAccessories(character, "Drip")
	for _, assetId in ipairs(tier.AccessoryAssetIds or {}) do
		attachAccessory(humanoid, character, assetId, "Drip")
	end

	-- Shirt / Pants swap (only if the tier specifies them; otherwise keep the player's own).
	if tier.ShirtId and tier.ShirtId ~= 0 then
		local shirt = character:FindFirstChildOfClass("Shirt") or Instance.new("Shirt")
		shirt.ShirtTemplate = "rbxassetid://" .. tier.ShirtId
		shirt.Parent = character
	end
	if tier.PantsId and tier.PantsId ~= 0 then
		local pants = character:FindFirstChildOfClass("Pants") or Instance.new("Pants")
		pants.PantsTemplate = "rbxassetid://" .. tier.PantsId
		pants.Parent = character
	end

	-- Placeholder "drip badge": a small neon part on the torso so the tier is visible even with no asset IDs set.
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if torso then
		clear(torso, PREFIX .. "DripBadge")
		clear(torso, PREFIX .. "DripBadgeWeld")
		if level > 0 then
			local badge = Instance.new("Part")
			badge.Name = PREFIX .. "DripBadge"
			badge.Size = Vector3.new(0.6, 0.6, 0.2)
			badge.Material = Enum.Material.Neon
			badge.Color = tier.BadgeColor
			badge.CanCollide = false
			badge.CanQuery = false
			badge.Massless = true
			badge.CFrame = torso.CFrame * CFrame.new(0.6, 0.4, -0.6)
			local weld = Instance.new("WeldConstraint")
			weld.Name = PREFIX .. "DripBadgeWeld"
			weld.Part0 = torso
			weld.Part1 = badge
			weld.Parent = torso
			badge.Parent = torso
			-- Gold chain: neon links across the chest from the Streetwear tier up.
			if level >= 25 then
				for i = -2, 2 do
					local link = Instance.new("Part")
					link.Name = PREFIX .. "DripBadge"
					link.Shape = Enum.PartType.Ball
					link.Size = Vector3.new(0.22, 0.22, 0.22)
					link.Material = Enum.Material.Neon
					link.Color = tier.BadgeColor
					link.CanCollide = false
					link.CanQuery = false
					link.Massless = true
					link.CFrame = torso.CFrame * CFrame.new(i * 0.28, 0.75 - math.abs(i) * 0.12, -0.55)
					local lw = Instance.new("WeldConstraint")
					lw.Name = PREFIX .. "DripBadgeWeld"
					lw.Part0 = torso
					lw.Part1 = link
					lw.Parent = torso
					link.Parent = torso
				end
			end
			-- VISUAL POLISH TODO (optional): real outfit/accessory sets per tier (Config.Visuals.Drip.OutfitTiers).
		end
	end

	character:SetAttribute("DripTier", tier.Label)
end

---------------------------------------------------------------------------
-- CONFIDENCE: walk animation swap + emote unlocks + NPC reaction flag
---------------------------------------------------------------------------
function AvatarVisuals.ApplyConfidenceVisual(player, level)
	local character = getCharacterParts(player)
	if not character then
		return
	end
	local cfg = Config.Visuals.Confidence
	local tier = pickTier(cfg.WalkAnimTiers, level)

	-- Swap the default Animate script's walk/run animations. Works for R15's "Animate" LocalScript
	-- because its Animation instances replicate from the server-owned character.
	local animate = character:FindFirstChild("Animate")
	if animate then
		local function setAnim(folderName, animName, id)
			local folder = animate:FindFirstChild(folderName)
			local anim = folder and folder:FindFirstChild(animName)
			if anim and anim:IsA("Animation") then
				if id then
					if not anim:GetAttribute("MogOriginalId") then
						anim:SetAttribute("MogOriginalId", anim.AnimationId)
					end
					anim.AnimationId = id
				elseif anim:GetAttribute("MogOriginalId") then
					anim.AnimationId = anim:GetAttribute("MogOriginalId")
				end
			end
		end
		setAnim("walk", "WalkAnim", tier.WalkAnimId)
		setAnim("run", "RunAnim", tier.RunAnimId)
		-- VISUAL POLISH TODO: custom swagger walk cycles, idle poses per tier.
	end

	-- Emote unlock list exposed for a future emote wheel UI.
	local unlocked = {}
	for _, row in ipairs(cfg.EmoteUnlocks) do
		if level >= row.MinLevel then
			table.insert(unlocked, row.Emote)
		end
	end
	player:SetAttribute("UnlockedEmotes", table.concat(unlocked, ","))

	-- NPCs react to very confident players even pre-Halo (NPCReactionService reads this).
	character:SetAttribute("HighConfidence", level >= cfg.NPCReactionMinLevel)
	character:SetAttribute("ConfidenceTier", tier.Label)
end

---------------------------------------------------------------------------
-- HALO: PointLight + particle ring above the head
---------------------------------------------------------------------------
function AvatarVisuals.ApplyHaloVisual(player, enabled, colorKey)
	local character, _, _, head = getCharacterParts(player)
	if not character then
		return
	end
	clear(character, PREFIX .. "Halo")
	character:SetAttribute("HasHalo", enabled == true)
	if not enabled then
		return
	end

	local cfg = Config.Visuals.Halo
	local color = cfg.Colors[colorKey] or cfg.Colors.Default

	local halo = Instance.new("Part")
	halo.Name = PREFIX .. "Halo"
	halo.Shape = Enum.PartType.Cylinder
	halo.Size = Vector3.new(0.15, cfg.Radius * 2, cfg.Radius * 2)
	halo.Material = Enum.Material.Neon
	halo.Color = color
	halo.CanCollide = false
	halo.CanQuery = false
	halo.Massless = true
	halo.CFrame = head.CFrame * CFrame.new(0, cfg.HeightAboveHead, 0) * CFrame.Angles(0, 0, math.rad(90))

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = head
	weld.Part1 = halo
	weld.Parent = halo

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = cfg.LightBrightness
	light.Range = cfg.LightRange
	light.Parent = halo

	local ring = Instance.new("ParticleEmitter")
	ring.Color = ColorSequence.new(color)
	ring.Rate = 25
	ring.Lifetime = NumberRange.new(0.6, 1)
	ring.Speed = NumberRange.new(0.5, 1)
	ring.SpreadAngle = Vector2.new(360, 360)
	ring.Size = NumberSequence.new(0.25, 0)
	ring.LightEmission = 1
	ring.Parent = halo

	halo:SetAttribute("Spin", true) -- EffectsController spins Spin-tagged parts on the client
	-- Soft god-ray beam pointing up from the halo.
	local beam = Instance.new("ParticleEmitter")
	beam.Name = "Beam"
	beam.Color = ColorSequence.new(color)
	beam.Rate = 8
	beam.Lifetime = NumberRange.new(1.2, 1.8)
	beam.Speed = NumberRange.new(2, 3)
	beam.SpreadAngle = Vector2.new(8, 8)
	beam.EmissionDirection = Enum.NormalId.Right -- cylinder's axis
	beam.Size = NumberSequence.new(0.8, 0)
	beam.Transparency = NumberSequence.new(0.6, 1)
	beam.LightEmission = 1
	beam.Parent = halo
	halo.Parent = character
	-- VISUAL POLISH TODO (optional): swap the Part for assets/models/Halo_Ring.fbx once uploaded as a MeshPart.
end

---------------------------------------------------------------------------
-- TITLE BILLBOARD (leaderboard title over the head — status flex only)
---------------------------------------------------------------------------
function AvatarVisuals.ApplyTitleBillboard(player, title, isVIP)
	local character, _, _, head = getCharacterParts(player)
	if not character then
		return
	end
	clear(head, PREFIX .. "TitleBillboard")
	local bb = Instance.new("BillboardGui")
	bb.Name = PREFIX .. "TitleBillboard"
	bb.Size = UDim2.fromOffset(160, 22)
	bb.StudsOffset = Vector3.new(0, 2.6, 0)
	bb.MaxDistance = 80
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = isVIP and Color3.fromRGB(255, 215, 0) or Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.3
	label.TextStrokeColor3 = Color3.fromRGB(40, 0, 70)
	label.Text = (isVIP and "👑 " or "") .. title
	label.Parent = bb
	bb.Parent = head
	-- Rank-up flourish and tier colours are applied by the client EffectsController (Title attribute change).
end

---------------------------------------------------------------------------
-- LEVEL-UP BURST: one-shot particle ring on the character (visible to everyone)
---------------------------------------------------------------------------
function AvatarVisuals.PlayLevelUpBurst(player, color, big)
	local _, _, root = getCharacterParts(player)
	if not root then
		return
	end
	local burst = Instance.new("ParticleEmitter")
	burst.Name = PREFIX .. "Burst"
	burst.Color = ColorSequence.new(color or Color3.new(1, 1, 1), Color3.new(1, 1, 1))
	burst.Lifetime = NumberRange.new(0.5, big and 1.2 or 0.8)
	burst.Speed = NumberRange.new(big and 12 or 7, big and 18 or 10)
	burst.SpreadAngle = Vector2.new(180, 180)
	burst.Size = NumberSequence.new(big and 0.6 or 0.35, 0)
	burst.Transparency = NumberSequence.new(0, 1)
	burst.LightEmission = 1
	burst.Drag = 4
	burst.Rate = 0
	burst.Parent = root
	burst:Emit(big and 80 or 25)
	if big then
		local flash = Instance.new("PointLight")
		flash.Color = color or Color3.new(1, 1, 1)
		flash.Brightness = 6
		flash.Range = 20
		flash.Parent = root
		task.delay(0.6, function() flash:Destroy() end)
	end
	task.delay(2, function() burst:Destroy() end)
end

---------------------------------------------------------------------------
-- COSMETICS (Cosmetic Shop purchases): trail recolour, name colour, aura shape, emotes
---------------------------------------------------------------------------
function AvatarVisuals.ApplyCosmetics(player, profile)
	local character, _, root, head = getCharacterParts(player)
	if not character then
		return
	end

	-- Trail: recolour the aura trail, or create one if the player hasn't reached the trail level yet.
	local trailDef = StatManager.GetEquippedCosmetic(profile, "Trail")
	local trail = root:FindFirstChild(PREFIX .. "AuraTrail")
	if trailDef then
		if not trail then
			local a0 = root:FindFirstChild(PREFIX .. "TrailA0") or Instance.new("Attachment")
			a0.Name = PREFIX .. "TrailA0"
			a0.Position = Vector3.new(-1, 0, 0)
			a0.Parent = root
			local a1 = root:FindFirstChild(PREFIX .. "TrailA1") or Instance.new("Attachment")
			a1.Name = PREFIX .. "TrailA1"
			a1.Position = Vector3.new(1, 0, 0)
			a1.Parent = root
			trail = Instance.new("Trail")
			trail.Name = PREFIX .. "AuraTrail"
			trail.Attachment0 = a0
			trail.Attachment1 = a1
			trail.Lifetime = 0.6
			trail.Transparency = NumberSequence.new(0.3, 1)
			trail.LightEmission = 0.5
			trail.Parent = root
		end
		local keypoints = {}
		local colors = trailDef.Data.Colors
		for i, c in ipairs(colors) do
			table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / math.max(1, #colors - 1), c))
		end
		if #keypoints == 1 then
			table.insert(keypoints, ColorSequenceKeypoint.new(1, colors[1]))
		end
		trail.Color = ColorSequence.new(keypoints)
		-- VISUAL POLISH TODO: custom trail textures per cosmetic.
	end

	-- Name colour on the title billboard.
	local nameDef = StatManager.GetEquippedCosmetic(profile, "NameColor")
	local bb = head:FindFirstChild(PREFIX .. "TitleBillboard")
	local label = bb and bb:FindFirstChildOfClass("TextLabel")
	if label and nameDef then
		label.TextColor3 = nameDef.Data.Color
	end

	-- Aura shape: scale/recolour the aura emitter. VISUAL POLISH TODO: texture swap (Data.TextureId).
	local auraDef = StatManager.GetEquippedCosmetic(profile, "AuraShape")
	local emitter = root:FindFirstChild(PREFIX .. "Aura")
	if emitter and auraDef then
		emitter.Color = ColorSequence.new(auraDef.Data.Color)
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3 * auraDef.Data.SizeScale),
			NumberSequenceKeypoint.new(1, 0),
		})
		if auraDef.Data.TextureId and auraDef.Data.TextureId ~= 0 then
			emitter.Texture = "rbxassetid://" .. auraDef.Data.TextureId
		end
	end

	-- Emotes: append purchased emote to the UnlockedEmotes attribute (future emote wheel).
	local emoteDef = StatManager.GetEquippedCosmetic(profile, "Emote")
	if emoteDef then
		local current = player:GetAttribute("UnlockedEmotes") or ""
		if not string.find(current, emoteDef.Data.Emote, 1, true) then
			player:SetAttribute("UnlockedEmotes", current == "" and emoteDef.Data.Emote or (current .. "," .. emoteDef.Data.Emote))
		end
	end
end

---------------------------------------------------------------------------
-- Apply everything from a profile (call on respawn + after any level change)
---------------------------------------------------------------------------
function AvatarVisuals.ApplyAll(player, profile)
	if not getCharacterParts(player) then
		return
	end
	AvatarVisuals.ApplyPhysiqueVisual(player, StatManager.GetLevel(profile, "Physique"))
	AvatarVisuals.ApplyIQVisual(player, StatManager.GetLevel(profile, "IQ"))
	AvatarVisuals.ApplyAuraVisual(player, StatManager.GetLevel(profile, "Aura"))
	AvatarVisuals.ApplyDripVisual(player, StatManager.GetLevel(profile, "Drip"))
	AvatarVisuals.ApplyConfidenceVisual(player, StatManager.GetLevel(profile, "Confidence"))
	AvatarVisuals.ApplyHaloVisual(player, profile.HaloUnlocked == true, profile.HaloColor)
	AvatarVisuals.ApplyTitleBillboard(player, StatManager.GetTitle(profile), profile.OwnedPasses and profile.OwnedPasses.VIP)
	AvatarVisuals.ApplyCosmetics(player, profile)
end

--- Apply only the visual for one stat (cheaper on a single level-up).
function AvatarVisuals.ApplyStat(player, profile, statKey)
	local level = StatManager.GetLevel(profile, statKey)
	local fn = AvatarVisuals["Apply" .. statKey .. "Visual"]
	if fn then
		fn(player, level)
	end
	AvatarVisuals.ApplyCosmetics(player, profile) -- re-apply overrides the stat visual may have rebuilt
end

return AvatarVisuals
