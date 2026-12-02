--[[
	EffectsController  (LocalScript)
	Location: StarterPlayer/StarterPlayerScripts/EffectsController

	All client-side juice that isn't a UI panel:
	  * Sounds (Config.Sounds) for taps, level-ups, milestones, purchases, errors, halo, prestige
	  * Floating "+N Clout" text at the station you tapped
	  * Camera shake + screen pulse on milestones / halo unlock / prestige
	  * Spins any BasePart with attribute Spin = true (halo, prestige gem)
	  * Rank-up celebration when your leaderboard rank improves
	  * Title flourish on the character when the Title attribute changes

	Listens to: StationFeedback, LevelUpFeedback, Notify, HaloUnlocked,
	LeaderboardUpdated, Player attribute changes.
	Everything here is cosmetic; the server owns all state.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)
local Theme = require(Modules.Theme)
local Remotes = require(Modules.Remotes)

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

---------------------------------------------------------------------------
-- Sounds
---------------------------------------------------------------------------
local soundCache = {}

local function getSound(key)
	local def = Config.Sounds[key]
	if not def or not def.Id or def.Id == "" then
		return nil
	end
	local s = soundCache[key]
	if not s then
		s = Instance.new("Sound")
		s.Name = "Mog_" .. key
		s.SoundId = def.Id
		s.Volume = def.Volume or 0.5
		s.PlaybackSpeed = def.PlaybackSpeed or 1
		s.Parent = SoundService
		soundCache[key] = s
	end
	return s
end

local function play(key, pitchJitter)
	local s = getSound(key)
	if not s then
		return
	end
	local clone = s:Clone()
	if pitchJitter then
		clone.PlaybackSpeed = s.PlaybackSpeed * (1 + (math.random() - 0.5) * pitchJitter)
	end
	clone.Parent = SoundService
	clone:Play()
	clone.Ended:Once(function() clone:Destroy() end)
	task.delay(8, function() if clone.Parent then clone:Destroy() end end)
end

-- Expose for UIController (button clicks) without another module.
local bridge = Instance.new("BindableEvent")
bridge.Name = "Mog_PlaySound"
bridge.Parent = ReplicatedStorage
bridge.Event:Connect(function(key, jitter) play(key, jitter) end)

---------------------------------------------------------------------------
-- Camera shake + screen pulse
---------------------------------------------------------------------------
local shakeUntil, shakeMag = 0, 0
RunService.RenderStepped:Connect(function()
	if os.clock() < shakeUntil then
		local m = shakeMag * ((shakeUntil - os.clock()) / 0.4)
		camera.CFrame = camera.CFrame * CFrame.new((math.random() - 0.5) * m, (math.random() - 0.5) * m, 0)
	end
end)

local function shake(magnitude, duration)
	shakeMag = magnitude
	shakeUntil = os.clock() + (duration or 0.4)
end

local pulseGui = Instance.new("ScreenGui")
pulseGui.Name = "Mog_Pulse"
pulseGui.IgnoreGuiInset = true
pulseGui.DisplayOrder = 40
pulseGui.ResetOnSpawn = false
pulseGui.Parent = player:WaitForChild("PlayerGui")

local function pulse(color, strength, duration)
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = 1 - (strength or 0.35)
	f.BorderSizePixel = 0
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 1), NumberSequenceKeypoint.new(1, 0) })
	g.Rotation = 90
	g.Parent = f
	f.Parent = pulseGui
	local t = TweenService:Create(f, TweenInfo.new(duration or 0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
	t:Play()
	t.Completed:Once(function() f:Destroy() end)
end

---------------------------------------------------------------------------
-- Floating world text (+N Clout at stations, level-up on self)
---------------------------------------------------------------------------
local function floatText(worldPos, text, color, size)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(worldPos + Vector3.new((math.random() - 0.5) * 1.5, 0, (math.random() - 0.5) * 1.5))
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, size or 40)
	bb.AlwaysOnTop = true
	bb.StudsOffset = Vector3.new(0, 0, 0)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = Color3.fromRGB(20, 0, 40)
	label.Font = Theme.FontBlack
	label.TextScaled = true
	label.Parent = bb
	local scale = Instance.new("UIScale")
	scale.Scale = 0.3
	scale.Parent = label
	bb.Parent = anchor
	anchor.Parent = Workspace
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(bb, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 3.5, 0) }):Play()
	task.delay(0.6, function()
		TweenService:Create(label, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
	task.delay(1.2, function() anchor:Destroy() end)
end

local function stationPosition(statKey)
	local def = Config.Stats[statKey]
	local folder = Workspace:FindFirstChild("Stations")
	local station = folder and def and folder:FindFirstChild(def.StationName)
	if not station then
		return nil
	end
	if station:IsA("BasePart") then
		return station.Position + Vector3.new(0, station.Size.Y / 2 + 1, 0)
	end
	local root = station.PrimaryPart or station:FindFirstChildWhichIsA("BasePart")
	return root and (root.Position + Vector3.new(0, 5, 0)) or nil
end

local function fmt(n)
	n = math.floor(n or 0)
	if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
	if n >= 1e4 then return ("%.1fK"):format(n / 1e3) end
	return tostring(n)
end

---------------------------------------------------------------------------
-- Spin-tagged parts (halo, prestige gem) — purely visual, client-only rotation
---------------------------------------------------------------------------
local spinning = {}
local function trackSpin(inst)
	if inst:IsA("BasePart") and inst:GetAttribute("Spin") then
		spinning[inst] = inst.CFrame
	end
end
for _, inst in ipairs(Workspace:GetDescendants()) do trackSpin(inst) end
Workspace.DescendantAdded:Connect(trackSpin)
Workspace.DescendantRemoving:Connect(function(inst) spinning[inst] = nil end)
RunService.Heartbeat:Connect(function(dt)
	for part in pairs(spinning) do
		if part.Parent then
			if part.Anchored then
				-- Static props (prestige gem): bob + spin in place.
				local base = spinning[part]
				local t = os.clock()
				part.CFrame = base * CFrame.new(0, math.sin(t * 2) * 0.2, 0) * CFrame.Angles(0, t * 1.2, 0)
			else
				-- Welded accessories (halo): the weld owns the CFrame, so animate the beam's particle rotation instead.
				local beam = part:FindFirstChild("Beam")
				if beam then
					beam.Rotation = NumberRange.new((os.clock() * 90) % 360)
				end
			end
		else
			spinning[part] = nil
		end
	end
end)

---------------------------------------------------------------------------
-- Remote-driven effects
---------------------------------------------------------------------------
Remotes.Get("StationFeedback").OnClientEvent:Connect(function(statKey, amount)
	play("Tap", 0.2)
	local pos = stationPosition(statKey)
	if not pos then
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		pos = root and (root.Position + Vector3.new(0, 3, 0))
	end
	if pos then
		floatText(pos, ("+%s 💸"):format(fmt(amount)), Theme.StatColors[statKey] or Theme.Colors.Green, 40)
	end
end)

Remotes.Get("LevelUpFeedback").OnClientEvent:Connect(function(statKey, level, milestone)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local color = Theme.StatColors[statKey] or Theme.Colors.Accent
	if milestone then
		play("Milestone")
		shake(0.35, 0.45)
		pulse(color, 0.45, 0.8)
		if root then
			floatText(root.Position + Vector3.new(0, 4, 0), ("🏆 %s Lv.%d!"):format(Config.Stats[statKey].DisplayName, level), Theme.Colors.Gold, 56)
		end
	else
		play("LevelUp", 0.15)
		if root then
			floatText(root.Position + Vector3.new(0, 3.5, 0), ("%s Lv.%d"):format(Config.Stats[statKey].Emoji, level), color, 36)
		end
	end
end)

Remotes.Get("Notify").OnClientEvent:Connect(function(kind)
	if kind == "purchase" then
		play("Purchase")
		pulse(Theme.Colors.Purple, 0.2, 0.4)
	elseif kind == "error" then
		play("Error")
	elseif kind == "success" then
		play("RankUp")
	end
end)

Remotes.Get("HaloUnlocked").OnClientEvent:Connect(function()
	play("Halo")
	shake(0.6, 0.9)
	pulse(Theme.Colors.Gold, 0.7, 2.5)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		for i = 1, 3 do
			task.delay(i * 0.3, function()
				floatText(root.Position + Vector3.new(0, 4 + i, 0), i == 1 and "😇 HALO" or (i == 2 and "EFFECT" or "UNLOCKED"), Theme.Colors.Gold, 64)
			end)
		end
	end
end)

-- Rank-up celebration: compare SelfRank between leaderboard pushes.
local lastRank = nil
Remotes.Get("LeaderboardUpdated").OnClientEvent:Connect(function(payload)
	local rank = payload and payload.SelfRank
	if rank and lastRank and rank < lastRank then
		play("RankUp")
		pulse(Theme.Colors.Accent2, 0.3, 0.7)
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root then
			floatText(root.Position + Vector3.new(0, 4, 0), ("📈 Rank #%d"):format(rank), Theme.Colors.Accent2, 48)
		end
	end
	if rank then
		lastRank = rank
	end
end)

-- Title flourish: when the server changes our Title attribute, pop the billboard.
player:GetAttributeChangedSignal("Title"):Connect(function()
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local bb = head and head:FindFirstChild("Mog_TitleBillboard")
	local label = bb and bb:FindFirstChildOfClass("TextLabel")
	if label then
		Theme.punch(label, 1.6, 0.5)
		Theme.flash(label, Theme.Colors.Gold, 1.2)
	end
	play("RankUp")
end)

player:GetAttributeChangedSignal("Prestige"):Connect(function()
	play("Prestige")
	shake(0.5, 0.8)
	pulse(Theme.Colors.Accent, 0.6, 1.5)
end)

print("[EffectsController] ready")
