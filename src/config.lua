--[[
    Blox Fruits Server Finder - User Configuration
    You can edit this file directly, or adjust settings in real-time through the UI.
]]

local Config = {
    -- Discord Webhook Settings
    -- Paste your Discord Webhook URL between the quotation marks (optional).
    WebhookURL = "",
    WebhookEnabled = false,

    -- Fruit Scan Filter
    -- Options: "RareOnly" (Mythical and Legendary fruits only), "All" (all fruits), "MythicalOnly".
    FruitFilter = "RareOnly",
    MinFruitRarity = 4, -- 4 = Legendary & Mythical (Kitsune, Dragon, Leopard, Dough, Portal, Buddha, etc.)
    NotifyAllFruits = false,

    -- Boss Detectors
    DetectBosses = true,
    DetectEliteBosses = true, -- Sea 3 Elite Hunters (Urban, Deandre, Diablo)
    DetectRaidBosses = true,  -- rip_indra, Dough King, Darkbeard, etc.

    -- World Event Detectors (Disabled by default as requested, can be toggled via UI)
    DetectMirageIsland = false,
    DetectFullMoon = false,
    DetectSwordDealer = true, -- Sea 2 Legendary Sword Dealer (Shisui, Wando, Saddi)

    -- Server Hopper Settings
    AutoHop = false,
    HopDelay = 5,             -- Seconds to scan the server before moving to the next one.
    MaxServerPlayers = 11,     -- Avoid nearly full servers (the usual maximum is 12 players).
    MinServerPlayers = 1,      -- Optionally avoid completely empty servers.

    -- Behavior on Finding Rare Target (Switchable Mode)
    AutoStayOnFind = true,    -- Stop hopping and stay in the server when a rare target is found.
    AutoTeleport = false,     -- Automatically teleport directly to the fruit or boss location.
    SoundAlert = true,        -- Play an alert sound when a rare target is found.
    NotifyInGame = true,      -- Show in-game notifications.

    -- Internal Cache
    VisitedJobIds = {},
}

return Config
