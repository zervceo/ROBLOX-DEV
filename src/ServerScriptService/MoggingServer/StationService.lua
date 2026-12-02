--[[
	StationService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/StationService

	Stat-specific "stations" in the world (Mirror, Library, Ring Light, Fit
	Check, Podium). Tapping one gives an instant Clout burst that scales with
	the matching stat's level and every active multiplier.

	World setup: Workspace/Stations/<Config.Stats[key].StationName> (a Part or
	Model). If a station is missing and AUTO_CREATE_PLACEHOLDER_STATIONS is
	true, a plain labelled Part is spawned so the loop is playable immediately.

	Signals:
	  StationService.CloutEarned:Fire(player, statKey, amount)
]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local StatManager = require(Modules.StatManager)
local Signal = require(Modules.Signal)
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)
local PropBuilder = require(script.Parent.PropBuilder)

local StationService = {}
StationService.CloutEarned = Signal.new()

local STATIONS_FOLDER = "Stations"
local lastTap = {} -- [player] = { [statKey] = os.clock() }

local function getStationsFolder()
	local folder = Workspace:FindFirstChild(STATIONS_FOLDER)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = STATIONS_FOLDER
		folder.Parent = Workspace
	end
	return folder
end

--- Build a procedural station model (see PropBuilder) when none exists in Workspace.
local function createPlaceholderStation(folder, statKey, def)
	local model = PropBuilder.BuildStation(statKey, def.PlaceholderStationPosition or Vector3.new(0, 0, 0))
	model.Name = def.StationName
	PropBuilder.AddLabel(model, ("%s %s"):format(def.Emoji, def.StationLabel), Color3.fromRGB(255, 255, 255))
	model.Parent = folder
	return model
end

local function getPromptParent(station)
	if station:IsA("BasePart") then
		return station
	end
	if station:IsA("Model") then
		local named = station:GetAttribute("PromptPart")
		return (named and station:FindFirstChild(named)) or station.PrimaryPart or station:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function onStationTapped(player, statKey)
	local profile = DataService.Get(player)
	if not profile then
		return
	end

	local now = os.clock()
	lastTap[player] = lastTap[player] or {}
	if now - (lastTap[player][statKey] or 0) < Config.STATION_TAP_COOLDOWN then
		return
	end
	lastTap[player][statKey] = now

	local reward = StatManager.GetStationReward(profile, statKey, os.time())
	StatManager.AddClout(profile, reward)
	profile.LifetimeClout = (profile.LifetimeClout or 0) + reward

	-- Client EffectsController renders floating "+N" text, a burst at the station and SFX from this event.
	Remotes.Get("StationFeedback"):FireClient(player, statKey, reward)
	StationService.CloutEarned:Fire(player, statKey, reward)
	-- VISUAL POLISH TODO (optional): station-specific custom animations (mirror flash, page flip, camera shutter).
end

local function wireStation(station, statKey, def)
	local promptParent = getPromptParent(station)
	if not promptParent then
		warn("[StationService] Station has no BasePart: " .. station:GetFullName())
		return
	end
	local prompt = promptParent:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TapPrompt"
		prompt.ActionText = def.StationPrompt
		prompt.ObjectText = def.StationLabel
		prompt.HoldDuration = Config.STATION_PROMPT_HOLD_DURATION
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Style = Enum.ProximityPromptStyle.Default
		prompt.Parent = promptParent
	end
	prompt.Triggered:Connect(function(player)
		onStationTapped(player, statKey)
	end)
	station:SetAttribute("StatKey", statKey)
end

function StationService.Init()
	local folder = getStationsFolder()
	for _, statKey in ipairs(Config.STAT_ORDER) do
		local def = Config.Stats[statKey]
		local station = folder:FindFirstChild(def.StationName)
		if not station and Config.AUTO_CREATE_PLACEHOLDER_STATIONS then
			station = createPlaceholderStation(folder, statKey, def)
		end
		if station then
			wireStation(station, statKey, def)
		else
			warn("[StationService] Missing station " .. def.StationName)
		end
	end

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastTap[player] = nil
	end)
	print("[StationService] ready")
end

return StationService
