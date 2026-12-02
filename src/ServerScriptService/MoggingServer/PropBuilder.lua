--[[
	PropBuilder  (ModuleScript)
	Location: ServerScriptService/MoggingServer/PropBuilder

	Builds the in-game stations and shop kiosks out of plain Parts, matching
	the Blender models in blender/build_models.py, so the map looks finished
	without any mesh uploads. StationService / ShopService call these when a
	station or kiosk is missing from Workspace.

	Each builder returns a Model with PrimaryPart set to an invisible, anchored
	"Root" at the base centre; everything else is anchored too (no welds needed).
	To use the real Blender meshes later, drop them into Workspace/Stations or
	Workspace/Shops with the right names and these builders simply aren't called.

	Public:
	  PropBuilder.BuildStation(statKey, position) -> Model
	  PropBuilder.BuildShop(shopKey, position)    -> Model
	  PropBuilder.AddLabel(model, text, color)    -> BillboardGui
]]

local PropBuilder = {}

---------------------------------------------------------------------------
-- Primitive helpers (all anchored, no collisions on decorative bits)
---------------------------------------------------------------------------

local COLORS = {
	Wood = Color3.fromRGB(115, 72, 36),
	Dark = Color3.fromRGB(32, 32, 38),
	Steel = Color3.fromRGB(180, 184, 192),
	Glass = Color3.fromRGB(205, 230, 255),
	Gold = Color3.fromRGB(255, 200, 64),
	Neon = Color3.fromRGB(255, 250, 230),
	Pink = Color3.fromRGB(255, 90, 190),
	Cyan = Color3.fromRGB(80, 230, 255),
	Red = Color3.fromRGB(215, 30, 30),
	Purple = Color3.fromRGB(115, 40, 165),
	PurpleDark = Color3.fromRGB(75, 25, 115),
	Stone = Color3.fromRGB(90, 90, 100),
	Black = Color3.fromRGB(14, 14, 14),
}
local BOOKS = {
	Color3.fromRGB(205, 50, 50), Color3.fromRGB(50, 100, 205), Color3.fromRGB(50, 180, 75),
	Color3.fromRGB(230, 180, 25), Color3.fromRGB(150, 50, 180), Color3.fromRGB(230, 115, 25),
}

local function part(model, name, size, cframe, color, material, opts)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = (opts and opts.Collide) or false
	p.CastShadow = true
	if opts and opts.Shape then
		p.Shape = opts.Shape
	end
	if opts and opts.Transparency then
		p.Transparency = opts.Transparency
	end
	if opts and opts.Reflectance then
		p.Reflectance = opts.Reflectance
	end
	p.Parent = model
	return p
end

local function cyl(model, name, radius, length, cframe, color, material, opts)
	-- Roblox cylinders lie along X; callers pass a CFrame already rotated as needed.
	return part(model, name, Vector3.new(length, radius * 2, radius * 2), cframe, color, material, { Shape = Enum.PartType.Cylinder, Collide = opts and opts.Collide, Transparency = opts and opts.Transparency })
end

local function ball(model, name, radius, cframe, color, material)
	return part(model, name, Vector3.new(radius * 2, radius * 2, radius * 2), cframe, color, material, { Shape = Enum.PartType.Ball })
end

local function light(parent, color, brightness, range)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Brightness = brightness or 1.5
	l.Range = range or 12
	l.Parent = parent
	return l
end

local function newModel(name, position)
	local model = Instance.new("Model")
	model.Name = name
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CFrame = CFrame.new(position)
	root.Parent = model
	model.PrimaryPart = root
	return model, CFrame.new(position)
end

