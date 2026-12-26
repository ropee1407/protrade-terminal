--!strict
-- Robux. A receipt pays out once per PurchaseId, and Roblox is only told "granted"
-- after the save that contains the goods is confirmed.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Server = script.Parent.Parent
local Money = require(ReplicatedStorage.Configs.MonetizationConfig)
local Net = require(Server.Net)
local Passes = require(Server.Passes)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Save = require(ServerScriptService.ServerConfigs.SaveConfig)

local Store = {}

type Grant = (player: Player) -> ()
local products: { [number]: Grant } = {}

-- Puts a developer product on sale. ID 0 means "not on sale".
function Store.sell(productId: number, grant: Grant)
	if productId > 0 then
		products[productId] = grant
	end
end

local function grantProduct(player: Player, grant: { [string]: any })
	if grant.Boost then
		Progress.addBoost(player, grant.Boost, grant.Seconds)
	end
	if grant.Shards then
		Progress.addShards(player, grant.Shards)
	end
	if grant.StatReset then
		Progress.resetStats(player)
	end
end

local function grantRune(player: Player, id: string)
	local profile = Profiles.get(player)
	if profile then
		profile.PermRunes[id] = true
		Profiles.touch(player, "PermRunes")
	end
end

function Store.receipt(info: any): Enum.ProductPurchaseDecision
	local later = Enum.ProductPurchaseDecision.NotProcessedYet
	local grant = products[info.ProductId]
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not grant or not player then
		return later
	end
	local profile = Profiles.get(player)
	if not profile then
		return later
	end
	local id = tostring(info.PurchaseId)
	if not table.find(profile.Receipts, id) then
		grant(player)
		table.insert(profile.Receipts, id)
		while #profile.Receipts > Save.ReceiptsKept do
			table.remove(profile.Receipts, 1)
		end
		Net.notice(player, "Purchased", nil, "Good")
	end
	local saved = Profiles.saveAndWait(player, function(data: any)
		return data ~= nil and data.Receipts ~= nil and table.find(data.Receipts, id) ~= nil
	end)
	return if saved then Enum.ProductPurchaseDecision.PurchaseGranted else later
end

function Store.init()
	for _, item in Money.Products do
		Store.sell(item.Id, function(player)
			grantProduct(player, item.Grant)
		end)
	end
	for id, item in Money.Permanent do
		Store.sell(item.Id, function(player)
			grantRune(player, id)
		end)
	end
	MarketplaceService.ProcessReceipt = Store.receipt

	local function check(player: Player, name: string, passId: number)
		for attempt = 1, 3 do
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok then
				if owns and player.Parent then
					Passes.set(player, name)
				end
				return
			end
			task.wait(attempt * 2)
		end
		warn("Could not check pass", name, "for", player.UserId)
	end
	Profiles.Loaded:Connect(function(player: Player)
		for name, pass in Money.Passes do
			if pass.Id > 0 then
				task.spawn(check, player, name, pass.Id)
			end
		end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		for name, pass in Money.Passes do
			if bought and pass.Id > 0 and pass.Id == passId then
				Passes.set(player, name)
				Net.notice(player, "Purchased", nil, "Good")
			end
		end
	end)
	Players.PlayerRemoving:Connect(Passes.clear)
end

return Store
