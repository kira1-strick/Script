--[[
    Blox Fruits Constants & Database (v2.6.4 - Updated Dec 2026)
    Reflects Update 28-30 fruit reworks/renames (Blade, Eagle, Creation,
    Lightning, Tiger, Magnet), updated prices/rarities, renamed LSD swords
    (Saishi, Oroshi, Shizu), and Sea 1-3 boss additions/renames.
]]

local Constants = {}

Constants.PlaceIds = {
    Sea1 = 2753915549,
    Sea2 = 4442272183,
    Sea3 = 7449423635,
}

Constants.SeaNames = {
    [2753915549] = "Sea 1 (First Sea)",
    [4442272183] = "Sea 2 (Second Sea)",
    [7449423635] = "Sea 3 (Third Sea)",
}

Constants.Rarities = {
    Common = 1,
    Uncommon = 2,
    Rare = 3,
    Legendary = 4,
    Mythical = 5,
}

Constants.RarityNames = {
    [1] = "Common",
    [2] = "Uncommon",
    [3] = "Rare",
    [4] = "Legendary",
    [5] = "Mythical",
}

Constants.RarityColors = {
    [1] = 0x808080, -- Gray
    [2] = 0x2ECC71, -- Green
    [3] = 0x3498DB, -- Blue
    [4] = 0x9B59B6, -- Purple
    [5] = 0xE67E22, -- Orange / Mythical Gold
}

Constants.SpecialColors = {
    Mirage = 0x00FFFF,      -- Cyan
    Kitsune = 0x4FC3F7,     -- Light Azure
    FullMoon = 0xF1C40F,    -- Golden Yellow
    Boss = 0xE74C3C,        -- Red
    Elite = 0xFF007F,       -- Deep Pink
    SwordDealer = 0x1ABC9C, -- Teal
}

-- All 42 available Blox Fruits (verified Dec 2026)
Constants.Fruits = {
    -- Mythical (5) - 14 fruits
    ["Dragon"] = { Rarity = 5, Price = 15000000, English = "Dragon" },
    ["Control"] = { Rarity = 5, Price = 9000000, English = "Control" },
    ["Kitsune"] = { Rarity = 5, Price = 8000000, English = "Kitsune" },
    ["Magnet"] = { Rarity = 5, Price = 6000000, English = "Magnet" },
    ["Venom"] = { Rarity = 5, Price = 6000000, English = "Venom" },
    ["Tiger"] = { Rarity = 5, Price = 5000000, English = "Tiger" },
    ["Yeti"] = { Rarity = 5, Price = 5000000, English = "Yeti" },
    ["Spirit"] = { Rarity = 5, Price = 3400000, English = "Spirit" },
    ["Gas"] = { Rarity = 5, Price = 3200000, English = "Gas" },
    ["Shadow"] = { Rarity = 5, Price = 2900000, English = "Shadow" },
    ["Dough"] = { Rarity = 5, Price = 2800000, English = "Dough" },
    ["Mammoth"] = { Rarity = 5, Price = 2700000, English = "Mammoth" },
    ["T-Rex"] = { Rarity = 5, Price = 2700000, English = "T-Rex" },
    ["Gravity"] = { Rarity = 5, Price = 2500000, English = "Gravity" },

    -- Legendary (4) - 11 fruits
    ["Blizzard"] = { Rarity = 4, Price = 2400000, English = "Blizzard" },
    ["Pain"] = { Rarity = 4, Price = 2300000, English = "Pain" },
    ["Lightning"] = { Rarity = 4, Price = 2100000, English = "Lightning" },
    ["Portal"] = { Rarity = 4, Price = 1900000, English = "Portal" },
    ["Phoenix"] = { Rarity = 4, Price = 1800000, English = "Phoenix" },
    ["Sound"] = { Rarity = 4, Price = 1700000, English = "Sound" },
    ["Spider"] = { Rarity = 4, Price = 1500000, English = "Spider" },
    ["Creation"] = { Rarity = 4, Price = 1400000, English = "Creation" },
    ["Love"] = { Rarity = 4, Price = 1300000, English = "Love" },
    ["Buddha"] = { Rarity = 4, Price = 1200000, English = "Buddha" },
    ["Quake"] = { Rarity = 4, Price = 1000000, English = "Quake" },

    -- Rare (3) - 4 fruits
    ["Magma"] = { Rarity = 3, Price = 960000, English = "Magma" },
    ["Ghost"] = { Rarity = 3, Price = 940000, English = "Ghost" },
    ["Rubber"] = { Rarity = 3, Price = 750000, English = "Rubber" },
    ["Light"] = { Rarity = 3, Price = 650000, English = "Light" },

    -- Uncommon (2) - 6 fruits
    ["Diamond"] = { Rarity = 2, Price = 600000, English = "Diamond" },
    ["Eagle"] = { Rarity = 2, Price = 550000, English = "Eagle" },
    ["Dark"] = { Rarity = 2, Price = 500000, English = "Dark" },
    ["Sand"] = { Rarity = 2, Price = 420000, English = "Sand" },
    ["Ice"] = { Rarity = 2, Price = 350000, English = "Ice" },
    ["Flame"] = { Rarity = 2, Price = 250000, English = "Flame" },

    -- Common (1) - 7 fruits
    ["Spike"] = { Rarity = 1, Price = 180000, English = "Spike" },
    ["Smoke"] = { Rarity = 1, Price = 100000, English = "Smoke" },
    ["Bomb"] = { Rarity = 1, Price = 80000, English = "Bomb" },
    ["Spring"] = { Rarity = 1, Price = 60000, English = "Spring" },
    ["Blade"] = { Rarity = 1, Price = 30000, English = "Blade" },
    ["Spin"] = { Rarity = 1, Price = 7500, English = "Spin" },
    ["Rocket"] = { Rarity = 1, Price = 5000, English = "Rocket" },
}

