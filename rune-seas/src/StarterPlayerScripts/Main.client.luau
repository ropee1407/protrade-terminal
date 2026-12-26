--!strict
-- The client's only entry point.
local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Client = script.Parent:WaitForChild("Client")
local Hud = require(Client.Hud)
local Link = require(Client.Link)
local Menus = require(Client.Menus)
local Style = require(Client.Style)
local Text = require(ReplicatedStorage.Shared.Text)

-- Start in the player's own language; Settings can change it.
local locale = Players.LocalPlayer.LocaleId
if string.sub(if locale ~= "" then locale else LocalizationService.RobloxLocaleId, 1, 2) == "th" then
	Text.Lang = "th"
end

Style.start()

-- A cover until the save and the land under the player are here.
local cover, gui = Style.screen("Cover", 100)
gui.ScreenInsets = Enum.ScreenInsets.None
local sheet = Style.make("Frame", { BackgroundColor3 = Style.Color.Panel, Size = UDim2.fromScale(1, 1), Parent = cover })
Style.glyph(sheet, "Odin", Style.Color.Accent, 92, UDim2.new(0.5, 0, 0.5, -58), Vector2.new(0.5, 0.5))
Style.text(sheet, Text.ui("GameName"), 40, { Font = Enum.Font.BuilderSansExtraBold, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 0.5, 6) })
Style.text(sheet, Text.ui("Loading"), 16, { TextColor3 = Style.Color.Dim, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 0.5, 66) })
Style.text(sheet, Text.ui("Tip" .. math.random(1, 6)), 15, { TextColor3 = Style.Color.Accent, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 1, -58) })

Hud.Menu = Menus.toggle

for _, name in {
	"Link", "Spark", "Bodies", "Motion", "Input", "Poses", "Fx", "Looks", "Window", "Hud", "Menus", "Talk", "TradeUi", "Tags", "Sailing", "Ocean",
} do
	-- One broken module must not take the others with it.
	task.spawn(function()
		(require(Client:WaitForChild(name) :: any) :: any).start()
	end)
end

Link.on("World", function(kind: string, raid: any)
	if kind == "Raid" then
		Hud.Raid = raid
	end
end)
Link.open()

while not (Link.Data and workspace:GetAttribute("WorldReady") and Players.LocalPlayer.Character) do
	task.wait(0.2)
end
task.wait(0.6)
Style.tween(sheet, 0.5, { BackgroundTransparency = 1 })
task.wait(0.35)
gui:Destroy()

if Link.Data and Link.Data.Level <= 2 then
	task.wait(1.5)
	Hud.toast(Text.ui(if require(Client.Input).Touch then "HelloTouch" else "HelloKeys"), "Quest")
end
