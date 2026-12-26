--!strict
-- The one window: the main menu, NPC panels and trades all open in here, one at a time.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Input = require(script.Parent.Input)
local Link = require(script.Parent.Link)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)

export type Page = {
	Id: string,
	Title: () -> string,
	Width: number,
	Height: number,
	Build: (body: Frame) -> (),
	-- Save keys that redraw the page; nil redraws on any.
	Watch: { [string]: boolean }?,
	OnClose: (() -> ())?,
	-- Shrink to the height of the column inside; Height is then the most it takes.
	Fit: boolean?,
}

local Window = {
	Page = nil :: Page?,
	Closed = Signal.new(),
}

local root: Frame
local shade: TextButton
local panel: Frame
local title: TextLabel
local body: Frame? = nil
local tickers: { () -> () } = {}
local dirty = false

-- Runs twice a second while the page is on screen, for countdowns.
function Window.every(run: () -> ())
	table.insert(tickers, run)
	run()
end

local function draw()
	local page = Window.Page
	if not page then
		return
	end
	local old = body
	local places: { [string]: Vector2 } = {}
	if old then
		for _, item in old:GetDescendants() do
			if item:IsA("ScrollingFrame") then
				places[item.Name] = item.CanvasPosition
			end
		end
	end
	table.clear(tickers)
	title.Text = page.Title()
	local new = Style.box(panel, UDim2.new(1, -24, 1, -58), UDim2.fromOffset(12, 48))
	new.Name = "Body"
	body = new
	page.Build(new)
	local column = page.Fit and new:FindFirstChildWhichIsA("ScrollingFrame")
	local layout = column and column:FindFirstChildOfClass("UIListLayout")
	if layout then
		local function fit()
			-- Measured in screen pixels, the panel in design units.
			local tall = layout.AbsoluteContentSize.Y / Style.Scale
			if tall > 0 and Window.Page == page then
				local most = math.min(page.Height, Style.Height - 16)
				panel.Size = UDim2.fromOffset(panel.Size.X.Offset, math.clamp(tall + 66, 130, most))
			end
		end
		layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
		fit()
	end
	-- The new page needs one frame to know its height before it can scroll back.
	task.defer(function()
		for _, item in new:GetDescendants() do
			if item:IsA("ScrollingFrame") and places[item.Name] then
				item.CanvasPosition = places[item.Name]
			end
		end
		if old then
			old:Destroy()
		end
	end)
end

function Window.refresh()
	draw()
end

function Window.open(page: Page)
	local before = Window.Page
	if before and before.Id ~= page.Id and before.OnClose then
		before.OnClose()
	end
	if before and before.Id ~= page.Id and body then
		body:Destroy()
		body = nil
	end
	Window.Page = page
	Input.Busy = true
	Input.fire(false)
	panel.Size = UDim2.fromOffset(math.min(page.Width, Style.Width - 20), math.min(page.Height, Style.Height - 16))
	shade.Visible = true
	draw()
	if not before then
		Sounds.ui("Click")
	end
end

function Window.close()
	local page = Window.Page
	if not page then
		return
	end
	Window.Page = nil
	Input.Busy = false
	shade.Visible = false
	table.clear(tickers)
	if body then
		body:Destroy()
		body = nil
	end
	if page.OnClose then
		page.OnClose()
	end
	Window.Closed:Fire(page.Id)
end

function Window.start()
	root = Style.screen("Window", 20)
	shade = Style.make("TextButton", {
		Name = "Shade", Text = "", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55,
		-- Modal frees the mouse when shift lock is on.
		Modal = true, Visible = false, Parent = root,
	})
	shade.Activated:Connect(function()
		Window.close()
	end)
	-- A button of its own, so clicks inside the panel do not reach the shade.
	panel = Style.make("TextButton", {
		Name = "Panel", Text = "", BackgroundColor3 = Style.Color.Panel, Size = UDim2.fromOffset(700, 440),
		Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Parent = shade,
	})
	Style.round(panel, 12)
	Style.edge(panel, Style.Color.Line, 1, 0.2)
	title = Style.text(panel, "", 19, { Name = "Title", Font = Style.Bold, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -70, 0, 26) })
	local close = Style.make("TextButton", {
		Name = "Close", Text = "", BackgroundColor3 = Style.Color.Raised, Size = UDim2.fromOffset(34, 34),
		Position = UDim2.new(1, -9, 0, 8), AnchorPoint = Vector2.new(1, 0), Parent = panel,
	}) :: TextButton
	Style.round(close, 8)
	Style.glyph(close, "Close", Style.Color.Text, 18, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 0.1)
	close.Activated:Connect(function()
		Window.close()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.ButtonB and Window.Page then
			Window.close()
		end
	end)
	Link.Changed:Connect(function(changed: { [string]: boolean })
		local page = Window.Page
		if page then
			for key in changed do
				if not page.Watch or page.Watch[key] then
					dirty = true
				end
			end
		end
	end)
	Link.Relabel:Connect(draw)
	Style.Resized:Connect(function()
		local page = Window.Page
		if page then
			Window.open(page)
		end
	end)
	while true do
		task.wait(0.25)
		if dirty then
			dirty = false
			draw()
		end
		for _, run in table.clone(tickers) do
			run()
		end
	end
end

return Window
