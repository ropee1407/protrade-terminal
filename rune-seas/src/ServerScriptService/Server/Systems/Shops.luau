--!strict
-- Weapons, accessories, equipping and settings.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Codes = require(game:GetService("ServerScriptService").ServerConfigs.CodeConfig)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local ShopConfig = require(ReplicatedStorage.Configs.ShopConfig)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)
local World = require(script.Parent.World)

local Shops = {}

local SELLER = { Blade = "Smith", Ranged = "Fletcher", Accessory = "Tailor" }

local function sellerOf(class: string, id: string): string?
	if class == "Style" then
		for npc, style in ShopConfig.Styles :: { [string]: string } do
			if style == id then
				return npc
			end
		end
		return nil
	end
	return (SELLER :: any)[class]
end

function Shops.init()
	Net.handle("Buy", function(player: Player, class: any, id: any)
		local profile = Profiles.get(player)
		if not profile or type(class) ~= "string" or type(id) ~= "string" or profile.Owned[class] == nil then
			return false, "Error"
		end
		local item = (Weapons :: any)[class][id]
		if not item or not item.Price then
			return false, "Error"
		end
		local npc = sellerOf(class, id)
		if not npc or World.near(player, npc) ~= item.Island then
			return false, "TooFar"
		elseif profile.Owned[class][id] then
			return false, "AlreadyOwned"
		elseif profile.Level < (item.Level or 1) then
			return false, "NeedLevel", { level = item.Level }
		end
		if item.StylesNeeded then
			local ready = 0
			for style in profile.Owned.Style do
				if style ~= id and Formula.mastery(profile, "Style", style) >= item.StyleMastery then
					ready += 1
				end
			end
			if ready < item.StylesNeeded then
				return false, "NeedStyles", { count = item.StylesNeeded, mastery = item.StyleMastery }
			end
		end
		if not Progress.pay(player, item.Price) then
			return false, "NoGold"
		end
		profile.Owned[class][id] = true
		profile.Equip[class] = id
		Profiles.touch(player, "Owned", "Equip")
		Characters.refresh(player)
		Characters.hold(player, (player:GetAttribute("Held") :: number?) or 1)
		return true, "Bought", { item = { class, id } }
	end)

	Net.handle("Equip", function(player: Player, class: any, id: any)
		local profile = Profiles.get(player)
		if not profile or type(class) ~= "string" or type(id) ~= "string" or profile.Owned[class] == nil then
			return false, "Error"
		end
		if id == "" and class == "Style" or id ~= "" and not profile.Owned[class][id] then
			return false, "Error"
		end
		local fighter = Fighters.of(player)
		if fighter and (fighter.TagUntil or 0) > os.clock() then
			return false, "InCombat"
		end
		profile.Equip[class] = id
		Profiles.touch(player, "Equip")
		Characters.refresh(player)
		Characters.hold(player, (player:GetAttribute("Held") :: number?) or 1)
		return true
	end, 5, 10)

	Net.handle("SetSetting", function(player: Player, name: any, value: any)
		local profile = Profiles.get(player)
		if not profile then
			return false, "Error"
		end
		if name == "Lang" and (value == "en" or value == "th") then
			profile.Settings.Lang = value
		elseif (name == "Sound" or name == "Shake") and type(value) == "boolean" then
			profile.Settings[name] = value
		elseif name == "PvP" and type(value) == "boolean" then
			local fighter = Fighters.of(player)
			if fighter and (fighter.TagUntil or 0) > os.clock() then
				return false, "InCombat"
			end
			profile.Settings.PvP = value
			Characters.refresh(player)
		else
			return false, "Error"
		end
		Profiles.touch(player, "Settings")
		return true
	end)

	Net.handle("Redeem", function(player: Player, text: any)
		local profile = Profiles.get(player)
		if not profile or type(text) ~= "string" or #text > 40 then
			return false, "CodeBad"
		end
		local name = string.upper((string.gsub(text, "%s", "")))
		local code = Codes[name]
		if not code or (code.Until > 0 and os.time() > code.Until) then
			return false, "CodeBad"
		elseif profile.Codes[name] then
			return false, "CodeUsed"
		end
		profile.Codes[name] = true
		Profiles.touch(player, "Codes")
		if code.Boost then
			Progress.addBoost(player, code.Boost, code.Seconds or 0)
		end
		if code.Gold then
			Progress.addGold(player, code.Gold, true)
		end
		if code.StatReset then
			Progress.resetStats(player)
		end
		return true, "CodeGood"
	end, 0.5, 4)
end

return Shops
