--!strict
-- Looks up every line a player can read. Config files hold "English|Thai".
local Configs = script.Parent.Parent.Configs
local Names: { [string]: { [string]: string } } = require(Configs.Text.Names) :: any
local Moves: { [string]: { [string]: string } } = require(Configs.Text.Moves) :: any
local Ui: { [string]: string } = require(Configs.Text.Ui) :: any

export type Lang = "en" | "th"

local Text = { Lang = "en" :: Lang }

local function pick(line: string, lang: Lang?): string
	local cut = string.find(line, "|", 1, true)
	if not cut then
		return line
	end
	if (lang or Text.Lang) == "th" then
		return string.sub(line, cut + 1)
	end
	return string.sub(line, 1, cut - 1)
end

-- Fills {name} placeholders.
local function fill(line: string, args: { [string]: any }?): string
	if not args then
		return line
	end
	return (string.gsub(line, "{(%w+)}", function(key: string)
		local value = args[key]
		return if value == nil then "" else tostring(value)
	end))
end

function Text.name(kind: string, id: string, lang: Lang?): string
	local group = Names[kind]
	local line = group and group[id]
	return if line then pick(line, lang) else id
end

function Text.move(weapon: string, key: string, lang: Lang?): string
	local group = Moves[weapon]
	local line = group and group[key]
	return if line then pick(line, lang) else key
end

function Text.ui(key: string, args: { [string]: any }?, lang: Lang?): string
	local line = Ui[key]
	return if line then fill(pick(line, lang), args) else key
end

-- Argument values of the form { "Kind", "Id" } become localized names.
function Text.notice(key: string, args: { [string]: any }?, lang: Lang?): string
	local resolved: { [string]: any } = {}
	for name, value in args or {} do
		if type(value) == "table" then
			resolved[name] = Text.name(value[1], value[2], lang)
		elseif type(value) == "number" then
			resolved[name] = Text.number(value)
		else
			resolved[name] = value
		end
	end
	return Text.ui(key, resolved, lang)
end

-- 1234567 -> 1,234,567
function Text.number(value: number): string
	local digits = string.format("%d", math.floor(value + 0.5))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	return (string.gsub(out, "^(%-?),", "%1"))
end

-- 1234567 -> 1.23M
function Text.short(value: number): string
	for _, unit in { { 1e9, 2, "B" }, { 1e6, 2, "M" }, { 1e4, 1, "K" } } :: { { any } } do
		if value >= unit[1] then
			local scaled = value / (if unit[3] == "K" then 1e3 else unit[1])
			-- 30.0K reads better as 30K. Rounding down never promises more than there is.
			local step = 10 ^ unit[2]
			local text = string.format("%." .. unit[2] .. "f", math.floor(scaled * step + 1e-6) / step)
			return (string.gsub(string.gsub(text, "0+$", ""), "%.$", "")) .. unit[3]
		end
	end
	return Text.number(value)
end

function Text.clock(seconds: number): string
	local whole = math.max(0, math.floor(seconds))
	if whole >= 3600 then
		return string.format("%d:%02d:%02d", whole // 3600, whole % 3600 // 60, whole % 60)
	end
	return string.format("%d:%02d", whole // 60, whole % 60)
end

return Text
