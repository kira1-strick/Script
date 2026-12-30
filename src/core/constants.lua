--[[
    Blox Fruits Constants & Database
    Compatible with Delta Executor (Mobile & PC)
]]

local Constants = {}

-- Blox Fruits Place IDs
Constants.PlaceIds = {
    Sea1 = 2753915549,
    Sea2 = 4442272183,
    Sea3 = 7449423635,
}

-- Sea Names mapping
Constants.SeaNames = {
    [2753915549] = "Sea 1 (First Sea)",
    [4442272183] = "Sea 2 (Second Sea)",
    [7449423635] = "Sea 3 (Third Sea)",
}

-- Rarity Enums & Metadata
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

-- Embed Colors (Hexadecimal integers for Discord)
Constants.RarityColors = {
    [1] = 0x808080, -- Gray
    [2] = 0x2ECC71, -- Green
    [3] = 0x3498DB, -- Blue
    [4] = 0x9B59B6, -- Purple
    [5] = 0xE67E22, -- Orange / Mythical Gold
}

Constants.SpecialColors = {
    Mirage = 0x00FFFF,   -- Cyan
    FullMoon = 0xF1C40F, -- Golden Yellow
    Boss = 0xE74C3C,     -- Red
    Elite = 0xFF007F,    -- Deep Pink
    SwordDealer = 0x1ABC9C, -- Teal
}

-- Comprehensive Fruit Rarity Table (All Blox Fruits up to Update 24 / Latest)
Constants.Fruits = {
    -- Mythical (5)
    ["Kitsune"] = { Rarity = 5, Price = 8000000, English = "Kitsune" },
    ["Dragon"] = { Rarity = 5, Price = 5000000, English = "Dragon" },
    ["Leopard"] = { Rarity = 5, Price = 5000000, English = "Leopard" },
    ["Yeti"] = { Rarity = 5, Price = 5000000, English = "Yeti" },
    ["Gas"] = { Rarity = 5, Price = 4200000, English = "Gas" },
    ["T-Rex"] = { Rarity = 5, Price = 2700000, English = "T-Rex" },
    ["Mammoth"] = { Rarity = 5, Price = 2700000, English = "Mammoth" },
    ["Dough"] = { Rarity = 5, Price = 2800000, English = "Dough" },
    ["Shadow"] = { Rarity = 5, Price = 2900000, English = "Shadow" },
    ["Venom"] = { Rarity = 5, Price = 3000000, English = "Venom" },
    ["Control"] = { Rarity = 5, Price = 3200000, English = "Control" },
    ["Spirit"] = { Rarity = 5, Price = 3400000, English = "Spirit" },
    ["Gravity"] = { Rarity = 5, Price = 2500000, English = "Gravity" },

    -- Legendary (4)
    ["Blizzard"] = { Rarity = 4, Price = 2400000, English = "Blizzard" },
    ["Pain"] = { Rarity = 4, Price = 2300000, English = "Pain" },
    ["Sound"] = { Rarity = 4, Price = 1700000, English = "Sound" },
    ["Phoenix"] = { Rarity = 4, Price = 1800000, English = "Phoenix" },
    ["Portal"] = { Rarity = 4, Price = 1900000, English = "Portal" },
    ["Rumble"] = { Rarity = 4, Price = 2100000, English = "Rumble" },
    ["Spider"] = { Rarity = 4, Price = 1500000, English = "Spider" },
    ["Love"] = { Rarity = 4, Price = 1300000, English = "Love" },
    ["Buddha"] = { Rarity = 4, Price = 1200000, English = "Buddha" },
    ["Quake"] = { Rarity = 4, Price = 1000000, English = "Quake" },
    ["Magma"] = { Rarity = 4, Price = 850000, English = "Magma" },

    -- Rare (3)
    ["Ghost"] = { Rarity = 3, Price = 940000, English = "Ghost" },
    ["Barrier"] = { Rarity = 3, Price = 800000, English = "Barrier" },
    ["Rubber"] = { Rarity = 3, Price = 750000, English = "Rubber" },
    ["Light"] = { Rarity = 3, Price = 650000, English = "Light" },
    ["Diamond"] = { Rarity = 3, Price = 600000, English = "Diamond" },

    -- Uncommon (2)
    ["Dark"] = { Rarity = 2, Price = 500000, English = "Dark" },
    ["Sand"] = { Rarity = 2, Price = 420000, English = "Sand" },
    ["Ice"] = { Rarity = 2, Price = 350000, English = "Ice" },
    ["Falcon"] = { Rarity = 2, Price = 300000, English = "Falcon" },
    ["Flame"] = { Rarity = 2, Price = 250000, English = "Flame" },
    ["Spike"] = { Rarity = 2, Price = 180000, English = "Spike" },

    -- Common (1)
    ["Smoke"] = { Rarity = 1, Price = 100000, English = "Smoke" },
    ["Bomb"] = { Rarity = 1, Price = 80000, English = "Bomb" },
    ["Spring"] = { Rarity = 1, Price = 60000, English = "Spring" },
    ["Chop"] = { Rarity = 1, Price = 30000, English = "Chop" },
    ["Spin"] = { Rarity = 1, Price = 7500, English = "Spin" },
    ["Rocket"] = { Rarity = 1, Price = 5000, English = "Rocket" },
}

