-- Every line a player can read exists in English and Thai, and every key the code asks for exists.
local test, equal = Harness.test, Harness.equal

test("every line has an English and a Thai half with the same blanks", function()
	local bad = {}
	for _, name in { "Ui", "Names", "Moves" } do
		local function check(path: string, value: any)
			if type(value) == "table" then
				for key, item in value do
					check(path .. "." .. key, item)
				end
				return
			end
			local cut = string.find(value, "|", 1, true)
			if not cut or cut == 1 or cut == #value or string.find(value, "|", cut + 1, true) then
				table.insert(bad, path)
				return
			end
			local function blanks(half: string): string
				local found = {}
				for word in string.gmatch(half, "{(%w+)}") do
					found[word] = true
				end
				local list = {}
				for word in found do
					table.insert(list, word)
				end
				table.sort(list)
				return table.concat(list, ",")
			end
			if blanks(string.sub(value, 1, cut - 1)) ~= blanks(string.sub(value, cut + 1)) then
				table.insert(bad, path .. " (blanks differ)")
			end
		end
		check(name, Harness.module("ReplicatedStorage/Configs/Text/" .. name))
	end
	equal(table.concat(bad, "; "), "")
end)


local Configs = "ReplicatedStorage/Configs/"
local Names = Harness.module(Configs .. "Text/Names")
local Moves = Harness.module(Configs .. "Text/Moves")
local Runes = Harness.module(Configs .. "RuneConfig")
local Weapons = Harness.module(Configs .. "WeaponConfig")
local Islands = Harness.module(Configs .. "IslandConfig")
local Mobs = Harness.module(Configs .. "MobConfig")
local Races = Harness.module(Configs .. "RaceConfig")
local Titles = Harness.module(Configs .. "TitleConfig")
local Shop = Harness.module(Configs .. "ShopConfig")
local Sea = Harness.module(Configs .. "SeaConfig")
local Money = Harness.module(Configs .. "MonetizationConfig")
local Formula = Harness.module("ReplicatedStorage/Shared/Formula")

test("everything with an id has a name", function()
	local missing = {}
	local function need(kind: string, id: string?)
		if id and id ~= "" and not (Names[kind] and Names[kind][id]) then
			table.insert(missing, kind .. "." .. id)
		end
	end
	local function all(kind: string, list: any)
		for id in list do
			need(kind, id)
		end
	end
	all("Rune", Runes.Runes)
	all("RuneNote", Runes.Runes)
	for _, rune in Runes.Runes do
		need("Rarity", rune.Rarity)
		need("Type", rune.Type)
		all("Bonus", rune.Passive or {})
	end
	for _, class in Weapons.Classes do
		all(class, Weapons[class])
		need("Slot", class)
	end
	all("Accessory", Weapons.Accessory)
	all("Mob", Mobs.Mobs or Mobs)
	all("Island", Islands.Islands)
	all("Race", Races.Races)
	all("RaceNote", Races.Races)
	all("Title", Titles.Titles)
	all("Ability", Shop.Abilities)
	all("AbilityNote", Shop.Abilities)
	all("Boat", Sea.Boats)
	all("Pass", Money.Passes)
	all("PassNote", Money.Passes)
	all("Product", Money.Products)
	for _, race in Races.Races do
		for _, passive in race.Passive do
			all("Bonus", passive)
		end
	end
	for _, title in Titles.Titles do
		all("Bonus", title.Bonus or {})
	end
	for _, item in Weapons.Accessory do
		all("Bonus", item.Bonus or {})
	end
	table.sort(missing)
	equal(table.concat(missing, ", "), "")
end)

test("every move of every rune and weapon has a name", function()
	local missing = {}
	local function check(class: string, id: string)
		for key in Formula.moves(class, id) do
			if key ~= "M1" and not (Moves[id] and Moves[id][key]) then
				table.insert(missing, class .. "." .. id .. "." .. key)
			end
		end
	end
	for id in Runes.Runes do
		check("Rune", id)
	end
	for _, class in Weapons.Classes do
		for id in Weapons[class] do
			check(class, id)
		end
	end
	table.sort(missing)
	equal(table.concat(missing, ", "), "")
end)

test("ids point at things that exist", function()
	local bad = {}
	local function want(found: any, what: string)
		if not found then
			table.insert(bad, what)
		end
	end
	local mobs = Mobs.Mobs or Mobs
	for id, island in Islands.Islands do
		for _, camp in island.Camps do
			want(mobs[camp.Mob], id .. " camp " .. tostring(camp.Mob))
		end
		want(not island.Boss or mobs[island.Boss.Mob or island.Boss], id .. " boss")
	end
	for id, mob in mobs do
		for _, drop in mob.Drops or {} do
			local group = if drop.Kind == "Accessory" then Weapons.Accessory elseif drop.Kind == "Material" then Names.Material else Weapons[drop.Kind]
			want(group and group[drop.Id], id .. " drop " .. tostring(drop.Kind) .. " " .. tostring(drop.Id))
		end
	end
	for id, title in Titles.Titles do
		want(not title.Boss or mobs[title.Boss], id .. " boss")
	end
	equal(table.concat(bad, ", "), "")
end)