-- Normalized (lowercase, no spaces/punctuation) alias mapping for legacy workspace names
Constants.FruitAliases = {
    ["chop"] = "Blade",
    ["falcon"] = "Eagle",
    ["barrier"] = "Creation",
    ["rumble"] = "Lightning",
    ["leopard"] = "Tiger",
    ["eastdragon"] = "Dragon",
    ["westdragon"] = "Dragon",
    ["dragoneast"] = "Dragon",
    ["dragonwest"] = "Dragon",
    ["trex"] = "T-Rex",
    ["door"] = "Portal",
    ["kilo"] = "Rocket",
}

-- Elite Pirates (Sea 3)
Constants.EliteBosses = {
    ["Urban"] = { Sea = 3, Title = "Urban the Elite Pirate", English = "Urban" },
    ["Deandre"] = { Sea = 3, Title = "Deandre the Elite Pirate", English = "Deandre" },
    ["Diablo"] = { Sea = 3, Title = "Diablo the Elite Pirate", English = "Diablo" },
}

-- Special / Raid / Island Bosses (includes legacy + renamed names through Update 30/31)
Constants.SpecialBosses = {
    -- Sea 3
    ["rip_indra"] = { Sea = 3, Tier = "Raid", English = "rip_indra" },
    ["rip_indra (True Form)"] = { Sea = 3, Tier = "Raid", English = "rip_indra (True Form)" },
    ["rip_indra True Form"] = { Sea = 3, Tier = "Raid", English = "rip_indra True Form" },
    ["Dough King"] = { Sea = 3, Tier = "Raid", English = "Dough King" },
    ["Tyrant of the Skies"] = { Sea = 3, Tier = "Raid", English = "Tyrant of the Skies" },
    ["Cake Prince"] = { Sea = 3, Tier = "Special", English = "Cake Prince" },
    ["Soul Reaper"] = { Sea = 3, Tier = "Special", English = "Soul Reaper" },
    ["Heaven's Guardian"] = { Sea = 3, Tier = "Boss", English = "Heaven's Guardian" },
    ["Cake Queen"] = { Sea = 3, Tier = "Boss", English = "Cake Queen" },
    ["Beautiful Pirate"] = { Sea = 3, Tier = "Boss", English = "Beautiful Pirate" },
    ["Captain Elephant"] = { Sea = 3, Tier = "Boss", English = "Captain Elephant" },
    ["Stone"] = { Sea = 3, Tier = "Boss", English = "Stone" },
    ["Island Empress"] = { Sea = 3, Tier = "Boss", English = "Island Empress" },
    ["Kilo Admiral"] = { Sea = 3, Tier = "Boss", English = "Kilo Admiral" },

    -- Sea 2
    ["Darkbeard"] = { Sea = 2, Tier = "Raid", English = "Darkbeard" },
    ["Order"] = { Sea = 2, Tier = "Raid", English = "Order" },
    ["Cursed Captain"] = { Sea = 2, Tier = "Special", English = "Cursed Captain" },
    ["Don Swan"] = { Sea = 2, Tier = "Boss", English = "Don Swan" },
    ["Tide Keeper"] = { Sea = 2, Tier = "Boss", English = "Tide Keeper" },
    ["Awakened Ice Admiral"] = { Sea = 2, Tier = "Boss", English = "Awakened Ice Admiral" },
    ["Smoke Admiral"] = { Sea = 2, Tier = "Boss", English = "Smoke Admiral" },
    ["Orbitus"] = { Sea = 2, Tier = "Boss", English = "Orbitus" },
    ["Fajita"] = { Sea = 2, Tier = "Boss", English = "Orbitus (legacy Fajita)" },
    ["Jeremy"] = { Sea = 2, Tier = "Boss", English = "Jeremy" },
    ["Diamond"] = { Sea = 2, Tier = "Boss", English = "Diamond" },

    -- Sea 1
    ["Greybeard"] = { Sea = 1, Tier = "Raid", English = "Greybeard" },
    ["Saber Expert"] = { Sea = 1, Tier = "Special", English = "Saber Expert" },
    ["The Saw"] = { Sea = 1, Tier = "Special", English = "The Saw" },
    ["The Gorilla King"] = { Sea = 1, Tier = "Boss", English = "The Gorilla King" },
    ["Bobby"] = { Sea = 1, Tier = "Boss", English = "Bobby" },
    ["Yeti"] = { Sea = 1, Tier = "Boss", English = "Yeti" },
    ["Mob Leader"] = { Sea = 1, Tier = "Boss", English = "Mob Leader" },
    ["Vice Admiral"] = { Sea = 1, Tier = "Boss", English = "Vice Admiral" },
    ["Warden"] = { Sea = 1, Tier = "Boss", English = "Warden" },
    ["Ice Admiral"] = { Sea = 1, Tier = "Boss", English = "Ice Admiral" },
    ["Magma General"] = { Sea = 1, Tier = "Boss", English = "Magma General" },
    ["Magma Admiral"] = { Sea = 1, Tier = "Boss", English = "Magma General (legacy Magma Admiral)" },
    ["Fishman Lord"] = { Sea = 1, Tier = "Boss", English = "Fishman Lord" },
    ["Sky Warlord"] = { Sea = 1, Tier = "Boss", English = "Sky Warlord" },
    ["Wysper"] = { Sea = 1, Tier = "Boss", English = "Sky Warlord (legacy Wysper)" },
    ["Lightning God"] = { Sea = 1, Tier = "Boss", English = "Lightning God" },
    ["Thunder God"] = { Sea = 1, Tier = "Boss", English = "Lightning God (legacy Thunder God)" },
    ["Cyborg"] = { Sea = 1, Tier = "Boss", English = "Cyborg" },
    -- Note: Chief Warden & Swan were removed in Update 30 (kept out of default list)
}

-- Verified Full Moon texture asset ID used by Blox Fruits Lighting.Sky.MoonTextureId
Constants.VerifiedFullMoonId = "9709149431"
-- Unverified alt ID retained from original repo (only used if Config.StrictFullMoon = false)
Constants.LegacyFullMoonIds = { "9709149431", "9709149052" }

return Constants
