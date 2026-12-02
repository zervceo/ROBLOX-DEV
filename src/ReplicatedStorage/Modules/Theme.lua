--[[
	Theme  (ModuleScript)
	Location: ReplicatedStorage/Modules/Theme

	Single place for the game's look: palette, fonts, radii, strokes, and a
	handful of styling + animation helpers used by every client script.
	Change a colour here and every panel, button and toast follows.

	Style: "brainrot luxury" — deep purple/black glass panels, hot pink and
	gold accents, chunky rounded buttons, neon strokes. Everything is built
	from Roblox UI primitives (UICorner, UIStroke, UIGradient, UIPadding) so
	no image uploads are required. Swap in ImageLabels later if desired.
]]

local TweenService = game:GetService("TweenService")

local Theme = {}

---------------------------------------------------------------------------
-- Palette
---------------------------------------------------------------------------
Theme.Colors = {
	Bg = Color3.fromRGB(16, 12, 26),          -- panel base
	BgLight = Color3.fromRGB(30, 22, 48),     -- rows / content wells
	BgHud = Color3.fromRGB(12, 9, 20),
	Stroke = Color3.fromRGB(120, 70, 200),    -- neon purple outline
	Text = Color3.fromRGB(245, 240, 255),
	TextDim = Color3.fromRGB(170, 160, 200),
	Accent = Color3.fromRGB(255, 70, 160),    -- hot pink
	Accent2 = Color3.fromRGB(120, 220, 255),  -- cyan
	Gold = Color3.fromRGB(255, 200, 60),
	Green = Color3.fromRGB(80, 230, 130),
	Red = Color3.fromRGB(255, 80, 90),
	Purple = Color3.fromRGB(170, 100, 255),
	Disabled = Color3.fromRGB(70, 65, 85),
}

-- Per-stat accent colours (tabs, bursts, floating text).
Theme.StatColors = {
	Physique = Color3.fromRGB(255, 110, 90),
	IQ = Color3.fromRGB(110, 190, 255),
	Aura = Color3.fromRGB(200, 120, 255),
	Drip = Color3.fromRGB(255, 200, 80),
	Confidence = Color3.fromRGB(90, 240, 160),
}

Theme.Font = Enum.Font.GothamBold
Theme.FontBlack = Enum.Font.GothamBlack
Theme.FontBody = Enum.Font.Gotham
Theme.Radius = 12
Theme.RadiusSmall = 8

---------------------------------------------------------------------------
-- Styling helpers (idempotent; safe to call on any GuiObject)
---------------------------------------------------------------------------

function Theme.corner(obj, radius)
	local c = obj:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or Theme.Radius)
	c.Parent = obj
	return c
end

function Theme.stroke(obj, color, thickness, transparency)
	local s = obj:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	s.Color = color or Theme.Colors.Stroke
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0.2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = obj
	return s
end

function Theme.gradient(obj, c1, c2, rotation)
	local g = obj:FindFirstChildOfClass("UIGradient") or Instance.new("UIGradient")
	g.Color = ColorSequence.new(c1, c2)
	g.Rotation = rotation or 90
	g.Parent = obj
	return g
end

function Theme.padding(obj, px)
	local p = obj:FindFirstChildOfClass("UIPadding") or Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = obj
	return p
end

--- Glass panel look: dark gradient, neon stroke, rounded.
function Theme.panel(frame)
	frame.BackgroundColor3 = Theme.Colors.Bg
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	Theme.corner(frame, Theme.Radius)
	Theme.stroke(frame, Theme.Colors.Stroke, 2, 0.1)
	Theme.gradient(frame, Color3.fromRGB(34, 24, 56), Theme.Colors.Bg, 90)
	return frame
end

--- Row / well inside a panel.
function Theme.well(frame)
	frame.BackgroundColor3 = Theme.Colors.BgLight
	frame.BorderSizePixel = 0
	Theme.corner(frame, Theme.RadiusSmall)
	Theme.stroke(frame, Theme.Colors.Stroke, 1, 0.6)
	return frame
end

