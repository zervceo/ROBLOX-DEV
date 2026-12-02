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

--- Build a plain placeholder station part.
--  VISUAL POLISH TODO: replace with real mirror / bookshelf / ring light / runway / podium models.
local function createPlaceholderStation(folder, statKey, def)
	local part = Instance.new("Part")
	part.Name = def.StationName
	part.Size = Vector3.new(4, 4, 1)
	part.Anchored = true
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.fromRGB(200, 200, 200)
	part.Position = def.PlaceholderStationPosition or Vector3.new(0, 2, 0)

	local bb = Instance.new("BillboardGui")
	bb.Name = "Label"
	bb.Size = UDim2.fromOffset(160, 40)
	bb.StudsOffset = Vector3.new(0, 3, 0)
	bb.AlwaysOnTop = true
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Text = ("%s %s\n(%s)"):format(def.Emoji, def.StationLabel, def.DisplayName)
	label.Parent = bb
	bb.Parent = part

	part.Parent = folder
	return part
end

local function getPromptParent(station)
	if station:IsA("BasePart") then
		return station
	end
	if station:IsA("Model") then
		return station.PrimaryPart or station:FindFirstChildWhichIsA("BasePart", true)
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

	Remotes.Get("StationFeedback"):FireClient(player, statKey, reward)
	StationService.CloutEarned:Fire(player, statKey, reward)
	-- VISUAL POLISH TODO: station-specific VFX (mirror flash, page flip, camera shutter), floating "+N Clout" text, SFX.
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
