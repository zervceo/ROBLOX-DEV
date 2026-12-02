--[[
	NPCReactionService  (ModuleScript)
	Location: ServerScriptService/MoggingServer/NPCReactionService

	Proximity-based NPC reactions. Every ScanInterval seconds, each NPC rig in
	Workspace/NPCs looks for the nearest player character flagged by
	AvatarVisuals/HaloService:
	  * character attribute "HasHalo" == true        -> full reaction (turn + "impressed" anim + speech bubble)
	  * character attribute "HighConfidence" == true -> light reaction (turn + bubble only)

	World setup: Workspace/NPCs (Folder) containing R15 rigs (Rig Builder
	plugin -> "R15 Block Rig" is fine). Each needs a Humanoid + HumanoidRootPart.
	Rigs can be anchored at the HumanoidRootPart; we rotate them via CFrame.

	Purely cosmetic — NPCs never affect gameplay or other players.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Config = require(Modules.Config)

local NPCReactionService = {}

local npcState = {} -- [npcModel] = { LastReaction = clock, Track = AnimationTrack|nil }

local function getFolder()
	local folder = Workspace:FindFirstChild(Config.NPC.FolderName)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = Config.NPC.FolderName
		folder.Parent = Workspace
		print(("[NPCReaction] Created empty Workspace/%s — drop R15 rigs in there to enable reactions."):format(Config.NPC.FolderName))
	end
	return folder
end

--- Collect flagged characters once per scan: { {Root=part, Full=bool}, ... }
local function collectTargets()
	local targets = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root then
			local full = character:GetAttribute("HasHalo") == true
			local light = character:GetAttribute("HighConfidence") == true
			if full or light then
				table.insert(targets, { Root = root, Full = full, Player = player })
			end
		end
	end
	return targets
end

local function getTrack(npc, humanoid)
	local state = npcState[npc]
	if state.Track then
		return state.Track
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = Config.NPC.ImpressedAnimationId
	local ok, track = pcall(animator.LoadAnimation, animator, anim)
	if ok then
		track.Priority = Enum.AnimationPriority.Action
		state.Track = track
		return track
	end
	warn("[NPCReaction] LoadAnimation failed: " .. tostring(track))
	return nil
end

--- Speech bubble: rounded, stroked, pops in with a Back tween, fades out.
local function showBubble(npc, head, text)
	local existing = head:FindFirstChild("Mog_ReactionBubble")
	if existing then
		existing:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "Mog_ReactionBubble"
	bb.Size = UDim2.fromOffset(200, 46)
	bb.StudsOffset = Vector3.new(0, 2.8, 0)
	bb.AlwaysOnTop = true
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	frame.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 70, 160)
	stroke.Thickness = 2
	stroke.Parent = frame
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -12, 1, -8)
	label.Position = UDim2.fromOffset(6, 4)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(30, 10, 50)
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.Text = text
	label.Parent = frame
	frame.Parent = bb
	local scale = Instance.new("UIScale")
	scale.Scale = 0.2
	scale.Parent = frame
	bb.Parent = head
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(Config.NPC.ReactionBubbleDuration, function()
		if bb.Parent then
			local t = TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0 })
			t:Play()
			t.Completed:Wait()
			bb:Destroy()
		end
	end)
	-- VISUAL POLISH TODO (optional): bubble tail image, typewriter text.
end

local function reactNPC(npc, target, now)
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart")
	local head = npc:FindFirstChild("Head")
	if not humanoid or not root then
		return
	end
	npcState[npc] = npcState[npc] or { LastReaction = 0 }
	local state = npcState[npc]

	-- Turn to face the target (keep upright).
	local lookAt = Vector3.new(target.Root.Position.X, root.Position.Y, target.Root.Position.Z)
	local goal = CFrame.lookAt(root.Position, lookAt)
	root.CFrame = root.CFrame:Lerp(goal, Config.NPC.TurnSpeed)

	if now - state.LastReaction < Config.NPC.ReactionCooldown then
		return
	end
	state.LastReaction = now

	if target.Full then
		local track = getTrack(npc, humanoid)
		if track then
			track:Play()
		end
		-- Sparkle eyes: short burst from the head so the reaction reads from a distance.
		if head then
			local sparkle = head:FindFirstChild("Mog_Sparkle")
			if not sparkle then
				sparkle = Instance.new("ParticleEmitter")
				sparkle.Name = "Mog_Sparkle"
				sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 240, 150))
				sparkle.Lifetime = NumberRange.new(0.5, 0.9)
				sparkle.Speed = NumberRange.new(2, 4)
				sparkle.SpreadAngle = Vector2.new(60, 60)
				sparkle.Size = NumberSequence.new(0.25, 0)
				sparkle.LightEmission = 1
				sparkle.Rate = 0
				sparkle.Parent = head
			end
			sparkle:Emit(12)
		end
		-- VISUAL POLISH TODO (optional): custom "impressed" animation, gasp SFX.
	end
	if head then
		local lines = Config.NPC.ReactionLines
		showBubble(npc, head, lines[math.random(1, #lines)])
	end
end

function NPCReactionService.Init()
	local folder = getFolder()
	task.spawn(function()
		while true do
			task.wait(Config.NPC.ScanInterval)
			local targets = collectTargets()
			if #targets > 0 then
				local now = os.clock()
				local radiusSq = Config.NPC.ReactionRadius ^ 2
				for _, npc in ipairs(folder:GetChildren()) do
					local root = npc:FindFirstChild("HumanoidRootPart")
					if root then
						local best, bestDist = nil, radiusSq
						for _, target in ipairs(targets) do
							local d = (target.Root.Position - root.Position).Magnitude ^ 2
							-- Prefer haloed players over merely confident ones at equal distance.
							if d < bestDist or (best and target.Full and not best.Full and d < radiusSq) then
								best, bestDist = target, d
							end
						end
						if best then
							pcall(reactNPC, npc, best, now)
						end
					end
				end
			end
		end
	end)
	folder.ChildRemoved:Connect(function(child)
		npcState[child] = nil
	end)
	print("[NPCReactionService] ready")
end

return NPCReactionService