--- Floating label above a prop (station/kiosk name).
function PropBuilder.AddLabel(model, text, color)
	local root = model.PrimaryPart
	local bb = Instance.new("BillboardGui")
	bb.Name = "Label"
	bb.Size = UDim2.fromOffset(200, 50)
	bb.StudsOffset = Vector3.new(0, 8, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 80
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = Color3.fromRGB(30, 0, 50)
	label.Text = text
	label.Parent = bb
	bb.Parent = root
	return bb
end

---------------------------------------------------------------------------
-- Stations
---------------------------------------------------------------------------
local stationBuilders = {}

stationBuilders.Physique = function(model, cf)
	part(model, "Frame", Vector3.new(4.2, 6.4, 0.4), cf * CFrame.new(0, 3.4, 0), COLORS.Wood, Enum.Material.Wood)
	part(model, "Pane", Vector3.new(3.6, 5.8, 0.1), cf * CFrame.new(0, 3.4, -0.2), COLORS.Glass, Enum.Material.Glass, { Reflectance = 0.6 })
	part(model, "FootL", Vector3.new(0.8, 0.3, 1.6), cf * CFrame.new(-1.6, 0.15, 0), COLORS.Dark, Enum.Material.Metal)
	part(model, "FootR", Vector3.new(0.8, 0.3, 1.6), cf * CFrame.new(1.6, 0.15, 0), COLORS.Dark, Enum.Material.Metal)
	cyl(model, "Bar", 0.08, 1.8, cf * CFrame.new(2.9, 0.35, 0.6), COLORS.Steel, Enum.Material.Metal)
	cyl(model, "WeightL", 0.35, 0.3, cf * CFrame.new(2.05, 0.35, 0.6), COLORS.Dark, Enum.Material.Metal)
	cyl(model, "WeightR", 0.35, 0.3, cf * CFrame.new(3.75, 0.35, 0.6), COLORS.Dark, Enum.Material.Metal)
	return model:FindFirstChild("Pane")
end

stationBuilders.IQ = function(model, cf)
	part(model, "Back", Vector3.new(5, 6, 0.2), cf * CFrame.new(0, 3, 0.6), COLORS.Wood, Enum.Material.Wood)
	part(model, "SideL", Vector3.new(0.2, 6, 1.4), cf * CFrame.new(-2.4, 3, 0), COLORS.Wood, Enum.Material.Wood)
	part(model, "SideR", Vector3.new(0.2, 6, 1.4), cf * CFrame.new(2.4, 3, 0), COLORS.Wood, Enum.Material.Wood)
	part(model, "Top", Vector3.new(5, 0.2, 1.4), cf * CFrame.new(0, 6.1, 0), COLORS.Wood, Enum.Material.Wood)
	local rng = Random.new(42)
	for i, z in ipairs({ 0.1, 1.6, 3.1, 4.6 }) do
		part(model, "Shelf" .. i, Vector3.new(4.6, 0.2, 1.4), cf * CFrame.new(0, z + 0.1, 0), COLORS.Wood, Enum.Material.Wood)
		local x = -2.1
		while x < 2.1 do
			local w = rng:NextNumber(0.25, 0.5)
			local h = rng:NextNumber(0.9, 1.3)
			part(model, "Book", Vector3.new(w, h, 1), cf * CFrame.new(x + w / 2, z + 0.2 + h / 2, -0.1), BOOKS[rng:NextInteger(1, #BOOKS)], Enum.Material.Fabric)
			x += w + 0.04
		end
	end
	return model:FindFirstChild("Back")
end

stationBuilders.Aura = function(model, cf)
	for i = 0, 2 do
		local a = i * 2 * math.pi / 3
		local legCF = cf * CFrame.new(math.sin(a) * 0.9, 1.2, math.cos(a) * 0.9) * CFrame.Angles(math.cos(a) * 0.6, 0, -math.sin(a) * 0.6) * CFrame.Angles(0, 0, math.pi / 2)
		cyl(model, "Leg" .. i, 0.08, 2.6, legCF, COLORS.Dark, Enum.Material.Metal)
	end
	cyl(model, "Pole", 0.1, 3.0, cf * CFrame.new(0, 3.6, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Dark, Enum.Material.Metal)
	-- Ring: 16 neon segments around a circle (Roblox has no torus primitive).
	local ring = part(model, "RingCenter", Vector3.new(0.2, 0.2, 0.2), cf * CFrame.new(0, 5.2, 0), COLORS.Neon, Enum.Material.Neon, { Transparency = 1 })
	light(ring, COLORS.Neon, 2.5, 18)
	for i = 0, 15 do
		local a = i * 2 * math.pi / 16
		local seg = part(model, "RingSeg", Vector3.new(0.65, 0.36, 0.3),
			cf * CFrame.new(math.cos(a) * 1.6, 5.2 + math.sin(a) * 1.6, 0) * CFrame.Angles(0, 0, a + math.pi / 2), COLORS.Neon, Enum.Material.Neon)
		seg.CastShadow = false
	end
	part(model, "PhoneMount", Vector3.new(0.6, 1.1, 0.15), cf * CFrame.new(0, 5.2, -0.05), COLORS.Black, Enum.Material.SmoothPlastic)
	return ring
end

stationBuilders.Drip = function(model, cf)
	cyl(model, "PostL", 0.1, 5.8, cf * CFrame.new(-2.2, 2.9, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Steel, Enum.Material.Metal)
	cyl(model, "PostR", 0.1, 5.8, cf * CFrame.new(2.2, 2.9, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Steel, Enum.Material.Metal)
	cyl(model, "Rail", 0.08, 4.6, cf * CFrame.new(0, 5.7, 0), COLORS.Steel, Enum.Material.Metal)
	part(model, "BaseL", Vector3.new(1.6, 0.15, 1.6), cf * CFrame.new(-2.2, 0.075, 0), COLORS.Dark, Enum.Material.Metal)
	part(model, "BaseR", Vector3.new(1.6, 0.15, 1.6), cf * CFrame.new(2.2, 0.075, 0), COLORS.Dark, Enum.Material.Metal)
	local rng = Random.new(7)
	for i = 0, 4 do
		local x = -1.6 + i * 0.8
		cyl(model, "Hook", 0.04, 0.5, cf * CFrame.new(x, 5.45, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Steel, Enum.Material.Metal)
		part(model, "Shirt", Vector3.new(0.7, 1.8, 0.12), cf * CFrame.new(x, 4.3, 0), BOOKS[rng:NextInteger(1, #BOOKS)], Enum.Material.Fabric)
	end
	local runway = part(model, "Runway", Vector3.new(5, 0.4, 2.2), cf * CFrame.new(0, 0.2, -2.4), COLORS.Pink, Enum.Material.Neon, { Collide = true })
	light(runway, COLORS.Pink, 1.2, 10)
	return runway
end

stationBuilders.Confidence = function(model, cf)
	part(model, "Base", Vector3.new(2.4, 0.3, 2), cf * CFrame.new(0, 0.15, 0), COLORS.Dark, Enum.Material.Metal, { Collide = true })
	part(model, "Column", Vector3.new(1.4, 3.2, 1.2), cf * CFrame.new(0, 1.9, 0), COLORS.Wood, Enum.Material.Wood, { Collide = true })
	part(model, "Top", Vector3.new(2.2, 0.25, 1.8), cf * CFrame.new(0, 3.6, -0.2) * CFrame.Angles(0.25, 0, 0), COLORS.Wood, Enum.Material.Wood)
	cyl(model, "MicStem", 0.04, 1.2, cf * CFrame.new(0.5, 4.3, -0.5) * CFrame.Angles(0.3, 0, math.pi / 2), COLORS.Steel, Enum.Material.Metal)
	ball(model, "MicHead", 0.16, cf * CFrame.new(0.5, 4.85, -0.86), COLORS.Black, Enum.Material.Metal)
	local plaque = part(model, "Plaque", Vector3.new(1, 0.5, 0.05), cf * CFrame.new(0, 2.6, -0.62), COLORS.Gold, Enum.Material.Metal, { Reflectance = 0.3 })
	return plaque
end

--- Build a station model for `statKey` at `position`. Returns the Model (PrimaryPart = Root).
function PropBuilder.BuildStation(statKey, position)
	local model, cf = newModel(statKey .. "Station", position)
	local builder = stationBuilders[statKey]
	if builder then
		builder(model, cf)
	else
		part(model, "Block", Vector3.new(4, 4, 1), cf * CFrame.new(0, 2, 0), COLORS.Stone)
	end
	-- Invisible interaction volume so the ProximityPrompt sits at chest height.
	local hit = part(model, "Interact", Vector3.new(5, 6, 4), cf * CFrame.new(0, 3, -0.5), COLORS.Stone, nil, { Transparency = 1 })
	model:SetAttribute("PromptPart", hit.Name)
	return model
end

---------------------------------------------------------------------------
-- Shop kiosks
---------------------------------------------------------------------------
local shopBuilders = {}

shopBuilders.BoostShop = function(model, cf)
	local body = part(model, "Body", Vector3.new(3.2, 7, 2.4), cf * CFrame.new(0, 3.5, 0), COLORS.Red, Enum.Material.SmoothPlastic, { Collide = true })
	part(model, "Window", Vector3.new(2, 4, 0.1), cf * CFrame.new(-0.4, 4.4, -1.2), COLORS.Glass, Enum.Material.Glass, { Transparency = 0.4 })
	part(model, "Panel", Vector3.new(0.7, 4, 0.1), cf * CFrame.new(1.15, 4.4, -1.2), COLORS.Black)
	part(model, "Slot", Vector3.new(1.6, 0.5, 0.1), cf * CFrame.new(-0.4, 1.4, -1.2), COLORS.Black)
	local sign = part(model, "Sign", Vector3.new(3.2, 0.8, 0.15), cf * CFrame.new(0, 6.5, -1.22), COLORS.Cyan, Enum.Material.Neon)
	light(sign, COLORS.Cyan, 2, 14)
	local rng = Random.new(3)
	for r = 0, 2 do
		for c = 0, 2 do
			cyl(model, "Can", 0.22, 0.7, cf * CFrame.new(-1 + c * 0.6, 3 + r * 1.2, -0.9) * CFrame.Angles(0, 0, math.pi / 2), BOOKS[rng:NextInteger(1, #BOOKS)], Enum.Material.Metal)
		end
	end
	return body
end

shopBuilders.CosmeticShop = function(model, cf)
	local body = part(model, "Body", Vector3.new(4, 7, 2), cf * CFrame.new(0, 3.5, 0), COLORS.Purple, Enum.Material.SmoothPlastic, { Collide = true })
	part(model, "DoorL", Vector3.new(1.9, 6.6, 0.15), cf * CFrame.new(-1, 3.5, -1.05), COLORS.PurpleDark)
	part(model, "DoorMirror", Vector3.new(1.5, 5.4, 0.05), cf * CFrame.new(-1, 3.6, -1.15), COLORS.Glass, Enum.Material.Glass, { Reflectance = 0.6 })
	cyl(model, "Handle", 0.06, 0.8, cf * CFrame.new(-0.2, 3.5, -1.2) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Gold, Enum.Material.Metal)
	part(model, "Interior", Vector3.new(1.7, 6.4, 1.6), cf * CFrame.new(1.05, 3.5, 0.1), COLORS.Black)
	cyl(model, "Rail", 0.05, 1.6, cf * CFrame.new(1.05, 6, 0.1), COLORS.Steel, Enum.Material.Metal)
	for i = 0, 2 do
		part(model, "Outfit", Vector3.new(0.4, 2, 0.1), cf * CFrame.new(0.6 + i * 0.45, 4.8, 0.1), BOOKS[i + 1], Enum.Material.Fabric)
	end
	local crown = part(model, "Crown", Vector3.new(4.2, 0.3, 2.2), cf * CFrame.new(0, 7.15, 0), COLORS.Gold, Enum.Material.Neon)
	light(crown, COLORS.Gold, 1.5, 14)
	return body
end

shopBuilders.PrestigeShop = function(model, cf)
	cyl(model, "Step1", 3, 0.4, cf * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Stone, Enum.Material.Slate, { Collide = true })
	cyl(model, "Step2", 2.3, 0.4, cf * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Stone, Enum.Material.Slate, { Collide = true })
	cyl(model, "Pillar", 0.6, 2.4, cf * CFrame.new(0, 2, 0) * CFrame.Angles(0, 0, math.pi / 2), COLORS.Stone, Enum.Material.Slate, { Collide = true })
	part(model, "Cap", Vector3.new(1.8, 0.3, 1.8), cf * CFrame.new(0, 3.35, 0), COLORS.Gold, Enum.Material.Metal, { Reflectance = 0.3 })
	-- Floating gem: a neon cube rotated 45° on two axes reads as an octahedron from a distance.
	local gem = part(model, "Gem", Vector3.new(1, 1, 1), cf * CFrame.new(0, 4.5, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)), COLORS.Gold, Enum.Material.Neon)
	gem:SetAttribute("Spin", true) -- EffectsController rotates parts tagged Spin on the client
	light(gem, COLORS.Gold, 3, 18)
	local orbit = part(model, "OrbitCenter", Vector3.new(0.1, 0.1, 0.1), cf * CFrame.new(0, 4.5, 0), COLORS.Cyan, nil, { Transparency = 1 })
	for i = 0, 11 do
		local a = i * 2 * math.pi / 12
		local seg = part(model, "OrbitSeg", Vector3.new(0.7, 0.1, 0.1), cf * CFrame.new(0, 4.5, 0) * CFrame.Angles(0.6, 0, 0) * CFrame.new(math.cos(a) * 1.3, 0, math.sin(a) * 1.3) * CFrame.Angles(0, -a, 0), COLORS.Cyan, Enum.Material.Neon)
		seg.CastShadow = false
	end
	return orbit
end

function PropBuilder.BuildShop(shopKey, position)
	local model, cf = newModel(shopKey, position)
	local builder = shopBuilders[shopKey]
	if builder then
		builder(model, cf)
	else
		part(model, "Block", Vector3.new(4, 6, 2), cf * CFrame.new(0, 3, 0), COLORS.Purple, nil, { Collide = true })
	end
	local hit = part(model, "Interact", Vector3.new(5, 7, 4), cf * CFrame.new(0, 3.5, -1), COLORS.Stone, nil, { Transparency = 1 })
	model:SetAttribute("PromptPart", hit.Name)
	return model
end

return PropBuilder
