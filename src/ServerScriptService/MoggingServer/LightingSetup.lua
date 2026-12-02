--[[
	LightingSetup  (ModuleScript)
	Location: ServerScriptService/MoggingServer/LightingSetup

	Applies the Config.Lighting preset: golden-hour sun, purple/pink
	atmosphere, bloom, colour correction and sun rays. Idempotent — reuses
	existing effect instances so Studio tweaks survive a rejoin.
	Skip by deleting the call in Main if you light the map by hand.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Modules").Config)

local LightingSetup = {}

local function ensure(className, name)
	local inst = Lighting:FindFirstChild(name)
	if not inst or inst.ClassName ~= className then
		inst = Instance.new(className)
		inst.Name = name
		inst.Parent = Lighting
	end
	return inst
end

function LightingSetup.Apply()
	local L = Config.Lighting
	Lighting.ClockTime = L.ClockTime
	Lighting.Brightness = L.Brightness
	Lighting.Ambient = L.Ambient
	Lighting.OutdoorAmbient = L.OutdoorAmbient
	Lighting.ColorShift_Top = L.ColorShiftTop
	Lighting.ColorShift_Bottom = L.ColorShiftBottom
	Lighting.FogColor = L.FogColor
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.6

	local atmo = ensure("Atmosphere", "Mog_Atmosphere")
	atmo.Density = L.Atmosphere.Density
	atmo.Offset = L.Atmosphere.Offset
	atmo.Color = L.Atmosphere.Color
	atmo.Decay = L.Atmosphere.Decay
	atmo.Glare = L.Atmosphere.Glare
	atmo.Haze = L.Atmosphere.Haze

	local bloom = ensure("BloomEffect", "Mog_Bloom")
	bloom.Intensity = L.Bloom.Intensity
	bloom.Size = L.Bloom.Size
	bloom.Threshold = L.Bloom.Threshold

	local cc = ensure("ColorCorrectionEffect", "Mog_ColorCorrection")
	cc.Saturation = L.ColorCorrection.Saturation
	cc.Contrast = L.ColorCorrection.Contrast
	cc.TintColor = L.ColorCorrection.TintColor

	local rays = ensure("SunRaysEffect", "Mog_SunRays")
	rays.Intensity = L.SunRays.Intensity
	rays.Spread = L.SunRays.Spread

	print("[LightingSetup] applied")
end

return LightingSetup
