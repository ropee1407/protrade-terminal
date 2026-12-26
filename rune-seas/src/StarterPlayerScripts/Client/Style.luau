--!strict
-- The look of every screen: colours, type sizes and the few shapes they are made of.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Glyphs = require(ReplicatedStorage.Shared.Glyphs)
local Icons = require(script.Parent.Icons)
local Signal = require(ReplicatedStorage.Shared.Signal)

local rgb = Color3.fromRGB

local Style = {
	Color = {
		Panel = rgb(17, 23, 34),
		Raised = rgb(29, 38, 54),
		Lifted = rgb(41, 53, 74),
		Line = rgb(58, 74, 101),
		Text = rgb(238, 241, 247),
		Dim = rgb(163, 175, 198),
		Accent = rgb(232, 178, 88),
		Good = rgb(116, 208, 142),
		Bad = rgb(238, 104, 96),
		Health = rgb(214, 74, 78),
		Energy = rgb(84, 158, 240),
		Shard = rgb(172, 130, 255),
	},
	Font = Enum.Font.BuilderSansMedium,
	Bold = Enum.Font.BuilderSansBold,
	-- Design units: a phone in landscape is about 460 high, a desktop about 800.
	Compact = false,
	Scale = 1,
	Width = 1280,
	Height = 720,
	-- The window changed enough to need a new layout.
	Resized = Signal.new(),
}

type Props = { [string]: any }

function Style.make(class: string, props: Props): any
	local item: any = Instance.new(class :: any)
	if item:IsA("GuiObject") then
		item.BorderSizePixel = 0
		if item:IsA("TextButton") then
			item.AutoButtonColor = false
		end
	end
	for key, value in props do
		if key ~= "Parent" then
			item[key] = value
		end
	end
	item.Parent = props.Parent
	return item
end

function Style.round(parent: Instance, radius: number)
	Style.make("UICorner", { CornerRadius = UDim.new(0, radius), Parent = parent })
end

function Style.edge(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	return Style.make("UIStroke", {
		Color = color or Style.Color.Line, Thickness = thickness or 1, Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent,
	})
end

function Style.pad(parent: Instance, x: number, y: number)
	Style.make("UIPadding", {
		PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y), Parent = parent,
	})
end

-- An invisible box.
function Style.box(parent: Instance, size: UDim2, position: UDim2?, anchor: Vector2?): Frame
	return Style.make("Frame", {
		BackgroundTransparency = 1, Size = size, Position = position or UDim2.new(), AnchorPoint = anchor or Vector2.zero, Parent = parent,
	})
end

function Style.panel(parent: Instance, size: UDim2, position: UDim2?, anchor: Vector2?): Frame
	local frame = Style.make("Frame", {
		BackgroundColor3 = Style.Color.Panel, BackgroundTransparency = 0.12, Size = size,
		Position = position or UDim2.new(), AnchorPoint = anchor or Vector2.zero, Parent = parent,
	})
	Style.round(frame, 10)
	Style.edge(frame, Style.Color.Line, 1, 0.35)
	return frame
end

function Style.text(parent: Instance, text: string, size: number, props: Props?): TextLabel
	local label = Style.make("TextLabel", {
		BackgroundTransparency = 1, Text = text, TextSize = size, Font = Style.Font, TextColor3 = Style.Color.Text,
		Size = UDim2.new(1, 0, 0, math.ceil(size * 1.35)), TextXAlignment = Enum.TextXAlignment.Left,
	})
	for key, value in props or {} do
		label[key] = value
	end
	label.Parent = parent
	return label
end

