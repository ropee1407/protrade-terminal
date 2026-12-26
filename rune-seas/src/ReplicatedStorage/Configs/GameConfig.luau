--!strict
-- Core numbers. Anything a designer may want to tune lives in Configs/.
return table.freeze({
	LevelCap = 2500,
	StatCap = 2500,
	PointsPerLevel = 3,
	MasteryCap = 600,
	-- Each mastery level adds this share of damage to its weapon.
	MasteryDamage = 0.0005,

	StartGold = 0,
	QuestKills = 8,

	-- Players
	BaseHealth = 100,
	HealthPerLevel = 4,
	HealthPerGuard = 6,
	BaseEnergy = 100,
	EnergyPerLevel = 0.6,
	EnergyPerStrike = 1.2,
	-- Moves cost Energy * (1 + Level * EnergyCostGrowth).
	EnergyCostGrowth = 0.004,
	EnergyRegen = 0.055,
	HealthRegen = 0.012,
	HealthRegenCalm = 0.05,
	CalmSeconds = 7,
	WalkSpeed = 26,
	JumpPower = 55,

	-- Weapon power = PowerBase + points * PowerPerPoint, then multiplied.
	PowerBase = 10,
	PowerPerPoint = 1.1,
	ComboSteps = 4,
	ComboInterval = 0.32,
	ComboPause = 0.55,
	MeleeReach = 11,

	-- Elemental runes ignore plain hits from weaker monsters.
	ElementalLevelRatio = 1.06,
	ElementalLevelGap = 8,
	-- Rune bearers lose this share of max health per second while swimming.
	DrownShare = 0.06,

	-- PvP
	PvpMinLevel = 20,
	PvpDamage = 0.32,
	PvpRepeatSeconds = 900,
	BountyBase = 1200,
	BountyCap = 30000000,
	CombatTagSeconds = 15,

	-- Aim points further than this from the caster are pulled in.
	MaxAim = 320,
	InterestRadius = 420,
	MobTick = 0.1,

	SeaLevel = 0,
	SeaHalfSize = 3000,

	CrewSize = 12,
	TradeSlots = 4,
	TradeMinLevel = 50,
	-- Both sides of a trade must be within this ratio in total rune price.
	TradeValueRatio = 0.4,

	StorageBase = 6,
	StoragePassBonus = 6,
	RuneCopies = 1,
})
