--[[
    Blox Fruits Server Finder - User Configuration (v2.3 Patched)
    Edit directly or toggle in real-time via the UI.
    Settings are persisted to DeltaBlox_Config.json (Bug 3 fix).
]]

local Config = {
    -- Discord Webhook Settings
    WebhookURL = "",
    WebhookEnabled = false,

    -- Fruit Scan Filter
    -- Options: "RareOnly" (Legendary & Mythical), "MythicalOnly", "All"
    FruitFilter = "RareOnly",
    MinFruitRarity = 4, -- 4 = Legendary & Mythical, 5 = Mythical only, 1 = All
    NotifyAllFruits = false,

    -- Boss Detectors
    DetectBosses = true,       -- Regular island bosses (Tier = "Boss")
    DetectEliteBosses = true,  -- Sea 3 Elite Pirates (Urban, Deandre, Diablo)
    DetectRaidBosses = true,   -- Raid & Special bosses (rip_indra, Dough King, Darkbeard, Tyrant of the Skies, etc.)

    -- World Event Detectors
    DetectMirageIsland = false, -- Mirage Island & Kitsune Island
    DetectFullMoon = false,     -- Full Moon texture check (strict verified ID by default)
    StrictFullMoon = true,      -- true = only match verified ID 9709149431 (avoids unverified alt ID)
    DetectSwordDealer = true,   -- Sea 2 Legendary Sword Dealer (Saishi, Oroshi, Shizu)

    -- Optional Read-Only Remote Check (CommF_)
    -- Disabled by default to avoid extra remote calls / network load.
    -- When enabled, only executes read-only "EliteHunter" "Progress" once per server (never auto-buys swords).
    UseRemoteCheck = false,

    -- Server Hopper Settings (Bug 1 & Bug 4 fix)
    AutoHop = false,
    HopDelay = 8,               -- Seconds to wait before hopping (supports fractional/0)
    MaxServerPlayers = 9,       -- Leaves buffer slots on 12-player servers (capped at maxPlayers - 1)
    MinServerPlayers = 2,       -- Skips nearly-empty/closing 1-player servers
    ServerSortOrder = "Asc",    -- "Asc" (low-pop first) or "Desc" (high-pop first)
    ExcludeFullGames = true,    -- Sends excludeFullGames=true to Roblox Games v1 API
    HopMaxPages = 7,            -- Games v1 pagination cap (~700 servers at limit=100)
    ServerPoolTTLSeconds = 45,  -- Reuse fetched candidates in memory before hitting API again
    HopCacheTTLSeconds = 1800,  -- Expire visited JobId cache entries after 30 minutes

    -- Alert / Behavior Settings
    AutoStayOnFind = true,
    AutoTeleport = false,
    SoundAlert = true,
    NotifyInGame = true,
    AlertCooldownSeconds = 120, -- Anti-spam cooldown per target inside the same server JobId

    -- Internal Cache (never persisted to DeltaBlox_Config.json)
    VisitedJobIds = {},
}

return Config