--- Chunky button with hover/press feedback. `color` is the base colour.
function Theme.button(btn, color)
	color = color or Theme.Colors.Purple
	btn.BackgroundColor3 = color
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.TextColor3 = Theme.Colors.Text
	btn.Font = Theme.Font
	Theme.corner(btn, Theme.RadiusSmall)
	Theme.stroke(btn, Color3.new(1, 1, 1), 1, 0.75)
	Theme.gradient(btn, Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 190), 90)
	btn:SetAttribute("BaseColor", color)
	if not btn:GetAttribute("ThemeWired") then
		btn:SetAttribute("ThemeWired", true)
		btn.MouseEnter:Connect(function()
			if btn.Active then
				TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = btn:GetAttribute("BaseColor"):Lerp(Color3.new(1, 1, 1), 0.15) }):Play()
			end
		end)
		btn.MouseLeave:Connect(function()
			TweenService:Create(btn, TweenInfo.new(0.15), { BackgroundColor3 = btn:GetAttribute("BaseColor") }):Play()
		end)
		btn.MouseButton1Down:Connect(function()
			if btn.Active then
				Theme.punch(btn, 0.94)
			end
		end)
	end
	return btn
end

--- Update a themed button's colour (keeps hover logic in sync).
function Theme.setButtonColor(btn, color, enabled)
	local c = enabled == false and Theme.Colors.Disabled or color
	btn:SetAttribute("BaseColor", c)
	btn.BackgroundColor3 = c
	btn.Active = enabled ~= false
	btn.TextColor3 = enabled == false and Theme.Colors.TextDim or Theme.Colors.Text
end

function Theme.text(label, size, color, font)
	label.BackgroundTransparency = 1
	label.TextColor3 = color or Theme.Colors.Text
	label.Font = font or Theme.FontBody
	label.TextSize = size or 14
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	return label
end

---------------------------------------------------------------------------
-- Animation helpers
---------------------------------------------------------------------------

local function ensureScale(obj)
	local s = obj:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	s.Parent = obj
	return s
end

--- Quick squash-and-return (buttons, counters).
function Theme.punch(obj, scale, duration)
	local s = ensureScale(obj)
	s.Scale = scale or 0.9
	TweenService:Create(s, TweenInfo.new(duration or 0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

--- Pop a panel open with a scale/fade tween. Sets Visible = true.
function Theme.open(panel)
	panel.Visible = true
	local s = ensureScale(panel)
	s.Scale = 0.85
	panel.BackgroundTransparency = 1
	TweenService:Create(s, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(panel, TweenInfo.new(0.15), { BackgroundTransparency = 0.05 }):Play()
end

--- Shrink a panel closed, then hide it.
function Theme.close(panel)
	local s = ensureScale(panel)
	local t = TweenService:Create(s, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.9 })
	t:Play()
	t.Completed:Once(function()
		panel.Visible = false
		s.Scale = 1
	end)
end

function Theme.toggle(panel)
	if panel.Visible then
		Theme.close(panel)
	else
		Theme.open(panel)
	end
end

--- Flash a label's colour then return to base.
function Theme.flash(label, color, duration)
	local base = label.TextColor3
	label.TextColor3 = color
	TweenService:Create(label, TweenInfo.new(duration or 0.5), { TextColor3 = base }):Play()
end

--- Animate a numeric display from its last value to `target` via `format(n)`.
--  Stores state on the label; returns immediately.
function Theme.countTo(label, target, format, duration)
	local from = label:GetAttribute("CountValue") or target
	label:SetAttribute("CountValue", target)
	if from == target then
		label.Text = format(target)
		return
	end
	local token = (label:GetAttribute("CountToken") or 0) + 1
	label:SetAttribute("CountToken", token)
	task.spawn(function()
		local t0 = os.clock()
		duration = duration or 0.4
		while true do
			local a = math.clamp((os.clock() - t0) / duration, 0, 1)
			a = 1 - (1 - a) ^ 3 -- ease-out cubic
			label.Text = format(from + (target - from) * a)
			if a >= 1 or label:GetAttribute("CountToken") ~= token then
				break
			end
			task.wait()
		end
	end)
end

return Theme