-- Boss Lists Categorized by Importance & Sea
Constants.EliteBosses = {
    ["Urban"] = { Sea = 3, Title = "Urban the Elite Pirate", English = "Urban" },
    ["Deandre"] = { Sea = 3, Title = "Deandre the Elite Pirate", English = "Deandre" },
    ["Diablo"] = { Sea = 3, Title = "Diablo the Elite Pirate", English = "Diablo" },
}

Constants.SpecialBosses = {
    -- Sea 3 Special/Raid Bosses
    ["rip_indra"] = { Sea = 3, Tier = "Raid", English = "rip_indra" },
    ["rip_indra (True Form)"] = { Sea = 3, Tier = "Raid", English = "rip_indra (True Form)" },
    ["Dough King"] = { Sea = 3, Tier = "Raid", English = "Dough King" },
    ["Cake Prince"] = { Sea = 3, Tier = "Special", English = "Cake Prince" },
    ["Soul Reaper"] = { Sea = 3, Tier = "Special", English = "Soul Reaper" },
    ["Cake Queen"] = { Sea = 3, Tier = "Boss", English = "Cake Queen" },
    ["Beautiful Pirate"] = { Sea = 3, Tier = "Boss", English = "Beautiful Pirate" },
    ["Captain Elephant"] = { Sea = 3, Tier = "Boss", English = "Captain Elephant" },
    ["Stone"] = { Sea = 3, Tier = "Boss", English = "Stone" },
    ["Island Empress"] = { Sea = 3, Tier = "Boss", English = "Island Empress" },
    ["Kilo Admiral"] = { Sea = 3, Tier = "Boss", English = "Kilo Admiral" },

    -- Sea 2 Special Bosses
    ["Darkbeard"] = { Sea = 2, Tier = "Raid", English = "Darkbeard" },
    ["Cursed Captain"] = { Sea = 2, Tier = "Special", English = "Cursed Captain" },
    ["Order"] = { Sea = 2, Tier = "Raid", English = "Order" },
    ["Don Swan"] = { Sea = 2, Tier = "Boss", English = "Don Swan" },
    ["Tide Keeper"] = { Sea = 2, Tier = "Boss", English = "Tide Keeper" },
    ["Awakened Ice Admiral"] = { Sea = 2, Tier = "Boss", English = "Awakened Ice Admiral" },
    ["Smoke Admiral"] = { Sea = 2, Tier = "Boss", English = "Smoke Admiral" },
    ["Fajita"] = { Sea = 2, Tier = "Boss", English = "Fajita" },
    ["Jeremy"] = { Sea = 2, Tier = "Boss", English = "Jeremy" },
    ["Diamond"] = { Sea = 2, Tier = "Boss", English = "Diamond" },

    -- Sea 1 Special Bosses
    ["Saber Expert"] = { Sea = 1, Tier = "Special", English = "Saber Expert" },
    ["The Saw"] = { Sea = 1, Tier = "Special", English = "The Saw" },
    ["Greybeard"] = { Sea = 1, Tier = "Raid", English = "Greybeard" },
    ["The Gorilla King"] = { Sea = 1, Tier = "Boss", English = "The Gorilla King" },
    ["Bobby"] = { Sea = 1, Tier = "Boss", English = "Bobby" },
    ["Yeti"] = { Sea = 1, Tier = "Boss", English = "Yeti" },
    ["Mob Leader"] = { Sea = 1, Tier = "Boss", English = "Mob Leader" },
    ["Vice Admiral"] = { Sea = 1, Tier = "Boss", English = "Vice Admiral" },
    ["Warden"] = { Sea = 1, Tier = "Boss", English = "Warden" },
    ["Chief Warden"] = { Sea = 1, Tier = "Boss", English = "Chief Warden" },
    ["Swan"] = { Sea = 1, Tier = "Boss", English = "Swan" },
    ["Magma Admiral"] = { Sea = 1, Tier = "Boss", English = "Magma Admiral" },
    ["Fishman Lord"] = { Sea = 1, Tier = "Boss", English = "Fishman Lord" },
    ["Wysper"] = { Sea = 1, Tier = "Boss", English = "Wysper" },
    ["Thunder God"] = { Sea = 1, Tier = "Boss", English = "Thunder God" },
    ["Cyborg"] = { Sea = 1, Tier = "Boss", English = "Cyborg" },
}

-- Full Moon Moon Texture IDs used by Blox Fruits skybox
Constants.FullMoonAssetIds = {
    ["rbxassetid://9709149431"] = true,
    ["rbxassetid://9709149052"] = true,
    ["http://www.roblox.com/asset/?id=9709149431"] = true,
    ["http://www.roblox.com/asset/?id=9709149052"] = true,
    ["9709149431"] = true,
    ["9709149052"] = true,
}

return Constants