-- Wrapped text that grows as tall as it needs.
function Style.note(parent: Instance, text: string, size: number, props: Props?): TextLabel
	local label = Style.text(parent, text, size, props)
	label.TextWrapped = true
	label.TextColor3 = if props and props.TextColor3 then props.TextColor3 :: Color3 else Style.Color.Dim
	label.Size = UDim2.new(1, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.TextYAlignment = Enum.TextYAlignment.Top
	return label
end

function Style.stack(parent: Instance, gap: number, sideways: boolean?, align: Enum.HorizontalAlignment?): UIListLayout
	return Style.make("UIListLayout", {
		Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = if sideways then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		VerticalAlignment = if sideways then Enum.VerticalAlignment.Center else Enum.VerticalAlignment.Top,
		Parent = parent,
	})
end

function Style.scroll(parent: Instance, size: UDim2, position: UDim2?): ScrollingFrame
	return Style.make("ScrollingFrame", {
		BackgroundTransparency = 1, Size = size, Position = position or UDim2.new(), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5, ScrollBarImageColor3 = Style.Color.Line, Parent = parent,
	})
end

export type ButtonOptions = { Size: UDim2?, Position: UDim2?, Anchor: Vector2?, Tone: string?, TextSize: number?, Off: boolean?, Order: number? }

-- Tone: Main (filled amber), Quiet (outlined), Bad.
function Style.button(parent: Instance, text: string, options: ButtonOptions, click: () -> ()): TextButton
	local tone = options.Tone or "Quiet"
	local off = options.Off == true
	local fill = if tone == "Main" then Style.Color.Accent elseif tone == "Bad" then Style.Color.Bad else Style.Color.Lifted
	local button = Style.make("TextButton", {
		Text = text, Font = Style.Bold, TextSize = options.TextSize or 15,
		TextColor3 = if tone == "Quiet" then Style.Color.Text else Style.Color.Panel,
		BackgroundColor3 = fill, Size = options.Size or UDim2.new(0, 120, 0, 34), LayoutOrder = options.Order or 0,
		Position = options.Position or UDim2.new(), AnchorPoint = options.Anchor or Vector2.zero, Parent = parent,
	}) :: TextButton
	Style.round(button, 7)
	if off then
		button.BackgroundColor3 = Style.Color.Raised
		button.TextColor3 = Style.Color.Dim
	end
	button.MouseEnter:Connect(function()
		if not off then
			button.BackgroundColor3 = fill:Lerp(Color3.new(1, 1, 1), 0.14)
		end
	end)
	button.MouseLeave:Connect(function()
		if not off then
			button.BackgroundColor3 = fill
		end
	end)
	button.Activated:Connect(function()
		click()
	end)
	return button
end

export type Bar = { Frame: Frame, Fill: Frame, Label: TextLabel?, Set: (share: number) -> () }

function Style.bar(parent: Instance, color: Color3, size: UDim2, position: UDim2?, anchor: Vector2?): Bar
	local frame = Style.make("Frame", {
		BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, Size = size,
		Position = position or UDim2.new(), AnchorPoint = anchor or Vector2.zero, Parent = parent,
	})
	Style.round(frame, 5)
	local fill = Style.make("Frame", { Name = "Fill", BackgroundColor3 = color, Size = UDim2.fromScale(1, 1), Parent = frame })
	Style.round(fill, 5)
	return {
		Frame = frame, Fill = fill,
		Set = function(share: number)
			fill.Size = UDim2.fromScale(math.clamp(share, 0, 1), 1)
		end,
	}
end

-- Item colours can be darker than a panel; this lifts them until they show.
function Style.visible(color: Color3): Color3
	local light = color.R * 0.3 + color.G * 0.59 + color.B * 0.11
	return if light < 0.5 then color:Lerp(Color3.new(1, 1, 1), (0.5 - light) / (1 - light)) else color
end

-- A rune or icon, carved out of thin rotated frames.
function Style.glyph(parent: Instance, id: string, color: Color3, size: number, position: UDim2?, anchor: Vector2?, weight: number?): Frame
	local box = Style.box(parent, UDim2.fromOffset(size, size), position, anchor)
	box.Name = "Glyph"
	for _, stroke in Glyphs[id] or Icons[id] or {} do
		local x1, y1, x2, y2 = stroke[1] * size, stroke[2] * size, stroke[3] * size, stroke[4] * size
		local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
		local thick = math.max(1.5, size * (weight or 0.075))
		local line = Style.make("Frame", {
			BackgroundColor3 = color, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
			Size = UDim2.fromOffset(length + thick * 0.8, thick),
			Rotation = math.deg(math.atan2(y2 - y1, x2 - x1)), Parent = box,
		})
		Style.make("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = line })
	end
	return box
end

function Style.recolor(glyph: Frame, color: Color3)
	for _, line in glyph:GetChildren() do
		if line:IsA("Frame") then
			line.BackgroundColor3 = color
		end
	end
end

-- Empties a container but keeps its layout objects.
function Style.clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

function Style.tween(item: Instance, seconds: number, goal: Props, ease: Enum.EasingStyle?)
	TweenService:Create(item, TweenInfo.new(seconds, ease or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
end

-- Screens --------------------------------------------------------------------------------

local roots: { { Gui: ScreenGui, Root: Frame, Scale: UIScale } } = {}

local function measure()
	local camera = workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local compact = size.Y < 560
	local scale = if compact then size.Y / 460 else math.clamp(size.Y / 800, 0.75, 1.8)
	-- Narrow windows and upright phones: never less than 700 units across.
	scale = math.min(scale, size.X / 700)
	local changed = compact ~= Style.Compact
	Style.Compact, Style.Scale = compact, scale
	Style.Width, Style.Height = size.X / scale, size.Y / scale
	for _, entry in roots do
		entry.Scale.Scale = scale
		entry.Root.Size = UDim2.fromScale(1 / scale, 1 / scale)
	end
	if changed then
		Style.Resized:Fire()
	end
end

-- A full-screen layer, measured in design units, inside the phone's safe area.
function Style.screen(name: string, order: number): (Frame, ScreenGui)
	local gui = Style.make("ScreenGui", {
		Name = name, DisplayOrder = order, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets, Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	local root = Style.box(gui, UDim2.fromScale(1 / Style.Scale, 1 / Style.Scale))
	root.Name = "Root"
	local scale = Style.make("UIScale", { Scale = Style.Scale, Parent = root }) :: UIScale
	table.insert(roots, { Gui = gui, Root = root, Scale = scale })
	return root, gui
end

-- Height of Roblox's own top bar in design units.
function Style.topBar(): number
	local inset = GuiService:GetGuiInset()
	return inset.Y / Style.Scale
end

function Style.start()
	measure()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(measure)
	end
end

return Style
